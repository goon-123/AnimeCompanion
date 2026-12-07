//! Legacy multibyte charsets (Shift_JIS/MS932, EUC-JP, EUC-KR, GBK, Big5,
//! the other Windows code pages) for `Charset.forName`, `String(bytes, cs)`,
//! `String.getBytes(cs)` and `URLEncoder`/`URLDecoder`. The interpreter keeps
//! the Unicode and Latin-1 charsets it already handles; only names it would
//! refuse reach encoding_rs.
use dexvm::vm::object::{ArrayData, Native};
use dexvm::vm::{error::JvmError, NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use encoding_rs::Encoding;
use std::sync::OnceLock;
type R = Result<JValue, NatErr>;
const MAX_TEXT: usize = 16 << 20;

/// Names the interpreter's own `normalize_charset` accepts stay with it.
fn interpreter_handles(name: &str) -> bool {
    let up = name.trim().to_uppercase();
    matches!(
        up.as_str(),
        "UTF8"
            | "UTF_8"
            | "UTF-8"
            | "US-ASCII"
            | "ASCII"
            | "US_ASCII"
            | "646"
            | "UTF-16"
            | "UTF16"
            | "UTF_16"
            | "UTF-16LE"
            | "UTF16LE"
            | "UTF_16LE"
            | "UTF-16BE"
            | "UTF16BE"
            | "UTF_16BE"
            | "UTF-32"
            | "UTF32"
            | "UTF_32"
            | "WINDOWS-1252"
            | "WINDOWS1252"
            | "CP1252"
            | "CP819"
    ) || up.contains("8859")
        || up.starts_with("LATIN")
        || up == "L1"
}
/// A legacy charset by its Java or WHATWG name, with the name `Charset.name()` reports.
fn legacy(name: &str) -> Option<(&'static Encoding, String)> {
    let name = name.trim();
    if name.is_empty() || name.len() > 40 || interpreter_handles(name) {
        return None;
    }
    let up = name.to_uppercase();
    let (label, java) = match up.as_str() {
        "MS932" | "CP932" | "WINDOWS-31J" | "WINDOWS-932" | "CSWINDOWS31J" | "X-MS932" => {
            ("shift_jis", Some("windows-31j"))
        }
        "SJIS" | "SHIFT-JIS" | "SHIFT_JIS" | "X-SJIS" | "MS_KANJI" | "CSSHIFTJIS" => {
            ("shift_jis", Some("Shift_JIS"))
        }
        "MS949" | "CP949" | "X-WINDOWS-949" | "WINDOWS-949" | "UHC" => {
            ("euc-kr", Some("x-windows-949"))
        }
        "MS936" | "CP936" | "WINDOWS-936" => ("gbk", Some("GBK")),
        "MS950" | "CP950" | "X-WINDOWS-950" | "WINDOWS-950" => ("big5", Some("x-windows-950")),
        "EUCJIS" | "EUC_JP" | "X-EUC-JP" => ("euc-jp", Some("EUC-JP")),
        "EUC_KR" | "KSC5601" | "KS_C_5601-1987" => ("euc-kr", Some("EUC-KR")),
        "EUC_CN" => ("gb2312", Some("GB2312")),
        _ => (name, None),
    };
    let encoding = Encoding::for_label(label.as_bytes())?;
    if encoding == encoding_rs::UTF_8
        || encoding == encoding_rs::UTF_16LE
        || encoding == encoding_rs::UTF_16BE
        || encoding == encoding_rs::REPLACEMENT
        || encoding == encoding_rs::X_USER_DEFINED
    {
        return None;
    }
    let java = java.map_or_else(|| encoding.name().to_string(), str::to_string);
    Some((encoding, java))
}
/// The charset a `Charset` object or a charset name names.
fn charset_name(vm: &mut Vm, value: JValue) -> Option<String> {
    if value.is_null_ref() {
        return None;
    }
    vm.str_of_jvalue(value)
}
fn bytes_of(vm: &mut Vm, value: JValue) -> Result<Vec<u8>, NatErr> {
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Byte(data))) => Ok(data.iter().map(|&b| b as u8).collect()),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
fn decode(encoding: &'static Encoding, bytes: &[u8]) -> String {
    encoding.decode_without_bom_handling(bytes).0.into_owned()
}
fn set_string(vm: &mut Vm, receiver: JValue, text: String) -> R {
    if receiver.is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.arena.objects[receiver.as_obj() as usize].native = Some(Native::Str(text));
    Ok(JValue::Null)
}

