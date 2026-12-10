//! Shared JSON tree serializers and Map encoding. Guest DTO serializers still
//! execute normally; no source IDs, DTO names or website rules are substituted.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, JsonVal, Native};
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;
const SERIALIZERS: &[(&str, &str, &str)] = &[
    (
        "Lkotlinx/serialization/json/JsonElementSerializer;",
        "JsonElement",
        "Lkotlinx/serialization/json/JsonElement$Companion;",
    ),
    (
        "Lkotlinx/serialization/json/JsonPrimitiveSerializer;",
        "JsonPrimitive",
        "Lkotlinx/serialization/json/JsonPrimitive$Companion;",
    ),
    (
        "Lkotlinx/serialization/json/JsonNullSerializer;",
        "JsonNull",
        "Lkotlinx/serialization/json/JsonNull;",
    ),
    (
        "Lkotlinx/serialization/json/JsonLiteralSerializer;",
        "JsonLiteral",
        "Lkotlinx/serialization/json/JsonLiteral;",
    ),
    (
        "Lkotlinx/serialization/json/JsonObjectSerializer;",
        "JsonObject",
        "Lkotlinx/serialization/json/JsonObject$Companion;",
    ),
    (
        "Lkotlinx/serialization/json/JsonArraySerializer;",
        "JsonArray",
        "Lkotlinx/serialization/json/JsonArray$Companion;",
    ),
];
fn thrown(error: JvmError) -> NatErr {
    match error {
        JvmError::Uncaught(o) => NatErr::Throw(o),
        other => NatErr::Fatal(other),
    }
}
fn invalid(vm: &mut Vm, message: &str) -> NatErr {
    NatErr::Throw(vm.err_iae(message))
}
fn kind(vm: &mut Vm, serializer: JValue) -> Result<&'static str, NatErr> {
    let JValue::Obj(id) = serializer else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let desc = vm.str_of(vm.classes[vm.arena.objects[id as usize].class as usize].descriptor);
    SERIALIZERS
        .iter()
        .find(|(class, _, _)| *class == desc)
        .map(|(_, name, _)| *name)
        .ok_or_else(|| invalid(vm, "Invalid JSON serializer"))
}
fn check(vm: &mut Vm, serializer: JValue, value: JValue) -> Result<JsonVal, NatErr> {
    let kind = kind(vm, serializer)?;
    let Some(Native::Json(value)) = vm.payload_of(value) else {
        return Err(invalid(vm, "Expected a JsonElement"));
    };
    let valid = match kind {
        "JsonElement" => true,
        "JsonNull" => matches!(value, JsonVal::Null),
        "JsonObject" => matches!(value, JsonVal::Object(_)),
        "JsonArray" => matches!(value, JsonVal::Array(_)),
        "JsonLiteral" => matches!(
            value,
            JsonVal::Str(_) | JsonVal::Int(_) | JsonVal::Double(_) | JsonVal::Bool(_)
        ),
        _ => !matches!(value, JsonVal::Object(_) | JsonVal::Array(_)),
    };
    if !valid {
        return Err(invalid(vm, "JSON element does not match its serializer"));
    }
    validate(vm, &value, 0)?;
    Ok(value)
}
fn validate(vm: &mut Vm, value: &JsonVal, depth: usize) -> Result<(), NatErr> {
    if depth > 128 || vm.budget <= 0 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= 1;
    match value {
        JsonVal::Double(value) if !value.is_finite() => {
            return Err(invalid(vm, "Non-finite JSON number"))
        }
        JsonVal::Array(values) => {
            if values.len() > 100_000 {
                return Err(NatErr::Fatal(JvmError::BudgetExceeded));
            }
            for value in values {
                validate(vm, value, depth + 1)?;
            }
        }
        JsonVal::Object(values) => {
            if values.len() > 100_000 {
                return Err(NatErr::Fatal(JvmError::BudgetExceeded));
            }
            for (_, value) in values {
                validate(vm, value, depth + 1)?;
            }
        }
        _ => {}
    }
    Ok(())
}
fn deserialize(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::JsonDecoder { element, .. }) = vm.payload_of(args[1]) else {
        return Err(invalid(vm, "JsonElement requires a JSON decoder"));
    };
    let value = check(vm, args[0], element)?;
    if kind(vm, args[0])? == "JsonLiteral" {
        return vm
            .alloc_native(
                "Lkotlinx/serialization/json/JsonLiteral;",
                Native::Json(value),
            )
            .map_err(thrown);
    }
    Ok(element)
}
fn write(vm: &mut Vm, encoder: JValue, value: JsonVal) -> R {
    validate(vm, &value, 0)?;
    let JValue::Obj(id) = encoder else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let Some(Native::JsonEncoder { value: target, .. }) = &mut vm.arena.objects[id as usize].native
    else {
        return Err(invalid(vm, "Expected a JSON encoder"));
    };
    *target = Some(value);
    Ok(JValue::Null)
}
fn serialize(vm: &mut Vm, args: &[JValue]) -> R {
    let value = check(vm, args[0], args[2])?;
    write(vm, args[1], value)
}
fn enum_factory(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Array(ArrayData::Obj(values))) = vm.payload_of(args[1]) else {
        return Err(invalid(vm, "Expected enum values"));
    };
    if values.len() > 4096 || vm.budget <= values.len() as i64 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= values.len() as i64 + 1;
    let aliases = if let Some(value) = args.get(2) {
        match vm.payload_of(*value) {
            Some(Native::Array(ArrayData::Obj(names))) if names.len() == values.len() => {
                Some(names)
            }
            _ => return Err(invalid(vm, "Expected enum serial names")),
        }
    } else {
        None
    };
    let mut names = Vec::with_capacity(values.len());
    for (i, value) in values.iter().enumerate() {
        let alias = aliases.as_ref().map(|v| v[i]).unwrap_or(JValue::Null);
        let name = if alias.is_null_ref() {
            match vm.payload_of(*value) {
                Some(Native::Enum { name, .. }) => name,
                _ => return Err(invalid(vm, "Expected enum constant")),
            }
        } else {
            vm.str_of_jvalue(alias)
                .ok_or_else(|| invalid(vm, "Expected enum serial name"))?
        };
        if name.len() > 4096 || vm.budget <= name.len() as i64 {
            return Err(NatErr::Fatal(JvmError::BudgetExceeded));
        }
        vm.budget -= name.len() as i64 + 1;
        names.push(name);
    }
    let name = vm
        .str_of_jvalue(args[0])
        .ok_or_else(|| invalid(vm, "Expected enum name"))?;
    if name.len() > 4096 || vm.budget <= name.len() as i64 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= name.len() as i64 + 1;
    let result = vm
        .alloc_native(
            "Lkotlinx/serialization/internal/EnumSerializer;",
            Native::EnumSerializer { values, names },
        )
        .map_err(thrown)?;
    vm.arena.objects[result.as_obj() as usize].fields = vec![args[0]];
    Ok(result)
}
fn enum_descriptor(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::EnumSerializer { names, .. }) = vm.payload_of(args[0]) else {
        return Err(invalid(vm, "Expected enum serializer"));
    };
    let name = vm.arena.objects[args[0].as_obj() as usize]
        .fields
        .first()
        .and_then(|v| vm.str_of_jvalue(*v))
        .unwrap_or_default();
    let cost = names
        .iter()
        .fold(name.len() + 1, |n, s| n.saturating_add(s.len() + 1));
    if vm.budget <= cost as i64 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost as i64;
    vm.alloc_native(
        "Lkotlinx/serialization/internal/EnumDescriptor;",
        Native::SerialDescriptor {
            name,
            elements: names,
            element_annotations: vec![],
        },
    )
    .map_err(thrown)
}
fn enum_kind(vm: &mut Vm, _: &[JValue]) -> R {
    let class = "Lkotlinx/serialization/descriptors/SerialKind$ENUM;";
    let field = dexvm::vm::FieldRef {
        class_desc: vm.intern(class),
        name: vm.intern("INSTANCE"),
        ty: vm.intern(class),
    };
    vm.static_field_get(field).map_err(thrown)
}
fn enum_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::EnumSerializer { values, .. }) = vm.payload_of(args[0]) else {
        return Err(invalid(vm, "Expected enum serializer"));
    };
    if vm.budget <= values.len() as i64 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= values.len() as i64 + 1;
    let index = values
        .iter()
        .position(|v| *v == args[2])
        .ok_or_else(|| invalid(vm, "Enum value is not declared"))?;
    if vm.recursion_depth >= vm.depth_limit {
        return Err(NatErr::Fatal(JvmError::StackOverflow));
    }
    let descriptor = enum_descriptor(vm, &args[..1])?;
    vm.recursion_depth += 1;
    let result = vm.invoke_virtual_args(
        args[1],
        "encodeEnum",
        "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)V",
        vec![descriptor, JValue::Int(index as i32)],
    );
    vm.recursion_depth -= 1;
    result.map_err(thrown)
}
fn json_encode_enum(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::SerialDescriptor { elements, .. }) = vm.payload_of(args[1]) else {
        return Err(invalid(vm, "Expected enum descriptor"));
    };
    let name = usize::try_from(args[2].as_int())
        .ok()
        .and_then(|i| elements.get(i))
        .ok_or_else(|| invalid(vm, "Invalid enum index"))?;
    write(vm, args[0], JsonVal::Str(name.clone()))
}
fn singleton(vm: &mut Vm, class: &'static str) -> R {
    let field = dexvm::vm::FieldRef {
        class_desc: vm.intern(class),
        name: vm.intern("INSTANCE"),
        ty: vm.intern(class),
    };
    vm.static_field_get(field).map_err(thrown)
}
fn companion_serializer(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Obj(id) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let desc = vm.str_of(vm.classes[vm.arena.objects[id as usize].class as usize].descriptor);
    let class = SERIALIZERS
        .iter()
        .find(|(_, _, companion)| *companion == desc)
        .map(|(class, _, _)| *class)
        .ok_or_else(|| invalid(vm, "Invalid JSON companion"))?;
    singleton(vm, class)
}
fn descriptor(vm: &mut Vm, args: &[JValue]) -> R {
    let kind = kind(vm, args[0])?;
    let elements = match kind {
        "JsonElement" => vec![
            "JsonPrimitive",
            "JsonNull",
            "JsonLiteral",
            "JsonObject",
            "JsonArray",
        ],
        "JsonObject" => vec!["0", "1"],
        "JsonArray" => vec!["0"],
        _ => vec![],
    };
    let mut children = Vec::new();
    match kind {
        "JsonElement" => {
            for &(class, _, _) in &SERIALIZERS[1..] {
                children.push(singleton(vm, class)?);
            }
        }
        "JsonObject" => {
            children.push(singleton(
                vm,
                "Lkotlinx/serialization/internal/StringSerializer;",
            )?);
            children.push(singleton(vm, SERIALIZERS[0].0)?);
        }
        "JsonArray" => children.push(singleton(vm, SERIALIZERS[0].0)?),
        _ => {}
    }
    descriptor_with_children(
        vm,
        &format!("kotlinx.serialization.json.{kind}"),
        elements,
        children,
    )
}
fn descriptor_with_children(
    vm: &mut Vm,
    name: &str,
    elements: Vec<&str>,
    children: Vec<JValue>,
) -> R {
    let children = vm
        .alloc_native(
            "[Lkotlinx/serialization/KSerializer;",
            Native::Array(dexvm::vm::object::ArrayData::Obj(children)),
        )
        .map_err(thrown)?;
    let descriptor = vm
        .alloc_native(
            "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
            Native::SerialDescriptor {
                name: name.into(),
                element_annotations: vec![vec![]; elements.len()],
                elements: elements.into_iter().map(str::to_owned).collect(),
            },
        )
        .map_err(thrown)?;
    vm.arena.objects[descriptor.as_obj() as usize]
        .fields
        .push(children);
    Ok(descriptor)
}
fn map_serializer(vm: &mut Vm, args: &[JValue]) -> R {
    if args.iter().any(|a| a.is_null_ref()) {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.alloc_native(
        "Lkotlinx/serialization/internal/LinkedHashMapSerializer;",
        Native::LinkedHashMapSerializer {
            key: args[0],
            value: args[1],
        },
    )
    .map_err(thrown)
}
fn encode(vm: &mut Vm, serializer: JValue, value: JValue) -> Result<JsonVal, NatErr> {
    if vm.budget <= 0 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= 1;
    let json = vm
        .alloc_native("Lkotlinx/serialization/json/Json;", Native::Opaque)
        .map_err(thrown)?;
    super::json_compat::inherit_encoder_options(vm, json);
    let element = vm.invoke_virtual_args(json, "encodeToJsonElement", "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)Lkotlinx/serialization/json/JsonElement;", vec![serializer,value]).map_err(thrown)?;
    match vm.payload_of(element) {
        Some(Native::Json(v)) => Ok(v),
        _ => Err(invalid(vm, "Serializer did not produce JSON")),
    }
}
fn map_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    // Native-to-native calls do not enter an interpreter frame. Count this
    // reentry too, so cyclic serializers/maps cannot exhaust the Rust stack.
    if vm.recursion_depth >= vm.depth_limit.min(64) {
        return Err(NatErr::Fatal(JvmError::StackOverflow));
    }
    vm.recursion_depth += 1;
    let result = map_serialize_inner(vm, args);
    vm.recursion_depth -= 1;
    result
}
fn map_serialize_inner(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::LinkedHashMapSerializer { key, value }) = vm.payload_of(args[0]) else {
        return Err(invalid(vm, "Invalid map serializer"));
    };
    let Some(Native::Map(entries)) = vm.payload_of(args[2]) else {
        return Err(invalid(vm, "Expected a Map"));
    };
    if entries.len() > 100_000 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    let mut members = Vec::with_capacity(entries.len());
    for (k, v) in entries {
        let key = match encode(vm, key, k)? {
            JsonVal::Str(s) => s,
            JsonVal::Int(n) => n.to_string(),
            JsonVal::Double(n) if n.is_finite() => n.to_string(),
            JsonVal::Bool(b) => b.to_string(),
            JsonVal::Null => "null".into(),
            _ => return Err(invalid(vm, "JSON object keys must be primitive values")),
        };
        members.push((key, encode(vm, value, v)?));
    }
    write(vm, args[1], JsonVal::Object(members))
}
fn map_descriptor(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::LinkedHashMapSerializer { key, value }) = vm.payload_of(args[0]) else {
        return Err(invalid(vm, "Invalid map serializer"));
    };
    descriptor_with_children(
        vm,
        "kotlin.collections.LinkedHashMap",
        vec!["0", "1"],
        vec![key, value],
    )
}
fn boolean_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::BoolBox(value)) = vm.payload_of(args[2]) else {
        return Err(invalid(vm, "Expected a Boolean"));
    };
    vm.invoke_virtual_args(
        args[1],
        "encodeBoolean",
        "(Z)V",
        vec![JValue::Int(i32::from(value))],
    )
    .map_err(thrown)
}
fn boolean_deserialize(vm: &mut Vm, args: &[JValue]) -> R {
    let value = vm
        .invoke_virtual(args[1], "decodeBoolean", "()Z")
        .map_err(thrown)?;
    vm.alloc_native("Ljava/lang/Boolean;", Native::BoolBox(value.as_int() != 0))
        .map_err(thrown)
}
fn boolean_descriptor(vm: &mut Vm, _: &[JValue]) -> R {
    vm.alloc_native(
        "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        Native::SerialDescriptor {
            name: "kotlin.Boolean".into(),
            elements: vec![],
            element_annotations: vec![],
        },
    )
    .map_err(thrown)
}
fn install_singleton(vm: &mut Vm, class: &'static str) -> Result<(), JvmError> {
    let id = vm.ensure_class_by_desc(class)?;
    let key = (vm.intern("INSTANCE"), vm.intern(class));
    let value = vm.alloc_native(class, Native::Opaque)?;
    let owner = &mut vm.classes[id as usize];
    if !owner.static_fields.contains_key(&key) {
        let offset = owner.statics.len() as u32;
        owner.statics.push(value);
        owner.statics_lazy.push(None);
        owner.static_fields.insert(key, (id, offset));
    }
    let serializer = vm.ensure_class_by_desc("Lkotlinx/serialization/KSerializer;")?;
    if !vm.classes[id as usize].interfaces.contains(&serializer) {
        vm.classes[id as usize].interfaces.push(serializer);
    }
    Ok(())
}
fn kind_string(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Str(name)) = vm.payload_of(args[0]) else {
        return Err(invalid(vm, "Invalid serial kind"));
    };
    Ok(vm.alloc_string(&name))
}
fn kind_init(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Null)
}
fn install_kinds(vm: &mut Vm) -> Result<(), JvmError> {
    use dexvm::vm::class::{Class, ACC_ABSTRACT, ACC_PUBLIC};
    for (desc, parent) in [
        (
            "Lkotlinx/serialization/descriptors/SerialKind;",
            "Ljava/lang/Object;",
        ),
        (
            "Lkotlinx/serialization/descriptors/PrimitiveKind;",
            "Lkotlinx/serialization/descriptors/SerialKind;",
        ),
        (
            "Lkotlinx/serialization/descriptors/StructureKind;",
            "Lkotlinx/serialization/descriptors/SerialKind;",
        ),
        (
            "Lkotlinx/serialization/descriptors/PolymorphicKind;",
            "Lkotlinx/serialization/descriptors/SerialKind;",
        ),
    ] {
        let descriptor = vm.intern(desc);
        // Some APKs supply concrete descriptor-kind subclasses. Preserve a
        // bundled base implementation when it exists instead of shadowing it.
        let missing = match vm.ensure_class_by_desc(desc) {
            Ok(_) => false,
            Err(JvmError::Resolution(message)) if message == format!("class not found: {desc}") => {
                true
            }
            Err(error) => return Err(error),
        };
        if missing {
            let superclass = vm.ensure_class_by_desc(parent)?;
            let id = vm.classes.len() as u32;
            vm.classes.push(Class {
                id,
                descriptor,
                superclass: Some(superclass),
                access_flags: ACC_PUBLIC | ACC_ABSTRACT,
                is_abstract: true,
                ..Default::default()
            });
            vm.class_by_desc.insert(descriptor, id);
            for sig in ["()V", "(Lkotlin/jvm/internal/DefaultConstructorMarker;)V"] {
                vm.register_native(NativeEntry {
                    class: desc,
                    name: "<init>",
                    sig,
                    instance: true,
                    f: kind_init,
                })?;
            }
        }
    }
    for (class, parent, name) in [
        (
            "Lkotlinx/serialization/descriptors/PrimitiveKind$STRING;",
            "Lkotlinx/serialization/descriptors/PrimitiveKind;",
            "STRING",
        ),
        (
            "Lkotlinx/serialization/descriptors/PrimitiveKind$INT;",
            "Lkotlinx/serialization/descriptors/PrimitiveKind;",
            "INT",
        ),
        (
            "Lkotlinx/serialization/descriptors/PrimitiveKind$LONG;",
            "Lkotlinx/serialization/descriptors/PrimitiveKind;",
            "LONG",
        ),
        (
            "Lkotlinx/serialization/descriptors/PrimitiveKind$BOOLEAN;",
            "Lkotlinx/serialization/descriptors/PrimitiveKind;",
            "BOOLEAN",
        ),
        (
            "Lkotlinx/serialization/descriptors/PrimitiveKind$FLOAT;",
            "Lkotlinx/serialization/descriptors/PrimitiveKind;",
            "FLOAT",
        ),
        (
            "Lkotlinx/serialization/descriptors/PrimitiveKind$DOUBLE;",
            "Lkotlinx/serialization/descriptors/PrimitiveKind;",
            "DOUBLE",
        ),
        (
            "Lkotlinx/serialization/descriptors/StructureKind$LIST;",
            "Lkotlinx/serialization/descriptors/StructureKind;",
            "LIST",
        ),
        (
            "Lkotlinx/serialization/descriptors/StructureKind$MAP;",
            "Lkotlinx/serialization/descriptors/StructureKind;",
            "MAP",
        ),
        (
            "Lkotlinx/serialization/descriptors/StructureKind$CLASS;",
            "Lkotlinx/serialization/descriptors/StructureKind;",
            "CLASS",
        ),
        (
            "Lkotlinx/serialization/descriptors/PolymorphicKind$SEALED;",
            "Lkotlinx/serialization/descriptors/PolymorphicKind;",
            "SEALED",
        ),
        (
            "Lkotlinx/serialization/descriptors/SerialKind$ENUM;",
            "Lkotlinx/serialization/descriptors/SerialKind;",
            "ENUM",
        ),
    ] {
        vm.register_native(NativeEntry {
            class,
            name: "toString",
            sig: "()Ljava/lang/String;",
            instance: true,
            f: kind_string,
        })?;
        let id = vm.ensure_class_by_desc(class)?;
        vm.classes[id as usize].superclass = Some(vm.ensure_class_by_desc(parent)?);
        let key = (vm.intern("INSTANCE"), vm.intern(class));
        let value = vm.alloc_native(class, Native::Str(name.into()))?;
        let owner = &mut vm.classes[id as usize];
        if !owner.static_fields.contains_key(&key) {
            let offset = owner.statics.len() as u32;
            owner.statics.push(value);
            owner.statics_lazy.push(None);
            owner.static_fields.insert(key, (id, offset));
        }
    }
    Ok(())
}
/// `SealedClassSerializer` keeps `[serialName, baseClass, subclasses,
/// subclassSerializers, annotations]` in its fields (see `json_compat`); its
/// descriptor is cached after them so every caller sees the same object, as
/// upstream's `by lazy` descriptor does.
const SEALED_SERIALIZER: &str = "Lkotlinx/serialization/SealedClassSerializer;";
const SEALED_CACHE: usize = 5;
/// Upstream builds a `SerialDescriptorImpl` of kind `PolymorphicKind.SEALED`
/// with elements `type` and `value`. This runtime-only class keeps the plugin
/// descriptor layout (names, child serializers, annotations) and reports that
/// kind, which formats such as protobuf's one-of encoder check.
const SEALED_DESCRIPTOR: &str = "Lanimecompanion/runtime/SealedSerialDescriptor;";
const DESCRIPTOR_SIG: &str = "()Lkotlinx/serialization/descriptors/SerialDescriptor;";

