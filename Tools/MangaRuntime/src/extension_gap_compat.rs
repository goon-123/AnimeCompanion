//! Calls the 0.62.35 catalog check found missing in single extensions:
//! `JsonObject.keySet` (Pornhwa.me), `RequestBody.EMPTY` (SchaleNetwork),
//! `Cookie.Companion` (Webnex), `Format.format(Object)` on a `DecimalFormat`
//! (Webtoons.com) and the JSON decoder's whole-number, char and null reads
//! that custom serializers make (`decodeLong` for ReiManga), and
//! `MapsKt.plus` on a `JsonObject`, which kotlinx makes a `Map` (Dynasty
//! Scans adds a "type" field to each chapter object).

use dexvm::vm::error::JvmError;
use dexvm::vm::object::{JsonVal, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;

const DECODER: &str = "Lkotlinx/serialization/json/internal/StreamingJsonDecoder;";
const ELEMENT: &str = "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)";

fn register(
    vm: &mut Vm,
    class: &'static str,
    name: &'static str,
    sig: &'static str,
    instance: bool,
    f: NativeFn,
) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class,
        name,
        sig,
        instance,
        f,
    })
}

fn add_static(
    vm: &mut Vm,
    class: &str,
    name: &str,
    ty: &str,
    value: JValue,
) -> Result<(), JvmError> {
    let id = vm.ensure_class_by_desc(class)?;
    let key = (vm.intern(name), vm.intern(ty));
    if vm.classes[id as usize].static_fields.contains_key(&key) {
        return Ok(());
    }
    let class = &mut vm.classes[id as usize];
    let offset = class.statics.len() as u32;
    class.static_fields.insert(key, (id, offset));
    class.statics.push(value);
    class.statics_lazy.push(None);
    Ok(())
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    register(
        vm,
        "Lkotlinx/serialization/json/JsonObject;",
        "keySet",
        "()Ljava/util/Set;",
        true,
        json_object_keys,
    )?;
    // `Cookie.Companion.parse(url, header)` already exists; Kotlin reaches
    // it through this field.
    let companion = vm.alloc_native("Lokhttp3/Cookie$Companion;", Native::Opaque)?;
    add_static(
        vm,
        "Lokhttp3/Cookie;",
        "Companion",
        "Lokhttp3/Cookie$Companion;",
        companion,
    )?;
    let empty = vm.alloc_native(
        "Lokhttp3/RequestBody;",
        Native::RequestBody {
            data: vec![],
            content_type: None,
        },
    )?;
    add_static(
        vm,
        "Lokhttp3/RequestBody;",
        "EMPTY",
        "Lokhttp3/RequestBody;",
        empty,
    )?;
    register(
        vm,
        "Ljava/text/DecimalFormat;",
        "format",
        "(Ljava/lang/Object;)Ljava/lang/String;",
        true,
        decimal_format_object,
    )?;
    for (name, sig, f) in [
        ("decodeLong", "()J", decode_long as NativeFn),
        ("decodeShort", "()S", decode_short),
        ("decodeByte", "()B", decode_byte),
        ("decodeChar", "()C", decode_char),
        ("decodeNotNullMark", "()Z", decode_not_null_mark),
        ("decodeNull", "()Ljava/lang/Void;", decode_null),
    ] {
        register(vm, DECODER, name, sig, true, f)?;
    }
    for (name, sig, f) in [
        ("decodeShortElement", "S", short_element as NativeFn),
        ("decodeByteElement", "B", byte_element),
        ("decodeCharElement", "C", char_element),
    ] {
        let sig: &'static str = Box::leak(format!("{ELEMENT}{sig}").into_boxed_str());
        register(vm, DECODER, name, sig, true, f)?;
    }
    for (sig, f) in [
        (
            "(Ljava/util/Map;Lkotlin/Pair;)Ljava/util/Map;",
            map_plus_pair as NativeFn,
        ),
        (
            "(Ljava/util/Map;Ljava/util/Map;)Ljava/util/Map;",
            map_plus_map,
        ),
    ] {
        register(vm, "Lkotlin/collections/MapsKt;", "plus", sig, false, f)?;
    }
    Ok(())
}

