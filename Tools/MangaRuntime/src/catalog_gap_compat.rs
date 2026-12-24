//! Platform calls the catalog probe found missing in single extensions:
//! OkHttpClient.x509TrustManager, Interceptor.Chain timeouts, ByteString.of,
//! TimeZone.getID, weak references, java.time.Year, Duration division,
//! BufferedSource.readUtf8Line, Application.getResources, LocaleList,
//! Jsoup.parse with a parser and Kotlin's adapted function references.
//! Also links array types whose element type the extension's dex never
//! names, so `[La;` still casts to `TrustManager[]` as on Android.
use chrono::Datelike;
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, Native},
    NatErr, NativeEntry, NativeFn, Vm,
};
use dexvm::JValue;
type R = Result<JValue, NatErr>;

pub(super) const TRUST: &str = "Lapp/animecompanion/runtime/SystemTrustManager;";
const BYTE_STRING: &str = "Lokio/ByteString;";
const YEAR: &str = "Ljava/time/Year;";
const LOCALE_LIST: &str = "Landroid/os/LocaleList;";
const MAX_LINE: usize = 1 << 20;

fn charge(vm: &mut Vm, cost: i64) -> Result<(), NatErr> {
    if vm.budget <= cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}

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

fn existing(vm: &mut Vm, class: &str, name: &str, sig: &str) -> Option<NativeFn> {
    let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
    vm.natives.get(&key).copied()
}

fn this(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(args[0])
}

fn nothing(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Null)
}

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}

// ---- TLS ----

/// The host verifies certificates; extensions only pass this object back to
/// `OkHttpClient.Builder.sslSocketFactory`, which ignores it.
fn trust_manager(vm: &mut Vm, _args: &[JValue]) -> R {
    charge(vm, 1)?;
    vm.alloc_native(TRUST, Native::Opaque)
        .map_err(NatErr::Fatal)
}

fn accepted_issuers(vm: &mut Vm, _args: &[JValue]) -> R {
    vm.alloc_native(
        "[Ljava/security/cert/X509Certificate;",
        Native::Array(ArrayData::Obj(vec![])),
    )
    .map_err(NatErr::Fatal)
}

// ---- okio.ByteString ----

fn byte_array(vm: &Vm, value: JValue) -> Option<Vec<i8>> {
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Byte(bytes))) => Some(bytes),
        _ => None,
    }
}

fn byte_string(vm: &mut Vm, bytes: &[i8], offset: i32, count: i32) -> R {
    let (Ok(start), Ok(len)) = (usize::try_from(offset), usize::try_from(count)) else {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IndexOutOfBoundsException;",
            "offset or byteCount is negative",
        )));
    };
    let Some(slice) = start.checked_add(len).and_then(|end| bytes.get(start..end)) else {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IndexOutOfBoundsException;",
            "range outside the array",
        )));
    };
    charge(vm, 1 + (len / 4096) as i64)?;
    vm.alloc_native(BYTE_STRING, Native::Array(ArrayData::Byte(slice.to_vec())))
        .map_err(NatErr::Fatal)
}

/// `ByteString.of$default(companion, bytes, offset, byteCount, mask, marker)`.
fn byte_string_of_default(vm: &mut Vm, args: &[JValue]) -> R {
    let bytes = byte_array(vm, args[1]).ok_or_else(|| npe(vm))?;
    let mask = args[4].as_int();
    let offset = if mask & 2 != 0 { 0 } else { args[2].as_int() };
    let count = if mask & 4 != 0 {
        bytes.len() as i32 - offset
    } else {
        args[3].as_int()
    };
    byte_string(vm, &bytes, offset, count)
}

/// `ByteString.Companion.of(bytes, offset, byteCount)`.
fn byte_string_of_range(vm: &mut Vm, args: &[JValue]) -> R {
    let bytes = byte_array(vm, args[1]).ok_or_else(|| npe(vm))?;
    byte_string(vm, &bytes, args[2].as_int(), args[3].as_int())
}

/// `ByteString.Companion.of(vararg bytes)`.
fn byte_string_of(vm: &mut Vm, args: &[JValue]) -> R {
    let bytes = byte_array(vm, args[1]).ok_or_else(|| npe(vm))?;
    byte_string(vm, &bytes, 0, bytes.len() as i32)
}

fn byte_string_base64(vm: &mut Vm, args: &[JValue], url: bool) -> R {
    use base64::Engine as _;
    let bytes: Vec<u8> = byte_array(vm, args[0])
        .ok_or_else(|| npe(vm))?
        .into_iter()
        .map(|b| b as u8)
        .collect();
    charge(vm, 1 + (bytes.len() / 4096) as i64)?;
    let text = if url {
        base64::engine::general_purpose::URL_SAFE.encode(bytes)
    } else {
        base64::engine::general_purpose::STANDARD.encode(bytes)
    };
    Ok(vm.alloc_string(&text))
}

fn byte_string_base64_std(vm: &mut Vm, args: &[JValue]) -> R {
    byte_string_base64(vm, args, false)
}

fn byte_string_base64_url(vm: &mut Vm, args: &[JValue]) -> R {
    byte_string_base64(vm, args, true)
}

