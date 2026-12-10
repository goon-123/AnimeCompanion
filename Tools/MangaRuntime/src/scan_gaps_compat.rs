//! Small APIs the 0.62.24 catalog scan found missing in several sources:
//! `HttpException.code` (sources that catch Keiyoushi's `awaitSuccess`
//! failure and branch on the status), jsoup's `Element.className()`, and the
//! `CRC32` Keiyoushi's ZIP reader checks Unicode entry names with.
//! Also `Json.encodeToString`/`encodeToJsonElement` of a null value.
use std::sync::OnceLock;

use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, JsonVal, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
type R = Result<JValue, NatErr>;

const HTTP_EXCEPTION: &str = "Leu/kanade/tachiyomi/network/HttpException;";
const ELEMENT: &str = "Lorg/jsoup/nodes/Element;";
const CRC32: &str = "Ljava/util/zip/CRC32;";

/// The status an `HttpException` was made with; its message is
/// "HTTP error {code}" both when sources build one and when the runtime does.
fn http_exception_code(vm: &mut Vm, args: &[JValue]) -> R {
    let code = match vm.payload_of(args[0]) {
        Some(Native::Throwable { message, .. }) => message
            .as_deref()
            .and_then(|m| m.rsplit(' ').next())
            .and_then(|code| code.parse().ok()),
        _ => None,
    };
    Ok(JValue::Int(code.unwrap_or(0)))
}

/// `className()` is the trimmed `class` attribute, "" when there is none.
fn element_class_name(vm: &mut Vm, args: &[JValue]) -> R {
    let key = (
        vm.intern(ELEMENT),
        vm.intern("attr"),
        vm.intern("(Ljava/lang/String;)Ljava/lang/String;"),
    );
    let attr = *vm
        .natives
        .get(&key)
        .ok_or_else(|| NatErr::Fatal(JvmError::Resolution("no Element.attr native".into())))?;
    let name = vm.alloc_string("class");
    let value = attr(vm, &[args[0], name])?;
    let text = match vm.payload_of(value) {
        Some(Native::Str(text)) => text.trim().to_owned(),
        _ => String::new(),
    };
    Ok(vm.alloc_string(&text))
}

/// The running checksum lives in the object's first field.
fn crc_state(vm: &Vm, receiver: JValue) -> u32 {
    match vm.arena.objects[receiver.as_obj() as usize].fields.first() {
        Some(JValue::Long(value)) => *value as u32,
        _ => 0,
    }
}
fn set_crc_state(vm: &mut Vm, receiver: JValue, value: u32) {
    vm.arena.objects[receiver.as_obj() as usize].fields = vec![JValue::Long(i64::from(value))];
}
/// Continues a CRC-32 (IEEE 802.3, as `java.util.zip.CRC32`) over `bytes`.
fn crc32_update(crc: u32, bytes: &[i8]) -> u32 {
    let mut value = !crc;
    for &byte in bytes {
        value ^= u32::from(byte as u8);
        for _ in 0..8 {
            value = if value & 1 != 0 {
                (value >> 1) ^ 0xEDB8_8320
            } else {
                value >> 1
            };
        }
    }
    !value
}
fn crc_init(vm: &mut Vm, args: &[JValue]) -> R {
    set_crc_state(vm, args[0], 0);
    Ok(JValue::Null)
}
fn crc_value(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(i64::from(crc_state(vm, args[0]))))
}
fn crc_update_byte(vm: &mut Vm, args: &[JValue]) -> R {
    let crc = crc32_update(crc_state(vm, args[0]), &[args[1].as_int() as i8]);
    set_crc_state(vm, args[0], crc);
    Ok(JValue::Null)
}
fn crc_update_range(vm: &mut Vm, args: &[JValue], offset: i32, count: Option<i32>) -> R {
    let Some(Native::Array(ArrayData::Byte(bytes))) = vm.payload_of(args[1]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let count = count.unwrap_or(bytes.len() as i32);
    let range = usize::try_from(offset)
        .ok()
        .zip(usize::try_from(count).ok())
        .and_then(|(start, len)| bytes.get(start..start.checked_add(len)?));
    let Some(range) = range else {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/ArrayIndexOutOfBoundsException;",
            format!("offset {offset}, count {count}, length {}", bytes.len()),
        )));
    };
    let crc = crc32_update(crc_state(vm, args[0]), range);
    set_crc_state(vm, args[0], crc);
    Ok(JValue::Null)
}
fn crc_update_all(vm: &mut Vm, args: &[JValue]) -> R {
    crc_update_range(vm, args, 0, None)
}
fn crc_update_part(vm: &mut Vm, args: &[JValue]) -> R {
    let (offset, count) = (args[2].as_int(), args[3].as_int());
    crc_update_range(vm, args, offset, Some(count))
}

const JSON: &str = "Lkotlinx/serialization/json/Json;";
const ENCODE_TO_STRING: &str =
    "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)Ljava/lang/String;";
const ENCODE_TO_ELEMENT: &str = "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)Lkotlinx/serialization/json/JsonElement;";
static ENCODE_STRING: OnceLock<NativeFn> = OnceLock::new();
static ENCODE_ELEMENT: OnceLock<NativeFn> = OnceLock::new();

