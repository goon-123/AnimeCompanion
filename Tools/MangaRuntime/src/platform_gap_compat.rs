//! Platform APIs named by the 0.62.23 English catalog check: Java's
//! case-insensitive string order (PandaChaika), kotlin.time's JDK 8
//! conversions (Atsumaru) and Instant serializer (Schale Scans), and the
//! coroutine debug interface that bundled kotlinx.coroutines checks for (VIZ).
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
type R = Result<JValue, NatErr>;

const STRING_ORDER: &str = "Ljava/lang/String$CaseInsensitiveComparator;";
const INSTANT_SERIALIZER: &str = "Lkotlinx/serialization/internal/InstantSerializer;";
const STACK_FRAME: &str = "Lkotlin/coroutines/jvm/internal/CoroutineStackFrame;";
const MIHON_COMPANION: &str = "Lca/mpreg/imagedecoder/ImageDecoder$Companion;";
const TACHIYOMI_COMPANION: &str = "Ltachiyomi/decoder/ImageDecoder$Companion;";

/// `String.CASE_INSENSITIVE_ORDER.compare`: Java compares UTF-16 units after
/// upper-casing, then lower-casing, each unit on its own.
pub(super) fn compare_ignoring_case(left: &str, right: &str) -> i32 {
    fn fold(unit: u16, upper: bool) -> u16 {
        let Some(c) = char::from_u32(u32::from(unit)) else {
            return unit;
        };
        let mut mapped = if upper {
            c.to_uppercase().collect::<Vec<_>>()
        } else {
            c.to_lowercase().collect::<Vec<_>>()
        };
        match (mapped.pop(), mapped.is_empty()) {
            (Some(single), true) if (single as u32) <= 0xFFFF => single as u32 as u16,
            _ => unit,
        }
    }
    let (left, right): (Vec<u16>, Vec<u16>) = (
        left.encode_utf16().collect(),
        right.encode_utf16().collect(),
    );
    for (&a, &b) in left.iter().zip(&right) {
        if a == b {
            continue;
        }
        let (a, b) = (fold(a, true), fold(b, true));
        if a == b {
            continue;
        }
        let (a, b) = (fold(a, false), fold(b, false));
        if a != b {
            return i32::from(a) - i32::from(b);
        }
    }
    left.len() as i32 - right.len() as i32
}

fn string_order_compare(vm: &mut Vm, args: &[JValue]) -> R {
    let (Some(left), Some(right)) = (vm.str_of_jvalue(args[1]), vm.str_of_jvalue(args[2])) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    Ok(JValue::Int(compare_ignoring_case(&left, &right)))
}

fn to_java_instant(vm: &mut Vm, args: &[JValue]) -> R {
    let nanos = super::kotlin_runtime_compat::kotlin_instant_nanos(vm, args[0])?;
    vm.alloc_native(
        "Ljava/time/Instant;",
        Native::EpochMillis(nanos.div_euclid(1_000_000) as i64),
    )
    .map_err(NatErr::Fatal)
}

fn to_kotlin_instant(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::EpochMillis(millis)) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    super::kotlin_runtime_compat::kotlin_instant(vm, i128::from(millis) * 1_000_000)
}

/// ISO 8601 with an offset, as `kotlin.time.Instant.parse` accepts it.
pub(super) fn parse_instant_nanos(text: &str) -> Option<i128> {
    let text = text.trim();
    if text.len() > 64 {
        return None;
    }
    let parsed = chrono::DateTime::parse_from_rfc3339(text)
        .or_else(|_| chrono::DateTime::parse_from_str(text, "%Y-%m-%dT%H:%M%:z"))
        .or_else(|_| {
            chrono::DateTime::parse_from_str(&text.replace('Z', "+00:00"), "%Y-%m-%dT%H:%M%:z")
        })
        .ok()?;
    Some(
        i128::from(parsed.timestamp()) * 1_000_000_000
            + i128::from(parsed.timestamp_subsec_nanos()),
    )
}

/// `kotlin.time.Instant.toString()`: UTC, with the shortest of 0, 3, 6 or 9
/// fraction digits.
pub(super) fn format_instant(nanos: i128) -> Option<String> {
    let seconds = i64::try_from(nanos.div_euclid(1_000_000_000)).ok()?;
    let fraction = nanos.rem_euclid(1_000_000_000) as u32;
    let time = chrono::DateTime::from_timestamp(seconds, 0)?;
    let base = time.format("%Y-%m-%dT%H:%M:%S").to_string();
    let digits = if fraction == 0 {
        String::new()
    } else if fraction.is_multiple_of(1_000_000) {
        format!(".{:03}", fraction / 1_000_000)
    } else if fraction.is_multiple_of(1_000) {
        format!(".{:06}", fraction / 1_000)
    } else {
        format!(".{fraction:09}")
    };
    Some(format!("{base}{digits}Z"))
}

