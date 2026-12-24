//! `kotlin.io.encoding.Base64`, which Crunchyroll Manga reads its sign-in
//! token with. Android's and Java's own Base64 are in the pinned VM.
//!
//! Fields: alphabet (ordinal of `Alphabet`), padding (ordinal of
//! `Base64.PaddingOption`).
use base64::alphabet::{STANDARD, URL_SAFE};
use base64::engine::{DecodePaddingMode, GeneralPurpose, GeneralPurposeConfig};
use base64::Engine;
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;
const BASE64: &str = "Lkotlin/io/encoding/Base64;";
const DEFAULT: &str = "Lkotlin/io/encoding/Base64$Default;";
const PADDING: &str = "Lkotlin/io/encoding/Base64$PaddingOption;";
const PADDINGS: [&str; 4] = ["PRESENT", "ABSENT", "PRESENT_OPTIONAL", "ABSENT_OPTIONAL"];
const PLAIN: i32 = 0;
const URL: i32 = 1;
const MIME: i32 = 2;
const PEM: i32 = 3;
/// The largest text or array one call converts, as for an HTTP response.
const LIMIT: usize = 32_000_000;

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}
fn charge(vm: &mut Vm, bytes: usize) -> Result<(), NatErr> {
    let cost = 1 + bytes as i64 / 64;
    if bytes > LIMIT || vm.budget < cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}
