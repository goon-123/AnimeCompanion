//! Shared kotlinx.serialization and buffered-source compatibility.
use super::{abstract_function, JValue, NatErr, Vm};

pub(super) fn json_decode_sequentially(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::{JsonVal, Native};
    let sequential = match native(vm, args[0]) {
        Some(Native::JsonDecoder { element, .. }) => {
            matches!(native(vm, *element), Some(Native::Json(JsonVal::Array(_))))
        }
        _ => false,
    };
    Ok(JValue::Int(i32::from(sequential)))
}
pub(super) fn json_decode_boolean(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::{
        error::JvmError,
        object::{JsonVal, Native},
    };
    if vm.budget <= 0 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= 1;
    let element = match native(vm, args[0]) {
        Some(Native::JsonDecoder { element, .. }) => *element,
        _ => return Err(abstract_json_error(vm)),
    };
    match native(vm, element) {
        Some(Native::Json(JsonVal::Bool(value))) => Ok(JValue::Int(i32::from(*value))),
        _ => Err(NatErr::Throw(vm.throwable_of(
            "Lkotlinx/serialization/SerializationException;",
            "Expected a JSON boolean",
        ))),
    }
}
pub(super) fn json_element_index(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    super::serialization_elements_compat::normalize_aliases(vm, args)?;
    use dexvm::vm::object::{JsonVal, Native};
    // Read in place: copying the decoder, the descriptor and the object for
    // every field made each object cost the square of its size, and an
    // object holding a long list copied the whole list per field.
    let (element, index) = match native(vm, args[0]) {
        Some(Native::JsonDecoder { element, index, .. }) => (*element, *index),
        _ => return Err(abstract_json_error(vm)),
    };
    let (
        Some(Native::SerialDescriptor {
            elements: names, ..
        }),
        Some(Native::Json(JsonVal::Object(members))),
    ) = (native(vm, args[1]), native(vm, element))
    else {
        return Err(abstract_json_error(vm));
    };
    let start = index.max(0) as usize;
    let count = members.len();
    let found = members
        .iter()
        .enumerate()
        .skip(start)
        .find_map(|(offset, (name, _))| {
            names
                .iter()
                .position(|n| n == name)
                .map(|position| (offset, position))
        });
    // Mihon injects `Json { explicitNulls = false }`, which Keiyoushi's
    // `parseAs` uses: a required (non-default) member that is absent decodes
    // as null. Report each absent required member once after the present
    // ones; a non-nullable read of it still fails as a missing field.
    let absent: Vec<bool> = if found.is_none() {
        names
            .iter()
            .map(|wanted| !members.iter().any(|(name, _)| name == wanted))
            .collect()
    } else {
        vec![]
    };
    let decoder = args[0].as_obj();
    if let Some((offset, position)) = found {
        set_decoder_index(vm, decoder, offset + 1);
        return Ok(JValue::Int(position as i32));
    }
    if start < count {
        set_decoder_index(vm, decoder, count);
    }
    let optional = element_optional_flags(vm, args[1]);
    let mut position = start.max(count) - count;
    while position < absent.len() {
        set_decoder_index(vm, decoder, count + position + 1);
        if absent[position]
            && optional
                .as_ref()
                .is_some_and(|flags| flags.get(position) == Some(&false))
        {
            ABSENT_REQUIRED.with(|set| set.borrow_mut().insert((decoder, position as i32)));
            return Ok(JValue::Int(position as i32));
        }
        position += 1;
    }
    ABSENT_REQUIRED.with(|set| set.borrow_mut().retain(|(owner, _)| *owner != decoder));
    Ok(JValue::Int(-1))
}

/// An object's native payload, borrowed.
fn native(vm: &Vm, value: JValue) -> Option<&dexvm::vm::object::Native> {
    match value {
        JValue::Obj(id) => vm.arena.objects.get(id as usize)?.native.as_ref(),
        _ => None,
    }
}

thread_local! {
    /// (decoder object, element index) pairs reported as absent-but-required.
    static ABSENT_REQUIRED: std::cell::RefCell<std::collections::HashSet<(u32, i32)>> =
        std::cell::RefCell::new(std::collections::HashSet::new());
}

/// Forgets decoders an earlier operation left half way. Object ids are
/// reused, and every source on this thread shares the set.
pub(super) fn begin_operation() {
    ABSENT_REQUIRED.with(|set| set.borrow_mut().clear());
}

fn set_decoder_index(vm: &mut Vm, decoder: u32, value: usize) {
    if let Some(dexvm::vm::object::Native::JsonDecoder { index, .. }) =
        &mut vm.arena.objects[decoder as usize].native
    {
        *index = value as i32;
    }
}

/// `addElement(name, isOptional)` flags kept beside the descriptor. Unknown
/// descriptors return `None`, which keeps the previous strict behaviour.
fn element_optional_flags(vm: &Vm, descriptor: JValue) -> Option<Vec<bool>> {
    use dexvm::vm::object::{ArrayData, Native};
    let JValue::Obj(object) = descriptor else {
        return None;
    };
    let flags = vm
        .arena
        .objects
        .get(object as usize)?
        .fields
        .get(1)
        .copied()?;
    let JValue::Obj(flags) = flags else {
        return None;
    };
    match &vm.arena.objects.get(flags as usize)?.native {
        Some(Native::Array(ArrayData::Bool(values))) => Some(values.clone()),
        _ => None,
    }
}