/// The native this module replaced; a signature the interpreter never had
/// borrows its sibling that takes the charset the other way (a name for a
/// `Charset`, or the reverse), since those read either.
fn call_previous(slot: &OnceLock<NativeFn>, vm: &mut Vm, args: &[JValue]) -> R {
    if let Some(original) = slot.get() {
        return original(vm, args);
    }
    let sibling = [
        (&INIT_RANGE_NAMED, &INIT_RANGE),
        (&INIT_BYTES_NAMED, &INIT_BYTES),
        (&GET_BYTES_NAMED, &GET_BYTES),
        (&URL_ENCODE_CHARSET, &URL_ENCODE),
        (&URL_DECODE_CHARSET, &URL_DECODE),
    ]
    .into_iter()
    .find(|(missing, _)| std::ptr::eq(*missing, slot))
    .and_then(|(_, sibling)| sibling.get());
    let Some(original) = sibling else {
        return Err(NatErr::Fatal(JvmError::Resolution(
            "no method for this charset signature".into(),
        )));
    };
    let mut args = args.to_vec();
    if let Some(last) = args.last_mut() {
        if let Some(name) = vm.str_of_jvalue(*last) {
            *last = vm.alloc_string(&name);
        }
    }
    original(vm, &args)
}
static FOR_NAME: OnceLock<NativeFn> = OnceLock::new();
static IS_SUPPORTED: OnceLock<NativeFn> = OnceLock::new();
static INIT_BYTES: OnceLock<NativeFn> = OnceLock::new();
static INIT_BYTES_NAMED: OnceLock<NativeFn> = OnceLock::new();
static INIT_RANGE: OnceLock<NativeFn> = OnceLock::new();
static INIT_RANGE_NAMED: OnceLock<NativeFn> = OnceLock::new();
static GET_BYTES: OnceLock<NativeFn> = OnceLock::new();
static GET_BYTES_NAMED: OnceLock<NativeFn> = OnceLock::new();
static URL_ENCODE: OnceLock<NativeFn> = OnceLock::new();
static URL_ENCODE_CHARSET: OnceLock<NativeFn> = OnceLock::new();
static URL_DECODE: OnceLock<NativeFn> = OnceLock::new();
static URL_DECODE_CHARSET: OnceLock<NativeFn> = OnceLock::new();