/// kotlinx encodes a null value through `serializer.nullable` as `null`.
/// The runtime's `getNullable` hands back the serializer itself, so the
/// encoder cannot see that null is allowed; Kotlin's types only let a null
/// reach here through a nullable serializer (MangaCloud's captcha page).
fn encode_to_string(vm: &mut Vm, args: &[JValue]) -> R {
    if args[2].is_null_ref() {
        return Ok(vm.alloc_string("null"));
    }
    let encode = *ENCODE_STRING
        .get()
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    super::json_compat::with_encoder(vm, args, encode)
}
fn encode_to_element(vm: &mut Vm, args: &[JValue]) -> R {
    if args[2].is_null_ref() {
        return super::json_compat::node(vm, JsonVal::Null);
    }
    let encode = *ENCODE_ELEMENT
        .get()
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    super::json_compat::with_encoder(vm, args, encode)
}
static ENCODE_SINK: OnceLock<NativeFn> = OnceLock::new();
fn encode_to_sink(vm: &mut Vm, args: &[JValue]) -> R {
    let encode = *ENCODE_SINK
        .get()
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    super::json_compat::with_encoder(vm, args, encode)
}

fn wrap(
    vm: &mut Vm,
    class: &'static str,
    instance: bool,
    sig: &'static str,
    slot: &OnceLock<NativeFn>,
    name: &'static str,
    f: NativeFn,
) -> Result<(), JvmError> {
    let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
    let Some(previous) = vm.natives.get(&key).copied() else {
        return Ok(());
    };
    let _ = slot.set(previous);
    vm.register_native(NativeEntry {
        class,
        name,
        sig,
        instance,
        f,
    })
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    wrap(
        vm,
        JSON,
        true,
        ENCODE_TO_STRING,
        &ENCODE_STRING,
        "encodeToString",
        encode_to_string,
    )?;
    wrap(
        vm,
        JSON,
        true,
        ENCODE_TO_ELEMENT,
        &ENCODE_ELEMENT,
        "encodeToJsonElement",
        encode_to_element,
    )?;
    wrap(vm, "Lkotlinx/serialization/json/okio/OkioStreamsKt;", false,
        "(Lkotlinx/serialization/json/Json;Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;Lokio/BufferedSink;)V",
        &ENCODE_SINK, "encodeToBufferedSink", encode_to_sink)?;
    let entries: [(&'static str, &'static str, &'static str, NativeFn); 8] = [
        (HTTP_EXCEPTION, "getCode", "()I", http_exception_code),
        (
            ELEMENT,
            "className",
            "()Ljava/lang/String;",
            element_class_name,
        ),
        (CRC32, "<init>", "()V", crc_init),
        (CRC32, "reset", "()V", crc_init),
        (CRC32, "getValue", "()J", crc_value),
        (CRC32, "update", "(I)V", crc_update_byte),
        (CRC32, "update", "([B)V", crc_update_all),
        (CRC32, "update", "([BII)V", crc_update_part),
    ];
    for (class, name, sig, f) in entries {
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

#[cfg(test)]
mod tests {
    use super::*;

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm
    }

    #[test]
    fn json_encodes_a_null_value_as_null_and_others_as_before() {
        use dexvm::vm::object::PrimitiveSerializerKind;
        let mut vm = vm();
        super::super::json_compat::install(&mut vm).unwrap();
        let json = vm.alloc_native(JSON, Native::Opaque).unwrap();
        let strings = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/StringSerializer;",
                Native::PrimitiveSerializer(PrimitiveSerializerKind::String),
            )
            .unwrap();
        let text = |vm: &mut Vm, value: JValue| match vm.payload_of(value) {
            Some(Native::Str(text)) => text.to_string(),
            _ => panic!("not a string"),
        };
        let null = encode_to_string(&mut vm, &[json, strings, JValue::Null]).unwrap();
        assert_eq!(text(&mut vm, null), "null");
        let key = vm.alloc_string("0x4AAA");
        let quoted = encode_to_string(&mut vm, &[json, strings, key]).unwrap();
        assert_eq!(text(&mut vm, quoted), "\"0x4AAA\"");
        let element = encode_to_element(&mut vm, &[json, strings, JValue::Null]).unwrap();
        assert!(!element.is_null_ref());
    }

    #[test]
    fn http_exceptions_report_the_status_they_were_made_with() {
        let mut vm = vm();
        let thrown = vm.throwable_of(HTTP_EXCEPTION, "HTTP error 404");
        let code = http_exception_code(&mut vm, &[JValue::Obj(thrown)]).unwrap();
        assert_eq!(code, JValue::Int(404));
    }

    #[test]
    fn crc32_matches_java_for_whole_arrays_ranges_and_single_bytes() {
        let mut vm = vm();
        let id = vm.ensure_class_by_desc(CRC32).unwrap();
        let crc = JValue::Obj(vm.alloc_instance(id).unwrap());
        crc_init(&mut vm, &[crc]).unwrap();
        let text: Vec<i8> = b"123456789".iter().map(|&b| b as i8).collect();
        let array = vm
            .alloc_native("[B", Native::Array(ArrayData::Byte(text)))
            .unwrap();
        crc_update_all(&mut vm, &[crc, array]).unwrap();
        // The standard CRC-32 check value.
        assert_eq!(
            crc_value(&mut vm, &[crc]).unwrap(),
            JValue::Long(0xCBF4_3926)
        );
        crc_init(&mut vm, &[crc]).unwrap();
        crc_update_part(&mut vm, &[crc, array, JValue::Int(0), JValue::Int(4)]).unwrap();
        for byte in b"56789" {
            crc_update_byte(&mut vm, &[crc, JValue::Int(i32::from(*byte))]).unwrap();
        }
        assert_eq!(
            crc_value(&mut vm, &[crc]).unwrap(),
            JValue::Long(0xCBF4_3926)
        );
        assert!(crc_update_part(&mut vm, &[crc, array, JValue::Int(8), JValue::Int(2)]).is_err());
    }
}