/// Consumes an absent-required marker for this element, if any.
fn take_absent_required(args: &[JValue]) -> bool {
    let (JValue::Obj(decoder), Some(index)) = (args[0], args.get(2)) else {
        return false;
    };
    let index = index.as_int();
    ABSENT_REQUIRED.with(|set| set.borrow_mut().remove(&(decoder, index)))
}

fn missing_field(vm: &mut Vm, args: &[JValue]) -> NatErr {
    let index = args.get(2).map_or(-1, |value| value.as_int());
    let descriptor = args.get(1).copied().unwrap_or(JValue::Null);
    missing_fields(vm, descriptor, &[index.max(0) as usize])
}

/// kotlinx's MissingFieldException text, naming the absent members.
fn missing_fields(vm: &mut Vm, descriptor: JValue, indices: &[usize]) -> NatErr {
    use dexvm::vm::object::Native;
    let message = match vm.payload_of(descriptor) {
        Some(Native::SerialDescriptor { elements, name, .. }) if !indices.is_empty() => {
            let names: Vec<String> = indices
                .iter()
                .take(20)
                .map(|&index| elements.get(index).cloned().unwrap_or_default())
                .collect();
            if let [field] = names.as_slice() {
                format!(
                    "Field '{field}' is required for type with serial name '{name}', but it was missing"
                )
            } else {
                format!(
                    "Fields [{}] are required for type with serial name '{name}', but they were missing",
                    names.join(", ")
                )
            }
        }
        _ => "required serialized field is missing".to_owned(),
    };
    NatErr::Throw(vm.throwable_of("Lkotlinx/serialization/SerializationException;", &message))
}

/// `PluginExceptionsKt.throwMissingFieldException(seen, goldenMask, descriptor)`.
pub(super) fn throw_missing_field(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let missing = (args[1].as_int() & !args[0].as_int()) as u32;
    let indices: Vec<usize> = (0..32).filter(|bit| missing & (1 << bit) != 0).collect();
    Err(missing_fields(vm, args[2], &indices))
}

/// `throwArrayMissingFieldException(seenArray, goldenMaskArray, descriptor)`
/// for classes with more than 32 members.
pub(super) fn throw_array_missing_field(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::{ArrayData, Native};
    let ints = |value: Option<Native>| match value {
        Some(Native::Array(ArrayData::Int(values))) => values,
        _ => Vec::new(),
    };
    let seen = ints(vm.payload_of(args[0]));
    let golden = ints(vm.payload_of(args[1]));
    let mut indices = Vec::new();
    for (word, mask) in golden.iter().enumerate() {
        let missing = (mask & !seen.get(word).copied().unwrap_or(0)) as u32;
        indices.extend(
            (0..32)
                .filter(|bit| missing & (1 << bit) != 0)
                .map(|bit| word * 32 + bit),
        );
    }
    Err(missing_fields(vm, args[2], &indices))
}

/// Non-nullable element reads keep kotlinx's MissingFieldException contract
/// for members that were only reported because they were absent.
macro_rules! absent_aware {
    ($wrapper:ident, $original:ident, $nullable:expr) => {
        pub(super) static $original: std::sync::OnceLock<dexvm::vm::NativeFn> =
            std::sync::OnceLock::new();
        pub(super) fn $wrapper(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
            if take_absent_required(args) {
                if $nullable {
                    return Ok(JValue::Null);
                }
                return Err(missing_field(vm, args));
            }
            let original = *$original.get().ok_or_else(|| abstract_json_error(vm))?;
            original(vm, args)
        }
    };
}
absent_aware!(json_string_element, ORIGINAL_STRING_ELEMENT, false);
absent_aware!(json_int_element, ORIGINAL_INT_ELEMENT, false);
absent_aware!(json_long_element, ORIGINAL_LONG_ELEMENT, false);
absent_aware!(json_float_element, ORIGINAL_FLOAT_ELEMENT, false);
absent_aware!(json_double_element, ORIGINAL_DOUBLE_ELEMENT, false);
absent_aware!(json_boolean_element, ORIGINAL_BOOLEAN_ELEMENT, false);
absent_aware!(
    json_serializable_element,
    ORIGINAL_SERIALIZABLE_ELEMENT,
    false
);
absent_aware!(
    json_nullable_serializable_element,
    ORIGINAL_NULLABLE_SERIALIZABLE_ELEMENT,
    true
);

