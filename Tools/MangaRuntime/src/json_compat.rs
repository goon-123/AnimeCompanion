//! Nullable kotlinx JSON builders. Website requests remain guest bytecode.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{JsonVal, Native};
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;
const ELEMENT: &str = "Lkotlinx/serialization/json/JsonElementKt;";
const BUILDERS: &str = "Lkotlinx/serialization/json/JsonElementBuildersKt;";
const NULL: &str = "Lkotlinx/serialization/json/JsonNull;";

fn thrown(error: JvmError) -> NatErr {
    match error {
        JvmError::Uncaught(object) => NatErr::Throw(object),
        other => NatErr::Fatal(other),
    }
}
fn invalid(vm: &mut Vm, message: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/lang/IllegalArgumentException;", message))
}
pub(super) fn node(vm: &mut Vm, value: JsonVal) -> R {
    if matches!(value, JsonVal::Null) {
        let field = dexvm::vm::FieldRef {
            class_desc: vm.intern(NULL),
            name: vm.intern("INSTANCE"),
            ty: vm.intern(NULL),
        };
        return vm.static_field_get(field).map_err(thrown);
    }
    let class = match value {
        JsonVal::Array(_) => "Lkotlinx/serialization/json/JsonArray;",
        JsonVal::Object(_) => "Lkotlinx/serialization/json/JsonObject;",
        _ => "Lkotlinx/serialization/json/JsonPrimitive;",
    };
    vm.alloc_native(class, Native::Json(value)).map_err(thrown)
}
fn string(vm: &mut Vm, args: &[JValue]) -> R {
    let value = if args[0].is_null_ref() {
        JsonVal::Null
    } else {
        JsonVal::Str(
            vm.str_of_jvalue(args[0])
                .ok_or_else(|| invalid(vm, "Expected a string"))?,
        )
    };
    node(vm, value)
}
fn array_init(vm: &mut Vm, args: &[JValue]) -> R {
    let values = match vm.payload_of(args[1]) {
        Some(Native::Json(JsonVal::Array(values))) => values,
        Some(Native::List(items)) => items
            .into_iter()
            .map(|value| match vm.payload_of(value) {
                Some(Native::Json(value)) => Ok(value),
                _ => Err(invalid(vm, "JsonArray items must be JsonElements")),
            })
            .collect::<Result<Vec<_>, _>>()?,
        _ => return Err(invalid(vm, "JsonArray requires a list")),
    };
    if values.len() > 100_000 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= values.len() as i64;
    if vm.budget <= 0 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    let JValue::Obj(object) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    vm.arena.objects[object as usize].native = Some(Native::Json(JsonVal::Array(values)));
    Ok(JValue::Null)
}
fn number(vm: &mut Vm, args: &[JValue]) -> R {
    let value = if args[0].is_null_ref() {
        JsonVal::Null
    } else {
        match vm.payload_of(args[0]) {
            Some(Native::IntBox(n)) => JsonVal::Int(i64::from(n)),
            Some(Native::LongBox(n)) => JsonVal::Int(n),
            // Kotlin JsonPrimitive(Number) uses Number.toString(). Widening
            // the binary float directly changes 1.1 into 1.100000023841858,
            // which can select a different chapter in an exact-match API.
            Some(Native::FloatBox(n)) => JsonVal::Double(
                n.to_string()
                    .parse()
                    .map_err(|_| invalid(vm, "Invalid JSON float"))?,
            ),
            Some(Native::DoubleBox(n)) => JsonVal::Double(n),
            _ => return Err(invalid(vm, "Unsupported JSON number")),
        }
    };
    node(vm, value)
}
fn boolean(vm: &mut Vm, args: &[JValue]) -> R {
    let value = if args[0].is_null_ref() {
        JsonVal::Null
    } else if let Some(Native::BoolBox(value)) = vm.payload_of(args[0]) {
        JsonVal::Bool(value)
    } else {
        return Err(invalid(vm, "Expected a boxed boolean"));
    };
    node(vm, value)
}
fn null(vm: &mut Vm, _: &[JValue]) -> R {
    node(vm, JsonVal::Null)
}
fn put(vm: &mut Vm, args: &[JValue], primitive: dexvm::vm::NativeFn) -> R {
    let value = primitive(vm, &args[2..3])?;
    vm.invoke_virtual_args(args[0], "put", "(Ljava/lang/String;Lkotlinx/serialization/json/JsonElement;)Lkotlinx/serialization/json/JsonElement;", vec![args[1], value]).map_err(thrown)
}
fn put_string(vm: &mut Vm, args: &[JValue]) -> R {
    put(vm, args, string)
}
fn put_number(vm: &mut Vm, args: &[JValue]) -> R {
    put(vm, args, number)
}
fn put_boolean(vm: &mut Vm, args: &[JValue]) -> R {
    put(vm, args, boolean)
}
fn put_null(vm: &mut Vm, args: &[JValue]) -> R {
    put(vm, args, null)
}
fn add(vm: &mut Vm, args: &[JValue], primitive: dexvm::vm::NativeFn) -> R {
    let value = primitive(vm, &args[1..2])?;
    vm.invoke_virtual_args(
        args[0],
        "add",
        "(Lkotlinx/serialization/json/JsonElement;)Z",
        vec![value],
    )
    .map_err(thrown)
}
fn add_string(vm: &mut Vm, args: &[JValue]) -> R {
    add(vm, args, string)
}
fn add_number(vm: &mut Vm, args: &[JValue]) -> R {
    add(vm, args, number)
}
fn add_boolean(vm: &mut Vm, args: &[JValue]) -> R {
    add(vm, args, boolean)
}
fn add_null(vm: &mut Vm, args: &[JValue]) -> R {
    add(vm, args, null)
}
fn primitive(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.payload_of(args[0]) {
        Some(Native::Json(JsonVal::Object(_) | JsonVal::Array(_))) | None => {
            Err(invalid(vm, "Expected a JSON primitive"))
        }
        Some(Native::Json(_)) => Ok(args[0]),
        _ => Err(invalid(vm, "Expected a JSON primitive")),
    }
}
fn content(vm: &mut Vm, args: &[JValue]) -> R {
    let text = match vm.payload_of(args[0]) {
        Some(Native::Json(JsonVal::Null)) => "null".into(),
        Some(Native::Json(JsonVal::Str(s))) => s,
        Some(Native::Json(JsonVal::Int(n))) => n.to_string(),
        Some(Native::Json(JsonVal::Double(n))) => n.to_string(),
        Some(Native::Json(JsonVal::Bool(b))) => b.to_string(),
        _ => return Err(invalid(vm, "Expected a JSON primitive")),
    };
    Ok(vm.alloc_string(&text))
}