fn byte_string_digest(vm: &mut Vm, args: &[JValue], algorithm: &str) -> R {
    use sha2::Digest as _;
    let data: Vec<u8> = byte_array(vm, args[0])
        .ok_or_else(|| npe(vm))?
        .into_iter()
        .map(|b| b as u8)
        .collect();
    charge(vm, 1 + (data.len() / 1024) as i64)?;
    let digest = match algorithm {
        "md5" => md5::Md5::digest(&data).to_vec(),
        "sha1" => sha1::Sha1::digest(&data).to_vec(),
        "sha256" => sha2::Sha256::digest(&data).to_vec(),
        _ => sha2::Sha512::digest(&data).to_vec(),
    };
    let bytes: Vec<i8> = digest.into_iter().map(|b| b as i8).collect();
    byte_string(vm, &bytes, 0, bytes.len() as i32)
}

fn byte_string_md5(vm: &mut Vm, args: &[JValue]) -> R {
    byte_string_digest(vm, args, "md5")
}

fn byte_string_sha1(vm: &mut Vm, args: &[JValue]) -> R {
    byte_string_digest(vm, args, "sha1")
}

fn byte_string_sha256(vm: &mut Vm, args: &[JValue]) -> R {
    byte_string_digest(vm, args, "sha256")
}

fn byte_string_sha512(vm: &mut Vm, args: &[JValue]) -> R {
    byte_string_digest(vm, args, "sha512")
}

fn byte_string_hmac(vm: &mut Vm, args: &[JValue], algorithm: &str) -> R {
    use hmac::{Hmac, KeyInit as _, Mac as _};
    let data: Vec<u8> = byte_array(vm, args[0])
        .ok_or_else(|| npe(vm))?
        .into_iter()
        .map(|b| b as u8)
        .collect();
    let key: Vec<u8> = byte_array(vm, args[1])
        .ok_or_else(|| npe(vm))?
        .into_iter()
        .map(|b| b as u8)
        .collect();
    charge(vm, 1 + (data.len() / 1024) as i64)?;
    macro_rules! mac {
        ($hash:ty) => {{
            let mut mac = <Hmac<$hash>>::new_from_slice(&key).map_err(|_| npe(vm))?;
            mac.update(&data);
            mac.finalize().into_bytes().to_vec()
        }};
    }
    let digest = match algorithm {
        "sha1" => mac!(sha1::Sha1),
        "sha256" => mac!(sha2::Sha256),
        _ => mac!(sha2::Sha512),
    };
    let bytes: Vec<i8> = digest.into_iter().map(|b| b as i8).collect();
    byte_string(vm, &bytes, 0, bytes.len() as i32)
}

fn byte_string_hmac_sha1(vm: &mut Vm, args: &[JValue]) -> R {
    byte_string_hmac(vm, args, "sha1")
}

fn byte_string_hmac_sha256(vm: &mut Vm, args: &[JValue]) -> R {
    byte_string_hmac(vm, args, "sha256")
}

fn byte_string_hmac_sha512(vm: &mut Vm, args: &[JValue]) -> R {
    byte_string_hmac(vm, args, "sha512")
}

/// `ByteString.encodeUtf8(text)`, static or through `ByteString.Companion`:
/// the text is the last argument either way.
fn byte_string_encode_utf8(vm: &mut Vm, args: &[JValue]) -> R {
    let text = args
        .last()
        .and_then(|value| vm.str_of_jvalue(*value))
        .ok_or_else(|| npe(vm))?;
    let bytes: Vec<i8> = text.into_bytes().into_iter().map(|b| b as i8).collect();
    byte_string(vm, &bytes, 0, bytes.len() as i32)
}

/// `ByteString.decodeBase64(text)`: okio accepts both alphabets, missing
/// padding and whitespace, and returns null for anything else.
fn byte_string_decode_base64(vm: &mut Vm, args: &[JValue]) -> R {
    use base64::Engine as _;
    let text = args
        .last()
        .and_then(|value| vm.str_of_jvalue(*value))
        .ok_or_else(|| npe(vm))?;
    charge(vm, 1 + (text.len() / 4096) as i64)?;
    let cleaned: String = text
        .chars()
        .filter(|c| !c.is_whitespace())
        .map(|c| match c {
            '-' => '+',
            '_' => '/',
            c => c,
        })
        .collect();
    let engine = base64::engine::GeneralPurpose::new(
        &base64::alphabet::STANDARD,
        base64::engine::GeneralPurposeConfig::new()
            .with_decode_padding_mode(base64::engine::DecodePaddingMode::Indifferent),
    );
    match engine.decode(cleaned.trim_end_matches('=')) {
        Ok(decoded) => {
            let bytes: Vec<i8> = decoded.into_iter().map(|b| b as i8).collect();
            byte_string(vm, &bytes, 0, bytes.len() as i32)
        }
        Err(_) => Ok(JValue::Null),
    }
}

// ---- java.util.TimeZone ----

fn time_zone_id(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::TimeZone(id)) = vm.payload_of(args[0]) else {
        return Err(npe(vm));
    };
    Ok(vm.alloc_string(&id))
}

// ---- java.lang.ref.WeakReference / SoftReference ----
// The referent lives in the payload, so guest subclasses keep their fields.

fn reference_init(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::List(vec![args[1]]));
    Ok(JValue::Null)
}

fn reference_get(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.payload_of(args[0]) {
        Some(Native::List(values)) => Ok(values.first().copied().unwrap_or(JValue::Null)),
        _ => Ok(JValue::Null),
    }
}

fn reference_clear(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::List(vec![JValue::Null]));
    Ok(JValue::Null)
}

// ---- java.time.Year ----