/// Wraps the decoder's element reads; call after every other JSON override.
pub(super) fn install_absent_required(vm: &mut Vm) -> Result<(), String> {
    const DECODER: &str = "Lkotlinx/serialization/json/internal/StreamingJsonDecoder;";
    const SERIALIZABLE: &str = "(Lkotlinx/serialization/descriptors/SerialDescriptor;ILkotlinx/serialization/DeserializationStrategy;Ljava/lang/Object;)Ljava/lang/Object;";
    let entries: [(
        &'static str,
        &'static str,
        &std::sync::OnceLock<dexvm::vm::NativeFn>,
        dexvm::vm::NativeFn,
    ); 8] = [
        (
            "decodeStringElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Ljava/lang/String;",
            &ORIGINAL_STRING_ELEMENT,
            json_string_element,
        ),
        (
            "decodeIntElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)I",
            &ORIGINAL_INT_ELEMENT,
            json_int_element,
        ),
        (
            "decodeLongElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)J",
            &ORIGINAL_LONG_ELEMENT,
            json_long_element,
        ),
        (
            "decodeFloatElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)F",
            &ORIGINAL_FLOAT_ELEMENT,
            json_float_element,
        ),
        (
            "decodeDoubleElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)D",
            &ORIGINAL_DOUBLE_ELEMENT,
            json_double_element,
        ),
        (
            "decodeBooleanElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Z",
            &ORIGINAL_BOOLEAN_ELEMENT,
            json_boolean_element,
        ),
        (
            "decodeSerializableElement",
            SERIALIZABLE,
            &ORIGINAL_SERIALIZABLE_ELEMENT,
            json_serializable_element,
        ),
        (
            "decodeNullableSerializableElement",
            SERIALIZABLE,
            &ORIGINAL_NULLABLE_SERIALIZABLE_ELEMENT,
            json_nullable_serializable_element,
        ),
    ];
    for (name, sig, slot, wrapper) in entries {
        let key = (vm.intern(DECODER), vm.intern(name), vm.intern(sig));
        let current = *vm
            .natives
            .get(&key)
            .ok_or_else(|| format!("Missing JSON decoder {name}"))?;
        if current as usize != wrapper as usize {
            let _ = slot.set(current);
        }
        vm.register_native(dexvm::vm::NativeEntry {
            class: DECODER,
            name,
            sig,
            instance: true,
            f: wrapper,
        })
        .map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn abstract_json_error(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.throwable_of(
        "Ljava/lang/IllegalArgumentException;",
        "Expected a JSON object and descriptor",
    ))
}

pub(super) static ORIGINAL_LIST_DECODER: std::sync::OnceLock<dexvm::vm::NativeFn> =
    std::sync::OnceLock::new();

pub(super) fn unsupported_serialization(_vm: &mut Vm, _args: &[JValue]) -> Result<JValue, NatErr> {
    Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
        "Unsupported serialization operation".into(),
    )))
}