fn element_deserialize(vm: &mut Vm, args: &[JValue]) -> R {
    if !matches!(vm.payload_of(args[0]), Some(Native::JsonElementSerializer)) {
        return super::abstract_function(vm, args);
    }
    match vm.payload_of(args[1]) {
        Some(Native::JsonDecoder { element, .. }) => Ok(element),
        _ => Err(invalid(vm, "JsonElement requires a JSON decoder")),
    }
}

// Model constructors in the pinned core leave these non-null Kotlin properties
// unset. Initialize on first access, including models reconstructed by the host.
fn model_memo(vm: &mut Vm, args: &[JValue]) -> R {
    let memo = match vm.payload_of(args[0]) {
        Some(Native::SManga { memo, .. } | Native::SChapter { memo, .. }) => memo,
        _ => return Err(invalid(vm, "Expected a source model")),
    };
    if !memo.is_null_ref() {
        return Ok(memo);
    }
    let value = node(vm, JsonVal::Object(Vec::new()))?;
    match &mut vm.arena.objects[args[0].as_obj() as usize].native {
        Some(Native::SManga { memo, .. } | Native::SChapter { memo, .. }) => *memo = value,
        _ => return Err(invalid(vm, "Expected a source model")),
    }
    Ok(value)
}

fn sealed_init(vm: &mut Vm, args: &[JValue]) -> R {
    let object = &mut vm.arena.objects[args[0].as_obj() as usize];
    object.native = Some(Native::Opaque);
    // [serialName, baseClass, subclasses, subclassSerializers, annotations];
    // the constructor without class annotations leaves the last one null.
    object.fields = args[1..].to_vec();
    object.fields.resize(5, JValue::Null);
    Ok(JValue::Null)
}
fn builder_module(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::SerializersModule { polys }) = vm.payload_of(args[0]) else {
        return Err(invalid(vm, "Invalid JSON builder"));
    };
    vm.alloc_native(
        "Lkotlinx/serialization/modules/SerializersModule;",
        Native::SerializersModule { polys },
    )
    .map_err(thrown)
}
fn sealed_deserialize(vm: &mut Vm, args: &[JValue]) -> R {
    use dexvm::vm::object::ArrayData;
    let fields = vm.arena.objects[args[0].as_obj() as usize].fields.clone();
    if fields.len() < 4 {
        return Err(invalid(vm, "Invalid sealed serializer"));
    }
    let (element, module) = match vm.payload_of(args[1]) {
        Some(Native::JsonDecoder {
            element, module, ..
        }) => (element, module),
        _ => return Err(invalid(vm, "Sealed serializer requires JSON")),
    };
    let key = match vm.payload_of(element) {
        Some(Native::Json(JsonVal::Object(members))) => members.into_iter().find_map(|(k, v)| {
            if k == "type" {
                if let JsonVal::Str(s) = v {
                    Some(s)
                } else {
                    None
                }
            } else {
                None
            }
        }),
        _ => None,
    };
    let serializers = match vm.payload_of(fields[3]) {
        Some(Native::Array(ArrayData::Obj(values))) => values,
        _ => return Err(invalid(vm, "Invalid sealed subclasses")),
    };
    for serializer in serializers {
        let descriptor = vm
            .invoke_virtual(
                serializer,
                "getDescriptor",
                "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
            )
            .map_err(thrown)?;
        let name = vm
            .invoke_virtual(descriptor, "getSerialName", "()Ljava/lang/String;")
            .map_err(thrown)?;
        if vm.str_of_jvalue(name) == key && key.is_some() {
            return vm
                .invoke_virtual_args(
                    serializer,
                    "deserialize",
                    "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
                    vec![args[1]],
                )
                .map_err(thrown);
        }
    }
    if let Some(Native::SerializersModule { polys }) = module.and_then(|m| vm.payload_of(m)) {
        for (base, _, fallback) in polys {
            // KClass instances need not have the same object identity.
            let equal = vm
                .invoke_virtual_args(base, "equals", "(Ljava/lang/Object;)Z", vec![fields[1]])
                .map_err(thrown)?
                .as_int()
                != 0;
            if equal {
                if let Some(fallback) = fallback {
                    let key = key
                        .as_ref()
                        .map(|s| vm.alloc_string(s))
                        .unwrap_or(JValue::Null);
                    let serializer = vm
                        .invoke_virtual_args(
                            fallback,
                            "invoke",
                            "(Ljava/lang/Object;)Ljava/lang/Object;",
                            vec![key],
                        )
                        .map_err(thrown)?;
                    if !serializer.is_null_ref() {
                        return vm
                            .invoke_virtual_args(
                                serializer,
                                "deserialize",
                                "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
                                vec![args[1]],
                            )
                            .map_err(thrown);
                    }
                }
            }
        }
    }
    Err(invalid(vm, "No serializer for JSON subtype"))
}