fn year(vm: &mut Vm, value: i32) -> R {
    charge(vm, 1)?;
    let year = vm
        .alloc_native(YEAR, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[year.as_obj() as usize].fields = vec![JValue::Int(value)];
    Ok(year)
}

fn year_value(vm: &Vm, value: JValue) -> Option<i32> {
    if value.is_null_ref() {
        return None;
    }
    match vm
        .arena
        .objects
        .get(value.as_obj() as usize)?
        .fields
        .first()?
    {
        JValue::Int(year) => Some(*year),
        _ => None,
    }
}

fn year_now(vm: &mut Vm, _args: &[JValue]) -> R {
    let seconds = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let current = chrono::DateTime::from_timestamp(seconds, 0)
        .map(|d| d.year())
        .unwrap_or(1970);
    year(vm, current)
}

fn year_of(vm: &mut Vm, args: &[JValue]) -> R {
    let value = args[0].as_int();
    if !(-999_999_999..=999_999_999).contains(&value) {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/time/DateTimeException;",
            format!("Invalid value for Year: {value}"),
        )));
    }
    year(vm, value)
}

fn year_get_value(vm: &mut Vm, args: &[JValue]) -> R {
    year_value(vm, args[0])
        .map(JValue::Int)
        .ok_or_else(|| npe(vm))
}

fn year_to_string(vm: &mut Vm, args: &[JValue]) -> R {
    let value = year_value(vm, args[0]).ok_or_else(|| npe(vm))?;
    Ok(vm.alloc_string(&value.to_string()))
}

fn leap(year: i32) -> bool {
    (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}

fn year_is_leap(vm: &mut Vm, args: &[JValue]) -> R {
    let value = year_value(vm, args[0]).ok_or_else(|| npe(vm))?;
    Ok(JValue::Int(i32::from(leap(value))))
}

fn year_static_is_leap(_vm: &mut Vm, args: &[JValue]) -> R {
    let value = args[0].as_long();
    Ok(JValue::Int(i32::from(
        i32::try_from(value).map(leap).unwrap_or(false),
    )))
}

fn year_length(vm: &mut Vm, args: &[JValue]) -> R {
    let value = year_value(vm, args[0]).ok_or_else(|| npe(vm))?;
    Ok(JValue::Int(if leap(value) { 366 } else { 365 }))
}

fn year_compare(vm: &mut Vm, args: &[JValue]) -> R {
    let (Some(a), Some(b)) = (year_value(vm, args[0]), year_value(vm, args[1])) else {
        return Err(npe(vm));
    };
    Ok(JValue::Int(a.cmp(&b) as i32))
}

fn year_equals(vm: &mut Vm, args: &[JValue]) -> R {
    let same = vm
        .arena
        .objects
        .get(args[1].as_obj() as usize)
        .is_some_and(|o| vm.class_desc_str(o.class) == "java.time.Year")
        && year_value(vm, args[0]) == year_value(vm, args[1]);
    Ok(JValue::Int(i32::from(!args[1].is_null_ref() && same)))
}

fn year_hash(vm: &mut Vm, args: &[JValue]) -> R {
    year_value(vm, args[0])
        .map(JValue::Int)
        .ok_or_else(|| npe(vm))
}

// ---- kotlin.time.Duration (milliseconds ABI) ----

fn duration_div(_vm: &mut Vm, args: &[JValue]) -> R {
    let millis = args[0].as_long();
    let scale = i64::from(args[1].as_int());
    Ok(JValue::Long(if scale == 0 {
        match millis.signum() {
            0 => 0,
            1 => i64::MAX,
            _ => i64::MIN,
        }
    } else {
        millis.checked_div(scale).unwrap_or(i64::MAX)
    }))
}

/// `Duration * Int` in the runtime's millisecond ABI; overflow saturates
/// like Kotlin's infinite durations.
fn duration_times(_vm: &mut Vm, args: &[JValue]) -> R {
    let millis = args[0].as_long();
    let scale = i64::from(args[1].as_int());
    Ok(JValue::Long(millis.checked_mul(scale).unwrap_or(
        if (millis < 0) == (scale < 0) {
            i64::MAX
        } else {
            i64::MIN
        },
    )))
}

// ---- okio.BufferedSource.readUtf8Line ----

fn read_utf8_line(vm: &mut Vm, args: &[JValue], strict: bool) -> R {
    let Some(Native::OkioBuf { bytes, pos }) = vm
        .arena
        .objects
        .get_mut(args[0].as_obj() as usize)
        .and_then(|o| o.native.as_mut())
    else {
        return Err(npe(vm));
    };
    let start = (*pos).min(bytes.len());
    if start >= bytes.len() {
        return if strict {
            Err(NatErr::Throw(
                vm.throwable_of("Ljava/io/EOFException;", "end of stream"),
            ))
        } else {
            Ok(JValue::Null)
        };
    }
    let rest = &bytes[start..];
    let (line, consumed) = match rest.iter().position(|&b| b == b'\n') {
        Some(index) => {
            let line = rest[..index].strip_suffix(b"\r").unwrap_or(&rest[..index]);
            (line.to_vec(), index + 1)
        }
        None if strict => {
            return Err(NatErr::Throw(
                vm.throwable_of("Ljava/io/EOFException;", "no line terminator"),
            ))
        }
        None => (rest.to_vec(), rest.len()),
    };
    if line.len() > MAX_LINE {
        return Err(NatErr::Throw(
            vm.throwable_of("Ljava/io/IOException;", "line too long"),
        ));
    }
    *pos = start + consumed;
    charge(vm, 1 + (line.len() / 4096) as i64)?;
    let text = String::from_utf8_lossy(&line).into_owned();
    Ok(vm.alloc_string(&text))
}

fn read_line(vm: &mut Vm, args: &[JValue]) -> R {
    read_utf8_line(vm, args, false)
}

fn read_line_strict(vm: &mut Vm, args: &[JValue]) -> R {
    read_utf8_line(vm, args, true)
}

// ---- android.os.LocaleList ----

fn default_locale(vm: &mut Vm) -> R {
    let f = existing(
        vm,
        "Ljava/util/Locale;",
        "getDefault",
        "()Ljava/util/Locale;",
    )
    .ok_or_else(|| {
        NatErr::Fatal(JvmError::Resolution(
            "no method getDefault ()Ljava/util/Locale; found (on Ljava/util/Locale;)".into(),
        ))
    })?;
    f(vm, &[])
}

fn locale_list(vm: &mut Vm, _args: &[JValue]) -> R {
    charge(vm, 1)?;
    let locale = default_locale(vm)?;
    let list = vm
        .alloc_native(LOCALE_LIST, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[list.as_obj() as usize].fields = vec![locale];
    Ok(list)
}

fn locale_list_get(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    let first = vm.arena.objects[args[0].as_obj() as usize]
        .fields
        .first()
        .copied()
        .unwrap_or(JValue::Null);
    Ok(if args[1].as_int() == 0 {
        first
    } else {
        JValue::Null
    })
}

fn locale_list_size(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Int(1))
}

fn locale_list_empty(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Int(0))
}

