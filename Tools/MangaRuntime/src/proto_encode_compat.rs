//! `ProtoBuf.encodeToByteArray` for extensions that store their own data as
//! protobuf (Pepper&Carrot keeps its language list in preferences this way).
//!
//! The pinned VM decodes protobuf but refused to encode. This encoder drives
//! the extension's generated serializer through a shim `Encoder` and writes
//! the wire format the VM's decoder reads back: fields numbered by
//! `@ProtoNumber` or position + 1, strings and messages length-delimited,
//! integers as varints, a list as one repeated field (number 1 at the root).
//! The VM's decoder also gains root lists (`decodeFromByteArray<List<T>>`).
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, Native, PrimitiveSerializerKind, WireValue};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::sync::OnceLock;

type R = Result<JValue, NatErr>;

const ENCODER: &str = "Lkotlinx/serialization/protobuf/internal/AniNextProtoEncoder;";
const PROTO_BUF: &str = "Lkotlinx/serialization/protobuf/ProtoBuf;";
const PROTO_DECODER: &str = "Lkotlinx/serialization/protobuf/ProtoDecoder;";
const SERIALIZE: &str = "(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V";
const DESC: &str = "Lkotlinx/serialization/descriptors/SerialDescriptor;";
/// Nested messages and lists deeper than this are refused.
const MAX_DEPTH: i32 = 64;
/// Encoded output larger than this is refused.
const MAX_BYTES: usize = 4 * 1024 * 1024;

// Encoder state: fields [parent encoder or null, field number, mode, depth];
// the payload holds the bytes written so far.
const SLOT: i32 = 0; // nothing written yet: a value or a structure may follow
const MESSAGE: i32 = 1; // a structure: elements go into this encoder's bytes
const LIST: i32 = 2; // a collection: items go into the parent as one field

fn thrown(error: JvmError) -> NatErr {
    match error {
        JvmError::Uncaught(id) => NatErr::Throw(id),
        other => NatErr::Fatal(other),
    }
}

fn iae(vm: &mut Vm, message: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/lang/IllegalArgumentException;", message))
}

fn new_encoder(vm: &mut Vm, parent: JValue, field: i32, depth: i32) -> R {
    if depth > MAX_DEPTH {
        return Err(iae(vm, "Protobuf value is nested too deeply"));
    }
    let class = vm.ensure_class_by_desc(ENCODER).map_err(NatErr::Fatal)?;
    let id = vm.arena.alloc(
        class,
        vec![
            parent,
            JValue::Int(field),
            JValue::Int(SLOT),
            JValue::Int(depth),
        ],
        Some(Native::ByteArrayOutputStream(Vec::new())),
    );
    Ok(JValue::Obj(id))
}