/// A `Map` argument's entries: the interpreter's own maps, and `JsonObject`s
/// as maps of names to elements, as kotlinx defines them.
fn map_entries(vm: &mut Vm, value: JValue) -> Result<Vec<(JValue, JValue)>, NatErr> {
    let fields = match object_native(vm, value) {
        Some(Native::Map(entries)) => return Ok(entries.clone()),
        Some(Native::Json(JsonVal::Object(fields))) => fields.clone(),
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    charge(vm, 1 + fields.len() as i64)?;
    let mut entries = Vec::with_capacity(fields.len());
    for (name, element) in fields {
        let key = vm.alloc_string(&name);
        let class = match element {
            JsonVal::Object(_) => "Lkotlinx/serialization/json/JsonObject;",
            JsonVal::Array(_) => "Lkotlinx/serialization/json/JsonArray;",
            JsonVal::Null => "Lkotlinx/serialization/json/JsonNull;",
            _ => "Lkotlinx/serialization/json/JsonPrimitive;",
        };
        let element = vm
            .alloc_native(class, Native::Json(element))
            .map_err(NatErr::Fatal)?;
        entries.push((key, element));
    }
    Ok(entries)
}

/// Kotlin's `plus`: a new `LinkedHashMap` where a later value replaces an
/// equal key's value in place.
fn put(
    vm: &mut Vm,
    entries: &mut Vec<(JValue, JValue)>,
    key: JValue,
    value: JValue,
) -> Result<(), NatErr> {
    for entry in entries.iter_mut() {
        if super::kotlin_collection_compat::equals(vm, entry.0, key)? {
            entry.1 = value;
            return Ok(());
        }
    }
    entries.push((key, value));
    Ok(())
}

fn map_plus_pair(vm: &mut Vm, args: &[JValue]) -> R {
    let mut entries = map_entries(vm, args[0])?;
    let (key, value) = match object_native(vm, args[1]) {
        Some(Native::Pair(key, value)) => (*key, *value),
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    charge(vm, 1 + entries.len() as i64)?;
    put(vm, &mut entries, key, value)?;
    vm.alloc_native("Ljava/util/LinkedHashMap;", Native::Map(entries))
        .map_err(NatErr::Fatal)
}

fn map_plus_map(vm: &mut Vm, args: &[JValue]) -> R {
    let mut entries = map_entries(vm, args[0])?;
    let extra = map_entries(vm, args[1])?;
    charge(vm, 1 + (entries.len() * extra.len()) as i64)?;
    for (key, value) in extra {
        put(vm, &mut entries, key, value)?;
    }
    vm.alloc_native("Ljava/util/LinkedHashMap;", Native::Map(entries))
        .map_err(NatErr::Fatal)
}

fn charge(vm: &mut Vm, cost: i64) -> Result<(), NatErr> {
    if vm.budget <= cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}

fn serialization_error(vm: &mut Vm, message: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of("Lkotlinx/serialization/SerializationException;", message))
}

fn json_object_keys(vm: &mut Vm, args: &[JValue]) -> R {
    let keys: Vec<String> = match object_native(vm, args[0]) {
        Some(Native::Json(JsonVal::Object(entries))) => {
            entries.iter().map(|(key, _)| key.clone()).collect()
        }
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    charge(vm, 1 + keys.len() as i64)?;
    let items = keys.iter().map(|key| vm.alloc_string(key)).collect();
    vm.alloc_native("Ljava/util/LinkedHashSet;", Native::Set(items))
        .map_err(NatErr::Fatal)
}

fn object_native(vm: &Vm, value: JValue) -> Option<&Native> {
    match value {
        JValue::Obj(id) => vm.arena.objects.get(id as usize)?.native.as_ref(),
        _ => None,
    }
}

/// `NumberFormat.format(Object)` formats any boxed number as Java does; the
/// interpreter already formats longs and doubles with the pattern.
fn decimal_format_object(vm: &mut Vm, args: &[JValue]) -> R {
    let (sig, value) = match object_native(vm, args[1]) {
        Some(Native::ByteBox(v)) => ("(J)Ljava/lang/String;", JValue::Long(i64::from(*v))),
        Some(Native::ShortBox(v)) => ("(J)Ljava/lang/String;", JValue::Long(i64::from(*v))),
        Some(Native::IntBox(v)) => ("(J)Ljava/lang/String;", JValue::Long(i64::from(*v))),
        Some(Native::LongBox(v)) => ("(J)Ljava/lang/String;", JValue::Long(*v)),
        Some(Native::FloatBox(v)) => ("(D)Ljava/lang/String;", JValue::Double(f64::from(*v))),
        Some(Native::DoubleBox(v)) => ("(D)Ljava/lang/String;", JValue::Double(*v)),
        _ => {
            return Err(NatErr::Throw(
                vm.err_iae("Cannot format given Object as a Number"),
            ))
        }
    };
    vm.invoke_virtual_args(args[0], "format", sig, vec![value])
        .map_err(NatErr::Fatal)
}

/// The JSON value a top-level `decode…()` reads.
fn decoded(vm: &mut Vm, decoder: JValue) -> Result<JsonVal, NatErr> {
    charge(vm, 1)?;
    let element = match object_native(vm, decoder) {
        Some(Native::JsonDecoder { element, .. }) => *element,
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    Ok(match object_native(vm, element) {
        // Only primitives are copied: decodeNotNullMark checks the kind
        // without cloning a whole object or array.
        Some(Native::Json(JsonVal::Object(_))) => JsonVal::Object(vec![]),
        Some(Native::Json(JsonVal::Array(_))) => JsonVal::Array(vec![]),
        Some(Native::Json(value)) => value.clone(),
        _ => JsonVal::Null,
    })
}

/// kotlinx reads a number with or without quotes and rejects a fraction.
fn whole(vm: &mut Vm, value: &JsonVal, min: i64, max: i64) -> Result<i64, NatErr> {
    let number = match value {
        JsonVal::Int(value) => Some(*value),
        JsonVal::Str(text) => text.trim().parse().ok(),
        JsonVal::Double(value) if value.fract() == 0.0 && value.abs() < 9.2e18 => {
            Some(*value as i64)
        }
        _ => None,
    };
    match number {
        Some(number) if (min..=max).contains(&number) => Ok(number),
        Some(number) => Err(serialization_error(
            vm,
            &format!("Failed to parse type for input '{number}'"),
        )),
        None => Err(serialization_error(vm, "Expected a JSON number")),
    }
}

fn decode_long(vm: &mut Vm, args: &[JValue]) -> R {
    let value = decoded(vm, args[0])?;
    whole(vm, &value, i64::MIN, i64::MAX).map(JValue::Long)
}

fn decode_short(vm: &mut Vm, args: &[JValue]) -> R {
    let value = decoded(vm, args[0])?;
    whole(vm, &value, i64::from(i16::MIN), i64::from(i16::MAX)).map(|v| JValue::Int(v as i32))
}

fn decode_byte(vm: &mut Vm, args: &[JValue]) -> R {
    let value = decoded(vm, args[0])?;
    whole(vm, &value, i64::from(i8::MIN), i64::from(i8::MAX)).map(|v| JValue::Int(v as i32))
}

fn single_char(vm: &mut Vm, text: &str) -> R {
    let mut units = text.encode_utf16();
    match (units.next(), units.next()) {
        (Some(unit), None) => Ok(JValue::Int(i32::from(unit))),
        _ => Err(serialization_error(
            vm,
            &format!("Expected single char, but got '{text}'"),
        )),
    }
}

fn decode_char(vm: &mut Vm, args: &[JValue]) -> R {
    match decoded(vm, args[0])? {
        JsonVal::Str(text) => single_char(vm, &text),
        _ => Err(serialization_error(vm, "Expected a JSON string")),
    }
}

fn decode_not_null_mark(vm: &mut Vm, args: &[JValue]) -> R {
    let value = decoded(vm, args[0])?;
    Ok(JValue::Int(i32::from(!matches!(value, JsonVal::Null))))
}

fn decode_null(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 1)?;
    let _ = args;
    Ok(JValue::Null)
}

/// Element reads narrow what the interpreter's own element reads return,
/// so absent fields and coercion behave the same.
fn int_element(vm: &mut Vm, args: &[JValue], min: i32, max: i32) -> R {
    let value = vm
        .invoke_virtual_args(
            args[0],
            "decodeIntElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)I",
            vec![args[1], args[2]],
        )
        .map_err(NatErr::Fatal)?
        .as_int();
    if (min..=max).contains(&value) {
        Ok(JValue::Int(value))
    } else {
        Err(serialization_error(
            vm,
            &format!("Failed to parse type for input '{value}'"),
        ))
    }
}

fn short_element(vm: &mut Vm, args: &[JValue]) -> R {
    int_element(vm, args, i32::from(i16::MIN), i32::from(i16::MAX))
}

fn byte_element(vm: &mut Vm, args: &[JValue]) -> R {
    int_element(vm, args, i32::from(i8::MIN), i32::from(i8::MAX))
}

fn char_element(vm: &mut Vm, args: &[JValue]) -> R {
    let value = vm
        .invoke_virtual_args(
            args[0],
            "decodeStringElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Ljava/lang/String;",
            vec![args[1], args[2]],
        )
        .map_err(NatErr::Fatal)?;
    let text = vm.str_of_jvalue(value).unwrap_or_default();
    single_char(vm, &text)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    fn json(vm: &mut Vm, value: JsonVal) -> JValue {
        vm.alloc_native(
            "Lkotlinx/serialization/json/JsonElement;",
            Native::Json(value),
        )
        .unwrap()
    }
    fn decoder(vm: &mut Vm, value: JsonVal) -> JValue {
        let element = json(vm, value);
        let native = Native::JsonDecoder {
            element,
            members: None,
            index: -1,
            module: None,
        };
        vm.alloc_native(DECODER, native).unwrap()
    }
    fn statics(vm: &mut Vm, class: &str, name: &str, ty: &str) -> JValue {
        let field = dexvm::vm::FieldRef {
            class_desc: vm.intern(class),
            name: vm.intern(name),
            ty: vm.intern(ty),
        };
        vm.static_field_get(field).unwrap()
    }

    /// Dynasty Scans 1.6.3: `JsonObject(chapter + ("type" to JsonPrimitive(..)))`.
    #[test]
    fn plus_on_a_json_object_gives_a_map_its_constructor_takes() {
        let mut vm = vm();
        let object = json(
            &mut vm,
            JsonVal::Object(vec![
                ("title".into(), JsonVal::Str("One".into())),
                ("type".into(), JsonVal::Str("old".into())),
            ]),
        );
        let key = vm.alloc_string("type");
        let value = json(&mut vm, JsonVal::Str("header".into()));
        let pair = vm
            .alloc_native("Lkotlin/Pair;", Native::Pair(key, value))
            .unwrap();
        let merged = map_plus_pair(&mut vm, &[object, pair]).unwrap();
        let Some(Native::Map(entries)) = vm.payload_of(merged) else {
            panic!("not a map")
        };
        let names: Vec<_> = entries
            .iter()
            .map(|(key, _)| vm.str_of_jvalue(*key).unwrap())
            .collect();
        assert_eq!(names, ["title", "type"]);
        assert!(matches!(
            vm.payload_of(entries[1].1),
            Some(Native::Json(JsonVal::Str(text))) if text == "header"
        ));
        assert!(matches!(
            vm.payload_of(entries[0].1),
            Some(Native::Json(JsonVal::Str(text))) if text == "One"
        ));

        let more = json(
            &mut vm,
            JsonVal::Object(vec![("extra".into(), JsonVal::Int(2))]),
        );
        let both = map_plus_map(&mut vm, &[merged, more]).unwrap();
        let Some(Native::Map(entries)) = vm.payload_of(both) else {
            panic!("not a map")
        };
        assert_eq!(entries.len(), 3);
    }

    #[test]
    fn json_object_keys_keep_their_order() {
        let mut vm = vm();
        let object = json(
            &mut vm,
            JsonVal::Object(vec![
                ("b".into(), JsonVal::Int(1)),
                ("a".into(), JsonVal::Null),
            ]),
        );
        let keys = json_object_keys(&mut vm, &[object]).unwrap();
        let Some(Native::Set(items)) = vm.payload_of(keys) else {
            panic!("not a set")
        };
        let names: Vec<_> = items
            .iter()
            .map(|item| vm.str_of_jvalue(*item).unwrap())
            .collect();
        assert_eq!(names, ["b", "a"]);
    }

    #[test]
    fn empty_request_body_and_cookie_companion_are_static_fields() {
        let mut vm = vm();
        let empty = statics(
            &mut vm,
            "Lokhttp3/RequestBody;",
            "EMPTY",
            "Lokhttp3/RequestBody;",
        );
        assert!(matches!(
            vm.payload_of(empty),
            Some(Native::RequestBody { data, content_type: None }) if data.is_empty()
        ));
        let companion = statics(
            &mut vm,
            "Lokhttp3/Cookie;",
            "Companion",
            "Lokhttp3/Cookie$Companion;",
        );
        assert!(!companion.is_null_ref());
    }

    #[test]
    fn decoder_reads_whole_numbers_chars_and_null_marks_as_kotlinx_does() {
        let mut vm = vm();
        for (value, expected) in [
            (JsonVal::Int(9_000_000_000), Some(9_000_000_000)),
            (JsonVal::Str("42".into()), Some(42)),
            (JsonVal::Double(7.0), Some(7)),
            (JsonVal::Double(7.5), None),
            (JsonVal::Null, None),
        ] {
            let decoder = decoder(&mut vm, value);
            let result = decode_long(&mut vm, &[decoder]);
            match expected {
                Some(expected) => assert_eq!(result.unwrap(), JValue::Long(expected)),
                None => assert!(matches!(result, Err(NatErr::Throw(_)))),
            }
        }
        let big = decoder(&mut vm, JsonVal::Int(70_000));
        assert!(decode_short(&mut vm, &[big]).is_err());
        let small = decoder(&mut vm, JsonVal::Int(-12));
        assert_eq!(decode_byte(&mut vm, &[small]).unwrap(), JValue::Int(-12));
        let letter = decoder(&mut vm, JsonVal::Str("é".into()));
        assert_eq!(decode_char(&mut vm, &[letter]).unwrap(), JValue::Int(0xe9));
        let word = decoder(&mut vm, JsonVal::Str("ab".into()));
        assert!(decode_char(&mut vm, &[word]).is_err());
        let null = decoder(&mut vm, JsonVal::Null);
        assert_eq!(
            decode_not_null_mark(&mut vm, &[null]).unwrap(),
            JValue::Int(0)
        );
        let object = decoder(&mut vm, JsonVal::Object(vec![]));
        assert_eq!(
            decode_not_null_mark(&mut vm, &[object]).unwrap(),
            JValue::Int(1)
        );
    }

    #[test]
    fn decimal_format_formats_boxed_numbers() {
        let mut vm = vm();
        // What `DecimalFormat(String)` stores.
        let format = vm
            .alloc_native("Ljava/text/DecimalFormat;", Native::Str("#,###".into()))
            .unwrap();
        let boxed = vm
            .alloc_native("Ljava/lang/Integer;", Native::IntBox(1_234_567))
            .unwrap();
        let text = decimal_format_object(&mut vm, &[format, boxed]).unwrap();
        assert_eq!(vm.str_of_jvalue(text).unwrap(), "1,234,567");
        let text_box = vm.alloc_string("x");
        assert!(decimal_format_object(&mut vm, &[format, text_box]).is_err());
    }
}