fn locale_list_tags(vm: &mut Vm, args: &[JValue]) -> R {
    let locale = locale_list_get(vm, &[args[0], JValue::Int(0)])?;
    if locale.is_null_ref() {
        return Ok(vm.alloc_string(""));
    }
    let Some(tag) = existing(
        vm,
        "Ljava/util/Locale;",
        "toLanguageTag",
        "()Ljava/lang/String;",
    ) else {
        return Ok(vm.alloc_string("en-US"));
    };
    tag(vm, &[locale])
}

// ---- org.jsoup.Jsoup.parse(InputStream, charset, baseUri, parser) ----

fn jsoup_parse_stream_with_parser(vm: &mut Vm, args: &[JValue]) -> R {
    let text = match vm.payload_of(args[0]) {
        Some(Native::ByteArrayInputStream { bytes, pos }) => {
            let start = pos.min(bytes.len());
            Some(String::from_utf8_lossy(&bytes[start..]).into_owned())
        }
        _ => None,
    };
    match text {
        Some(text) => {
            let parse = existing(vm, "Lorg/jsoup/Jsoup;", "parse", "(Ljava/lang/String;Ljava/lang/String;Lorg/jsoup/parser/Parser;)Lorg/jsoup/nodes/Document;")
                .ok_or_else(|| NatErr::Fatal(JvmError::Resolution("no method parse found (on Lorg/jsoup/Jsoup;)".into())))?;
            let html = vm.alloc_string(&text);
            parse(vm, &[html, args[2], args[3]])
        }
        None => {
            let parse = existing(vm, "Lorg/jsoup/Jsoup;", "parse", "(Ljava/io/InputStream;Ljava/lang/String;Ljava/lang/String;)Lorg/jsoup/nodes/Document;")
                .ok_or_else(|| NatErr::Fatal(JvmError::Resolution("no method parse found (on Lorg/jsoup/Jsoup;)".into())))?;
            parse(vm, &args[..3])
        }
    }
}

/// A dex may name `[Ljavax/net/ssl/TrustManager;` without naming
/// `Ljavax/net/ssl/TrustManager;` itself. The interpreter then makes a plain
/// synthetic array class that no other array can be cast to. Give those
/// array classes their element type through a descriptor-only dex.
fn link_array_elements(vm: &mut Vm) -> Result<(), JvmError> {
    use dexvm::dex::DexFile;
    use dexvm::vm::class::Class;
    use std::collections::{BTreeSet, HashSet};
    use std::sync::Arc;

    let mut wanted = BTreeSet::new();
    for dex in &vm.dexes {
        let names: HashSet<&str> = dex
            .types
            .iter()
            .filter_map(|&s| dex.strings.get(s as usize).map(|s| s.as_ref()))
            .collect();
        for &name in &names {
            let mut desc = name;
            // Each array level of a reference type, e.g. [[La; and [La;.
            while desc.starts_with("[L") || desc.starts_with("[[") {
                if names.contains(desc) && names.contains(&desc[1..]) {
                    break;
                }
                wanted.insert(desc.to_owned());
                desc = &desc[1..];
            }
        }
    }
    wanted.retain(|desc: &String| {
        let id = vm.intern(desc);
        vm.class_by_desc
            .get(&id)
            .is_none_or(|&class| vm.classes[class as usize].array_elem.is_none())
    });
    if wanted.is_empty() || wanted.len() > 4096 {
        return Ok(());
    }
    let elements: Vec<String> = wanted
        .iter()
        .map(|desc| desc[1..].to_owned())
        .collect::<BTreeSet<_>>()
        .into_iter()
        .collect();
    let dex_index = vm.dexes.len() as u32;
    vm.dexes.push(DexFile {
        data: Arc::from(Vec::<u8>::new()),
        strings: elements
            .iter()
            .map(|e| Arc::<str>::from(e.as_str()))
            .collect(),
        types: (0..elements.len() as u32).collect(),
        protos: vec![],
        fields: vec![],
        methods: vec![],
        classes: vec![],
    });
    let object = vm.ensure_class_by_desc("Ljava/lang/Object;")?;
    let cloneable = vm.ensure_class_by_desc("Ljava/lang/Cloneable;")?;
    let serializable = vm.ensure_class_by_desc("Ljava/io/Serializable;")?;
    for desc in &wanted {
        let Ok(element) = elements.binary_search(&desc[1..].to_owned()) else {
            continue;
        };
        let link = Some((dex_index, element as u32));
        let descriptor = vm.intern(desc);
        if let Some(&class) = vm.class_by_desc.get(&descriptor) {
            vm.classes[class as usize].array_elem = link;
            continue;
        }
        let id = vm.classes.len() as u32;
        vm.classes.push(Class {
            id,
            descriptor,
            superclass: Some(object),
            interfaces: vec![cloneable, serializable],
            array_elem: link,
            ..Default::default()
        });
        vm.class_by_desc.insert(descriptor, id);
    }
    Ok(())
}