pub(super) fn json_value(value: JsonVal, depth: usize) -> Option<serde_json::Value> {
    if depth > 128 {
        return None;
    }
    Some(match value {
        JsonVal::Null => serde_json::Value::Null,
        JsonVal::Str(s) => s.into(),
        JsonVal::Int(n) => n.into(),
        JsonVal::Double(n) => serde_json::Number::from_f64(n)?.into(),
        JsonVal::Bool(b) => b.into(),
        JsonVal::Array(values) => serde_json::Value::Array(
            values
                .into_iter()
                .map(|v| json_value(v, depth + 1))
                .collect::<Option<_>>()?,
        ),
        JsonVal::Object(values) => serde_json::Value::Object(
            values
                .into_iter()
                .map(|(k, v)| Some((k, json_value(v, depth + 1)?)))
                .collect::<Option<_>>()?,
        ),
    })
}
fn stringify(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Json(value)) = vm.payload_of(args[0]) else {
        return Err(invalid(vm, "Expected a JSON element"));
    };
    let value =
        json_value(value, 0).ok_or_else(|| invalid(vm, "Invalid or excessively nested JSON"))?;
    Ok(vm.alloc_string(&value.to_string()))
}

// The engine and its builder are native objects. Keep encodeDefaults on
// each instance so constructing a derived Json cannot mutate its parent.
fn encode_defaults(vm: &Vm, engine: JValue) -> bool {
    let JValue::Obj(id) = engine else {
        return false;
    };
    matches!(
        vm.arena.objects[id as usize].fields.first(),
        Some(JValue::Int(1))
    )
}
fn set_encode_defaults(vm: &mut Vm, args: &[JValue]) -> R {
    vm.arena.objects[args[0].as_obj() as usize].fields = vec![args[1]];
    Ok(JValue::Null)
}

thread_local! {
    // The pinned encoder creates a new streaming encoder for each nested
    // value. All of them belong to the Json call running on this VM thread.
    static ENCODE_DEFAULTS: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

fn should_encode_default(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(ENCODE_DEFAULTS.get())))
}

pub(super) fn with_encoder(vm: &mut Vm, args: &[JValue], encode: dexvm::vm::NativeFn) -> R {
    struct Restore(bool);
    impl Drop for Restore {
        fn drop(&mut self) {
            ENCODE_DEFAULTS.set(self.0);
        }
    }
    let _restore = Restore(ENCODE_DEFAULTS.replace(encode_defaults(vm, args[0])));
    encode(vm, args)
}

pub(super) fn inherit_encoder_options(vm: &mut Vm, json: JValue) {
    vm.arena.objects[json.as_obj() as usize].fields =
        vec![JValue::Int(i32::from(ENCODE_DEFAULTS.get()))];
}

// Both overloads run the actual configuration lambda. Allocate a distinct
// engine so assigning a serializers module cannot mutate Json.Default.
fn factory(vm: &mut Vm, args: &[JValue]) -> R {
    let inherited = match vm.payload_of(args[0]) {
        Some(Native::JsonWithModule { module }) => match vm.payload_of(module) {
            Some(Native::SerializersModule { polys }) => polys,
            _ => vec![],
        },
        _ => vec![],
    };
    let builder = vm
        .alloc_native(
            "Lkotlinx/serialization/json/JsonBuilder;",
            Native::SerializersModule { polys: inherited },
        )
        .map_err(thrown)?;
    let defaults = encode_defaults(vm, args[0]);
    set_encode_defaults(vm, &[builder, JValue::Int(i32::from(defaults))])?;
    vm.invoke_virtual_args(
        args[1],
        "invoke",
        "(Ljava/lang/Object;)Ljava/lang/Object;",
        vec![builder],
    )
    .map_err(thrown)?;
    let payload = match vm.payload_of(builder) {
        Some(Native::SerializersModule { polys }) => Native::SerializersModule { polys },
        _ => return Err(invalid(vm, "Invalid JSON configuration")),
    };
    let module = vm
        .alloc_native("Lkotlinx/serialization/modules/SerializersModule;", payload)
        .map_err(thrown)?;
    let defaults = encode_defaults(vm, builder);
    let engine = vm
        .alloc_native(
            "Lkotlinx/serialization/json/Json;",
            Native::JsonWithModule { module },
        )
        .map_err(thrown)?;
    set_encode_defaults(vm, &[engine, JValue::Int(i32::from(defaults))])?;
    Ok(engine)
}
fn factory_default(vm: &mut Vm, args: &[JValue]) -> R {
    let from = if args[2].as_int() & 1 != 0 {
        JValue::Null
    } else {
        args[0]
    };
    factory(vm, &[from, args[1]])
}