fn instant_deserialize(vm: &mut Vm, args: &[JValue]) -> R {
    let text = super::continuation_compat::invoke(
        vm,
        args[1],
        "decodeString",
        "()Ljava/lang/String;",
        vec![],
    )?;
    let text = vm.str_of_jvalue(text).unwrap_or_default();
    let Some(nanos) = parse_instant_nanos(&text) else {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IllegalArgumentException;",
            "Instant is not in ISO 8601 format",
        )));
    };
    super::kotlin_runtime_compat::kotlin_instant(vm, nanos)
}

fn instant_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    let nanos = super::kotlin_runtime_compat::kotlin_instant_nanos(vm, args[2])?;
    let text = format_instant(nanos).ok_or_else(|| {
        NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IllegalArgumentException;",
            "Instant is out of range",
        ))
    })?;
    let text = vm.alloc_string(&text);
    super::continuation_compat::invoke(
        vm,
        args[1],
        "encodeString",
        "(Ljava/lang/String;)V",
        vec![text],
    )?;
    Ok(JValue::Null)
}

fn instant_descriptor(vm: &mut Vm, _args: &[JValue]) -> R {
    vm.alloc_native(
        "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        Native::SerialDescriptor {
            name: "kotlin.time.Instant".into(),
            elements: vec![],
            element_annotations: vec![],
        },
    )
    .map_err(NatErr::Fatal)
}

/// Mihon's and Tachiyomi's native image decoders are app libraries AniNext
/// does not have. Extensions try them first and catch the LinkageError an
/// app without them raises, then decode with BitmapFactory (ToonLook,
/// Gallery Epic, WebtoonLib, ProComic, hv2tcomics).
fn decoder_unavailable(vm: &mut Vm, _args: &[JValue]) -> R {
    Err(NatErr::Throw(vm.throwable_of(
        "Ljava/lang/NoClassDefFoundError;",
        "Native image decoder is not available",
    )))
}

fn no_frame(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Null)
}