fn default_port(vm: &mut Vm, args: &[JValue]) -> R {
    let scheme = vm.str_of_jvalue(args[1]).ok_or_else(|| npe(vm))?;
    Ok(JValue::Int(match scheme.as_str() {
        "http" => 80,
        "https" => 443,
        _ => -1,
    }))
}

// ---- kotlin.jvm.internal.AdaptedFunctionReference ----
// Generated subclasses read the inherited `receiver` field.

const ADAPTED: &str = "Lkotlin/jvm/internal/AdaptedFunctionReference;";
const FUNCTION_REFERENCE: &str = "Lkotlin/jvm/internal/FunctionReferenceImpl;";
const ADAPTED_FIELDS: &[(&str, &str)] = &[
    ("receiver", "Ljava/lang/Object;"),
    ("owner", "Ljava/lang/Class;"),
    ("name", "Ljava/lang/String;"),
    ("signature", "Ljava/lang/String;"),
    ("isTopLevel", "Z"),
    ("arity", "I"),
    ("flags", "I"),
];

fn set_field(vm: &mut Vm, object: JValue, name: &str, ty: &str, value: JValue) {
    let class = vm.arena.objects[object.as_obj() as usize].class;
    let (name, ty) = (vm.intern(name), vm.intern(ty));
    if let Some(offset) = vm.field_offset(class, name, ty) {
        if let Some(slot) = vm.arena.objects[object.as_obj() as usize]
            .fields
            .get_mut(offset as usize)
        {
            *slot = value;
        }
    }
}

fn adapted_init(vm: &mut Vm, object: JValue, receiver: JValue, rest: &[JValue]) -> R {
    if object.is_null_ref() {
        return Err(npe(vm));
    }
    let (arity, owner, name, signature, flags) = (rest[0], rest[1], rest[2], rest[3], rest[4]);
    set_field(vm, object, "receiver", "Ljava/lang/Object;", receiver);
    set_field(vm, object, "owner", "Ljava/lang/Class;", owner);
    set_field(vm, object, "name", "Ljava/lang/String;", name);
    set_field(vm, object, "signature", "Ljava/lang/String;", signature);
    set_field(
        vm,
        object,
        "isTopLevel",
        "Z",
        JValue::Int(flags.as_int() & 1),
    );
    set_field(vm, object, "arity", "I", arity);
    set_field(vm, object, "flags", "I", JValue::Int(flags.as_int() >> 1));
    Ok(JValue::Null)
}

/// `<init>(arity, owner, name, signature, flags)`.
fn adapted_init_static(vm: &mut Vm, args: &[JValue]) -> R {
    adapted_init(
        vm,
        args[0],
        JValue::Null,
        &[args[1], args[2], args[3], args[4], args[5]],
    )
}

/// `<init>(arity, receiver, owner, name, signature, flags)`.
fn adapted_init_bound(vm: &mut Vm, args: &[JValue]) -> R {
    adapted_init(
        vm,
        args[0],
        args[2],
        &[args[1], args[3], args[4], args[5], args[6]],
    )
}