/// Kotlin's JsonPrimitive content: the text a literal was written as.
fn literal_text(value: &JsonVal) -> String {
    match value {
        JsonVal::Str(text) => text.clone(),
        JsonVal::Int(number) => number.to_string(),
        JsonVal::Double(number) => number.to_string(),
        JsonVal::Bool(flag) => flag.to_string(),
        JsonVal::Null => "null".into(),
        JsonVal::Object(_) | JsonVal::Array(_) => String::new(),
    }
}

/// kotlinx JSON elements are equal by content: a JsonLiteral by its text and
/// whether it is a string, a JsonObject as a map, a JsonArray as a list.
fn same_json(left: &JsonVal, right: &JsonVal) -> bool {
    match (left, right) {
        (JsonVal::Object(a), JsonVal::Object(b)) => {
            a.len() == b.len()
                && a.iter().all(|(key, value)| {
                    b.iter()
                        .any(|(other, item)| key == other && same_json(value, item))
                })
        }
        (JsonVal::Array(a), JsonVal::Array(b)) => {
            a.len() == b.len() && a.iter().zip(b).all(|(x, y)| same_json(x, y))
        }
        (JsonVal::Object(_) | JsonVal::Array(_), _)
        | (_, JsonVal::Object(_) | JsonVal::Array(_)) => false,
        (JsonVal::Null, JsonVal::Null) => true,
        (JsonVal::Null, _) | (_, JsonVal::Null) => false,
        (JsonVal::Str(a), JsonVal::Str(b)) => a == b,
        (JsonVal::Str(_), _) | (_, JsonVal::Str(_)) => false,
        (a, b) => literal_text(a) == literal_text(b),
    }
}

fn java_string_hash(text: &str) -> i32 {
    text.encode_utf16().fold(0i32, |hash, unit| {
        hash.wrapping_mul(31).wrapping_add(i32::from(unit))
    })
}

/// Consistent with `same_json`, as Java's map, list and literal hashes are.
fn json_hash(value: &JsonVal) -> i32 {
    match value {
        JsonVal::Object(members) => members.iter().fold(0i32, |sum, (key, item)| {
            sum.wrapping_add(java_string_hash(key) ^ json_hash(item))
        }),
        JsonVal::Array(items) => items.iter().fold(1i32, |hash, item| {
            hash.wrapping_mul(31).wrapping_add(json_hash(item))
        }),
        JsonVal::Null => 0,
        other => {
            let string = matches!(other, JsonVal::Str(_));
            31i32
                .wrapping_mul(if string { 1231 } else { 1237 })
                .wrapping_add(java_string_hash(&literal_text(other)))
        }
    }
}

fn element_equals(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0] == args[1] {
        return Ok(JValue::Int(1));
    }
    if args[1].is_null_ref() {
        return Ok(JValue::Int(0));
    }
    let (Some(Native::Json(left)), Some(Native::Json(right))) = (
        vm.arena.objects[args[0].as_obj() as usize].native.as_ref(),
        vm.arena.objects[args[1].as_obj() as usize].native.as_ref(),
    ) else {
        return Ok(JValue::Int(0));
    };
    Ok(JValue::Int(i32::from(same_json(left, right))))
}

fn element_hash(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.arena.objects[args[0].as_obj() as usize].native.as_ref() {
        Some(Native::Json(value)) => Ok(JValue::Int(json_hash(value))),
        _ => Ok(JValue::Int(args[0].as_obj() as i32)),
    }
}

fn not_a_number(vm: &mut Vm, text: &str, kind: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of(
        "Ljava/lang/NumberFormatException;",
        format!("{text} is not an {kind}"),
    ))
}