fn state(vm: &mut Vm, encoder: JValue) -> Result<(JValue, i32, i32, i32), NatErr> {
    let JValue::Obj(id) = encoder else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    match vm.arena.objects[id as usize].fields.as_slice() {
        [parent, JValue::Int(field), JValue::Int(mode), JValue::Int(depth)] => {
            Ok((*parent, *field, *mode, *depth))
        }
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}

fn set_mode(vm: &mut Vm, encoder: JValue, mode: i32) {
    if let JValue::Obj(id) = encoder {
        if let Some(slot) = vm.arena.objects[id as usize].fields.get_mut(2) {
            *slot = JValue::Int(mode);
        }
    }
}

fn bytes(vm: &Vm, encoder: JValue) -> Vec<u8> {
    match encoder {
        JValue::Obj(id) => match &vm.arena.objects[id as usize].native {
            Some(Native::ByteArrayOutputStream(bytes)) => bytes.clone(),
            _ => Vec::new(),
        },
        _ => Vec::new(),
    }
}

fn append(vm: &mut Vm, encoder: JValue, data: &[u8]) -> Result<(), NatErr> {
    let JValue::Obj(id) = encoder else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let full = match &mut vm.arena.objects[id as usize].native {
        Some(Native::ByteArrayOutputStream(bytes)) => {
            if bytes.len() + data.len() > MAX_BYTES {
                true
            } else {
                bytes.extend_from_slice(data);
                false
            }
        }
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    if full {
        return Err(iae(vm, "Protobuf value exceeds the size limit"));
    }
    Ok(())
}

fn varint(out: &mut Vec<u8>, mut value: u64) {
    while value >= 0x80 {
        out.push((value as u8) | 0x80);
        value >>= 7;
    }
    out.push(value as u8);
}

/// One field: `(number << 3) | wire type`, then the value.
fn field_bytes(field: i32, value: &WireValue) -> Vec<u8> {
    let mut out = Vec::new();
    let wire = match value {
        WireValue::Varint(_) => 0,
        WireValue::Fixed64(_) => 1,
        WireValue::Bytes(_) => 2,
        WireValue::Fixed32(_) => 5,
    };
    varint(&mut out, (u64::from(field.max(1) as u32) << 3) | wire);
    match value {
        WireValue::Varint(v) => varint(&mut out, *v as u64),
        WireValue::Fixed64(v) => out.extend_from_slice(&v.to_le_bytes()),
        WireValue::Fixed32(v) => out.extend_from_slice(&v.to_le_bytes()),
        WireValue::Bytes(data) => {
            varint(&mut out, data.len() as u64);
            out.extend_from_slice(data);
        }
    }
    out
}

/// The encoder a value at `(encoder, field)` is written into: a list writes
/// its items into its parent (the root list into itself).
fn target(vm: &mut Vm, encoder: JValue) -> Result<(JValue, i32), NatErr> {
    let (parent, field, mode, _) = state(vm, encoder)?;
    if mode == MESSAGE {
        return Err(iae(
            vm,
            "Protobuf message element written without its index",
        ));
    }
    Ok((
        if parent.is_null_ref() {
            encoder
        } else {
            parent
        },
        field,
    ))
}

/// Element `index` of a structure: `@ProtoNumber`, else position + 1. Mirrors
/// the VM decoder, which reads any annotation's int field as the number.
fn element_number(vm: &Vm, descriptor: JValue, index: i32) -> i32 {
    let annotations = match descriptor {
        JValue::Obj(id) => match &vm.arena.objects[id as usize].native {
            Some(Native::SerialDescriptor {
                element_annotations,
                ..
            }) => element_annotations
                .get(index.max(0) as usize)
                .cloned()
                .unwrap_or_default(),
            _ => Vec::new(),
        },
        _ => Vec::new(),
    };
    for annotation in annotations {
        if let JValue::Obj(id) = annotation {
            if let Some(number) =
                vm.arena.objects[id as usize]
                    .fields
                    .iter()
                    .find_map(|f| match f {
                        JValue::Int(n) => Some(*n),
                        _ => None,
                    })
            {
                if number > 0 {
                    return number;
                }
            }
        }
    }
    index + 1
}

/// Where an element of `encoder` goes: (encoder written into, field number).
fn element_target(
    vm: &mut Vm,
    encoder: JValue,
    descriptor: JValue,
    index: i32,
) -> Result<(JValue, i32), NatErr> {
    let (_, _, mode, _) = state(vm, encoder)?;
    if mode == MESSAGE {
        Ok((encoder, element_number(vm, descriptor, index)))
    } else {
        target(vm, encoder)
    }
}

fn write(vm: &mut Vm, into: JValue, field: i32, value: WireValue) -> Result<(), NatErr> {
    let data = field_bytes(field, &value);
    append(vm, into, &data)
}

fn string_value(vm: &mut Vm, value: JValue) -> Result<WireValue, NatErr> {
    let Some(text) = vm.str_of_jvalue(value) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    Ok(WireValue::Bytes(text.into_bytes()))
}

/// A boxed or primitive number as the wire value its serializer writes.
fn primitive_value(
    vm: &mut Vm,
    kind: PrimitiveSerializerKind,
    value: JValue,
) -> Result<WireValue, NatErr> {
    let raw = match vm.payload_of(value) {
        Some(Native::IntBox(v)) => JValue::Int(v),
        Some(Native::LongBox(v)) => JValue::Long(v),
        Some(Native::FloatBox(v)) => JValue::Float(v),
        Some(Native::DoubleBox(v)) => JValue::Double(v),
        _ => value,
    };
    Ok(match (kind, raw) {
        (PrimitiveSerializerKind::String, _) => string_value(vm, value)?,
        (PrimitiveSerializerKind::Int, JValue::Int(v)) => WireValue::Varint(i64::from(v)),
        (PrimitiveSerializerKind::Long, JValue::Long(v)) => WireValue::Varint(v),
        (PrimitiveSerializerKind::Long, JValue::Int(v)) => WireValue::Varint(i64::from(v)),
        (PrimitiveSerializerKind::Float, JValue::Float(v)) => WireValue::Fixed32(v.to_bits()),
        (PrimitiveSerializerKind::Double, JValue::Double(v)) => WireValue::Fixed64(v.to_bits()),
        _ => return Err(iae(vm, "Protobuf value does not match its serializer")),
    })
}

/// Writes `value` through `serializer` as field `field` of `into`.
fn encode_value(
    vm: &mut Vm,
    into: JValue,
    field: i32,
    serializer: JValue,
    value: JValue,
) -> Result<(), NatErr> {
    if value.is_null_ref() {
        return Ok(()); // protobuf omits absent values
    }
    let (_, _, _, depth) = state(vm, into)?;
    match vm.payload_of(serializer) {
        Some(Native::PrimitiveSerializer(kind)) => {
            let wire = primitive_value(vm, kind, value)?;
            return write(vm, into, field, wire);
        }
        Some(Native::ArrayListSerializer { child }) => {
            if let Some(Native::List(items)) = vm.payload_of(value) {
                for item in items {
                    encode_value(vm, into, field, child, item)?;
                }
                return Ok(());
            }
        }
        _ => {}
    }
    let slot = new_encoder(vm, into, field, depth + 1)?;
    vm.invoke_virtual_args(serializer, "serialize", SERIALIZE, vec![slot, value])
        .map_err(thrown)?;
    let (_, _, mode, _) = state(vm, slot)?;
    if mode == MESSAGE {
        let data = bytes(vm, slot);
        write(vm, into, field, WireValue::Bytes(data))?;
    }
    Ok(())
}

// ---- Encoder: a value, a structure or a collection at one field ----

fn begin_structure(vm: &mut Vm, args: &[JValue]) -> R {
    let (_, _, mode, _) = state(vm, args[0])?;
    if mode == SLOT {
        set_mode(vm, args[0], MESSAGE);
        return Ok(args[0]);
    }
    // A structure as an item of a list: a message of its own.
    let (into, field) = target(vm, args[0])?;
    let (_, _, _, depth) = state(vm, args[0])?;
    let child = new_encoder(vm, into, field, depth + 1)?;
    set_mode(vm, child, MESSAGE);
    Ok(child)
}

fn begin_collection(vm: &mut Vm, args: &[JValue]) -> R {
    let (_, _, mode, _) = state(vm, args[0])?;
    if mode != SLOT {
        return Err(iae(vm, "Nested protobuf lists are not supported"));
    }
    set_mode(vm, args[0], LIST);
    Ok(args[0])
}

fn end_structure(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Null)
}

fn encode_slot(vm: &mut Vm, encoder: JValue, value: WireValue) -> R {
    let (into, field) = target(vm, encoder)?;
    write(vm, into, field, value)?;
    Ok(JValue::Null)
}

fn encode_string(vm: &mut Vm, args: &[JValue]) -> R {
    let value = string_value(vm, args[1])?;
    encode_slot(vm, args[0], value)
}
fn encode_int(vm: &mut Vm, args: &[JValue]) -> R {
    let value = WireValue::Varint(i64::from(args[1].as_int()));
    encode_slot(vm, args[0], value)
}
fn encode_long(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Long(v) = args[1] else {
        return Err(iae(vm, "Protobuf long expected"));
    };
    encode_slot(vm, args[0], WireValue::Varint(v))
}
fn encode_float(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Float(v) = args[1] else {
        return Err(iae(vm, "Protobuf float expected"));
    };
    encode_slot(vm, args[0], WireValue::Fixed32(v.to_bits()))
}
fn encode_double(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Double(v) = args[1] else {
        return Err(iae(vm, "Protobuf double expected"));
    };
    encode_slot(vm, args[0], WireValue::Fixed64(v.to_bits()))
}
/// `encodeEnum(descriptor, index)`: the constant's position.
fn encode_enum(vm: &mut Vm, args: &[JValue]) -> R {
    let value = WireValue::Varint(i64::from(args[2].as_int()));
    encode_slot(vm, args[0], value)
}
fn nothing(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Null)
}
fn encode_serializable_value(vm: &mut Vm, args: &[JValue]) -> R {
    let (_, _, mode, _) = state(vm, args[0])?;
    if mode != SLOT {
        let (into, field) = target(vm, args[0])?;
        encode_value(vm, into, field, args[1], args[2])?;
        return Ok(JValue::Null);
    }
    if args[2].is_null_ref() {
        return Ok(JValue::Null);
    }
    if let Some(Native::PrimitiveSerializer(kind)) = vm.payload_of(args[1]) {
        let value = primitive_value(vm, kind, args[2])?;
        return encode_slot(vm, args[0], value);
    }
    vm.invoke_virtual_args(args[1], "serialize", SERIALIZE, vec![args[0], args[2]])
        .map_err(thrown)?;
    Ok(JValue::Null)
}
fn encode_inline(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(args[0])
}
fn true_value(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Int(1))
}