fn sealed_descriptor(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Obj(id) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let fields = vm.arena.objects[id as usize].fields.clone();
    if let Some(cached) = fields
        .get(SEALED_CACHE)
        .copied()
        .filter(|v| !v.is_null_ref())
    {
        return Ok(cached);
    }
    let Some(name) = fields.first().and_then(|n| vm.str_of_jvalue(*n)) else {
        return Err(invalid(vm, "Invalid sealed serializer"));
    };
    let string = singleton(vm, "Lkotlinx/serialization/internal/StringSerializer;")?;
    let children = vm
        .alloc_native(
            "[Lkotlinx/serialization/KSerializer;",
            Native::Array(ArrayData::Obj(vec![string, JValue::Null])),
        )
        .map_err(thrown)?;
    let descriptor = vm
        .alloc_native(
            SEALED_DESCRIPTOR,
            Native::SerialDescriptor {
                name,
                elements: vec!["type".into(), "value".into()],
                element_annotations: vec![vec![], vec![]],
            },
        )
        .map_err(thrown)?;
    vm.arena.objects[descriptor.as_obj() as usize]
        .fields
        .push(children);
    let owner = &mut vm.arena.objects[id as usize].fields;
    if owner.len() < SEALED_CACHE {
        owner.resize(SEALED_CACHE, JValue::Null);
    }
    if owner.len() == SEALED_CACHE {
        owner.push(descriptor);
    } else {
        owner[SEALED_CACHE] = descriptor;
    }
    Ok(descriptor)
}