fn adapted_arity(vm: &mut Vm, args: &[JValue]) -> R {
    let class = vm.arena.objects[args[0].as_obj() as usize].class;
    let (name, ty) = (vm.intern("arity"), vm.intern("I"));
    Ok(vm
        .field_offset(class, name, ty)
        .and_then(|offset| {
            vm.arena.objects[args[0].as_obj() as usize]
                .fields
                .get(offset as usize)
                .copied()
        })
        .unwrap_or(JValue::Int(0)))
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // TLS: a trust manager object for custom clients.
    register(
        vm,
        TRUST,
        "getAcceptedIssuers",
        "()[Ljava/security/cert/X509Certificate;",
        true,
        accepted_issuers,
    )?;
    register(
        vm,
        TRUST,
        "checkServerTrusted",
        "([Ljava/security/cert/X509Certificate;Ljava/lang/String;)V",
        true,
        nothing,
    )?;
    register(
        vm,
        TRUST,
        "checkClientTrusted",
        "([Ljava/security/cert/X509Certificate;Ljava/lang/String;)V",
        true,
        nothing,
    )?;
    let trust = vm.ensure_class_by_desc(TRUST)?;
    let x509 = super::kotlin_type_compat::marker(vm, "Ljavax/net/ssl/X509TrustManager;");
    if !vm.classes[trust as usize].interfaces.contains(&x509) {
        vm.classes[trust as usize].interfaces.push(x509);
    }
    register(
        vm,
        "Lokhttp3/OkHttpClient;",
        "x509TrustManager",
        "()Ljavax/net/ssl/X509TrustManager;",
        true,
        trust_manager,
    )?;
    register(
        vm,
        "Lokhttp3/OkHttpClient;",
        "getX509TrustManager",
        "()Ljavax/net/ssl/X509TrustManager;",
        true,
        trust_manager,
    )?;

    // Interceptor.Chain timeouts: the host applies its own.
    for name in ["withReadTimeout", "withConnectTimeout", "withWriteTimeout"] {
        register(
            vm,
            "Lokhttp3/Interceptor$Chain;",
            name,
            "(ILjava/util/concurrent/TimeUnit;)Lokhttp3/Interceptor$Chain;",
            true,
            this,
        )?;
    }

    // okio.ByteString constructors and encoders.
    register(
        vm,
        "Lokio/ByteString$Companion;",
        "of$default",
        "(Lokio/ByteString$Companion;[BIIILjava/lang/Object;)Lokio/ByteString;",
        false,
        byte_string_of_default,
    )?;
    register(
        vm,
        "Lokio/ByteString$Companion;",
        "of",
        "([BII)Lokio/ByteString;",
        true,
        byte_string_of_range,
    )?;
    register(
        vm,
        "Lokio/ByteString$Companion;",
        "of",
        "([B)Lokio/ByteString;",
        true,
        byte_string_of,
    )?;
    register(
        vm,
        "Lokio/ByteString$Companion;",
        "encodeUtf8",
        "(Ljava/lang/String;)Lokio/ByteString;",
        true,
        byte_string_encode_utf8,
    )?;
    register(
        vm,
        "Lokio/ByteString$Companion;",
        "decodeBase64",
        "(Ljava/lang/String;)Lokio/ByteString;",
        true,
        byte_string_decode_base64,
    )?;
    register(
        vm,
        BYTE_STRING,
        "encodeUtf8",
        "(Ljava/lang/String;)Lokio/ByteString;",
        false,
        byte_string_encode_utf8,
    )?;
    register(
        vm,
        BYTE_STRING,
        "md5",
        "()Lokio/ByteString;",
        true,
        byte_string_md5,
    )?;
    register(
        vm,
        BYTE_STRING,
        "sha1",
        "()Lokio/ByteString;",
        true,
        byte_string_sha1,
    )?;
    if existing(vm, BYTE_STRING, "sha256", "()Lokio/ByteString;").is_none() {
        register(
            vm,
            BYTE_STRING,
            "sha256",
            "()Lokio/ByteString;",
            true,
            byte_string_sha256,
        )?;
    }
    if existing(vm, BYTE_STRING, "sha512", "()Lokio/ByteString;").is_none() {
        register(
            vm,
            BYTE_STRING,
            "sha512",
            "()Lokio/ByteString;",
            true,
            byte_string_sha512,
        )?;
    }
    register(
        vm,
        BYTE_STRING,
        "hmacSha1",
        "(Lokio/ByteString;)Lokio/ByteString;",
        true,
        byte_string_hmac_sha1,
    )?;
    register(
        vm,
        BYTE_STRING,
        "hmacSha256",
        "(Lokio/ByteString;)Lokio/ByteString;",
        true,
        byte_string_hmac_sha256,
    )?;
    register(
        vm,
        BYTE_STRING,
        "hmacSha512",
        "(Lokio/ByteString;)Lokio/ByteString;",
        true,
        byte_string_hmac_sha512,
    )?;
    register(
        vm,
        BYTE_STRING,
        "decodeBase64",
        "(Ljava/lang/String;)Lokio/ByteString;",
        false,
        byte_string_decode_base64,
    )?;
    register(
        vm,
        BYTE_STRING,
        "base64",
        "()Ljava/lang/String;",
        true,
        byte_string_base64_std,
    )?;
    register(
        vm,
        BYTE_STRING,
        "base64Url",
        "()Ljava/lang/String;",
        true,
        byte_string_base64_url,
    )?;

    register(
        vm,
        "Ljava/util/TimeZone;",
        "getID",
        "()Ljava/lang/String;",
        true,
        time_zone_id,
    )?;

    for class in [
        "Ljava/lang/ref/WeakReference;",
        "Ljava/lang/ref/SoftReference;",
        "Ljava/lang/ref/Reference;",
    ] {
        register(
            vm,
            class,
            "<init>",
            "(Ljava/lang/Object;)V",
            true,
            reference_init,
        )?;
        register(
            vm,
            class,
            "get",
            "()Ljava/lang/Object;",
            true,
            reference_get,
        )?;
        register(vm, class, "clear", "()V", true, reference_clear)?;
    }
    let reference = vm.ensure_class_by_desc("Ljava/lang/ref/Reference;")?;
    for class in [
        "Ljava/lang/ref/WeakReference;",
        "Ljava/lang/ref/SoftReference;",
    ] {
        let id = vm.ensure_class_by_desc(class)?;
        vm.classes[id as usize].superclass = Some(reference);
    }

    register(vm, YEAR, "now", "()Ljava/time/Year;", false, year_now)?;
    register(vm, YEAR, "of", "(I)Ljava/time/Year;", false, year_of)?;
    register(vm, YEAR, "getValue", "()I", true, year_get_value)?;
    register(
        vm,
        YEAR,
        "toString",
        "()Ljava/lang/String;",
        true,
        year_to_string,
    )?;
    register(vm, YEAR, "isLeap", "()Z", true, year_is_leap)?;
    register(vm, YEAR, "isLeap", "(J)Z", false, year_static_is_leap)?;
    register(vm, YEAR, "length", "()I", true, year_length)?;
    register(
        vm,
        YEAR,
        "compareTo",
        "(Ljava/time/Year;)I",
        true,
        year_compare,
    )?;
    register(
        vm,
        YEAR,
        "compareTo",
        "(Ljava/lang/Object;)I",
        true,
        year_compare,
    )?;
    register(
        vm,
        YEAR,
        "equals",
        "(Ljava/lang/Object;)Z",
        true,
        year_equals,
    )?;
    register(vm, YEAR, "hashCode", "()I", true, year_hash)?;

    register(
        vm,
        "Lkotlin/time/Duration;",
        "div-UwyO8pc",
        "(JI)J",
        false,
        duration_div,
    )?;
    register(
        vm,
        "Lkotlin/time/Duration;",
        "times-UwyO8pc",
        "(JI)J",
        false,
        duration_times,
    )?;

    for class in [
        "Lokio/BufferedSource;",
        "Lokio/Buffer;",
        "Lokio/RealBufferedSource;",
    ] {
        register(
            vm,
            class,
            "readUtf8Line",
            "()Ljava/lang/String;",
            true,
            read_line,
        )?;
        register(
            vm,
            class,
            "readUtf8LineStrict",
            "()Ljava/lang/String;",
            true,
            read_line_strict,
        )?;
    }

    if let Some(resources) = existing(
        vm,
        "Landroid/content/res/Resources;",
        "getSystem",
        "()Landroid/content/res/Resources;",
    ) {
        for class in [
            "Landroid/app/Application;",
            "Landroid/content/Context;",
            "Landroid/content/ContextWrapper;",
        ] {
            if existing(
                vm,
                class,
                "getResources",
                "()Landroid/content/res/Resources;",
            )
            .is_none()
            {
                register(
                    vm,
                    class,
                    "getResources",
                    "()Landroid/content/res/Resources;",
                    true,
                    resources,
                )?;
            }
        }
    }

    register(
        vm,
        LOCALE_LIST,
        "getDefault",
        "()Landroid/os/LocaleList;",
        false,
        locale_list,
    )?;
    register(
        vm,
        LOCALE_LIST,
        "getAdjustedDefault",
        "()Landroid/os/LocaleList;",
        false,
        locale_list,
    )?;
    register(
        vm,
        LOCALE_LIST,
        "get",
        "(I)Ljava/util/Locale;",
        true,
        locale_list_get,
    )?;
    register(vm, LOCALE_LIST, "size", "()I", true, locale_list_size)?;
    register(vm, LOCALE_LIST, "isEmpty", "()Z", true, locale_list_empty)?;
    register(
        vm,
        LOCALE_LIST,
        "toLanguageTags",
        "()Ljava/lang/String;",
        true,
        locale_list_tags,
    )?;

    register(vm, "Lorg/jsoup/Jsoup;", "parse",
        "(Ljava/io/InputStream;Ljava/lang/String;Ljava/lang/String;Lorg/jsoup/parser/Parser;)Lorg/jsoup/nodes/Document;", false,
        jsoup_parse_stream_with_parser)?;

    // Function references (`::function`), adapted or not: the guest subclass
    // implements invoke itself and reads the bound receiver back from
    // CallableReference's fields (ToonLook's image decoder), so the
    // constructors must store them.
    for class in [ADAPTED, FUNCTION_REFERENCE] {
        register(
            vm,
            class,
            "<init>",
            "(ILjava/lang/Class;Ljava/lang/String;Ljava/lang/String;I)V",
            true,
            adapted_init_static,
        )?;
        register(
            vm,
            class,
            "<init>",
            "(ILjava/lang/Object;Ljava/lang/Class;Ljava/lang/String;Ljava/lang/String;I)V",
            true,
            adapted_init_bound,
        )?;
        register(vm, class, "getArity", "()I", true, adapted_arity)?;
        let id = vm.ensure_class_by_desc(class)?;
        if vm.classes[id as usize].instance_fields.is_empty() {
            for (offset, (name, ty)) in ADAPTED_FIELDS.iter().enumerate() {
                let (name, ty) = (vm.intern(name), vm.intern(ty));
                vm.classes[id as usize]
                    .instance_fields
                    .push((name, ty, 0x0004));
                vm.classes[id as usize]
                    .field_offsets
                    .insert((name, ty), offset as u32);
            }
        }
    }
    register(
        vm,
        "Lokhttp3/HttpUrl$Companion;",
        "defaultPort",
        "(Ljava/lang/String;)I",
        true,
        default_port,
    )?;
    link_array_elements(vm)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn companion_byte_string_factories_read_their_text_argument() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let companion = vm
            .alloc_native("Lokio/ByteString$Companion;", Native::Opaque)
            .unwrap();
        let text = vm.alloc_string("héllo");
        let encoded = byte_string_encode_utf8(&mut vm, &[companion, text]).unwrap();
        let bytes: Vec<u8> = byte_array(&vm, encoded)
            .unwrap()
            .into_iter()
            .map(|b| b as u8)
            .collect();
        assert_eq!(bytes, "héllo".as_bytes());
        let base64 = vm.alloc_string("aGk_\n-w");
        let decoded = byte_string_decode_base64(&mut vm, &[companion, base64]).unwrap();
        let bytes: Vec<u8> = byte_array(&vm, decoded)
            .unwrap()
            .into_iter()
            .map(|b| b as u8)
            .collect();
        assert_eq!(bytes, [0x68, 0x69, 0x3f, 0xfb]);
        let abc = vm.alloc_string("abc");
        let abc = byte_string_encode_utf8(&mut vm, &[abc]).unwrap();
        let md5 = byte_string_md5(&mut vm, &[abc]).unwrap();
        let hex: String = byte_array(&vm, md5)
            .unwrap()
            .into_iter()
            .map(|b| format!("{:02x}", b as u8))
            .collect();
        assert_eq!(hex, "900150983cd24fb0d6963f7d28e17f72");
        let key = vm.alloc_string("key");
        let key = byte_string_encode_utf8(&mut vm, &[key]).unwrap();
        let fox = vm.alloc_string("The quick brown fox jumps over the lazy dog");
        let fox = byte_string_encode_utf8(&mut vm, &[fox]).unwrap();
        let mac = byte_string_hmac_sha1(&mut vm, &[fox, key]).unwrap();
        let hex: String = byte_array(&vm, mac)
            .unwrap()
            .into_iter()
            .map(|b| format!("{:02x}", b as u8))
            .collect();
        assert_eq!(hex, "de7c9b85b8b78aa6bc8a7a36f70a90701c9db4d9");
        let invalid = vm.alloc_string("***");
        assert_eq!(
            byte_string_decode_base64(&mut vm, &[invalid]).unwrap(),
            JValue::Null
        );
    }

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm
    }

    #[test]
    fn byte_string_of_default_slices_with_defaults() {
        let mut vm = vm();
        let bytes = vm
            .alloc_native("[B", Native::Array(ArrayData::Byte(vec![1, 2, 3, 4])))
            .unwrap();
        let all = byte_string_of_default(
            &mut vm,
            &[
                JValue::Null,
                bytes,
                JValue::Int(0),
                JValue::Int(0),
                JValue::Int(6),
                JValue::Null,
            ],
        )
        .unwrap();
        assert_eq!(byte_array(&vm, all), Some(vec![1, 2, 3, 4]));
        let tail = byte_string_of_default(
            &mut vm,
            &[
                JValue::Null,
                bytes,
                JValue::Int(1),
                JValue::Int(0),
                JValue::Int(4),
                JValue::Null,
            ],
        )
        .unwrap();
        assert_eq!(byte_array(&vm, tail), Some(vec![2, 3, 4]));
        assert!(byte_string_of_default(
            &mut vm,
            &[
                JValue::Null,
                bytes,
                JValue::Int(3),
                JValue::Int(5),
                JValue::Int(0),
                JValue::Null
            ]
        )
        .is_err());
    }

    #[test]
    fn weak_references_return_their_referent_until_cleared() {
        let mut vm = vm();
        let class = vm
            .ensure_class_by_desc("Ljava/lang/ref/WeakReference;")
            .unwrap();
        let reference = JValue::Obj(vm.alloc_instance(class).unwrap());
        let value = vm.alloc_string("kept");
        reference_init(&mut vm, &[reference, value]).unwrap();
        assert_eq!(reference_get(&mut vm, &[reference]).unwrap(), value);
        reference_clear(&mut vm, &[reference]).unwrap();
        assert!(reference_get(&mut vm, &[reference]).unwrap().is_null_ref());
    }

    #[test]
    fn lines_split_on_crlf_and_end_with_null() {
        let mut vm = vm();
        let source = vm
            .alloc_native(
                "Lokio/Buffer;",
                Native::OkioBuf {
                    bytes: b"one\r\ntwo".to_vec(),
                    pos: 0,
                },
            )
            .unwrap();
        let first = read_line(&mut vm, &[source]).unwrap();
        assert_eq!(vm.str_of_jvalue(first).as_deref(), Some("one"));
        let second = read_line(&mut vm, &[source]).unwrap();
        assert_eq!(vm.str_of_jvalue(second).as_deref(), Some("two"));
        assert!(read_line(&mut vm, &[source]).unwrap().is_null_ref());
    }

    #[test]
    fn years_report_their_value_and_leap_status() {
        let mut vm = vm();
        let y = year_of(&mut vm, &[JValue::Int(2024)]).unwrap();
        assert_eq!(year_get_value(&mut vm, &[y]).unwrap(), JValue::Int(2024));
        assert_eq!(year_is_leap(&mut vm, &[y]).unwrap(), JValue::Int(1));
        assert_eq!(year_length(&mut vm, &[y]).unwrap(), JValue::Int(366));
        let now = year_now(&mut vm, &[]).unwrap();
        assert!(year_get_value(&mut vm, &[now]).unwrap().as_int() >= 2024);
    }

    #[test]
    fn duration_division_keeps_milliseconds() {
        let mut vm = vm();
        assert_eq!(
            duration_div(&mut vm, &[JValue::Long(9_000), JValue::Int(3)]).unwrap(),
            JValue::Long(3_000)
        );
        assert_eq!(
            duration_div(&mut vm, &[JValue::Long(5), JValue::Int(0)]).unwrap(),
            JValue::Long(i64::MAX)
        );
        assert_eq!(
            duration_times(&mut vm, &[JValue::Long(3_600_000), JValue::Int(24)]).unwrap(),
            JValue::Long(86_400_000)
        );
        assert_eq!(
            duration_times(&mut vm, &[JValue::Long(i64::MAX / 2), JValue::Int(-3)]).unwrap(),
            JValue::Long(i64::MIN)
        );
    }
}