// ---- CompositeEncoder: elements of a structure or items of a list ----

fn element(vm: &mut Vm, args: &[JValue], value: WireValue) -> R {
    let (into, field) = element_target(vm, args[0], args[1], args[2].as_int())?;
    write(vm, into, field, value)?;
    Ok(JValue::Null)
}
fn string_element(vm: &mut Vm, args: &[JValue]) -> R {
    let value = string_value(vm, args[3])?;
    element(vm, args, value)
}
fn int_element(vm: &mut Vm, args: &[JValue]) -> R {
    element(vm, args, WireValue::Varint(i64::from(args[3].as_int())))
}
fn long_element(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Long(v) = args[3] else {
        return Err(iae(vm, "Protobuf long expected"));
    };
    element(vm, args, WireValue::Varint(v))
}
fn float_element(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Float(v) = args[3] else {
        return Err(iae(vm, "Protobuf float expected"));
    };
    element(vm, args, WireValue::Fixed32(v.to_bits()))
}
fn double_element(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Double(v) = args[3] else {
        return Err(iae(vm, "Protobuf double expected"));
    };
    element(vm, args, WireValue::Fixed64(v.to_bits()))
}
fn serializable_element(vm: &mut Vm, args: &[JValue]) -> R {
    let (into, field) = element_target(vm, args[0], args[1], args[2].as_int())?;
    encode_value(vm, into, field, args[3], args[4])?;
    Ok(JValue::Null)
}
fn inline_element(vm: &mut Vm, args: &[JValue]) -> R {
    let (into, field) = element_target(vm, args[0], args[1], args[2].as_int())?;
    let (_, _, _, depth) = state(vm, args[0])?;
    let slot = new_encoder(vm, into, field, depth + 1)?;
    Ok(slot)
}