// Preserve the generated serializer as a GC-traced object field: protobuf
// asks the descriptor for nested types before it invokes their decoders.
pub(super) fn descriptor_init(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::{ArrayData, Native};
    let flags = vm
        .alloc_native("[Z", Native::Array(ArrayData::Bool(Vec::new())))
        .map_err(NatErr::Fatal)?;
    let name = vm.str_of_jvalue(args[1]).unwrap_or_default();
    let object = &mut vm.arena.objects[args[0].as_obj() as usize];
    object.native = Some(dexvm::vm::object::Native::SerialDescriptor {
        name,
        elements: Vec::new(),
        element_annotations: Vec::new(),
    });
    object.fields.push(args[2]);
    object.fields.push(flags);
    Ok(JValue::Null)
}
pub(super) fn descriptor_add_element(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::{ArrayData, Native};
    let name = vm
        .str_of_jvalue(args[1])
        .ok_or_else(|| abstract_json_error(vm))?;
    let flags = vm.arena.objects[args[0].as_obj() as usize]
        .fields
        .get(1)
        .copied()
        .ok_or_else(|| abstract_json_error(vm))?;
    let Some(Native::Array(ArrayData::Bool(flags))) =
        &mut vm.arena.objects[flags.as_obj() as usize].native
    else {
        return Err(abstract_json_error(vm));
    };
    if flags.len() >= 10_000 || vm.budget <= 0 {
        return Err(NatErr::Fatal(dexvm::vm::error::JvmError::BudgetExceeded));
    }
    flags.push(args[2].as_int() != 0);
    vm.budget -= 1;
    let Some(Native::SerialDescriptor {
        elements,
        element_annotations,
        ..
    }) = &mut vm.arena.objects[args[0].as_obj() as usize].native
    else {
        return Err(abstract_json_error(vm));
    };
    elements.push(name);
    element_annotations.push(Vec::new());
    Ok(JValue::Null)
}
pub(super) fn descriptor_element_optional(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::{ArrayData, Native};
    let (name, elements) = match vm.payload_of(args[0]) {
        Some(Native::SerialDescriptor { name, elements, .. }) => {
            (base_name(&name).to_owned(), elements)
        }
        _ => return Err(abstract_json_error(vm)),
    };
    if name.starts_with("kotlinx.serialization.json.")
        || name == "kotlin.collections.LinkedHashMap"
        || name == "kotlin.collections.ArrayList"
    {
        let index = args[1].as_int();
        if index >= 0
            && ((name.ends_with("JsonArray")
                || name.ends_with("JsonObject")
                || name.starts_with("kotlin.collections."))
                || (index as usize) < elements.len())
        {
            return Ok(JValue::Int(0));
        }
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IndexOutOfBoundsException;",
            "Invalid descriptor index",
        )));
    }
    let flags = vm.arena.objects[args[0].as_obj() as usize]
        .fields
        .get(1)
        .copied()
        .ok_or_else(|| abstract_json_error(vm))?;
    let optional = match vm.payload_of(flags) {
        Some(Native::Array(ArrayData::Bool(flags))) => {
            flags.get(args[1].as_int() as usize).copied()
        }
        _ => None,
    }
    .ok_or_else(|| {
        NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IndexOutOfBoundsException;",
            "Invalid descriptor index",
        ))
    })?;
    Ok(JValue::Int(i32::from(optional)))
}
pub(super) fn element_descriptor(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::{ArrayData, Native};
    let JValue::Int(index) = args[1] else {
        return Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
            "Invalid descriptor index".into(),
        )));
    };
    let list = matches!(vm.payload_of(args[0]), Some(Native::SerialDescriptor { name, .. }) if matches!(base_name(&name), "kotlin.collections.ArrayList" | "kotlinx.serialization.json.JsonArray"));
    let map = matches!(vm.payload_of(args[0]), Some(Native::SerialDescriptor { name, .. }) if matches!(base_name(&name), "kotlin.collections.LinkedHashMap" | "kotlinx.serialization.json.JsonObject"));
    let valid = matches!(vm.payload_of(args[0]), Some(Native::SerialDescriptor { elements, .. })
        if index >= 0 && (list || map || (index as usize) < elements.len()));
    if !valid {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IndexOutOfBoundsException;",
            "Invalid descriptor child index",
        )));
    }
    let serializer = vm.arena.objects[args[0].as_obj() as usize]
        .fields
        .first()
        .copied()
        .unwrap_or(JValue::Null);
    if let Some(Native::Array(ArrayData::Obj(children))) = vm.payload_of(serializer) {
        let offset = if list {
            0
        } else if map {
            index as usize % 2
        } else {
            index as usize
        };
        let child = children
            .get(offset)
            .copied()
            .ok_or_else(|| abstract_json_error(vm))?;
        return vm
            .invoke_virtual(
                child,
                "getDescriptor",
                "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
            )
            .map_err(NatErr::Fatal);
    }
    if list {
        return vm
            .invoke_virtual(
                serializer,
                "getDescriptor",
                "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
            )
            .map_err(NatErr::Fatal);
    }
    let (children, nullable) = recording_nullable(vm, |vm| {
        vm.invoke_virtual(
            serializer,
            "childSerializers",
            "()[Lkotlinx/serialization/KSerializer;",
        )
    });
    let children = children.map_err(NatErr::Fatal)?;
    let child = match vm.payload_of(children) {
        Some(Native::Array(ArrayData::Obj(children))) => children.get(index as usize).copied(),
        _ => None,
    }
    .ok_or_else(|| {
        NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IndexOutOfBoundsException;",
            "Invalid descriptor child index",
        ))
    })?;
    let descriptor = vm
        .invoke_virtual(
            child,
            "getDescriptor",
            "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
        )
        .map_err(NatErr::Fatal)?;
    match child {
        JValue::Obj(id) if nullable.contains(&id) => Ok(nullable_descriptor(vm, descriptor)),
        _ => Ok(descriptor),
    }
}

/// The serial name without the `?` kotlinx gives a nullable type's descriptor.
pub(super) fn base_name(name: &str) -> &str {
    name.strip_suffix('?').unwrap_or(name)
}

thread_local! {
    /// While a generated serializer lists its children: the serializers
    /// `getNullable` handed out, so the nullable members can be told apart.
    static NULLABLE_CHILDREN: std::cell::RefCell<Option<Vec<u32>>> =
        const { std::cell::RefCell::new(None) };
}

fn recording_nullable<T>(vm: &mut Vm, run: impl FnOnce(&mut Vm) -> T) -> (T, Vec<u32>) {
    let previous = NULLABLE_CHILDREN.with(|cell| cell.replace(Some(Vec::new())));
    let result = run(vm);
    let recorded = NULLABLE_CHILDREN
        .with(|cell| cell.replace(previous))
        .unwrap_or_default();
    (result, recorded)
}

thread_local! {
    /// The serializers `getNullable` was asked for, so that JSON `null` can
    /// be told apart from a missing value when one of them reads a document.
    static NULLABLE: std::cell::RefCell<std::collections::HashSet<u32>> =
        std::cell::RefCell::new(std::collections::HashSet::new());
}
/// More than any extension holds; a kept session must not grow without end.
const NULLABLE_LIMIT: usize = 4096;

/// Whether a decode of `null` through this serializer answers null, as
/// `serializer.nullable` does upstream.
pub(super) fn reads_null(serializer: JValue) -> bool {
    match serializer {
        JValue::Obj(id) => NULLABLE.with(|seen| seen.borrow().contains(&id)),
        _ => false,
    }
}