fn codec(vm: &mut Vm, class: &str, alphabet: i32, padding: i32) -> R {
    let value = vm
        .alloc_native(class, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[value.as_obj() as usize].fields =
        vec![JValue::Int(alphabet), JValue::Int(padding)];
    Ok(value)
}
fn settings(vm: &mut Vm, codec: JValue) -> Result<(i32, i32), NatErr> {
    if codec.is_null_ref() {
        return Err(npe(vm));
    }
    match vm.arena.objects[codec.as_obj() as usize].fields[..] {
        [JValue::Int(alphabet), JValue::Int(padding)] => Ok((alphabet, padding)),
        _ => Err(npe(vm)),
    }
}
fn url_safe(vm: &mut Vm, _: &[JValue]) -> R {
    codec(vm, BASE64, URL, 0)
}
fn mime(vm: &mut Vm, _: &[JValue]) -> R {
    codec(vm, BASE64, MIME, 0)
}
fn pem(vm: &mut Vm, _: &[JValue]) -> R {
    codec(vm, BASE64, PEM, 0)
}
fn with_padding(vm: &mut Vm, args: &[JValue]) -> R {
    let (alphabet, _) = settings(vm, args[0])?;
    let Some(Native::Enum { ordinal, .. }) = vm.payload_of(args[1]) else {
        return Err(npe(vm));
    };
    codec(vm, BASE64, alphabet, ordinal)
}
fn engine(alphabet: i32, padding: i32) -> GeneralPurpose {
    let symbols = if alphabet == URL { URL_SAFE } else { STANDARD };
    let config = GeneralPurposeConfig::new()
        // Kotlin writes padding for PRESENT and PRESENT_OPTIONAL.
        .with_encode_padding(padding == 0 || padding == 2)
        .with_decode_padding_mode(match padding {
            0 => DecodePaddingMode::RequireCanonical,
            1 => DecodePaddingMode::RequireNone,
            _ => DecodePaddingMode::Indifferent,
        });
    GeneralPurpose::new(&symbols, config)
}
/// The text or bytes from `start` to `end`.
fn part(vm: &mut Vm, value: JValue, start: i32, end: Option<i32>) -> Result<Vec<u8>, NatErr> {
    if value.is_null_ref() {
        return Err(npe(vm));
    }
    let bytes: Vec<u8> = match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Byte(data))) => data.into_iter().map(|b| b as u8).collect(),
        Some(Native::Str(text)) => text.into_bytes(),
        _ => vm
            .invoke_virtual(value, "toString", "()Ljava/lang/String;")
            .map_err(|error| match error {
                JvmError::Uncaught(object) => NatErr::Throw(object),
                other => NatErr::Fatal(other),
            })
            .map(|text| vm.str_of_jvalue(text).unwrap_or_default().into_bytes())?,
    };
    let end = end.unwrap_or(bytes.len() as i32);
    if start < 0 || end < start || end as usize > bytes.len() {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IndexOutOfBoundsException;",
            "Base64 range is outside the source",
        )));
    }
    charge(vm, (end - start) as usize)?;
    Ok(bytes[start as usize..end as usize].to_vec())
}
fn decoded(vm: &mut Vm, codec: JValue, mut text: Vec<u8>) -> R {
    let (alphabet, padding) = settings(vm, codec)?;
    if alphabet == MIME || alphabet == PEM {
        // Line breaks and anything else outside the alphabet are skipped.
        text.retain(|c| c.is_ascii_alphanumeric() || matches!(c, b'+' | b'/' | b'='));
    }
    match engine(alphabet, padding).decode(&text) {
        Ok(bytes) => {
            let bytes = bytes.into_iter().map(|b| b as i8).collect();
            vm.alloc_native("[B", Native::Array(ArrayData::Byte(bytes)))
                .map_err(NatErr::Fatal)
        }
        Err(error) => Err(NatErr::Throw(vm.err_iae(error.to_string()))),
    }
}
fn encoded(vm: &mut Vm, codec: JValue, bytes: &[u8]) -> Result<String, NatErr> {
    let (alphabet, padding) = settings(vm, codec)?;
    let text = engine(alphabet, padding).encode(bytes);
    let line = match alphabet {
        MIME => 76,
        PEM => 64,
        _ => return Ok(text),
    };
    let lines: Vec<&str> = (0..text.len())
        .step_by(line)
        .map(|at| &text[at..text.len().min(at + line)])
        .collect();
    Ok(lines.join("\r\n"))
}
fn decode(vm: &mut Vm, args: &[JValue]) -> R {
    let text = part(vm, args[1], args[2].as_int(), Some(args[3].as_int()))?;
    decoded(vm, args[0], text)
}
/// Start and end of a `$default` call: codec, source, start, end, mask.
fn defaults(args: &[JValue]) -> (i32, Option<i32>) {
    let mask = args[4].as_int();
    let start = if mask & 2 == 0 { args[2].as_int() } else { 0 };
    (start, (mask & 4 == 0).then(|| args[3].as_int()))
}
fn decode_default(vm: &mut Vm, args: &[JValue]) -> R {
    let (start, end) = defaults(args);
    let text = part(vm, args[1], start, end)?;
    decoded(vm, args[0], text)
}
fn encode(vm: &mut Vm, args: &[JValue]) -> R {
    let bytes = part(vm, args[1], args[2].as_int(), Some(args[3].as_int()))?;
    let text = encoded(vm, args[0], &bytes)?;
    Ok(vm.alloc_string(&text))
}
fn encode_default(vm: &mut Vm, args: &[JValue]) -> R {
    let (start, end) = defaults(args);
    let bytes = part(vm, args[1], start, end)?;
    let text = encoded(vm, args[0], &bytes)?;
    Ok(vm.alloc_string(&text))
}
fn ascii(vm: &mut Vm, text: String) -> R {
    let bytes = text.into_bytes().into_iter().map(|b| b as i8).collect();
    vm.alloc_native("[B", Native::Array(ArrayData::Byte(bytes)))
        .map_err(NatErr::Fatal)
}
fn encode_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    let bytes = part(vm, args[1], args[2].as_int(), Some(args[3].as_int()))?;
    let text = encoded(vm, args[0], &bytes)?;
    ascii(vm, text)
}
fn encode_bytes_default(vm: &mut Vm, args: &[JValue]) -> R {
    let (start, end) = defaults(args);
    let bytes = part(vm, args[1], start, end)?;
    let text = encoded(vm, args[0], &bytes)?;
    ascii(vm, text)
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let entries: &[(&'static str, &'static str, &'static str, bool, NativeFn)] = &[
        (
            DEFAULT,
            "getUrlSafe",
            "()Lkotlin/io/encoding/Base64;",
            true,
            url_safe,
        ),
        (
            DEFAULT,
            "getMime",
            "()Lkotlin/io/encoding/Base64;",
            true,
            mime,
        ),
        (
            DEFAULT,
            "getPem",
            "()Lkotlin/io/encoding/Base64;",
            true,
            pem,
        ),
        (
            BASE64,
            "withPadding",
            "(Lkotlin/io/encoding/Base64$PaddingOption;)Lkotlin/io/encoding/Base64;",
            true,
            with_padding,
        ),
        (
            BASE64,
            "decode",
            "(Ljava/lang/CharSequence;II)[B",
            true,
            decode,
        ),
        (BASE64, "decode", "([BII)[B", true, decode),
        (
            BASE64,
            "decode$default",
            "(Lkotlin/io/encoding/Base64;Ljava/lang/CharSequence;IIILjava/lang/Object;)[B",
            false,
            decode_default,
        ),
        (
            BASE64,
            "decode$default",
            "(Lkotlin/io/encoding/Base64;[BIIILjava/lang/Object;)[B",
            false,
            decode_default,
        ),
        (BASE64, "encode", "([BII)Ljava/lang/String;", true, encode),
        (
            BASE64,
            "encode$default",
            "(Lkotlin/io/encoding/Base64;[BIIILjava/lang/Object;)Ljava/lang/String;",
            false,
            encode_default,
        ),
        (BASE64, "encodeToByteArray", "([BII)[B", true, encode_bytes),
        (
            BASE64,
            "encodeToByteArray$default",
            "(Lkotlin/io/encoding/Base64;[BIIILjava/lang/Object;)[B",
            false,
            encode_bytes_default,
        ),
    ];
    for &(class, name, sig, instance, f) in entries {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })?;
    }
    // The companion object is itself the standard codec.
    let base = vm.ensure_class_by_desc(BASE64)?;
    let companion = vm.ensure_class_by_desc(DEFAULT)?;
    vm.classes[companion as usize].superclass = Some(base);
    let standard = codec(vm, DEFAULT, PLAIN, 0).map_err(|error| match error {
        NatErr::Fatal(error) => error,
        NatErr::Throw(object) => JvmError::Uncaught(object),
    })?;
    super::multipart_compat::static_value(vm, BASE64, "Default", DEFAULT, standard)?;
    let padding = super::kotlin_type_compat::marker(vm, PADDING);
    let padding = &mut vm.classes[padding as usize];
    padding.is_interface = false;
    padding.is_abstract = false;
    let parent = vm.ensure_class_by_desc("Ljava/lang/Enum;")?;
    let padding = vm.ensure_class_by_desc(PADDING)?;
    vm.classes[padding as usize].superclass = Some(parent);
    for (ordinal, name) in PADDINGS.iter().enumerate() {
        let value = vm.alloc_native(
            PADDING,
            Native::Enum {
                name: (*name).into(),
                ordinal: ordinal as i32,
            },
        )?;
        super::multipart_compat::static_value(vm, PADDING, name, PADDING, value)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn text(vm: &mut Vm, codec: JValue, encoded: &str) -> Result<String, NatErr> {
        let source = vm.alloc_string(encoded);
        let bytes = decode_default(
            vm,
            &[
                codec,
                source,
                JValue::Int(0),
                JValue::Int(0),
                JValue::Int(6),
                JValue::Null,
            ],
        )?;
        let Some(Native::Array(ArrayData::Byte(bytes))) = vm.payload_of(bytes) else {
            panic!("no bytes")
        };
        Ok(String::from_utf8(bytes.into_iter().map(|b| b as u8).collect()).unwrap())
    }

    #[test]
    fn padding_and_alphabets_follow_kotlin() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let plain = codec(&mut vm, DEFAULT, PLAIN, 0).unwrap();
        let url = url_safe(&mut vm, &[plain]).unwrap();
        assert_eq!(text(&mut vm, plain, "aGk=").unwrap(), "hi");
        // Kotlin wants the padding unless told otherwise.
        assert!(text(&mut vm, plain, "aGk").is_err());
        assert!(text(&mut vm, plain, "a-_k").is_err());
        let optional = codec(&mut vm, BASE64, URL, 3).unwrap();
        for token in ["eyJhIjoiPz8_In0", "eyJhIjoiPz8_In0="] {
            assert_eq!(text(&mut vm, optional, token).unwrap(), r#"{"a":"???"}"#);
        }
        assert!(text(&mut vm, url, "eyJhIjoiPz8_In0").is_err());
        let mail = mime(&mut vm, &[plain]).unwrap();
        assert_eq!(text(&mut vm, mail, "aG\r\nk=").unwrap(), "hi");
        assert_eq!(encoded(&mut vm, optional, b"???").unwrap(), "Pz8_");
        assert_eq!(encoded(&mut vm, optional, b"hi").unwrap(), "aGk");
        assert_eq!(encoded(&mut vm, plain, b"hi").unwrap(), "aGk=");
        let long = encoded(&mut vm, mail, &[0; 60]).unwrap();
        assert_eq!(long.find("\r\n"), Some(76));
    }
}