// ---- entry points ----

fn serializer_arg(vm: &Vm, args: &[JValue]) -> Option<(JValue, JValue)> {
    // (this?, serializer, value[, mask, marker]): the serializer is the first
    // object argument that is not the ProtoBuf receiver (an `Opaque` shim).
    let mut iter = args.iter().copied().skip_while(|v| match v {
        JValue::Obj(id) => matches!(vm.arena.objects[*id as usize].native, Some(Native::Opaque)),
        _ => true,
    });
    let serializer = iter.next()?;
    let value = iter.next()?;
    Some((serializer, value))
}

fn encode_to_byte_array(vm: &mut Vm, args: &[JValue]) -> R {
    let Some((serializer, value)) = serializer_arg(vm, args) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let root = new_encoder(vm, JValue::Null, 1, 0)?;
    // A root value is written as its own fields; a root list as field 1.
    match vm.payload_of(serializer) {
        Some(Native::ArrayListSerializer { child }) => match vm.payload_of(value) {
            Some(Native::List(items)) => {
                for item in items {
                    encode_value(vm, root, 1, child, item)?;
                }
            }
            _ => {
                vm.invoke_virtual_args(serializer, "serialize", SERIALIZE, vec![root, value])
                    .map_err(thrown)?;
            }
        },
        _ => {
            vm.invoke_virtual_args(serializer, "serialize", SERIALIZE, vec![root, value])
                .map_err(thrown)?;
        }
    }
    let data = bytes(vm, root).into_iter().map(|b| b as i8).collect();
    vm.alloc_native("[B", Native::Array(ArrayData::Byte(data)))
        .map_err(NatErr::Fatal)
}

static DECODE_LIST: OnceLock<NativeFn> = OnceLock::new();