/// `BuiltinSerializersKt.getNullable`: the runtime decodes nulls through the
/// serializer itself, so it returns the same serializer, except while a
/// descriptor lists its children: then a copy marks the member as nullable.
pub(super) fn nullable_serializer(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let JValue::Obj(id) = args[0] else {
        return Ok(args[0]);
    };
    NULLABLE.with(|seen| {
        let mut seen = seen.borrow_mut();
        if seen.len() >= NULLABLE_LIMIT {
            seen.clear();
        }
        seen.insert(id);
    });
    if !NULLABLE_CHILDREN.with(|cell| cell.borrow().is_some()) {
        return Ok(args[0]);
    }
    let object = vm.arena.objects[id as usize].clone();
    let copy = vm.arena.alloc(object.class, object.fields, object.native);
    NULLABLE_CHILDREN.with(|cell| {
        if let Some(recorded) = cell.borrow_mut().as_mut() {
            recorded.push(copy);
        }
    });
    Ok(JValue::Obj(copy))
}

/// kotlinx's `SerialDescriptorForNullable`: the same descriptor whose serial
/// name ends in `?` and whose `isNullable` is true.
fn nullable_descriptor(vm: &mut Vm, descriptor: JValue) -> JValue {
    use dexvm::vm::object::Native;
    let JValue::Obj(id) = descriptor else {
        return descriptor;
    };
    let mut object = vm.arena.objects[id as usize].clone();
    match &mut object.native {
        Some(Native::SerialDescriptor { name, .. }) if !name.ends_with('?') => name.push('?'),
        _ => return descriptor,
    }
    JValue::Obj(vm.arena.alloc(object.class, object.fields, object.native))
}