fn add_interface(vm: &mut Vm, class: &str, interface: &str) -> Result<(), JvmError> {
    let class = vm.ensure_class_by_desc(class)?;
    let interface = vm.ensure_class_by_desc(interface)?;
    if !vm.classes[class as usize].interfaces.contains(&interface) {
        vm.classes[class as usize].interfaces.push(interface);
    }
    Ok(())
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

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // Guest classes that implement or test for the interface must find it
    // when they load, so it exists before any extension class.
    super::kotlin_type_compat::marker(vm, STACK_FRAME);
    // `::function` references are KFunctions; ToonLook's image decoder casts
    // its bound reference to one.
    let callable = super::kotlin_type_compat::marker(vm, "Lkotlin/reflect/KCallable;");
    let function = super::kotlin_type_compat::marker(vm, "Lkotlin/reflect/KFunction;");
    if !vm.classes[function as usize].interfaces.contains(&callable) {
        vm.classes[function as usize].interfaces.push(callable);
    }
    for reference in [
        "Lkotlin/jvm/internal/FunctionReferenceImpl;",
        "Lkotlin/jvm/internal/AdaptedFunctionReference;",
    ] {
        add_interface(vm, reference, "Lkotlin/reflect/KFunction;")?;
    }
    let entries: [(&'static str, &'static str, &'static str, bool, NativeFn); 14] = [
        (MIHON_COMPANION, "open$default", "(Lca/mpreg/imagedecoder/ImageDecoder$Companion;Ljava/io/InputStream;ZILjava/lang/Object;)Lca/mpreg/imagedecoder/ImageDecoder;", false, decoder_unavailable),
        (MIHON_COMPANION, "open", "(Ljava/io/InputStream;Z)Lca/mpreg/imagedecoder/ImageDecoder;", true, decoder_unavailable),
        (TACHIYOMI_COMPANION, "newInstance$default", "(Ltachiyomi/decoder/ImageDecoder$Companion;Ljava/io/InputStream;Z[BILjava/lang/Object;)Ltachiyomi/decoder/ImageDecoder;", false, decoder_unavailable),
        (TACHIYOMI_COMPANION, "newInstance", "(Ljava/io/InputStream;Z[B)Ltachiyomi/decoder/ImageDecoder;", true, decoder_unavailable),
        ("Ljava/lang/LinkageError;", "__marker", "()V", true, no_frame),
        (
            STRING_ORDER,
            "compare",
            "(Ljava/lang/Object;Ljava/lang/Object;)I",
            true,
            string_order_compare,
        ),
        (
            STRING_ORDER,
            "compare",
            "(Ljava/lang/String;Ljava/lang/String;)I",
            true,
            string_order_compare,
        ),
        (
            "Lkotlin/time/jdk8/InstantConversionsJDK8Kt;",
            "toJavaInstant",
            "(Lkotlin/time/Instant;)Ljava/time/Instant;",
            false,
            to_java_instant,
        ),
        (
            "Lkotlin/time/jdk8/InstantConversionsJDK8Kt;",
            "toKotlinInstant",
            "(Ljava/time/Instant;)Lkotlin/time/Instant;",
            false,
            to_kotlin_instant,
        ),
        (
            INSTANT_SERIALIZER,
            "deserialize",
            "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
            true,
            instant_deserialize,
        ),
        (
            INSTANT_SERIALIZER,
            "serialize",
            "(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V",
            true,
            instant_serialize,
        ),
        (
            INSTANT_SERIALIZER,
            "getDescriptor",
            "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
            true,
            instant_descriptor,
        ),
        (
            STACK_FRAME,
            "getCallerFrame",
            "()Lkotlin/coroutines/jvm/internal/CoroutineStackFrame;",
            true,
            no_frame,
        ),
        (
            STACK_FRAME,
            "getStackTraceElement",
            "()Ljava/lang/StackTraceElement;",
            true,
            no_frame,
        ),
    ];
    for (class, name, sig, instance, f) in entries {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })?;
    }
    add_interface(vm, STRING_ORDER, "Ljava/util/Comparator;")?;
    add_interface(vm, STRING_ORDER, "Ljava/io/Serializable;")?;
    let order = vm.alloc_native(STRING_ORDER, Native::Opaque)?;
    add_static(
        vm,
        "Ljava/lang/String;",
        "CASE_INSENSITIVE_ORDER",
        "Ljava/util/Comparator;",
        order,
    )?;
    for interface in [
        "Lkotlinx/serialization/KSerializer;",
        "Lkotlinx/serialization/SerializationStrategy;",
        "Lkotlinx/serialization/DeserializationStrategy;",
    ] {
        add_interface(vm, INSTANT_SERIALIZER, interface)?;
    }
    // NoClassDefFoundError and NoSuchMethodError are LinkageErrors in Java.
    let error = vm.ensure_class_by_desc("Ljava/lang/Error;")?;
    let linkage = vm.ensure_class_by_desc("Ljava/lang/LinkageError;")?;
    vm.classes[linkage as usize].superclass = Some(error);
    for class in [
        "Ljava/lang/NoClassDefFoundError;",
        "Ljava/lang/NoSuchMethodError;",
    ] {
        let id = vm.ensure_class_by_desc(class)?;
        vm.classes[id as usize].superclass = Some(linkage);
    }
    for (owner, companion) in [
        ("Lca/mpreg/imagedecoder/ImageDecoder;", MIHON_COMPANION),
        ("Ltachiyomi/decoder/ImageDecoder;", TACHIYOMI_COMPANION),
    ] {
        let value = vm.alloc_native(companion, Native::Opaque)?;
        let owner_entry: &'static str = owner;
        vm.register_native(NativeEntry {
            class: owner_entry,
            name: "__marker",
            sig: "()V",
            instance: true,
            f: no_frame,
        })?;
        add_static(vm, owner, "Companion", companion, value)?;
    }
    let serializer = vm.alloc_native(INSTANT_SERIALIZER, Native::Opaque)?;
    add_static(
        vm,
        INSTANT_SERIALIZER,
        "INSTANCE",
        INSTANT_SERIALIZER,
        serializer,
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use dexvm::vm::FieldRef;

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        super::super::kotlin_runtime_compat::install(&mut vm).unwrap();
        super::super::catalog_gap_compat::install(&mut vm).unwrap();
        install(&mut vm).unwrap();
        vm
    }

    #[test]
    fn case_insensitive_order_matches_java() {
        assert_eq!(compare_ignoring_case("Page 2", "page 2"), 0);
        assert!(compare_ignoring_case("a", "B") < 0);
        assert!(compare_ignoring_case("image10", "Image1") > 0);
        assert_eq!(compare_ignoring_case("ÉTÉ", "été"), 0);
        let mut vm = vm();
        let field = FieldRef {
            class_desc: vm.intern("Ljava/lang/String;"),
            name: vm.intern("CASE_INSENSITIVE_ORDER"),
            ty: vm.intern("Ljava/util/Comparator;"),
        };
        let order = vm.static_field_get(field).unwrap();
        let comparator = vm.ensure_class_by_desc("Ljava/util/Comparator;").unwrap();
        let class = vm.arena.objects[order.as_obj() as usize].class;
        assert!(vm.is_assignable(class, comparator).unwrap());
        let (a, b) = (vm.alloc_string("B.jpg"), vm.alloc_string("a.jpg"));
        let result = vm
            .invoke_virtual_args(
                order,
                "compare",
                "(Ljava/lang/Object;Ljava/lang/Object;)I",
                vec![a, b],
            )
            .unwrap();
        assert!(result.as_int() > 0);
    }

    #[test]
    fn instants_parse_format_and_convert_like_kotlin() {
        assert_eq!(
            parse_instant_nanos("2025-01-02T03:04:05.678Z"),
            Some(1_735_787_045_678_000_000)
        );
        assert_eq!(
            parse_instant_nanos("2025-01-02T05:04:05+02:00"),
            Some(1_735_787_045_000_000_000)
        );
        assert_eq!(parse_instant_nanos("2025-01-02"), None);
        assert_eq!(
            format_instant(1_735_787_045_678_000_000).as_deref(),
            Some("2025-01-02T03:04:05.678Z")
        );
        assert_eq!(
            format_instant(1_735_787_045_000_000_000).as_deref(),
            Some("2025-01-02T03:04:05Z")
        );
        let mut vm = vm();
        let instant =
            super::super::kotlin_runtime_compat::kotlin_instant(&mut vm, 1_735_787_045_678_000_000)
                .unwrap();
        let java = to_java_instant(&mut vm, &[instant]).unwrap();
        assert!(matches!(
            vm.payload_of(java),
            Some(Native::EpochMillis(1_735_787_045_678))
        ));
        let back = to_kotlin_instant(&mut vm, &[java]).unwrap();
        assert_eq!(
            super::super::kotlin_runtime_compat::kotlin_instant_nanos(&mut vm, back).unwrap(),
            1_735_787_045_678_000_000
        );
    }

    #[test]
    fn instant_serializer_and_stack_frame_are_linkable() {
        let mut vm = vm();
        let field = FieldRef {
            class_desc: vm.intern(INSTANT_SERIALIZER),
            name: vm.intern("INSTANCE"),
            ty: vm.intern(INSTANT_SERIALIZER),
        };
        let serializer = vm.static_field_get(field).unwrap();
        let strategy = vm
            .ensure_class_by_desc("Lkotlinx/serialization/DeserializationStrategy;")
            .unwrap();
        let class = vm.arena.objects[serializer.as_obj() as usize].class;
        assert!(vm.is_assignable(class, strategy).unwrap());
        let frame = vm.ensure_class_by_desc(STACK_FRAME).unwrap();
        assert!(vm.classes[frame as usize].is_interface);
        let missing = vm
            .ensure_class_by_desc("Ljava/lang/NoClassDefFoundError;")
            .unwrap();
        let linkage = vm.ensure_class_by_desc("Ljava/lang/LinkageError;").unwrap();
        assert!(vm.is_assignable(missing, linkage).unwrap());
        let result = vm.invoke_static(
            MIHON_COMPANION,
            "open$default",
            "(Lca/mpreg/imagedecoder/ImageDecoder$Companion;Ljava/io/InputStream;ZILjava/lang/Object;)Lca/mpreg/imagedecoder/ImageDecoder;",
            vec![JValue::Null, JValue::Null, JValue::Int(0), JValue::Int(0), JValue::Null],
        );
        let Err(JvmError::Uncaught(thrown)) = result else {
            panic!("{result:?}");
        };
        let thrown = vm.arena.objects[thrown as usize].class;
        assert!(vm.is_assignable(thrown, linkage).unwrap());
        let reference = vm
            .ensure_class_by_desc("Lkotlin/jvm/internal/FunctionReferenceImpl;")
            .unwrap();
        let function = vm
            .ensure_class_by_desc("Lkotlin/reflect/KFunction;")
            .unwrap();
        assert!(vm.is_assignable(reference, function).unwrap());
    }
}