/// `ArrayListSerializer.deserialize` at the root of a protobuf message: the
/// list is the repeated field the message starts with.
fn array_list_deserialize(vm: &mut Vm, args: &[JValue]) -> R {
    if let JValue::Obj(id) = args[1] {
        let empty = match &mut vm.arena.objects[id as usize].native {
            Some(Native::ProtoDecoder {
                fields,
                cursor,
                cur_field,
                cur_val,
            }) if cur_field.is_none() && *cursor == 0 => match fields.first() {
                Some((number, value)) => {
                    *cur_field = Some(*number);
                    *cur_val = Some(value.clone());
                    *cursor = 1;
                    false
                }
                None => true,
            },
            _ => false,
        };
        if empty {
            return vm
                .alloc_native("Ljava/util/ArrayList;", Native::List(Vec::new()))
                .map_err(NatErr::Fatal);
        }
    }
    let original = DECODE_LIST.get().copied().ok_or_else(|| {
        NatErr::Fatal(JvmError::Resolution(
            "no ArrayListSerializer decoder".into(),
        ))
    })?;
    original(vm, args)
}

static DECODE_ELEMENT: OnceLock<NativeFn> = OnceLock::new();

/// `decodeNullableSerializableElement`: protobuf omits a null field, so an
/// element that is present decodes like any other.
fn decode_nullable_element(vm: &mut Vm, args: &[JValue]) -> R {
    let original = DECODE_ELEMENT.get().copied().ok_or_else(|| {
        NatErr::Fatal(JvmError::Resolution(
            "no ProtoDecoder element decoder".into(),
        ))
    })?;
    original(vm, args)
}

static DECODE_BYTES: OnceLock<NativeFn> = OnceLock::new();

/// An empty message is a valid encoding of an empty root list.
fn decode_from_byte_array(vm: &mut Vm, args: &[JValue]) -> R {
    if let Some((serializer, data)) = serializer_arg(vm, args) {
        let empty =
            matches!(vm.payload_of(data), Some(Native::Array(ArrayData::Byte(b))) if b.is_empty());
        if empty
            && matches!(
                vm.payload_of(serializer),
                Some(Native::ArrayListSerializer { .. })
            )
        {
            return vm
                .alloc_native("Ljava/util/ArrayList;", Native::List(Vec::new()))
                .map_err(NatErr::Fatal);
        }
    }
    let original = DECODE_BYTES
        .get()
        .copied()
        .ok_or_else(|| NatErr::Fatal(JvmError::Resolution("no ProtoBuf decoder".into())))?;
    original(vm, args)
}