fn sealed_kind(vm: &mut Vm, _: &[JValue]) -> R {
    singleton(
        vm,
        "Lkotlinx/serialization/descriptors/PolymorphicKind$SEALED;",
    )
}

/// Upstream `findPolymorphicSerializer`: the serializer registered for the
/// value's exact class, else for a class it extends. Class names may be
/// obfuscated, so this compares classes, never names.
fn sealed_subclass_serializer(vm: &mut Vm, fields: &[JValue], value: JValue) -> R {
    use dexvm::vm::object::ClassOrPrim;
    let JValue::Obj(object) = value else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let class = vm.arena.objects[object as usize].class;
    let (
        Some(Native::Array(ArrayData::Obj(classes))),
        Some(Native::Array(ArrayData::Obj(serializers))),
    ) = (
        fields.get(2).and_then(|c| vm.payload_of(*c)),
        fields.get(3).and_then(|s| vm.payload_of(*s)),
    )
    else {
        return Err(invalid(vm, "Invalid sealed subclasses"));
    };
    let ids: Vec<Option<u32>> = classes
        .iter()
        .map(|c| match vm.payload_of(*c) {
            Some(Native::ClassObj(ClassOrPrim::Class(id))) => Some(id),
            _ => None,
        })
        .collect();
    if let Some(index) = ids.iter().position(|id| *id == Some(class)) {
        return serializers
            .get(index)
            .copied()
            .ok_or_else(|| invalid(vm, "Invalid sealed subclasses"));
    }
    for (index, id) in ids.iter().enumerate() {
        if let Some(id) = *id {
            if vm.is_assignable(class, id).map_err(thrown)? {
                return serializers
                    .get(index)
                    .copied()
                    .ok_or_else(|| invalid(vm, "Invalid sealed subclasses"));
            }
        }
    }
    let base = fields
        .first()
        .and_then(|n| vm.str_of_jvalue(*n))
        .unwrap_or_default();
    let message =
        format!("Serializer for a subclass is not found in the polymorphic scope of '{base}'");
    Err(NatErr::Throw(vm.throwable_of(
        "Lkotlinx/serialization/SerializationException;",
        &message,
    )))
}