/// The interpreter canonicalizes "UTF8" and "UTF_8" but refuses the exact
/// name "UTF-8" (and `Charsets.UTF_8` itself) in `forName`, `isSupported`
/// and `URLEncoder`/`URLDecoder`; hand it a spelling it accepts.
fn interpreter_args(vm: &mut Vm, args: &[JValue], index: usize, name: &str) -> Vec<JValue> {
    let mut args = args.to_vec();
    if name.trim().eq_ignore_ascii_case("UTF-8") {
        args[index] = vm.alloc_string("UTF8");
    }
    args
}
fn for_name(vm: &mut Vm, args: &[JValue]) -> R {
    let name = charset_name(vm, args[0]).unwrap_or_default();
    match legacy(&name) {
        Some((_, java)) => vm
            .alloc_native("Ljava/nio/charset/Charset;", Native::Str(java))
            .map_err(NatErr::Fatal),
        None => {
            let args = interpreter_args(vm, args, 0, &name);
            call_previous(&FOR_NAME, vm, &args)
        }
    }
}
fn is_supported(vm: &mut Vm, args: &[JValue]) -> R {
    let name = charset_name(vm, args[0]).unwrap_or_default();
    if legacy(&name).is_some() {
        return Ok(JValue::Int(1));
    }
    let args = interpreter_args(vm, args, 0, &name);
    call_previous(&IS_SUPPORTED, vm, &args)
}
fn init(vm: &mut Vm, args: &[JValue], charset: usize, slot: &OnceLock<NativeFn>) -> R {
    let name = charset_name(vm, args[charset]).unwrap_or_default();
    let Some((encoding, _)) = legacy(&name) else {
        return call_previous(slot, vm, args);
    };
    let bytes = bytes_of(vm, args[1])?;
    let bytes = if charset == 4 {
        let (offset, length) = (args[2].as_int(), args[3].as_int());
        let end = i64::from(offset) + i64::from(length);
        if offset < 0 || length < 0 || end > bytes.len() as i64 {
            return Err(NatErr::Throw(vm.throwable_of(
                "Ljava/lang/StringIndexOutOfBoundsException;",
                format!("offset {offset}, count {length}, length {}", bytes.len()),
            )));
        }
        bytes[offset as usize..end as usize].to_vec()
    } else {
        bytes
    };
    let text = decode(encoding, &bytes);
    set_string(vm, args[0], text)
}
fn init_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    init(vm, args, 2, &INIT_BYTES)
}
fn init_bytes_named(vm: &mut Vm, args: &[JValue]) -> R {
    init(vm, args, 2, &INIT_BYTES_NAMED)
}
fn init_range(vm: &mut Vm, args: &[JValue]) -> R {
    init(vm, args, 4, &INIT_RANGE)
}
fn init_range_named(vm: &mut Vm, args: &[JValue]) -> R {
    init(vm, args, 4, &INIT_RANGE_NAMED)
}
fn encoded(encoding: &'static Encoding, text: &str) -> Result<Vec<u8>, NatErr> {
    if text.len() > MAX_TEXT {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    // Java replaces characters the charset lacks with '?'.
    let mut out = Vec::with_capacity(text.len());
    let mut buffer = [0u8; 4];
    for character in text.chars() {
        let (bytes, _, unmappable) = encoding.encode(character.encode_utf8(&mut buffer));
        if unmappable {
            out.push(b'?');
        } else {
            out.extend_from_slice(&bytes);
        }
    }
    Ok(out)
}
fn get_bytes(vm: &mut Vm, args: &[JValue], slot: &OnceLock<NativeFn>) -> R {
    let name = charset_name(vm, args[1]).unwrap_or_default();
    let Some((encoding, _)) = legacy(&name) else {
        return call_previous(slot, vm, args);
    };
    let text = vm
        .str_of_jvalue(args[0])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    let bytes = encoded(encoding, &text)?;
    vm.alloc_native(
        "[B",
        Native::Array(ArrayData::Byte(
            bytes.into_iter().map(|b| b as i8).collect(),
        )),
    )
    .map_err(NatErr::Fatal)
}
fn get_bytes_charset(vm: &mut Vm, args: &[JValue]) -> R {
    get_bytes(vm, args, &GET_BYTES)
}
fn get_bytes_named(vm: &mut Vm, args: &[JValue]) -> R {
    get_bytes(vm, args, &GET_BYTES_NAMED)
}
/// application/x-www-form-urlencoded, as `URLEncoder` writes it.
fn form_encode(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 3);
    for &b in bytes {
        match b {
            b'a'..=b'z' | b'A'..=b'Z' | b'0'..=b'9' | b'.' | b'-' | b'*' | b'_' => {
                out.push(b as char)
            }
            b' ' => out.push('+'),
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}
fn form_decode(vm: &mut Vm, text: &str) -> Result<Vec<u8>, NatErr> {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        match bytes[index] {
            b'+' => {
                out.push(b' ');
                index += 1;
            }
            b'%' => {
                let hex = bytes
                    .get(index + 1..index + 3)
                    .and_then(|h| std::str::from_utf8(h).ok())
                    .and_then(|h| u8::from_str_radix(h, 16).ok())
                    .ok_or_else(|| {
                        NatErr::Throw(
                            vm.err_iae("URLDecoder: Illegal hex characters in escape (%) pattern"),
                        )
                    })?;
                out.push(hex);
                index += 3;
            }
            other => {
                out.push(other);
                index += 1;
            }
        }
    }
    Ok(out)
}
fn url_encode(vm: &mut Vm, args: &[JValue], slot: &OnceLock<NativeFn>) -> R {
    let name = charset_name(vm, args[1]).unwrap_or_default();
    let Some((encoding, _)) = legacy(&name) else {
        let args = interpreter_args(vm, args, 1, &name);
        return call_previous(slot, vm, &args);
    };
    let text = vm
        .str_of_jvalue(args[0])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    let bytes = encoded(encoding, &text)?;
    Ok(vm.alloc_string(&form_encode(&bytes)))
}
fn url_decode(vm: &mut Vm, args: &[JValue], slot: &OnceLock<NativeFn>) -> R {
    let name = charset_name(vm, args[1]).unwrap_or_default();
    let Some((encoding, _)) = legacy(&name) else {
        let args = interpreter_args(vm, args, 1, &name);
        return call_previous(slot, vm, &args);
    };
    let text = vm
        .str_of_jvalue(args[0])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    let bytes = form_decode(vm, &text)?;
    Ok(vm.alloc_string(&decode(encoding, &bytes)))
}
fn url_encode_named(vm: &mut Vm, args: &[JValue]) -> R {
    url_encode(vm, args, &URL_ENCODE)
}
fn url_encode_charset(vm: &mut Vm, args: &[JValue]) -> R {
    url_encode(vm, args, &URL_ENCODE_CHARSET)
}
fn url_decode_named(vm: &mut Vm, args: &[JValue]) -> R {
    url_decode(vm, args, &URL_DECODE)
}
fn url_decode_charset(vm: &mut Vm, args: &[JValue]) -> R {
    url_decode(vm, args, &URL_DECODE_CHARSET)
}

/// Wraps an existing native; registers ours alone when there was none.
fn wrap(
    vm: &mut Vm,
    (class, name, sig, instance): (&'static str, &'static str, &'static str, bool),
    slot: &OnceLock<NativeFn>,
    f: NativeFn,
) -> Result<(), JvmError> {
    let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
    if let Some(current) = vm.natives.get(&key).copied() {
        if current as usize != f as usize {
            let _ = slot.set(current);
        }
    }
    vm.register_native(NativeEntry {
        class,
        name,
        sig,
        instance,
        f,
    })
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    const STRING: &str = "Ljava/lang/String;";
    const CHARSET: &str = "Ljava/nio/charset/Charset;";
    type Entry = (&'static str, &'static str, &'static str, bool);
    let table: [(Entry, &OnceLock<NativeFn>, NativeFn); 12] = [
        (
            (
                CHARSET,
                "forName",
                "(Ljava/lang/String;)Ljava/nio/charset/Charset;",
                false,
            ),
            &FOR_NAME,
            for_name,
        ),
        (
            (CHARSET, "isSupported", "(Ljava/lang/String;)Z", false),
            &IS_SUPPORTED,
            is_supported,
        ),
        (
            (STRING, "<init>", "([BLjava/nio/charset/Charset;)V", true),
            &INIT_BYTES,
            init_bytes,
        ),
        (
            (STRING, "<init>", "([BLjava/lang/String;)V", true),
            &INIT_BYTES_NAMED,
            init_bytes_named,
        ),
        (
            (STRING, "<init>", "([BIILjava/nio/charset/Charset;)V", true),
            &INIT_RANGE,
            init_range,
        ),
        (
            (STRING, "<init>", "([BIILjava/lang/String;)V", true),
            &INIT_RANGE_NAMED,
            init_range_named,
        ),
        (
            (STRING, "getBytes", "(Ljava/nio/charset/Charset;)[B", true),
            &GET_BYTES,
            get_bytes_charset,
        ),
        (
            (STRING, "getBytes", "(Ljava/lang/String;)[B", true),
            &GET_BYTES_NAMED,
            get_bytes_named,
        ),
        (
            (
                "Ljava/net/URLEncoder;",
                "encode",
                "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
                false,
            ),
            &URL_ENCODE,
            url_encode_named,
        ),
        (
            (
                "Ljava/net/URLEncoder;",
                "encode",
                "(Ljava/lang/String;Ljava/nio/charset/Charset;)Ljava/lang/String;",
                false,
            ),
            &URL_ENCODE_CHARSET,
            url_encode_charset,
        ),
        (
            (
                "Ljava/net/URLDecoder;",
                "decode",
                "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
                false,
            ),
            &URL_DECODE,
            url_decode_named,
        ),
        (
            (
                "Ljava/net/URLDecoder;",
                "decode",
                "(Ljava/lang/String;Ljava/nio/charset/Charset;)Ljava/lang/String;",
                false,
            ),
            &URL_DECODE_CHARSET,
            url_decode_charset,
        ),
    ];
    for (entry, slot, f) in table {
        wrap(vm, entry, slot, f)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        super::super::uri_compat::install(&mut vm).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    fn call_static(vm: &mut Vm, class: &str, name: &str, sig: &str, args: Vec<JValue>) -> JValue {
        match vm.invoke_static(class, name, sig, args) {
            Ok(value) => value,
            Err(JvmError::Uncaught(id)) => {
                let class = vm.class_desc_str(vm.arena.objects[id as usize].class);
                let message = match vm.payload_of(JValue::Obj(id)) {
                    Some(Native::Throwable { message, .. }) => message,
                    _ => None,
                };
                panic!("{class}: {message:?}")
            }
            Err(other) => panic!("{other}"),
        }
    }
    #[test]
    fn the_exact_name_utf_8_works_in_url_encoding_and_charset_lookup() {
        let sig = "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;";
        let mut vm = vm();
        let (text, name) = (vm.alloc_string("a b/é"), vm.alloc_string("UTF-8"));
        let encoded = call_static(
            &mut vm,
            "Ljava/net/URLEncoder;",
            "encode",
            sig,
            vec![text, name],
        );
        assert_eq!(vm.str_of_jvalue(encoded).unwrap(), "a+b%2F%C3%A9");
        let decoded = call_static(
            &mut vm,
            "Ljava/net/URLDecoder;",
            "decode",
            sig,
            vec![encoded, name],
        );
        assert_eq!(vm.str_of_jvalue(decoded).unwrap(), "a b/é");
        let supported = call_static(
            &mut vm,
            "Ljava/nio/charset/Charset;",
            "isSupported",
            "(Ljava/lang/String;)Z",
            vec![name],
        );
        assert_eq!(supported, JValue::Int(1));
    }
    #[test]
    fn legacy_names_resolve_and_unicode_names_stay_with_the_interpreter() {
        assert_eq!(legacy("MS932").unwrap().1, "windows-31j");
        assert_eq!(legacy("Shift_JIS").unwrap().1, "Shift_JIS");
        assert_eq!(legacy("EUC-KR").unwrap().1, "EUC-KR");
        assert_eq!(legacy("gbk").unwrap().1, "GBK");
        for name in [
            "UTF-8",
            "utf8",
            "ISO-8859-1",
            "windows-1252",
            "UTF-16LE",
            "x-user-defined",
            "",
            "nope",
        ] {
            assert!(legacy(name).is_none(), "{name}");
        }
        let mut vm = vm();
        let name = vm.alloc_string("MS932");
        let charset = call_static(
            &mut vm,
            "Ljava/nio/charset/Charset;",
            "forName",
            "(Ljava/lang/String;)Ljava/nio/charset/Charset;",
            vec![name],
        );
        assert_eq!(vm.str_of_jvalue(charset).unwrap(), "windows-31j");
        let utf8 = vm.alloc_string("UTF-8");
        let charset = call_static(
            &mut vm,
            "Ljava/nio/charset/Charset;",
            "forName",
            "(Ljava/lang/String;)Ljava/nio/charset/Charset;",
            vec![utf8],
        );
        assert_eq!(vm.str_of_jvalue(charset).unwrap(), "UTF-8");
        let unknown = vm.alloc_string("x-no-such-charset");
        assert!(vm
            .invoke_static(
                "Ljava/nio/charset/Charset;",
                "forName",
                "(Ljava/lang/String;)Ljava/nio/charset/Charset;",
                vec![unknown],
            )
            .is_err());
    }
    #[test]
    fn shift_jis_and_euc_kr_round_trip_through_strings_and_urls() {
        let mut vm = vm();
        // "漫画" in Shift_JIS.
        let sjis: Vec<i8> = [0x96u8, 0x9F, 0x89, 0xE6]
            .iter()
            .map(|&b| b as i8)
            .collect();
        let bytes = vm
            .alloc_native("[B", Native::Array(ArrayData::Byte(sjis.clone())))
            .unwrap();
        let charset = vm
            .alloc_native(
                "Ljava/nio/charset/Charset;",
                Native::Str("windows-31j".into()),
            )
            .unwrap();
        let fresh = |vm: &mut Vm| {
            vm.alloc_native("Ljava/lang/String;", Native::Str(String::new()))
                .unwrap()
        };
        let text = fresh(&mut vm);
        init_bytes(&mut vm, &[text, bytes, charset]).unwrap();
        assert_eq!(vm.str_of_jvalue(text).unwrap(), "漫画");
        let range = fresh(&mut vm);
        init_range(
            &mut vm,
            &[range, bytes, JValue::Int(2), JValue::Int(2), charset],
        )
        .unwrap();
        assert_eq!(vm.str_of_jvalue(range).unwrap(), "画");
        assert!(init_range(
            &mut vm,
            &[range, bytes, JValue::Int(3), JValue::Int(2), charset]
        )
        .is_err());
        let back = get_bytes_charset(&mut vm, &[text, charset]).unwrap();
        let Some(Native::Array(ArrayData::Byte(round))) = vm.payload_of(back) else {
            panic!("Expected bytes")
        };
        assert_eq!(round, sjis);
        let korean = vm.alloc_string("만화 a");
        let name = vm.alloc_string("EUC-KR");
        let encoded = url_encode_named(&mut vm, &[korean, name]).unwrap();
        assert_eq!(vm.str_of_jvalue(encoded).unwrap(), "%B8%B8%C8%AD+a");
        let decoded = url_decode_named(&mut vm, &[encoded, name]).unwrap();
        assert_eq!(vm.str_of_jvalue(decoded).unwrap(), "만화 a");
        let emoji = vm.alloc_string("a😀");
        let replaced = get_bytes_named(&mut vm, &[emoji, name]).unwrap();
        assert!(
            matches!(vm.payload_of(replaced), Some(Native::Array(ArrayData::Byte(b))) if b == [b'a' as i8, b'?' as i8])
        );
        let plain = vm.alloc_string("a b");
        let utf8 = vm.alloc_string("UTF-8");
        let encoded = url_encode_named(&mut vm, &[plain, utf8]).unwrap();
        assert_eq!(vm.str_of_jvalue(encoded).unwrap(), "a+b");
    }
}