fn wrap(
    vm: &mut Vm,
    class: &'static str,
    name: &'static str,
    sig: &'static str,
    slot: &OnceLock<NativeFn>,
    f: NativeFn,
) -> Result<(), JvmError> {
    let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
    if let Some(current) = vm.natives.get(&key).copied() {
        if current as usize != f as usize {
            let _ = slot.set(current);
        }
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    Ok(())
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let begin = format!("({DESC})Lkotlinx/serialization/encoding/CompositeEncoder;");
    let collection = format!("({DESC}I)Lkotlinx/serialization/encoding/CompositeEncoder;");
    let end = format!("({DESC})V");
    let enumeration = format!("({DESC}I)V");
    let inline = format!("({DESC})Lkotlinx/serialization/encoding/Encoder;");
    let element_sig = |ty: &str| format!("({DESC}I{ty})V");
    let serializable =
        format!("({DESC}ILkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)V");
    let entries: Vec<(String, String, NativeFn)> = vec![
        ("beginStructure".into(), begin, begin_structure),
        ("beginCollection".into(), collection, begin_collection),
        ("endStructure".into(), end, end_structure),
        (
            "encodeString".into(),
            "(Ljava/lang/String;)V".into(),
            encode_string,
        ),
        ("encodeInt".into(), "(I)V".into(), encode_int),
        ("encodeShort".into(), "(S)V".into(), encode_int),
        ("encodeByte".into(), "(B)V".into(), encode_int),
        ("encodeChar".into(), "(C)V".into(), encode_int),
        ("encodeBoolean".into(), "(Z)V".into(), encode_int),
        ("encodeLong".into(), "(J)V".into(), encode_long),
        ("encodeFloat".into(), "(F)V".into(), encode_float),
        ("encodeDouble".into(), "(D)V".into(), encode_double),
        ("encodeEnum".into(), enumeration, encode_enum),
        ("encodeNull".into(), "()V".into(), nothing),
        ("encodeNotNullMark".into(), "()V".into(), nothing),
        ("encodeInline".into(), inline, encode_inline),
        (
            "encodeSerializableValue".into(),
            "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)V".into(),
            encode_serializable_value,
        ),
        (
            "encodeNullableSerializableValue".into(),
            "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)V".into(),
            encode_serializable_value,
        ),
        (
            "encodeStringElement".into(),
            element_sig("Ljava/lang/String;"),
            string_element,
        ),
        ("encodeIntElement".into(), element_sig("I"), int_element),
        ("encodeShortElement".into(), element_sig("S"), int_element),
        ("encodeByteElement".into(), element_sig("B"), int_element),
        ("encodeCharElement".into(), element_sig("C"), int_element),
        ("encodeBooleanElement".into(), element_sig("Z"), int_element),
        ("encodeLongElement".into(), element_sig("J"), long_element),
        ("encodeFloatElement".into(), element_sig("F"), float_element),
        (
            "encodeDoubleElement".into(),
            element_sig("D"),
            double_element,
        ),
        (
            "encodeSerializableElement".into(),
            serializable.clone(),
            serializable_element,
        ),
        (
            "encodeNullableSerializableElement".into(),
            serializable,
            serializable_element,
        ),
        (
            "encodeInlineElement".into(),
            format!("({DESC}I)Lkotlinx/serialization/encoding/Encoder;"),
            inline_element,
        ),
        (
            "shouldEncodeElementDefault".into(),
            format!("({DESC}I)Z"),
            true_value,
        ),
    ];
    for (name, sig, f) in entries {
        let name: &'static str = Box::leak(name.into_boxed_str());
        let sig: &'static str = Box::leak(sig.into_boxed_str());
        vm.register_native(NativeEntry {
            class: ENCODER,
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    // Registering creates the shim class; it is both kinds of encoder.
    let encoder = vm.ensure_class_by_desc(ENCODER)?;
    for interface in [
        "Lkotlinx/serialization/encoding/Encoder;",
        "Lkotlinx/serialization/encoding/CompositeEncoder;",
    ] {
        let interface = vm.ensure_class_by_desc(interface)?;
        if !vm.classes[encoder as usize].interfaces.contains(&interface) {
            vm.classes[encoder as usize].interfaces.push(interface);
        }
    }
    for (class, sig, instance) in [
        (
            PROTO_BUF,
            "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)[B",
            true,
        ),
        (
            "Lkotlinx/serialization/protobuf/ProtoBuf$Default;",
            "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)[B",
            true,
        ),
        (
            "Lkotlinx/serialization/protobuf/ProtoBuf$Companion;",
            "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)[B",
            true,
        ),
    ] {
        vm.register_native(NativeEntry {
            class,
            name: "encodeToByteArray",
            sig,
            instance,
            f: encode_to_byte_array,
        })?;
    }
    wrap(
        vm,
        "Lkotlinx/serialization/internal/ArrayListSerializer;",
        "deserialize",
        "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
        &DECODE_LIST,
        array_list_deserialize,
    )?;
    let element_sig = format!("({DESC}ILkotlinx/serialization/DeserializationStrategy;Ljava/lang/Object;)Ljava/lang/Object;");
    let element_sig: &'static str = Box::leak(element_sig.into_boxed_str());
    let key = (
        vm.intern(PROTO_DECODER),
        vm.intern("decodeSerializableElement"),
        vm.intern(element_sig),
    );
    if let Some(current) = vm.natives.get(&key).copied() {
        let _ = DECODE_ELEMENT.set(current);
        vm.register_native(NativeEntry {
            class: PROTO_DECODER,
            name: "decodeNullableSerializableElement",
            sig: element_sig,
            instance: true,
            f: decode_nullable_element,
        })?;
    }
    wrap(
        vm,
        PROTO_BUF,
        "decodeFromByteArray",
        "(Lkotlinx/serialization/DeserializationStrategy;[B)Ljava/lang/Object;",
        &DECODE_BYTES,
        decode_from_byte_array,
    )?;
    Ok(())
}