/// Upstream `AbstractPolymorphicSerializer.serialize`: a structure with the
/// subclass's serial name at index 0 and its value at index 1. JSON encoders
/// get upstream's JSON form instead, the class discriminator `type` written
/// into the subclass object.
fn sealed_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    if args[1].is_null_ref() || args[2].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let descriptor = sealed_descriptor(vm, &args[..1])?;
    let root = args[0].as_obj() as usize;
    let fields = vm.arena.objects[root].fields.clone();
    let actual = sealed_subclass_serializer(vm, &fields, args[2])?;
    let base = vm.arena.objects[root].fields.len();
    let result = (|| {
        let actual_descriptor = vm
            .invoke_virtual(actual, "getDescriptor", DESCRIPTOR_SIG)
            .map_err(thrown)?;
        vm.arena.objects[root].fields.push(actual_descriptor);
        let name = vm
            .invoke_virtual(actual_descriptor, "getSerialName", "()Ljava/lang/String;")
            .map_err(thrown)?;
        vm.arena.objects[root].fields.push(name);
        if matches!(vm.payload_of(args[1]), Some(Native::JsonEncoder { .. })) {
            let discriminator = vm.str_of_jvalue(name).unwrap_or_default();
            let JsonVal::Object(mut members) = encode(vm, actual, args[2])? else {
                return Err(invalid(
                    vm,
                    "A sealed subclass must encode as a JSON object",
                ));
            };
            members.retain(|(key, _)| key != "type");
            members.insert(0, ("type".into(), JsonVal::Str(discriminator)));
            return write(vm, args[1], JsonVal::Object(members));
        }
        let begin = "(Lkotlinx/serialization/descriptors/SerialDescriptor;)Lkotlinx/serialization/encoding/CompositeEncoder;";
        let composite = vm
            .invoke_virtual_args(args[1], "beginStructure", begin, vec![descriptor])
            .map_err(thrown)?;
        if composite.is_null_ref() {
            return Err(NatErr::Throw(vm.err_npe()));
        }
        vm.arena.objects[root].fields.push(composite);
        vm.invoke_virtual_args(
            composite,
            "encodeStringElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;ILjava/lang/String;)V",
            vec![descriptor, JValue::Int(0), name],
        )
        .map_err(thrown)?;
        vm.invoke_virtual_args(
            composite,
            "encodeSerializableElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;ILkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)V",
            vec![descriptor, JValue::Int(1), actual, args[2]],
        )
        .map_err(thrown)?;
        vm.invoke_virtual_args(
            composite,
            "endStructure",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;)V",
            vec![descriptor],
        )
        .map_err(thrown)?;
        Ok(JValue::Null)
    })();
    vm.arena.objects[root].fields.truncate(base);
    result
}