pub(super) fn descriptor_nullable(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::Native;
    let nullable = matches!(
        vm.payload_of(args[0]),
        Some(Native::SerialDescriptor { name, .. }) if name.ends_with('?')
    );
    Ok(JValue::Int(i32::from(nullable)))
}
// Generated, primitive and collection descriptors themselves are not nullable;
// kotlinx.serialization represents nullable types with a separate wrapper.
pub(super) fn descriptor_not_nullable(_vm: &mut Vm, _args: &[JValue]) -> Result<JValue, NatErr> {
    Ok(JValue::Int(0))
}
pub(super) fn empty_serializers_module(vm: &mut Vm, _args: &[JValue]) -> Result<JValue, NatErr> {
    vm.alloc_native(
        "Lkotlinx/serialization/modules/SerializersModule;",
        dexvm::vm::object::Native::SerializersModule { polys: Vec::new() },
    )
    .map_err(NatErr::Fatal)
}
pub(super) fn decode_serializable_value(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    vm.invoke_virtual_args(
        args[1],
        "deserialize",
        "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
        vec![args[0]],
    )
    .map_err(NatErr::Fatal)
}
pub(super) fn buffered_read_byte(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::Native;
    let object = &mut vm.arena.objects[args[0].as_obj() as usize];
    if let Some(Native::OkioBuf { bytes, pos }) = &mut object.native {
        if let Some(byte) = bytes.get(*pos) {
            let byte = *byte;
            *pos += 1;
            return Ok(JValue::Int(byte as i8 as i32));
        }
    }
    Err(NatErr::Throw(vm.throwable_of(
        "Ljava/io/EOFException;",
        "Buffer is exhausted",
    )))
}
pub(super) fn buffered_read_utf8(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::Native;
    let JValue::Long(count) = args[1] else {
        return abstract_function(vm, args);
    };
    if count < 0 {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IllegalArgumentException;",
            "Negative byte count",
        )));
    }
    let count = usize::try_from(count).map_err(|_| {
        NatErr::Throw(vm.throwable_of("Ljava/lang/IllegalArgumentException;", "Invalid byte count"))
    })?;
    let text = match &mut vm.arena.objects[args[0].as_obj() as usize].native {
        Some(Native::OkioBuf { bytes, pos }) if count <= bytes.len().saturating_sub(*pos) => {
            let text = String::from_utf8_lossy(&bytes[*pos..*pos + count]).into_owned();
            *pos += count;
            Some(text)
        }
        _ => None,
    }
    .ok_or_else(|| {
        NatErr::Throw(vm.throwable_of("Ljava/io/EOFException;", "Buffer is exhausted"))
    })?;
    Ok(vm.alloc_string(&text))
}
pub(super) fn byte_array_serializer(vm: &mut Vm, _args: &[JValue]) -> Result<JValue, NatErr> {
    // The protobuf implementation compares this singleton by identity when
    // deciding whether a value is a wire byte string or a nested message.
    let class = vm
        .ensure_class_by_desc("Lkotlinx/serialization/internal/ByteArraySerializer;")
        .map_err(NatErr::Fatal)?;
    if let Some(value) = vm.classes[class as usize].statics.first() {
        return Ok(*value);
    }
    let value = vm
        .alloc_native(
            "Lkotlinx/serialization/internal/ByteArraySerializer;",
            dexvm::vm::object::Native::Opaque,
        )
        .map_err(NatErr::Fatal)?;
    vm.classes[class as usize].statics.push(value);
    vm.classes[class as usize].statics_lazy.push(None);
    Ok(value)
}
/// `ByteArraySerializer.descriptor`: kotlinx's "kotlin.ByteArray", a list
/// with one element. J-Novel's bundled protobuf reader asks for it while it
/// walks a message that has a bytes field. One object, as in kotlinx.
pub(super) fn byte_array_descriptor(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let JValue::Obj(serializer) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    if let Some(descriptor @ JValue::Obj(_)) = vm.arena.objects[serializer as usize].fields.first()
    {
        return Ok(*descriptor);
    }
    let descriptor = vm
        .alloc_native(
            "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
            dexvm::vm::object::Native::SerialDescriptor {
                name: "kotlin.ByteArray".into(),
                elements: vec!["0".into()],
                element_annotations: vec![vec![]],
            },
        )
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[serializer as usize].fields = vec![descriptor];
    Ok(descriptor)
}
/// `ByteArraySerializer.INSTANCE`, the same object `ByteArraySerializer()`
/// returns: a protobuf reader bundled in the extension (J-Novel) compares
/// serializers with it by identity.
pub(super) fn install_byte_array_instance(vm: &mut Vm) -> Result<(), String> {
    const CLASS: &str = "Lkotlinx/serialization/internal/ByteArraySerializer;";
    // Without the class (a trimmed test VM) there is nothing to expose.
    if byte_array_serializer(vm, &[]).is_err() {
        return Ok(());
    }
    let id = vm.ensure_class_by_desc(CLASS).map_err(|e| e.to_string())?;
    let key = (vm.intern("INSTANCE"), vm.intern(CLASS));
    vm.classes[id as usize]
        .static_fields
        .entry(key)
        .or_insert((id, 0));
    let serializer = vm
        .ensure_class_by_desc("Lkotlinx/serialization/KSerializer;")
        .map_err(|e| e.to_string())?;
    if !vm.classes[id as usize].interfaces.contains(&serializer) {
        vm.classes[id as usize].interfaces.push(serializer);
    }
    Ok(())
}
pub(super) fn primitive_descriptor(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::{Native, PrimitiveSerializerKind};
    let name = match vm.payload_of(args[0]) {
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::String)) => "kotlin.String",
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::Int)) => "kotlin.Int",
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::Long)) => "kotlin.Long",
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::Float)) => "kotlin.Float",
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::Double)) => "kotlin.Double",
        _ => return abstract_function(vm, args),
    };
    vm.alloc_native(
        "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        Native::SerialDescriptor {
            name: name.into(),
            elements: vec![],
            element_annotations: vec![],
        },
    )
    .map_err(NatErr::Fatal)
}
pub(super) fn primitive_deserialize(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::{Native, PrimitiveSerializerKind};
    let (method, sig) = match vm.payload_of(args[0]) {
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::String)) => {
            ("decodeString", "()Ljava/lang/String;")
        }
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::Int)) => ("decodeInt", "()I"),
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::Long)) => ("decodeLong", "()J"),
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::Float)) => ("decodeFloat", "()F"),
        Some(Native::PrimitiveSerializer(PrimitiveSerializerKind::Double)) => {
            ("decodeDouble", "()D")
        }
        _ => return abstract_function(vm, args),
    };
    let value = vm
        .invoke_virtual(args[1], method, sig)
        .map_err(NatErr::Fatal)?;
    match value {
        JValue::Int(value) => vm
            .alloc_native("Ljava/lang/Integer;", Native::IntBox(value))
            .map_err(NatErr::Fatal),
        JValue::Long(value) => vm
            .alloc_native("Ljava/lang/Long;", Native::LongBox(value))
            .map_err(NatErr::Fatal),
        JValue::Float(value) => vm
            .alloc_native("Ljava/lang/Float;", Native::FloatBox(value))
            .map_err(NatErr::Fatal),
        JValue::Double(value) => vm
            .alloc_native("Ljava/lang/Double;", Native::DoubleBox(value))
            .map_err(NatErr::Fatal),
        other => Ok(other),
    }
}
pub(super) fn list_descriptor(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::Native;
    let child = match vm.payload_of(args[0]) {
        Some(Native::ArrayListSerializer { child }) => child,
        _ => return abstract_function(vm, args),
    };
    let descriptor = vm
        .alloc_native(
            "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
            Native::SerialDescriptor {
                name: "kotlin.collections.ArrayList".into(),
                elements: vec!["0".into()],
                element_annotations: vec![vec![]],
            },
        )
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[descriptor.as_obj() as usize]
        .fields
        .push(child);
    Ok(descriptor)
}
pub(super) fn list_deserialize(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::{error::JvmError, object::Native};
    if matches!(
        vm.payload_of(args[1]),
        Some(Native::JsonDecoder { .. } | Native::ProtoDecoder { .. })
    ) {
        return ORIGINAL_LIST_DECODER
            .get()
            .ok_or_else(|| NatErr::Fatal(JvmError::Resolution("Missing list decoder".into())))?(
            vm, args,
        );
    }
    let child = match vm.payload_of(args[0]) {
        Some(Native::ArrayListSerializer { child }) => child,
        _ => return abstract_function(vm, args),
    };
    let root = args[0].as_obj() as usize;
    let base = vm.arena.objects[root].fields.len();
    let result = (|| {
        let descriptor = list_descriptor(vm, args)?;
        vm.arena.objects[root].fields.push(descriptor);
        let decoder = vm.invoke_virtual_args(args[1], "beginStructure", "(Lkotlinx/serialization/descriptors/SerialDescriptor;)Lkotlinx/serialization/encoding/CompositeDecoder;", vec![descriptor]).map_err(NatErr::Fatal)?;
        vm.arena.objects[root].fields.push(decoder);
        let list = vm
            .alloc_native("Ljava/util/ArrayList;", Native::List(Vec::new()))
            .map_err(NatErr::Fatal)?;
        vm.arena.objects[root].fields.push(list);
        let sequential = vm
            .invoke_virtual(decoder, "decodeSequentially", "()Z")
            .map_err(NatErr::Fatal)?
            .as_int()
            != 0;
        let count = if sequential {
            vm.invoke_virtual_args(
                decoder,
                "decodeCollectionSize",
                "(Lkotlinx/serialization/descriptors/SerialDescriptor;)I",
                vec![descriptor],
            )
            .map_err(NatErr::Fatal)?
            .as_int()
        } else {
            -1
        };
        if sequential && !(0..=10_000).contains(&count) {
            return Err(NatErr::Fatal(JvmError::Resolution(
                "Invalid collection size".into(),
            )));
        }
        let mut length = 0;
        loop {
            let index = if sequential {
                if length == count {
                    break;
                }
                length
            } else {
                vm.invoke_virtual_args(
                    decoder,
                    "decodeElementIndex",
                    "(Lkotlinx/serialization/descriptors/SerialDescriptor;)I",
                    vec![descriptor],
                )
                .map_err(NatErr::Fatal)?
                .as_int()
            };
            if index == -1 {
                break;
            }
            if index != length || length >= 10_000 {
                return Err(NatErr::Fatal(JvmError::Resolution(
                    "Invalid or oversized collection".into(),
                )));
            }
            let item = vm.invoke_virtual_args(decoder, "decodeSerializableElement", "(Lkotlinx/serialization/descriptors/SerialDescriptor;ILkotlinx/serialization/DeserializationStrategy;Ljava/lang/Object;)Ljava/lang/Object;", vec![descriptor, JValue::Int(index), child, JValue::Null]).map_err(NatErr::Fatal)?;
            if let Some(Native::List(items)) = &mut vm.arena.objects[list.as_obj() as usize].native
            {
                items.push(item);
            }
            length += 1;
        }
        vm.invoke_virtual_args(
            decoder,
            "endStructure",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;)V",
            vec![descriptor],
        )
        .map_err(NatErr::Fatal)?;
        Ok(list)
    })();
    vm.arena.objects[root].fields.truncate(base);
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use dexvm::vm::object::Native;

    #[test]
    fn byte_array_descriptor_is_one_list_named_like_kotlinx() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_native(dexvm::vm::NativeEntry {
            class: "Lkotlinx/serialization/internal/ByteArraySerializer;",
            name: "getDescriptor",
            sig: "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
            instance: true,
            f: byte_array_descriptor,
        })
        .unwrap();
        let serializer = byte_array_serializer(&mut vm, &[]).unwrap();
        let descriptor = byte_array_descriptor(&mut vm, &[serializer]).unwrap();
        assert_eq!(
            byte_array_descriptor(&mut vm, &[serializer]).unwrap(),
            descriptor
        );
        assert!(matches!(
            vm.payload_of(descriptor),
            Some(dexvm::vm::object::Native::SerialDescriptor { name, elements, .. })
                if name == "kotlin.ByteArray" && elements.len() == 1
        ));
    }
    #[test]
    fn byte_array_serializer_instance_is_the_builtin_singleton() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        const CLASS: &str = "Lkotlinx/serialization/internal/ByteArraySerializer;";
        vm.register_native(dexvm::vm::NativeEntry {
            class: CLASS,
            name: "deserialize",
            sig: "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
            instance: true,
            f: unsupported_serialization,
        })
        .unwrap();
        install_byte_array_instance(&mut vm).unwrap();
        let field = dexvm::vm::FieldRef {
            class_desc: vm.intern(CLASS),
            name: vm.intern("INSTANCE"),
            ty: vm.intern(CLASS),
        };
        let instance = vm.static_field_get(field).unwrap();
        assert!(!instance.is_null_ref());
        assert_eq!(byte_array_serializer(&mut vm, &[]).unwrap(), instance);
    }

    #[test]
    fn missing_field_errors_name_the_absent_members() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        let descriptor = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
                Native::SerialDescriptor {
                    name: "app.Title".into(),
                    elements: vec!["id".into(), "name".into(), "cover".into()],
                    element_annotations: vec![vec![], vec![], vec![]],
                },
            )
            .unwrap();
        let message = |vm: &mut Vm, error: NatErr| {
            let NatErr::Throw(thrown) = error else {
                panic!("Expected a thrown exception");
            };
            match &vm.arena.objects[thrown as usize].native {
                Some(Native::Throwable { message, .. }) => message.clone(),
                _ => None,
            }
        };
        let one = throw_missing_field(
            &mut vm,
            &[JValue::Int(0b101), JValue::Int(0b111), descriptor],
        )
        .unwrap_err();
        assert_eq!(
            message(&mut vm, one).as_deref(),
            Some("Field 'name' is required for type with serial name 'app.Title', but it was missing")
        );
        let two = throw_missing_field(
            &mut vm,
            &[JValue::Int(0b001), JValue::Int(0b111), descriptor],
        )
        .unwrap_err();
        assert_eq!(
            message(&mut vm, two).as_deref(),
            Some("Fields [name, cover] are required for type with serial name 'app.Title', but they were missing")
        );
        let nullable = nullable_descriptor(&mut vm, descriptor);
        assert_ne!(nullable, descriptor);
        assert_eq!(
            descriptor_nullable(&mut vm, &[nullable]).unwrap().as_int(),
            1
        );
        assert_eq!(
            descriptor_nullable(&mut vm, &[descriptor])
                .unwrap()
                .as_int(),
            0
        );
    }

    #[test]
    fn scalar_boolean_decoder_distinguishes_false_null_and_wrong_types() {
        use dexvm::vm::object::JsonVal;
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        for (value, expected) in [
            (JsonVal::Bool(true), Some(1)),
            (JsonVal::Bool(false), Some(0)),
            (JsonVal::Null, None),
            (JsonVal::Int(0), None),
            (JsonVal::Str("false".into()), None),
        ] {
            let element = vm
                .alloc_native(
                    "Lkotlinx/serialization/json/JsonPrimitive;",
                    Native::Json(value),
                )
                .unwrap();
            let decoder = vm
                .alloc_native(
                    "Lkotlinx/serialization/json/internal/StreamingJsonDecoder;",
                    Native::JsonDecoder {
                        element,
                        members: None,
                        index: 0,
                        module: None,
                    },
                )
                .unwrap();
            vm.gc(&[decoder.as_obj()]);
            match expected {
                Some(value) => assert_eq!(
                    json_decode_boolean(&mut vm, &[decoder]).unwrap(),
                    JValue::Int(value)
                ),
                None => assert!(matches!(
                    json_decode_boolean(&mut vm, &[decoder]),
                    Err(NatErr::Throw(_))
                )),
            }
            vm.budget = 0;
            assert!(matches!(
                json_decode_boolean(&mut vm, &[decoder]),
                Err(NatErr::Fatal(dexvm::vm::error::JvmError::BudgetExceeded))
            ));
            vm.budget = 1_000;
        }
    }

    #[test]
    fn buffered_reads_consume_exact_bytes_and_preserve_cursor_on_failure() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        let buffer = vm
            .alloc_native(
                "Lokio/BufferedSource;",
                Native::OkioBuf {
                    bytes: vec![0xe2, 0x82, 0xac, 0xff],
                    pos: 0,
                },
            )
            .unwrap();
        assert!(buffered_read_utf8(&mut vm, &[buffer, JValue::Long(5)]).is_err());
        assert!(buffered_read_utf8(&mut vm, &[buffer, JValue::Long(-1)]).is_err());
        let euro = buffered_read_utf8(&mut vm, &[buffer, JValue::Long(3)]).unwrap();
        assert_eq!(vm.str_of_jvalue(euro).as_deref(), Some("€"));
        assert!(matches!(
            buffered_read_byte(&mut vm, &[buffer]).unwrap(),
            JValue::Int(-1)
        ));
        assert!(buffered_read_byte(&mut vm, &[buffer]).is_err());
        assert!(matches!(
            vm.payload_of(buffer),
            Some(Native::OkioBuf { pos: 4, .. })
        ));
    }

    #[test]
    fn generated_descriptor_keeps_its_serializer_alive_across_gc() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        let serializer = vm
            .alloc_native("Ljava/lang/Object;", Native::Opaque)
            .unwrap();
        let descriptor = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
                Native::Opaque,
            )
            .unwrap();
        let name = vm.alloc_string("Owned.model");
        descriptor_init(&mut vm, &[descriptor, name, serializer, JValue::Int(1)]).unwrap();
        vm.gc(&[descriptor.as_obj()]);
        assert!(matches!(vm.payload_of(serializer), Some(Native::Opaque)));
        assert_eq!(
            vm.arena.objects[descriptor.as_obj() as usize].fields[0].as_obj(),
            serializer.as_obj()
        );
        assert!(element_descriptor(&mut vm, &[descriptor, JValue::Int(-1)]).is_err());
        assert!(element_descriptor(&mut vm, &[descriptor, JValue::Int(0)]).is_err());
    }

    #[test]
    fn generated_descriptor_retains_required_and_optional_flags_across_gc() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        let descriptor = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
                Native::Opaque,
            )
            .unwrap();
        let name = vm.alloc_string("Owned.model");
        descriptor_init(&mut vm, &[descriptor, name, JValue::Null, JValue::Int(2)]).unwrap();
        for (name, flag) in [("required", 0), ("optional", 1)] {
            let name = vm.alloc_string(name);
            descriptor_add_element(&mut vm, &[descriptor, name, JValue::Int(flag)]).unwrap();
        }
        vm.gc(&[descriptor.as_obj()]);
        for (index, flag) in [(0, 0), (1, 1)] {
            assert_eq!(
                descriptor_element_optional(&mut vm, &[descriptor, JValue::Int(index)]).unwrap(),
                JValue::Int(flag)
            );
        }
        for index in [-1, 2] {
            assert!(matches!(
                descriptor_element_optional(&mut vm, &[descriptor, JValue::Int(index)]),
                Err(NatErr::Throw(_))
            ));
        }
    }
}