/// `JsonPrimitive.long`: Kotlin parses the content as an integer literal
/// and throws for anything else. Returning 0 sent turbo-stream decoders
/// (DouDouDoujin, Tailspace) back to the root forever, which surfaced as an
/// execution limit instead of the extension's own error.
fn whole_number(vm: &mut Vm, value: JValue, kind: &str) -> Result<i64, NatErr> {
    if value.is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let literal = match vm.arena.objects[value.as_obj() as usize].native.as_ref() {
        Some(Native::Json(literal)) => literal.clone(),
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    match literal {
        JsonVal::Int(number) => Ok(number),
        JsonVal::Double(number) if number.fract() == 0.0 && number.abs() < 9.2e18 => {
            Ok(number as i64)
        }
        JsonVal::Str(ref text) => match text.trim().parse::<i64>() {
            Ok(number) => Ok(number),
            Err(_) => Err(not_a_number(vm, text, kind)),
        },
        other => Err(not_a_number(vm, &literal_text(&other), kind)),
    }
}

fn primitive_int(vm: &mut Vm, args: &[JValue]) -> R {
    let number = whole_number(vm, args[0], "Int")?;
    match i32::try_from(number) {
        Ok(number) => Ok(JValue::Int(number)),
        Err(_) => Err(not_a_number(vm, &number.to_string(), "Int")),
    }
}

fn primitive_long(vm: &mut Vm, args: &[JValue]) -> R {
    whole_number(vm, args[0], "Long").map(JValue::Long)
}

pub fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for class in [
        "Lkotlinx/serialization/json/JsonElement;",
        "Lkotlinx/serialization/json/JsonPrimitive;",
        "Lkotlinx/serialization/json/JsonObject;",
        "Lkotlinx/serialization/json/JsonArray;",
        NULL,
    ] {
        vm.register_native(NativeEntry {
            class,
            name: "equals",
            sig: "(Ljava/lang/Object;)Z",
            instance: true,
            f: element_equals,
        })?;
        vm.register_native(NativeEntry {
            class,
            name: "hashCode",
            sig: "()I",
            instance: true,
            f: element_hash,
        })?;
    }
    for (name, sig, f) in [
        (
            "getInt",
            "(Lkotlinx/serialization/json/JsonPrimitive;)I",
            primitive_int as dexvm::vm::NativeFn,
        ),
        (
            "getLong",
            "(Lkotlinx/serialization/json/JsonPrimitive;)J",
            primitive_long,
        ),
    ] {
        vm.register_native(NativeEntry {
            class: ELEMENT,
            name,
            sig,
            instance: false,
            f,
        })?;
    }
    for class in [
        "Leu/kanade/tachiyomi/source/model/SManga;",
        "Leu/kanade/tachiyomi/source/model/SChapter;",
    ] {
        vm.register_native(NativeEntry {
            class,
            name: "getMemo",
            sig: "()Lkotlinx/serialization/json/JsonObject;",
            instance: true,
            f: model_memo,
        })?;
    }
    vm.register_native(NativeEntry {
        class: "Lkotlinx/serialization/json/JsonArray;",
        name: "<init>",
        sig: "(Ljava/util/List;)V",
        instance: true,
        f: array_init,
    })?;
    let object = vm.ensure_class_by_desc("Lkotlinx/serialization/json/JsonObject;")?;
    let map = vm.ensure_class_by_desc("Ljava/util/Map;")?;
    if !vm.classes[object as usize].interfaces.contains(&map) {
        vm.classes[object as usize].interfaces.push(map);
    }
    let array = vm.ensure_class_by_desc("Lkotlinx/serialization/json/JsonArray;")?;
    let list = vm.ensure_class_by_desc("Ljava/util/List;")?;
    if !vm.classes[array as usize].interfaces.contains(&list) {
        vm.classes[array as usize].interfaces.push(list);
    }
    // invoke-interface must resolve the declared method before dispatching to
    // the generated serializer supplied by the extension.
    for class in [
        "Lkotlinx/serialization/KSerializer;",
        "Lkotlinx/serialization/DeserializationStrategy;",
    ] {
        vm.register_native(NativeEntry {
            class,
            name: "deserialize",
            sig: "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
            instance: true,
            f: element_deserialize,
        })?;
    }
    vm.register_native(NativeEntry {
        class: "Lkotlinx/serialization/json/JsonElement;",
        name: "toString",
        sig: "()Ljava/lang/String;",
        instance: true,
        f: stringify,
    })?;
    // A real, GC-rooted singleton (rather than an Opaque materialized field).
    let owner = vm.ensure_class_by_desc(NULL)?;
    let name = vm.intern("INSTANCE");
    let ty = vm.intern(NULL);
    if !vm.classes[owner as usize]
        .static_fields
        .contains_key(&(name, ty))
    {
        let value = vm.alloc_native(NULL, Native::Json(JsonVal::Null))?;
        let class = &mut vm.classes[owner as usize];
        let offset = class.statics.len() as u32;
        class.statics.push(value);
        class.statics_lazy.push(None);
        class.static_fields.insert((name, ty), (owner, offset));
    }
    for (ty, make, put, add) in [
        (
            "Ljava/lang/String;",
            string as dexvm::vm::NativeFn,
            put_string as dexvm::vm::NativeFn,
            add_string as dexvm::vm::NativeFn,
        ),
        ("Ljava/lang/Number;", number, put_number, add_number),
        ("Ljava/lang/Boolean;", boolean, put_boolean, add_boolean),
        ("Ljava/lang/Void;", null, put_null, add_null),
    ] {
        // NativeEntry descriptors have static lifetimes, so register the fixed
        // JVM overloads below; no APK names or obfuscated symbols are inspected.
        let signatures = match ty {
            "Ljava/lang/String;" => ("(Ljava/lang/String;)Lkotlinx/serialization/json/JsonPrimitive;", "(Lkotlinx/serialization/json/JsonObjectBuilder;Ljava/lang/String;Ljava/lang/String;)Lkotlinx/serialization/json/JsonElement;", "(Lkotlinx/serialization/json/JsonArrayBuilder;Ljava/lang/String;)Z"),
            "Ljava/lang/Number;" => ("(Ljava/lang/Number;)Lkotlinx/serialization/json/JsonPrimitive;", "(Lkotlinx/serialization/json/JsonObjectBuilder;Ljava/lang/String;Ljava/lang/Number;)Lkotlinx/serialization/json/JsonElement;", "(Lkotlinx/serialization/json/JsonArrayBuilder;Ljava/lang/Number;)Z"),
            "Ljava/lang/Boolean;" => ("(Ljava/lang/Boolean;)Lkotlinx/serialization/json/JsonPrimitive;", "(Lkotlinx/serialization/json/JsonObjectBuilder;Ljava/lang/String;Ljava/lang/Boolean;)Lkotlinx/serialization/json/JsonElement;", "(Lkotlinx/serialization/json/JsonArrayBuilder;Ljava/lang/Boolean;)Z"),
            _ => ("(Ljava/lang/Void;)Lkotlinx/serialization/json/JsonNull;", "(Lkotlinx/serialization/json/JsonObjectBuilder;Ljava/lang/String;Ljava/lang/Void;)Lkotlinx/serialization/json/JsonElement;", "(Lkotlinx/serialization/json/JsonArrayBuilder;Ljava/lang/Void;)Z"),
        };
        for (class, name, sig, f) in [
            (ELEMENT, "JsonPrimitive", signatures.0, make),
            (BUILDERS, "put", signatures.1, put),
            (BUILDERS, "add", signatures.2, add),
        ] {
            vm.register_native(NativeEntry {
                class,
                name,
                sig,
                instance: false,
                f,
            })?;
        }
    }
    for (class, name, sig, instance, f) in [
        ("Lkotlinx/serialization/SealedClassSerializer;", "<init>", "(Ljava/lang/String;Lkotlin/reflect/KClass;[Lkotlin/reflect/KClass;[Lkotlinx/serialization/KSerializer;[Ljava/lang/annotation/Annotation;)V", true, sealed_init as dexvm::vm::NativeFn),
        ("Lkotlinx/serialization/SealedClassSerializer;", "<init>", "(Ljava/lang/String;Lkotlin/reflect/KClass;[Lkotlin/reflect/KClass;[Lkotlinx/serialization/KSerializer;)V", true, sealed_init),
        ("Lkotlinx/serialization/SealedClassSerializer;", "deserialize", "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;", true, sealed_deserialize),
        ("Lkotlinx/serialization/json/internal/StreamingJsonEncoder;", "shouldEncodeElementDefault", "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Z", true, should_encode_default),
        ("Lkotlinx/serialization/json/JsonBuilder;", "setEncodeDefaults", "(Z)V", true, set_encode_defaults),
        ("Lkotlinx/serialization/json/JsonBuilder;", "getSerializersModule", "()Lkotlinx/serialization/modules/SerializersModule;", true, builder_module),
        (ELEMENT, "getJsonPrimitive", "(Lkotlinx/serialization/json/JsonElement;)Lkotlinx/serialization/json/JsonPrimitive;", false, primitive as dexvm::vm::NativeFn),
        ("Lkotlinx/serialization/json/JsonPrimitive;", "getContent", "()Ljava/lang/String;", true, content),
        ("Lkotlinx/serialization/json/JsonKt;", "Json", "(Lkotlinx/serialization/json/Json;Lkotlin/jvm/functions/Function1;)Lkotlinx/serialization/json/Json;", false, factory),
        ("Lkotlinx/serialization/json/JsonKt;", "Json$default", "(Lkotlinx/serialization/json/Json;Lkotlin/jvm/functions/Function1;ILjava/lang/Object;)Lkotlinx/serialization/json/Json;", false, factory_default),
    ] {
        vm.register_native(NativeEntry { class, name, sig, instance, f })?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn json_arrays_initialize_fresh_instances_and_keep_collection_interfaces() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let value = node(&mut vm, JsonVal::Str("owned".into())).unwrap();
        let list = vm
            .alloc_native("Ljava/util/ArrayList;", Native::List(vec![value]))
            .unwrap();
        let class = vm
            .ensure_class_by_desc("Lkotlinx/serialization/json/JsonArray;")
            .unwrap();
        let fresh = JValue::Obj(vm.alloc_instance(class).unwrap());
        array_init(&mut vm, &[fresh, list]).unwrap();
        assert!(
            matches!(vm.payload_of(fresh),Some(Native::Json(JsonVal::Array(v))) if v==vec![JsonVal::Str("owned".into())])
        );
        let iterable = vm.ensure_class_by_desc("Ljava/lang/Iterable;").unwrap();
        assert!(vm.is_assignable(class, iterable).unwrap());
        let object = vm
            .ensure_class_by_desc("Lkotlinx/serialization/json/JsonObject;")
            .unwrap();
        let map = vm.ensure_class_by_desc("Ljava/util/Map;").unwrap();
        assert!(vm.is_assignable(object, map).unwrap());
    }
    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    #[test]
    fn elements_are_equal_by_content() {
        // Tailspace compares a turbo-stream entry's first item with
        // JsonPrimitive("D"); identity made every date look like a list of
        // indexes and the decoder ran until the execution limit.
        let mut vm = vm();
        let d = vm.alloc_string("D");
        let marker = string(&mut vm, &[d]).unwrap();
        let parsed = node(&mut vm, JsonVal::Str("D".into())).unwrap();
        let number = node(&mut vm, JsonVal::Int(7)).unwrap();
        let quoted = node(&mut vm, JsonVal::Str("7".into())).unwrap();
        let same =
            |vm: &mut Vm, a: JValue, b: JValue| element_equals(vm, &[a, b]).unwrap().as_int();
        assert_eq!(same(&mut vm, parsed, marker), 1);
        assert_eq!(same(&mut vm, number, quoted), 0);
        assert_eq!(same(&mut vm, number, JValue::Null), 0);
        let hash = |vm: &mut Vm, a: JValue| element_hash(vm, &[a]).unwrap().as_int();
        assert_eq!(hash(&mut vm, parsed), hash(&mut vm, marker));
        let object = |pairs: Vec<(&str, JsonVal)>| {
            JsonVal::Object(pairs.into_iter().map(|(k, v)| (k.to_string(), v)).collect())
        };
        let left = node(
            &mut vm,
            object(vec![
                ("a", JsonVal::Int(1)),
                ("b", JsonVal::Array(vec![JsonVal::Null])),
            ]),
        )
        .unwrap();
        let right = node(
            &mut vm,
            object(vec![
                ("b", JsonVal::Array(vec![JsonVal::Null])),
                ("a", JsonVal::Int(1)),
            ]),
        )
        .unwrap();
        let other = node(&mut vm, object(vec![("a", JsonVal::Int(2))])).unwrap();
        assert_eq!(same(&mut vm, left, right), 1);
        assert_eq!(hash(&mut vm, left), hash(&mut vm, right));
        assert_eq!(same(&mut vm, left, other), 0);
    }
    #[test]
    fn whole_numbers_throw_for_other_content() {
        let mut vm = vm();
        let int = |vm: &mut Vm, value: JsonVal| {
            let element = node(vm, value).unwrap();
            primitive_int(vm, &[element]).map(|v| v.as_int())
        };
        assert_eq!(int(&mut vm, JsonVal::Int(42)).ok(), Some(42));
        assert_eq!(int(&mut vm, JsonVal::Str("12".into())).ok(), Some(12));
        assert_eq!(int(&mut vm, JsonVal::Double(3.0)).ok(), Some(3));
        // Kotlin throws; 0 sent turbo-stream decoders back to the root.
        for value in [
            JsonVal::Str("SingleFetchRedirect".into()),
            JsonVal::Double(1.5),
            JsonVal::Bool(true),
            JsonVal::Int(1 << 40),
        ] {
            assert!(matches!(int(&mut vm, value), Err(NatErr::Throw(_))));
        }
        let long = node(&mut vm, JsonVal::Int(1 << 40)).unwrap();
        assert_eq!(
            primitive_long(&mut vm, &[long]).unwrap(),
            JValue::Long(1 << 40)
        );
    }
    #[test]
    fn nullable_primitives_share_the_rooted_json_null_without_coercing_false() {
        let mut vm = vm();
        let nil = null(&mut vm, &[]).unwrap();
        for make in [string as dexvm::vm::NativeFn, number, boolean, null] {
            assert_eq!(make(&mut vm, &[JValue::Null]).unwrap(), nil);
            assert_eq!(make(&mut vm, &[JValue::Int(0)]).unwrap(), nil);
        }
        vm.gc(&[]);
        assert!(matches!(
            vm.payload_of(nil),
            Some(Native::Json(JsonVal::Null))
        ));
        assert_eq!(primitive(&mut vm, &[nil]).unwrap(), nil);
        let text = content(&mut vm, &[nil]).unwrap();
        assert_eq!(vm.str_of_jvalue(text).as_deref(), Some("null"));
        let boxed = vm
            .alloc_native("Ljava/lang/Boolean;", Native::BoolBox(false))
            .unwrap();
        let value = boolean(&mut vm, &[boxed]).unwrap();
        assert!(matches!(
            vm.payload_of(value),
            Some(Native::Json(JsonVal::Bool(false)))
        ));
    }
    #[test]
    fn puts_return_the_previous_element_and_arrays_accept_nullable_overloads() {
        let mut vm = vm();
        let builder = vm
            .alloc_native(
                "Lkotlinx/serialization/json/JsonObjectBuilder;",
                Native::Json(JsonVal::Object(vec![])),
            )
            .unwrap();
        let key = vm.alloc_string("owned");
        let text = vm.alloc_string("value");
        assert!(put_string(&mut vm, &[builder, key, text])
            .unwrap()
            .is_null_ref());
        let old = put_null(&mut vm, &[builder, key, JValue::Null]).unwrap();
        assert!(matches!(vm.payload_of(old),Some(Native::Json(JsonVal::Str(s))) if s == "value"));
        let old = put_string(&mut vm, &[builder, key, text]).unwrap();
        assert!(matches!(
            vm.payload_of(old),
            Some(Native::Json(JsonVal::Null))
        ));
        let array = vm
            .alloc_native(
                "Lkotlinx/serialization/json/JsonArrayBuilder;",
                Native::Json(JsonVal::Array(vec![])),
            )
            .unwrap();
        for add in [
            add_string as dexvm::vm::NativeFn,
            add_number,
            add_boolean,
            add_null,
        ] {
            assert_eq!(
                add(&mut vm, &[array, JValue::Null]).unwrap(),
                JValue::Int(1)
            );
        }
        assert!(
            matches!(vm.payload_of(array),Some(Native::Json(JsonVal::Array(v))) if v.len() == 4 && v.iter().all(|v| matches!(v,JsonVal::Null)))
        );
    }
    #[test]
    fn stringify_produces_json_not_object_identity_and_rejects_nonfinite_values() {
        let mut vm = vm();
        let value = node(
            &mut vm,
            JsonVal::Object(vec![
                ("escaped".into(), JsonVal::Str("\"&\n日本".into())),
                ("id".into(), JsonVal::Int(9_000_000_000_002)),
            ]),
        )
        .unwrap();
        let result = stringify(&mut vm, &[value]).unwrap();
        let parsed: serde_json::Value =
            serde_json::from_str(&vm.str_of_jvalue(result).unwrap()).unwrap();
        assert_eq!(parsed["escaped"], "\"&\n日本");
        assert_eq!(parsed["id"], 9_000_000_000_002_i64);
        let nan = node(&mut vm, JsonVal::Double(f64::NAN)).unwrap();
        assert!(matches!(stringify(&mut vm, &[nan]), Err(NatErr::Throw(_))));
    }
    #[test]
    fn float_json_numbers_keep_their_shortest_round_trip_value() {
        let mut vm = vm();
        let boxed = vm
            .alloc_native("Ljava/lang/Float;", Native::FloatBox(1.1))
            .unwrap();
        let value = number(&mut vm, &[boxed]).unwrap();
        let text = stringify(&mut vm, &[value]).unwrap();
        let parsed: serde_json::Value =
            serde_json::from_str(&vm.str_of_jvalue(text).unwrap()).unwrap();
        assert_eq!(parsed, serde_json::json!(1.1));
    }
    fn configure(vm: &mut Vm, args: &[JValue]) -> R {
        let Some(Native::SerializersModule { mut polys }) = vm.payload_of(args[1]) else {
            return Err(invalid(vm, "Missing builder module"));
        };
        polys.push((args[0], vec![], None));
        vm.arena.objects[args[1].as_obj() as usize].native =
            Some(Native::SerializersModule { polys });
        Ok(JValue::Null)
    }
    #[test]
    fn json_encode_defaults_are_inherited_and_scoped_to_the_engine() {
        let mut vm = vm();
        vm.register_native(NativeEntry {
            class: "LOwnedConfigure;",
            name: "invoke",
            sig: "(Ljava/lang/Object;)Ljava/lang/Object;",
            instance: true,
            f: configure,
        })
        .unwrap();
        let action = vm.alloc_native("LOwnedConfigure;", Native::Opaque).unwrap();
        let original = factory(&mut vm, &[JValue::Null, action]).unwrap();
        assert_eq!(
            with_encoder(&mut vm, &[original], should_encode_default).unwrap(),
            JValue::Int(0)
        );
        set_encode_defaults(&mut vm, &[original, JValue::Int(1)]).unwrap();
        let derived = factory(&mut vm, &[original, action]).unwrap();
        set_encode_defaults(&mut vm, &[original, JValue::Int(0)]).unwrap();
        assert_eq!(
            with_encoder(&mut vm, &[derived], should_encode_default).unwrap(),
            JValue::Int(1)
        );
        assert_eq!(should_encode_default(&mut vm, &[]).unwrap(), JValue::Int(0));
    }

    #[test]
    fn json_factories_inherit_but_never_mutate_the_original_module() {
        let mut vm = vm();
        vm.register_native(NativeEntry {
            class: "LOwnedConfigure;",
            name: "invoke",
            sig: "(Ljava/lang/Object;)Ljava/lang/Object;",
            instance: true,
            f: configure,
        })
        .unwrap();
        let action = vm.alloc_native("LOwnedConfigure;", Native::Opaque).unwrap();
        let original = factory(&mut vm, &[JValue::Null, action]).unwrap();
        let updated = factory(&mut vm, &[original, action]).unwrap();
        let defaulted =
            factory_default(&mut vm, &[original, action, JValue::Int(1), JValue::Null]).unwrap();
        assert_ne!(original, updated);
        vm.gc(&[original.as_obj(), updated.as_obj(), defaulted.as_obj()]);
        for (value, count) in [(original, 1), (updated, 2), (defaulted, 1)] {
            let Some(Native::JsonWithModule { module }) = vm.payload_of(value) else {
                panic!("Missing module");
            };
            assert!(
                matches!(vm.payload_of(module),Some(Native::SerializersModule { polys }) if polys.len() == count)
            );
        }
    }
}