fn install_sealed(vm: &mut Vm) -> Result<(), JvmError> {
    let descriptor = vm.intern(SEALED_DESCRIPTOR);
    if !vm.class_by_desc.contains_key(&descriptor) {
        let parent = vm.ensure_class_by_desc(
            "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        )?;
        let id = vm.classes.len() as u32;
        vm.classes.push(dexvm::vm::class::Class {
            id,
            descriptor,
            superclass: Some(parent),
            access_flags: dexvm::vm::class::ACC_PUBLIC,
            ..Default::default()
        });
        vm.class_by_desc.insert(descriptor, id);
    }
    for (class, name, sig, f) in [
        (
            SEALED_DESCRIPTOR,
            "getKind",
            "()Lkotlinx/serialization/descriptors/SerialKind;",
            sealed_kind as dexvm::vm::NativeFn,
        ),
        (
            SEALED_SERIALIZER,
            "getDescriptor",
            DESCRIPTOR_SIG,
            sealed_descriptor,
        ),
        (
            SEALED_SERIALIZER,
            "serialize",
            "(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V",
            sealed_serialize,
        ),
    ] {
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
    let enum_type = vm.intern("Lkotlinx/serialization/internal/EnumDescriptor;");
    if !vm.class_by_desc.contains_key(&enum_type) {
        let parent = vm.ensure_class_by_desc(
            "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        )?;
        let id = vm.classes.len() as u32;
        vm.classes.push(dexvm::vm::class::Class {
            id,
            descriptor: enum_type,
            superclass: Some(parent),
            access_flags: dexvm::vm::class::ACC_PUBLIC,
            ..Default::default()
        });
        vm.class_by_desc.insert(enum_type, id);
    }
    for (name,sig) in [
        ("createSimpleEnumSerializer","(Ljava/lang/String;[Ljava/lang/Enum;)Lkotlinx/serialization/KSerializer;"),
        ("createAnnotatedEnumSerializer","(Ljava/lang/String;[Ljava/lang/Enum;[Ljava/lang/String;[[Ljava/lang/annotation/Annotation;[Ljava/lang/annotation/Annotation;)Lkotlinx/serialization/KSerializer;"),
    ]{vm.register_native(NativeEntry{class:"Lkotlinx/serialization/internal/EnumsKt;",name,sig,instance:false,f:enum_factory})?;}
    for (class, name, sig, f) in [
        (
            "Lkotlinx/serialization/internal/EnumDescriptor;",
            "getKind",
            "()Lkotlinx/serialization/descriptors/SerialKind;",
            enum_kind as dexvm::vm::NativeFn,
        ),
        (
            "Lkotlinx/serialization/internal/EnumSerializer;",
            "serialize",
            "(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V",
            enum_serialize as dexvm::vm::NativeFn,
        ),
        (
            "Lkotlinx/serialization/internal/EnumSerializer;",
            "getDescriptor",
            "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
            enum_descriptor,
        ),
        (
            "Lkotlinx/serialization/json/internal/StreamingJsonEncoder;",
            "encodeEnum",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)V",
            json_encode_enum,
        ),
    ] {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    install_kinds(vm)?;
    install_sealed(vm)?;
    for &(class, _, companion) in SERIALIZERS {
        for (name, sig, f) in [
            (
                "deserialize",
                "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
                deserialize as dexvm::vm::NativeFn,
            ),
            (
                "serialize",
                "(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V",
                serialize,
            ),
            (
                "getDescriptor",
                "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
                descriptor,
            ),
        ] {
            vm.register_native(NativeEntry {
                class,
                name,
                sig,
                instance: true,
                f,
            })?;
        }
        // JsonLiteral has no public companion serializer API.
        if class != "Lkotlinx/serialization/json/JsonLiteralSerializer;" {
            vm.register_native(NativeEntry {
                class: companion,
                name: "serializer",
                sig: "()Lkotlinx/serialization/KSerializer;",
                instance: true,
                f: companion_serializer,
            })?;
        }
        let (decode_sig,encode_sig) = match class {
            "Lkotlinx/serialization/json/JsonElementSerializer;" => ("(Lkotlinx/serialization/encoding/Decoder;)Lkotlinx/serialization/json/JsonElement;","(Lkotlinx/serialization/encoding/Encoder;Lkotlinx/serialization/json/JsonElement;)V"),
            "Lkotlinx/serialization/json/JsonPrimitiveSerializer;" => ("(Lkotlinx/serialization/encoding/Decoder;)Lkotlinx/serialization/json/JsonPrimitive;","(Lkotlinx/serialization/encoding/Encoder;Lkotlinx/serialization/json/JsonPrimitive;)V"),
            "Lkotlinx/serialization/json/JsonNullSerializer;" => ("(Lkotlinx/serialization/encoding/Decoder;)Lkotlinx/serialization/json/JsonNull;","(Lkotlinx/serialization/encoding/Encoder;Lkotlinx/serialization/json/JsonNull;)V"),
            "Lkotlinx/serialization/json/JsonLiteralSerializer;" => ("(Lkotlinx/serialization/encoding/Decoder;)Lkotlinx/serialization/json/JsonLiteral;","(Lkotlinx/serialization/encoding/Encoder;Lkotlinx/serialization/json/JsonLiteral;)V"),
            "Lkotlinx/serialization/json/JsonObjectSerializer;" => ("(Lkotlinx/serialization/encoding/Decoder;)Lkotlinx/serialization/json/JsonObject;","(Lkotlinx/serialization/encoding/Encoder;Lkotlinx/serialization/json/JsonObject;)V"),
            _ => ("(Lkotlinx/serialization/encoding/Decoder;)Lkotlinx/serialization/json/JsonArray;","(Lkotlinx/serialization/encoding/Encoder;Lkotlinx/serialization/json/JsonArray;)V"),
        };
        vm.register_native(NativeEntry {
            class,
            name: "deserialize",
            sig: decode_sig,
            instance: true,
            f: deserialize,
        })?;
        vm.register_native(NativeEntry {
            class,
            name: "serialize",
            sig: encode_sig,
            instance: true,
            f: serialize,
        })?;
        install_singleton(vm, class)?;
        if companion.ends_with("$Companion;") {
            let owner = companion.replace("$Companion;", ";");
            let owner = vm.ensure_class_by_desc(&owner)?;
            let key = (vm.intern("Companion"), vm.intern(companion));
            if !vm.classes[owner as usize].static_fields.contains_key(&key) {
                let value = vm.alloc_native(companion, Native::Opaque)?;
                let class = &mut vm.classes[owner as usize];
                let offset = class.statics.len() as u32;
                class.statics.push(value);
                class.statics_lazy.push(None);
                class.static_fields.insert(key, (owner, offset));
            }
        }
    }
    for (class,name,sig,instance,f) in [
        ("Lkotlinx/serialization/internal/LinkedHashMapSerializer;","serialize","(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V",true,map_serialize as dexvm::vm::NativeFn),
        ("Lkotlinx/serialization/internal/LinkedHashMapSerializer;","getDescriptor","()Lkotlinx/serialization/descriptors/SerialDescriptor;",true,map_descriptor),
        ("Lkotlinx/serialization/builtins/BuiltinSerializersKt;","MapSerializer","(Lkotlinx/serialization/KSerializer;Lkotlinx/serialization/KSerializer;)Lkotlinx/serialization/KSerializer;",false,map_serializer),
        ("Lkotlinx/serialization/internal/BooleanSerializer;","serialize","(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V",true,boolean_serialize),
        ("Lkotlinx/serialization/internal/BooleanSerializer;","deserialize","(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",true,boolean_deserialize),
        ("Lkotlinx/serialization/internal/BooleanSerializer;","getDescriptor","()Lkotlinx/serialization/descriptors/SerialDescriptor;",true,boolean_descriptor),
        (PAIR,"<init>","(Lkotlinx/serialization/KSerializer;Lkotlinx/serialization/KSerializer;)V",true,pair_init),
        (PAIR,"serialize","(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V",true,pair_serialize),
        (PAIR,"deserialize","(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",true,pair_deserialize),
        (PAIR,"getDescriptor","()Lkotlinx/serialization/descriptors/SerialDescriptor;",true,pair_descriptor),
        ("Lkotlinx/serialization/builtins/BuiltinSerializersKt;","PairSerializer","(Lkotlinx/serialization/KSerializer;Lkotlinx/serialization/KSerializer;)Lkotlinx/serialization/KSerializer;",false,pair_serializer),
    ] { vm.register_native(NativeEntry {class,name,sig,instance,f})?; }
    install_singleton(vm, "Lkotlinx/serialization/internal/BooleanSerializer;")?;
    // Subclasses are cast to SerializationStrategy before encoding.
    let transforming = vm.ensure_class_by_desc(TRANSFORMING)?;
    for interface in [
        "Lkotlinx/serialization/KSerializer;",
        "Lkotlinx/serialization/SerializationStrategy;",
        "Lkotlinx/serialization/DeserializationStrategy;",
    ] {
        let interface = vm.ensure_class_by_desc(interface)?;
        if !vm.classes[transforming as usize]
            .interfaces
            .contains(&interface)
        {
            vm.classes[transforming as usize].interfaces.push(interface);
        }
    }
    for (name, sig, f) in [
        (
            "<init>",
            "(Lkotlinx/serialization/KSerializer;)V",
            transforming_init as dexvm::vm::NativeFn,
        ),
        (
            "deserialize",
            "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
            transforming_deserialize,
        ),
        (
            "getDescriptor",
            "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
            transforming_descriptor,
        ),
        (
            "serialize",
            "(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V",
            transforming_serialize,
        ),
        (
            "transformDeserialize",
            "(Lkotlinx/serialization/json/JsonElement;)Lkotlinx/serialization/json/JsonElement;",
            transforming_identity,
        ),
        (
            "transformSerialize",
            "(Lkotlinx/serialization/json/JsonElement;)Lkotlinx/serialization/json/JsonElement;",
            transforming_identity,
        ),
    ] {
        vm.register_native(NativeEntry {
            class: TRANSFORMING,
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    Ok(())
}

const PAIR: &str = "Lkotlinx/serialization/internal/PairSerializer;";

/// `PairSerializer(first, second)`: keeps both serializers. kotlinx writes a
/// Pair as `{"first": …, "second": …}` (Toonsutra saves its genre filters as
/// a list of pairs).
fn pair_init(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Obj(this) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    if args[1].is_null_ref() || args[2].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.arena.objects[this as usize].native = Some(Native::List(vec![args[1], args[2]]));
    Ok(JValue::Null)
}

fn pair_parts(vm: &mut Vm, this: JValue) -> Result<(JValue, JValue), NatErr> {
    match vm.payload_of(this) {
        Some(Native::List(values)) if values.len() == 2 => Ok((values[0], values[1])),
        _ => Err(invalid(vm, "PairSerializer was not initialized")),
    }
}

fn pair_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    let (first, second) = pair_parts(vm, args[0])?;
    let Some(Native::Pair(a, b)) = vm.payload_of(args[2]) else {
        return Err(invalid(vm, "Expected a Pair"));
    };
    let members = vec![
        ("first".to_string(), encode(vm, first, a)?),
        ("second".to_string(), encode(vm, second, b)?),
    ];
    write(vm, args[1], JsonVal::Object(members))
}

fn pair_deserialize(vm: &mut Vm, args: &[JValue]) -> R {
    let (first, second) = pair_parts(vm, args[0])?;
    let Some(Native::JsonDecoder {
        element, module, ..
    }) = vm.payload_of(args[1])
    else {
        return Err(invalid(vm, "PairSerializer can only be used with Json"));
    };
    let Some(Native::Json(JsonVal::Object(members))) = vm.payload_of(element) else {
        return Err(invalid(vm, "Expected a JSON object for a Pair"));
    };
    let json = match module {
        Some(module) => vm.alloc_native(
            "Lkotlinx/serialization/json/Json;",
            Native::JsonWithModule { module },
        ),
        None => vm.alloc_native("Lkotlinx/serialization/json/Json;", Native::Opaque),
    }
    .map_err(NatErr::Fatal)?;
    let mut parts = [JValue::Null; 2];
    for (slot, (name, serializer)) in [("first", first), ("second", second)]
        .into_iter()
        .enumerate()
    {
        let Some(value) = members
            .iter()
            .find(|(key, _)| key == name)
            .map(|(_, v)| v.clone())
        else {
            return Err(invalid(vm, "required serialized field is missing"));
        };
        let class = match value {
            JsonVal::Object(_) => "Lkotlinx/serialization/json/JsonObject;",
            JsonVal::Array(_) => "Lkotlinx/serialization/json/JsonArray;",
            JsonVal::Null => "Lkotlinx/serialization/json/JsonNull;",
            _ => "Lkotlinx/serialization/json/JsonPrimitive;",
        };
        let element = vm
            .alloc_native(class, Native::Json(value))
            .map_err(NatErr::Fatal)?;
        parts[slot] = super::continuation_compat::invoke(
            vm,
            json,
            "decodeFromJsonElement",
            "(Lkotlinx/serialization/DeserializationStrategy;Lkotlinx/serialization/json/JsonElement;)Ljava/lang/Object;",
            vec![serializer, element],
        )?;
    }
    vm.alloc_native("Lkotlin/Pair;", Native::Pair(parts[0], parts[1]))
        .map_err(NatErr::Fatal)
}

/// `BuiltinSerializersKt.PairSerializer(first, second)`.
fn pair_serializer(vm: &mut Vm, args: &[JValue]) -> R {
    if args.iter().any(|a| a.is_null_ref()) {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.alloc_native(PAIR, Native::List(vec![args[0], args[1]]))
        .map_err(thrown)
}

fn pair_descriptor(vm: &mut Vm, args: &[JValue]) -> R {
    let (first, second) = pair_parts(vm, args[0])?;
    descriptor_with_children(
        vm,
        "kotlin.Pair",
        vec!["first", "second"],
        vec![first, second],
    )
}

const TRANSFORMING: &str = "Lkotlinx/serialization/json/JsonTransformingSerializer;";

/// `JsonTransformingSerializer(tSerializer)`: keeps the wrapped serializer.
/// Subclasses (MangaDex 1.6.6, for one) override `transformDeserialize` to
/// reshape the JSON before the wrapped serializer reads it.
fn transforming_init(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Obj(this) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    if args[1].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.arena.objects[this as usize].native = Some(Native::List(vec![args[1]]));
    Ok(JValue::Null)
}

fn transforming_inner(vm: &mut Vm, this: JValue) -> R {
    match vm.payload_of(this) {
        Some(Native::List(values)) if values.len() == 1 => Ok(values[0]),
        _ => Err(invalid(
            vm,
            "JsonTransformingSerializer was not initialized",
        )),
    }
}

/// `deserialize(decoder)`: the decoder's element, through the subclass's
/// `transformDeserialize`, decoded by the wrapped serializer with the same
/// serializers module.
fn transforming_deserialize(vm: &mut Vm, args: &[JValue]) -> R {
    let inner = transforming_inner(vm, args[0])?;
    let Some(Native::JsonDecoder {
        element, module, ..
    }) = vm.payload_of(args[1])
    else {
        return Err(invalid(
            vm,
            "JsonTransformingSerializer can only be used with Json",
        ));
    };
    let element = super::continuation_compat::invoke(
        vm,
        args[0],
        "transformDeserialize",
        "(Lkotlinx/serialization/json/JsonElement;)Lkotlinx/serialization/json/JsonElement;",
        vec![element],
    )?;
    let json = match module {
        Some(module) => vm.alloc_native(
            "Lkotlinx/serialization/json/Json;",
            Native::JsonWithModule { module },
        ),
        None => vm.alloc_native("Lkotlinx/serialization/json/Json;", Native::Opaque),
    }
    .map_err(NatErr::Fatal)?;
    super::continuation_compat::invoke(
        vm,
        json,
        "decodeFromJsonElement",
        "(Lkotlinx/serialization/DeserializationStrategy;Lkotlinx/serialization/json/JsonElement;)Ljava/lang/Object;",
        vec![inner, element],
    )
}

fn transforming_descriptor(vm: &mut Vm, args: &[JValue]) -> R {
    let inner = transforming_inner(vm, args[0])?;
    super::continuation_compat::invoke(
        vm,
        inner,
        "getDescriptor",
        "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
        vec![],
    )
}

/// `serialize(encoder, value)`: the wrapped serializer's JSON, through the
/// subclass's `transformSerialize` (MangaTaro reshapes its search body).
fn transforming_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    let inner = transforming_inner(vm, args[0])?;
    let value = encode(vm, inner, args[2])?;
    let class = match value {
        JsonVal::Object(_) => "Lkotlinx/serialization/json/JsonObject;",
        JsonVal::Array(_) => "Lkotlinx/serialization/json/JsonArray;",
        JsonVal::Null => "Lkotlinx/serialization/json/JsonNull;",
        _ => "Lkotlinx/serialization/json/JsonPrimitive;",
    };
    let element = vm
        .alloc_native(class, Native::Json(value))
        .map_err(NatErr::Fatal)?;
    let element = super::continuation_compat::invoke(
        vm,
        args[0],
        "transformSerialize",
        "(Lkotlinx/serialization/json/JsonElement;)Lkotlinx/serialization/json/JsonElement;",
        vec![element],
    )?;
    let Some(Native::Json(value)) = vm.payload_of(element) else {
        return Err(invalid(vm, "transformSerialize did not return JSON"));
    };
    write(vm, args[1], value)
}

/// The base class leaves the element unchanged.
fn transforming_identity(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(args[1])
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn enum_factories_keep_aliases_descriptors_gc_json_and_bounds() {
        let mut vm = vm();
        let name = vm.alloc_string("owned.Direction");
        let first = vm
            .alloc_native(
                "Ljava/lang/Enum;",
                Native::Enum {
                    name: "FIRST".into(),
                    ordinal: 0,
                },
            )
            .unwrap();
        let second = vm
            .alloc_native(
                "Ljava/lang/Enum;",
                Native::Enum {
                    name: "SECOND".into(),
                    ordinal: 1,
                },
            )
            .unwrap();
        let values = vm
            .alloc_native(
                "[Ljava/lang/Enum;",
                Native::Array(ArrayData::Obj(vec![first, second])),
            )
            .unwrap();
        let simple = enum_factory(&mut vm, &[name, values]).unwrap();
        let alias = vm.alloc_string("second-alias");
        let aliases = vm
            .alloc_native(
                "[Ljava/lang/String;",
                Native::Array(ArrayData::Obj(vec![JValue::Null, alias])),
            )
            .unwrap();
        let annotated = enum_factory(
            &mut vm,
            &[name, values, aliases, JValue::Null, JValue::Null],
        )
        .unwrap();
        vm.gc(&[simple.as_obj(), annotated.as_obj(), values.as_obj()]);
        let descriptor = enum_descriptor(&mut vm, &[annotated]).unwrap();
        assert!(
            matches!(vm.payload_of(descriptor),Some(Native::SerialDescriptor{name,elements,..}) if name=="owned.Direction"&&elements==["FIRST","second-alias"])
        );
        let kind = enum_kind(&mut vm, &[descriptor]).unwrap();
        assert_eq!(vm.str_of_jvalue(kind).as_deref(), Some("ENUM"));
        let encoder = encoder(&mut vm);
        enum_serialize(&mut vm, &[annotated, encoder, second]).unwrap();
        assert!(
            matches!(vm.payload_of(encoder),Some(Native::JsonEncoder{value:Some(JsonVal::Str(v)),..}) if v=="second-alias")
        );
        assert!(matches!(
            enum_serialize(&mut vm, &[simple, encoder, JValue::Null]),
            Err(NatErr::Throw(_))
        ));
        assert!(matches!(
            json_encode_enum(&mut vm, &[encoder, descriptor, JValue::Int(2)]),
            Err(NatErr::Throw(_))
        ));
        vm.budget = 0;
        assert!(matches!(
            enum_factory(&mut vm, &[name, values]),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
    }
    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        for &entry in crate::FUNCTION_INTERFACES {
            vm.register_native(entry).unwrap();
        }
        for class in [
            "Lkotlinx/serialization/internal/StringSerializer;",
            "Lkotlinx/serialization/internal/IntSerializer;",
        ] {
            vm.register_native(NativeEntry {
                class,
                name: "getDescriptor",
                sig: "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
                instance: true,
                f: crate::primitive_descriptor,
            })
            .unwrap();
        }
        crate::json_compat::install(&mut vm).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    fn encoder(vm: &mut Vm) -> JValue {
        vm.alloc_native(
            "Lkotlinx/serialization/json/internal/StreamingJsonEncoder;",
            Native::JsonEncoder {
                value: None,
                elements: Vec::new(),
            },
        )
        .unwrap()
    }
    #[test]
    fn transforming_serializers_are_strategies_and_encode_through_the_wrapped_serializer() {
        let mut vm = vm();
        let class = SERIALIZERS
            .iter()
            .find(|(_, kind, _)| *kind == "JsonElement")
            .unwrap()
            .0;
        let inner = singleton(&mut vm, class).unwrap();
        let transforming = vm.ensure_class_by_desc(TRANSFORMING).unwrap();
        let strategy = vm
            .ensure_class_by_desc("Lkotlinx/serialization/SerializationStrategy;")
            .unwrap();
        assert!(vm.is_assignable(transforming, strategy).unwrap());
        let this = JValue::Obj(vm.alloc_instance(transforming).unwrap());
        transforming_init(&mut vm, &[this, inner]).unwrap();
        let value = JsonVal::Object(vec![("owned".into(), JsonVal::Int(1))]);
        let node = crate::json_compat::node(&mut vm, value.clone()).unwrap();
        let encoder = encoder(&mut vm);
        transforming_serialize(&mut vm, &[this, encoder, node]).unwrap();
        assert!(
            matches!(vm.payload_of(encoder),Some(Native::JsonEncoder {value:Some(v),..}) if v == value)
        );
    }
    #[test]
    fn json_serializers_are_rooted_singletons_and_reject_wrong_element_shapes() {
        let mut vm = vm();
        let values = [
            JsonVal::Null,
            JsonVal::Str("null".into()),
            JsonVal::Int(9_007_199_254_740_993),
            JsonVal::Bool(false),
            JsonVal::Array(vec![]),
            JsonVal::Object(vec![]),
        ];
        for (class, kind, _) in SERIALIZERS {
            let serializer = singleton(&mut vm, class).unwrap();
            vm.gc(&[]);
            assert_eq!(singleton(&mut vm, class).unwrap(), serializer);
            for value in &values {
                let valid = match *kind {
                    "JsonElement" => true,
                    "JsonNull" => matches!(value, JsonVal::Null),
                    "JsonArray" => matches!(value, JsonVal::Array(_)),
                    "JsonObject" => matches!(value, JsonVal::Object(_)),
                    "JsonLiteral" => !matches!(
                        value,
                        JsonVal::Null | JsonVal::Array(_) | JsonVal::Object(_)
                    ),
                    _ => !matches!(value, JsonVal::Array(_) | JsonVal::Object(_)),
                };
                let node = crate::json_compat::node(&mut vm, value.clone()).unwrap();
                let decoder = vm
                    .alloc_native(
                        "Lkotlinx/serialization/json/internal/StreamingJsonDecoder;",
                        Native::JsonDecoder {
                            element: node,
                            members: None,
                            index: 0,
                            module: None,
                        },
                    )
                    .unwrap();
                let encoder = encoder(&mut vm);
                if valid {
                    let decoded = deserialize(&mut vm, &[serializer, decoder]).unwrap();
                    assert!(matches!(vm.payload_of(decoded),Some(Native::Json(v)) if &v == value));
                    serialize(&mut vm, &[serializer, encoder, node]).unwrap();
                    assert!(
                        matches!(vm.payload_of(encoder),Some(Native::JsonEncoder {value:Some(v),..}) if &v == value)
                    );
                } else {
                    assert!(matches!(
                        deserialize(&mut vm, &[serializer, decoder]),
                        Err(NatErr::Throw(_))
                    ));
                    assert!(matches!(
                        serialize(&mut vm, &[serializer, encoder, node]),
                        Err(NatErr::Throw(_))
                    ));
                }
            }
        }
        let serializer = singleton(&mut vm, SERIALIZERS[0].0).unwrap();
        let nan = crate::json_compat::node(&mut vm, JsonVal::Double(f64::NAN)).unwrap();
        let encoder = encoder(&mut vm);
        assert!(matches!(
            serialize(&mut vm, &[serializer, encoder, nan]),
            Err(NatErr::Throw(_))
        ));
    }
    #[test]
    fn map_factory_keeps_both_serializers_and_nested_map_order_and_values() {
        let mut vm = vm();
        let key = singleton(&mut vm, "Lkotlinx/serialization/internal/StringSerializer;").unwrap();
        let element = singleton(&mut vm, SERIALIZERS[0].0).unwrap();
        let serializer = map_serializer(&mut vm, &[key, element]).unwrap();
        let first = vm.alloc_string("z\"日本");
        let second = vm.alloc_string("a");
        let number =
            crate::json_compat::node(&mut vm, JsonVal::Int(9_007_199_254_740_993)).unwrap();
        let null = crate::json_compat::node(&mut vm, JsonVal::Null).unwrap();
        let map = vm
            .alloc_native(
                "Ljava/util/LinkedHashMap;",
                Native::Map(vec![(first, number), (second, null)]),
            )
            .unwrap();
        let list_serializer = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/ArrayListSerializer;",
                Native::ArrayListSerializer { child: serializer },
            )
            .unwrap();
        let list = vm
            .alloc_native("Ljava/util/ArrayList;", Native::List(vec![map]))
            .unwrap();
        vm.gc(&[list_serializer.as_obj(), list.as_obj()]);
        assert_eq!(
            encode(&mut vm, list_serializer, list).unwrap(),
            JsonVal::Array(vec![JsonVal::Object(vec![
                ("z\"日本".into(), JsonVal::Int(9_007_199_254_740_993)),
                ("a".into(), JsonVal::Null)
            ])])
        );
        assert_eq!(vm.recursion_depth, 0);
    }
    #[test]
    fn pairs_round_trip_as_first_and_second() {
        let mut vm = vm();
        let string =
            singleton(&mut vm, "Lkotlinx/serialization/internal/StringSerializer;").unwrap();
        let pair = vm.alloc_native(PAIR, Native::Opaque).unwrap();
        pair_init(&mut vm, &[pair, string, string]).unwrap();
        let list_serializer = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/ArrayListSerializer;",
                Native::ArrayListSerializer { child: pair },
            )
            .unwrap();
        let (a, b) = (vm.alloc_string("Action"), vm.alloc_string("12"));
        let value = vm
            .alloc_native("Lkotlin/Pair;", Native::Pair(a, b))
            .unwrap();
        let list = vm
            .alloc_native("Ljava/util/ArrayList;", Native::List(vec![value]))
            .unwrap();
        let expected = JsonVal::Array(vec![JsonVal::Object(vec![
            ("first".into(), JsonVal::Str("Action".into())),
            ("second".into(), JsonVal::Str("12".into())),
        ])]);
        assert_eq!(encode(&mut vm, list_serializer, list).unwrap(), expected);

        let json = vm
            .alloc_native("Lkotlinx/serialization/json/Json;", Native::Opaque)
            .unwrap();
        let element = crate::json_compat::node(&mut vm, expected).unwrap();
        let decoded = vm
            .invoke_virtual_args(
                json,
                "decodeFromJsonElement",
                "(Lkotlinx/serialization/DeserializationStrategy;Lkotlinx/serialization/json/JsonElement;)Ljava/lang/Object;",
                vec![list_serializer, element],
            )
            .unwrap();
        let Some(Native::List(items)) = vm.payload_of(decoded) else {
            panic!("not a list");
        };
        let Some(Native::Pair(first, second)) = vm.payload_of(items[0]) else {
            panic!("not a pair");
        };
        assert_eq!(vm.str_of_jvalue(first).as_deref(), Some("Action"));
        assert_eq!(vm.str_of_jvalue(second).as_deref(), Some("12"));
        let descriptor = pair_descriptor(&mut vm, &[pair]).unwrap();
        assert!(matches!(
            vm.payload_of(descriptor),
            Some(Native::SerialDescriptor { name, elements, .. }) if name == "kotlin.Pair" && elements == ["first", "second"]
        ));
    }
    #[test]
    fn sealed_serializers_report_sealed_kind_pick_subclasses_by_class_and_write_json_type() {
        let mut vm = vm();
        let string =
            singleton(&mut vm, "Lkotlinx/serialization/internal/StringSerializer;").unwrap();
        let map = map_serializer(&mut vm, &[string, string]).unwrap();
        let list_id = vm.ensure_class_by_desc("Ljava/util/ArrayList;").unwrap();
        let map_id = vm
            .ensure_class_by_desc("Ljava/util/LinkedHashMap;")
            .unwrap();
        let list_class = vm.class_obj(list_id).unwrap();
        let map_class = vm.class_obj(map_id).unwrap();
        let classes = vm
            .alloc_native(
                "[Ljava/lang/Class;",
                Native::Array(ArrayData::Obj(vec![list_class, map_class])),
            )
            .unwrap();
        let serializers = vm
            .alloc_native(
                "[Lkotlinx/serialization/KSerializer;",
                Native::Array(ArrayData::Obj(vec![string, map])),
            )
            .unwrap();
        let name = vm.alloc_string("owned.Shape");
        let sealed = vm.alloc_native(SEALED_SERIALIZER, Native::Opaque).unwrap();
        vm.arena.objects[sealed.as_obj() as usize].fields =
            vec![name, JValue::Null, classes, serializers, JValue::Null];

        let descriptor = sealed_descriptor(&mut vm, &[sealed]).unwrap();
        assert_eq!(
            descriptor.as_obj(),
            sealed_descriptor(&mut vm, &[sealed]).unwrap().as_obj()
        );
        let kind = vm
            .invoke_virtual(
                descriptor,
                "getKind",
                "()Lkotlinx/serialization/descriptors/SerialKind;",
            )
            .unwrap();
        let kind = vm
            .invoke_virtual(kind, "toString", "()Ljava/lang/String;")
            .unwrap();
        assert_eq!(vm.str_of_jvalue(kind).as_deref(), Some("SEALED"));
        assert!(matches!(
            vm.payload_of(descriptor),
            Some(Native::SerialDescriptor { name, elements, .. }) if name == "owned.Shape" && elements == ["type", "value"]
        ));

        let key = vm.alloc_string("side");
        let side = vm.alloc_string("4");
        let value = vm
            .alloc_native("Ljava/util/LinkedHashMap;", Native::Map(vec![(key, side)]))
            .unwrap();
        let json = encoder(&mut vm);
        sealed_serialize(&mut vm, &[sealed, json, value]).unwrap();
        assert!(matches!(
            vm.payload_of(json),
            Some(Native::JsonEncoder { value: Some(JsonVal::Object(members)), .. }) if members == vec![
                ("type".to_owned(), JsonVal::Str("kotlin.collections.LinkedHashMap".into())),
                ("side".to_owned(), JsonVal::Str("4".into())),
            ]
        ));
        // Temporaries are unrooted again; only the cached descriptor stays.
        assert_eq!(
            vm.arena.objects[sealed.as_obj() as usize].fields.len(),
            SEALED_CACHE + 1
        );

        let stranger = vm.alloc_string("not a shape");
        let json = encoder(&mut vm);
        assert!(matches!(
            sealed_serialize(&mut vm, &[sealed, json, stranger]),
            Err(NatErr::Throw(_))
        ));
        assert_eq!(
            vm.arena.objects[sealed.as_obj() as usize].fields.len(),
            SEALED_CACHE + 1
        );
    }
    #[test]
    fn maps_reject_structured_keys_and_unwind_native_depth_on_failure() {
        let mut vm = vm();
        let element = singleton(&mut vm, SERIALIZERS[0].0).unwrap();
        let serializer = map_serializer(&mut vm, &[element, element]).unwrap();
        let key = crate::json_compat::node(&mut vm, JsonVal::Object(vec![])).unwrap();
        let value = crate::json_compat::node(&mut vm, JsonVal::Bool(false)).unwrap();
        let map = vm
            .alloc_native("Ljava/util/LinkedHashMap;", Native::Map(vec![(key, value)]))
            .unwrap();
        assert!(matches!(
            encode(&mut vm, serializer, map),
            Err(NatErr::Throw(_))
        ));
        assert_eq!(vm.recursion_depth, 0);
        let string =
            singleton(&mut vm, "Lkotlinx/serialization/internal/StringSerializer;").unwrap();
        let recursive = map_serializer(&mut vm, &[string, element]).unwrap();
        vm.arena.objects[recursive.as_obj() as usize].native =
            Some(Native::LinkedHashMapSerializer {
                key: string,
                value: recursive,
            });
        let key = vm.alloc_string("cycle");
        vm.arena.objects[map.as_obj() as usize].native = Some(Native::Map(vec![(key, map)]));
        vm.depth_limit = 4;
        assert!(matches!(
            encode(&mut vm, recursive, map),
            Err(NatErr::Fatal(JvmError::StackOverflow))
        ));
        assert_eq!(vm.recursion_depth, 0);
        vm.budget = 0;
        assert!(matches!(
            encode(&mut vm, serializer, map),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
    }
    #[test]
    fn map_keys_decode_through_their_key_serializer() {
        let mut vm = vm();
        let int = singleton(&mut vm, "Lkotlinx/serialization/internal/IntSerializer;").unwrap();
        let string =
            singleton(&mut vm, "Lkotlinx/serialization/internal/StringSerializer;").unwrap();
        let json = vm
            .alloc_native("Lkotlinx/serialization/json/Json;", Native::Opaque)
            .unwrap();
        let decode = |vm: &mut Vm, serializer: JValue, text: &str| {
            let text = vm.alloc_string(text);
            vm.invoke_virtual_args(
                json,
                "decodeFromString",
                "(Lkotlinx/serialization/DeserializationStrategy;Ljava/lang/String;)Ljava/lang/Object;",
                vec![serializer, text],
            )
        };
        // War For Rayuba: Map<Int, Chapter>, keys cast to Number.
        let by_number = map_serializer(&mut vm, &[int, string]).unwrap();
        let map = decode(&mut vm, by_number, r#"{"1":"one","20":"twenty"}"#).unwrap();
        let Some(Native::Map(entries)) = vm.payload_of(map) else {
            panic!("expected a map");
        };
        assert!(matches!(
            vm.payload_of(entries[0].0),
            Some(Native::IntBox(1))
        ));
        assert!(matches!(
            vm.payload_of(entries[1].0),
            Some(Native::IntBox(20))
        ));
        assert_eq!(vm.str_of_jvalue(entries[1].1).as_deref(), Some("twenty"));
        let by_name = map_serializer(&mut vm, &[string, string]).unwrap();
        let map = decode(&mut vm, by_name, r#"{"1":"one"}"#).unwrap();
        let Some(Native::Map(entries)) = vm.payload_of(map) else {
            panic!("expected a map");
        };
        assert_eq!(vm.str_of_jvalue(entries[0].0).as_deref(), Some("1"));
        assert!(decode(&mut vm, by_number, r#"{"x":"one"}"#).is_err());
        // DLsite: Map<Int, Int> rating counts, values also cast to Number.
        let counts = map_serializer(&mut vm, &[int, int]).unwrap();
        let map = decode(&mut vm, counts, r#"{"5":12,"4":3}"#).unwrap();
        let Some(Native::Map(entries)) = vm.payload_of(map) else {
            panic!("expected a map");
        };
        assert!(matches!(
            vm.payload_of(entries[0].1),
            Some(Native::IntBox(12))
        ));
        let list = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/ArrayListSerializer;",
                Native::ArrayListSerializer { child: int },
            )
            .unwrap();
        let items = decode(&mut vm, list, "[7,8]").unwrap();
        let Some(Native::List(items)) = vm.payload_of(items) else {
            panic!("expected a list");
        };
        assert!(matches!(vm.payload_of(items[1]), Some(Native::IntBox(8))));
    }

    #[test]
    fn json_and_map_descriptors_expose_real_kinds_and_child_serializers() {
        let mut vm = vm();
        for (class, name, _) in SERIALIZERS {
            let serializer = singleton(&mut vm, class).unwrap();
            let descriptor = descriptor(&mut vm, &[serializer]).unwrap();
            let kind = crate::descriptor_kind(&mut vm, &[descriptor]).unwrap();
            let name = match *name {
                "JsonElement" => "SEALED",
                "JsonNull" => "ENUM",
                "JsonObject" => "MAP",
                "JsonArray" => "LIST",
                _ => "STRING",
            };
            let actual = vm
                .invoke_virtual(kind, "toString", "()Ljava/lang/String;")
                .unwrap();
            assert_eq!(vm.str_of_jvalue(actual).as_deref(), Some(name));
            if name == "LIST" || name == "MAP" || name == "SEALED" {
                let child =
                    crate::element_descriptor(&mut vm, &[descriptor, JValue::Int(0)]).unwrap();
                assert!(matches!(
                    vm.payload_of(child),
                    Some(Native::SerialDescriptor { .. })
                ));
                assert_eq!(
                    crate::descriptor_element_optional(&mut vm, &[descriptor, JValue::Int(0)])
                        .unwrap(),
                    JValue::Int(0)
                );
            }
            assert!(matches!(
                crate::element_descriptor(&mut vm, &[descriptor, JValue::Int(-1)]),
                Err(NatErr::Throw(_))
            ));
        }
    }
}
