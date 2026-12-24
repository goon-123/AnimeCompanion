//! Small platform pieces whole extensions stopped on in the catalog audit:
//! TLS interfaces for custom OkHttp clients, okhttp3.Protocol, the
//! ByteString and Json companions, System.getProperties, Dispatchers.Default,
//! TreeMap reads, Comparator.reversed, compareBy and Random.nextLong.
//! JSON decoding of a non-JSON body (an HTML error page, a website check)
//! throws a catchable SerializationException as kotlinx does, instead of
//! stopping the VM.
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, JsonVal, Native},
    NatErr, NativeEntry, NativeFn, Vm,
};
use dexvm::JValue;
type R = Result<JValue, NatErr>;

const PROTOCOL: &str = "Lokhttp3/Protocol;";
const PROPERTIES: &str = "Ljava/util/Properties;";
const REVERSED: &str = "Lapp/animecompanion/runtime/ReversedComparator;";
const SELECTORS: &str = "Lapp/animecompanion/runtime/SelectorComparator;";

fn charge(vm: &mut Vm, cost: i64) -> Result<(), NatErr> {
    if vm.budget <= cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}

fn invoke(vm: &mut Vm, receiver: JValue, name: &str, sig: &str, args: Vec<JValue>) -> R {
    charge(vm, 1)?;
    if receiver.is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    if vm.recursion_depth >= vm.depth_limit {
        return Err(NatErr::Fatal(JvmError::StackOverflow));
    }
    vm.recursion_depth += 1;
    let result = vm.invoke_virtual_args(receiver, name, sig, args);
    vm.recursion_depth -= 1;
    result.map_err(|e| match e {
        JvmError::Uncaught(o) => NatErr::Throw(o),
        e => NatErr::Fatal(e),
    })
}

/// Reuses an existing native for another class or signature with the same
/// argument layout. Missing sources are skipped: nothing to alias.
fn alias(
    vm: &mut Vm,
    from: (&str, &str, &str),
    to: (&'static str, &'static str, &'static str),
    instance: bool,
) -> Result<(), JvmError> {
    let key = (vm.intern(from.0), vm.intern(from.1), vm.intern(from.2));
    let Some(f) = vm.natives.get(&key).copied() else {
        return Ok(());
    };
    vm.register_native(NativeEntry {
        class: to.0,
        name: to.1,
        sig: to.2,
        instance,
        f,
    })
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

fn properties(vm: &mut Vm, _args: &[JValue]) -> R {
    charge(vm, 1)?;
    let module = super::keiyoushi_runtime_compat::published(vm)?;
    vm.alloc_native(PROPERTIES, Native::Map(vec![module]))
        .map_err(NatErr::Fatal)
}

fn same_key(vm: &Vm, a: JValue, b: JValue) -> bool {
    match (vm.str_of_jvalue(a), vm.str_of_jvalue(b)) {
        (Some(x), Some(y)) => x == y,
        _ => a == b,
    }
}

/// `Map.remove(key, value)`: removes only when the key maps to that value.
fn remove_pair(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 1)?;
    let Some(Native::Map(mut entries)) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let Some(index) = entries
        .iter()
        .position(|(k, v)| same_key(vm, *k, args[1]) && *v == args[2])
    else {
        return Ok(JValue::Int(0));
    };
    entries.remove(index);
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::Map(entries));
    Ok(JValue::Int(1))
}

fn protocol_name(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    Ok(vm.arena.objects[args[0].as_obj() as usize]
        .fields
        .first()
        .copied()
        .unwrap_or(JValue::Null))
}

fn protocol_get(vm: &mut Vm, args: &[JValue]) -> R {
    let name = vm
        .str_of_jvalue(args[0])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    let field = match name.as_str() {
        "http/1.0" => "HTTP_1_0",
        "http/1.1" => "HTTP_1_1",
        "h2" => "HTTP_2",
        "h2_prior_knowledge" => "H2_PRIOR_KNOWLEDGE",
        "quic" => "QUIC",
        "h3" => "HTTP_3",
        _ => {
            return Err(NatErr::Throw(vm.throwable_of(
                "Ljava/io/IOException;",
                format!("Unexpected protocol: {name}"),
            )))
        }
    };
    let field = dexvm::vm::FieldRef {
        class_desc: vm.intern(PROTOCOL),
        name: vm.intern(field),
        ty: vm.intern(PROTOCOL),
    };
    vm.static_field_get(field).map_err(NatErr::Fatal)
}

fn next_long(vm: &mut Vm, _args: &[JValue]) -> R {
    use std::hash::{BuildHasher, Hasher};
    charge(vm, 1)?;
    let mut hasher = std::collections::hash_map::RandomState::new().build_hasher();
    hasher.write_u64(vm.budget as u64);
    Ok(JValue::Long(hasher.finish() as i64))
}

/// Kotlin's `Random.nextLong(from, until)` and `nextLong(until)`: uniform in
/// [from, until), and an empty range is an IllegalArgumentException.
fn next_long_between(vm: &mut Vm, from: i64, until: i64) -> R {
    if until <= from {
        return Err(NatErr::Throw(
            vm.err_iae(format!("Random range is empty: [{from}, {until}).")),
        ));
    }
    let JValue::Long(bits) = next_long(vm, &[])? else {
        unreachable!("next_long returns a long");
    };
    let span = (i128::from(until) - i128::from(from)) as u128;
    let offset = (bits as u64 as u128) % span;
    Ok(JValue::Long((i128::from(from) + offset as i128) as i64))
}
fn next_long_until(vm: &mut Vm, args: &[JValue]) -> R {
    next_long_between(vm, 0, args[1].as_long())
}
fn next_long_range(vm: &mut Vm, args: &[JValue]) -> R {
    next_long_between(vm, args[1].as_long(), args[2].as_long())
}

fn object(vm: &mut Vm, class: &str, fields: Vec<JValue>) -> R {
    let value = vm
        .alloc_native(class, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[value.as_obj() as usize].fields = fields;
    Ok(value)
}

/// `Comparator.reversed()` (a default method guest comparators inherit).
fn reversed(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 1)?;
    if args[0].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    object(vm, REVERSED, vec![args[0]])
}

fn reversed_compare(vm: &mut Vm, args: &[JValue]) -> R {
    let inner = vm.arena.objects[args[0].as_obj() as usize].fields[0];
    invoke(
        vm,
        inner,
        "compare",
        "(Ljava/lang/Object;Ljava/lang/Object;)I",
        vec![args[2], args[1]],
    )
}

fn reversed_reversed(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(vm.arena.objects[args[0].as_obj() as usize].fields[0])
}

/// `compareBy(vararg selectors)`: compares the selectors' values in order.
fn compare_by(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 1)?;
    if !matches!(
        vm.payload_of(args[0]),
        Some(Native::Array(ArrayData::Obj(_)))
    ) {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    object(vm, SELECTORS, vec![args[0]])
}

fn compare_values(vm: &mut Vm, a: JValue, b: JValue) -> Result<i32, NatErr> {
    match (a.is_null_ref(), b.is_null_ref()) {
        (true, true) => Ok(0),
        (true, false) => Ok(-1),
        (false, true) => Ok(1),
        _ => Ok(invoke(vm, a, "compareTo", "(Ljava/lang/Object;)I", vec![b])?.as_int()),
    }
}

fn as_mutable(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 1)?;
    Ok(args[0])
}

fn compare_values_native(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 1)?;
    Ok(JValue::Int(compare_values(vm, args[0], args[1])?))
}

/// Kotlin's `minOf(a, b)`: the first when equal.
fn min_of(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 1)?;
    Ok(if compare_values(vm, args[0], args[1])? <= 0 {
        args[0]
    } else {
        args[1]
    })
}

/// Kotlin's `minOf(a, b, c)` is `minOf(a, minOf(b, c))`.
fn min_of3(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 1)?;
    let rest = if compare_values(vm, args[1], args[2])? <= 0 {
        args[1]
    } else {
        args[2]
    };
    Ok(if compare_values(vm, args[0], rest)? <= 0 {
        args[0]
    } else {
        rest
    })
}

fn selectors_compare(vm: &mut Vm, args: &[JValue]) -> R {
    let array = vm.arena.objects[args[0].as_obj() as usize].fields[0];
    let Some(Native::Array(ArrayData::Obj(selectors))) = vm.payload_of(array) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    for selector in selectors {
        let a = invoke(
            vm,
            selector,
            "invoke",
            "(Ljava/lang/Object;)Ljava/lang/Object;",
            vec![args[1]],
        )?;
        let b = invoke(
            vm,
            selector,
            "invoke",
            "(Ljava/lang/Object;)Ljava/lang/Object;",
            vec![args[2]],
        )?;
        let order = compare_values(vm, a, b)?;
        if order != 0 {
            return Ok(JValue::Int(order));
        }
    }
    Ok(JValue::Int(0))
}

fn comparator_class(vm: &mut Vm, desc: &'static str, compare: NativeFn) -> Result<(), JvmError> {
    register(
        vm,
        desc,
        "compare",
        "(Ljava/lang/Object;Ljava/lang/Object;)I",
        true,
        compare,
    )?;
    register(
        vm,
        desc,
        "reversed",
        "()Ljava/util/Comparator;",
        true,
        if desc == REVERSED {
            reversed_reversed
        } else {
            reversed
        },
    )?;
    let id = vm.ensure_class_by_desc(desc)?;
    let comparator = vm.ensure_class_by_desc("Ljava/util/Comparator;")?;
    if !vm.classes[id as usize].interfaces.contains(&comparator) {
        vm.classes[id as usize].interfaces.push(comparator);
    }
    Ok(())
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // TLS: extensions that build their own OkHttp client implement these.
    // The host still verifies every certificate; the builder calls are no-ops.
    let trust = super::kotlin_type_compat::marker(vm, "Ljavax/net/ssl/TrustManager;");
    let x509 = super::kotlin_type_compat::marker(vm, "Ljavax/net/ssl/X509TrustManager;");
    if !vm.classes[x509 as usize].interfaces.contains(&trust) {
        vm.classes[x509 as usize].interfaces.push(trust);
    }
    super::kotlin_type_compat::marker(vm, "Ljavax/net/ssl/HostnameVerifier;");

    // okhttp3.Protocol constants (OkHttpClient.Builder.protocols(...)).
    register(
        vm,
        PROTOCOL,
        "toString",
        "()Ljava/lang/String;",
        true,
        protocol_name,
    )?;
    register(
        vm,
        PROTOCOL,
        "get",
        "(Ljava/lang/String;)Lokhttp3/Protocol;",
        false,
        protocol_get,
    )?;
    let protocol = vm.ensure_class_by_desc(PROTOCOL)?;
    vm.classes[protocol as usize].access_flags |= 0x4000; // enum
    for (field, name) in [
        ("HTTP_1_0", "http/1.0"),
        ("HTTP_1_1", "http/1.1"),
        ("SPDY_3", "spdy/3.1"),
        ("HTTP_2", "h2"),
        ("H2_PRIOR_KNOWLEDGE", "h2_prior_knowledge"),
        ("QUIC", "quic"),
        ("HTTP_3", "h3"),
    ] {
        let text = vm.alloc_string(name);
        let value = vm.alloc_native(PROTOCOL, Native::Opaque)?;
        vm.arena.objects[value.as_obj() as usize].fields = vec![text];
        super::multipart_compat::static_value(vm, PROTOCOL, field, PROTOCOL, value)?;
    }
    alias(
        vm,
        (
            "Lokhttp3/OkHttpClient$Builder;",
            "hostnameVerifier",
            "(Ljavax/net/ssl/HostnameVerifier;)Lokhttp3/OkHttpClient$Builder;",
        ),
        (
            "Lokhttp3/OkHttpClient$Builder;",
            "protocols",
            "(Ljava/util/List;)Lokhttp3/OkHttpClient$Builder;",
        ),
        true,
    )?;

    // Companion objects read through static fields.
    let companion = vm.alloc_native("Lokio/ByteString$Companion;", Native::Opaque)?;
    super::multipart_compat::static_value(
        vm,
        "Lokio/ByteString;",
        "Companion",
        "Lokio/ByteString$Companion;",
        companion,
    )?;
    // Json.Default is a Json: inherit decode/encode and the module getter.
    let base = vm.ensure_class_by_desc("Lkotlinx/serialization/json/Json;")?;
    let json = vm.ensure_class_by_desc("Lkotlinx/serialization/json/Json$Default;")?;
    if vm.classes[json as usize].superclass != Some(base) {
        vm.classes[json as usize].superclass = Some(base);
    }
    let json = JValue::Obj(vm.alloc_instance(json)?);
    super::multipart_compat::static_value(
        vm,
        "Lkotlinx/serialization/json/Json;",
        "Default",
        "Lkotlinx/serialization/json/Json$Default;",
        json,
    )?;

    // System.getProperties: a private map per call that holds only the
    // Keiyoushi Runtime module's entry. Keiyoushi's activity tracker shares
    // state through it, then finds no Activity.
    register(
        vm,
        "Ljava/lang/System;",
        "getProperties",
        "()Ljava/util/Properties;",
        false,
        properties,
    )?;
    register(
        vm,
        PROPERTIES,
        "remove",
        "(Ljava/lang/Object;Ljava/lang/Object;)Z",
        true,
        remove_pair,
    )?;
    let map = vm.ensure_class_by_desc("Ljava/util/HashMap;")?;
    let props = vm.ensure_class_by_desc(PROPERTIES)?;
    vm.classes[props as usize].superclass = Some(map);
    alias(
        vm,
        (
            "Ljava/util/HashMap;",
            "get",
            "(Ljava/lang/Object;)Ljava/lang/Object;",
        ),
        (
            PROPERTIES,
            "getProperty",
            "(Ljava/lang/String;)Ljava/lang/String;",
        ),
        true,
    )?;
    // Application.registerActivityLifecycleCallbacks: site_check_compat.

    // Dispatchers.Default runs inline like Dispatchers.IO.
    alias(
        vm,
        (
            "Lkotlinx/coroutines/Dispatchers;",
            "getIO",
            "()Lkotlinx/coroutines/CoroutineDispatcher;",
        ),
        (
            "Lkotlinx/coroutines/Dispatchers;",
            "getDefault",
            "()Lkotlinx/coroutines/CoroutineDispatcher;",
        ),
        false,
    )?;

    // TreeMap instances share the map payload; reads behave like HashMap's.
    for (name, sig) in [
        ("entrySet", "()Ljava/util/Set;"),
        ("keySet", "()Ljava/util/Set;"),
        ("values", "()Ljava/util/Collection;"),
        ("get", "(Ljava/lang/Object;)Ljava/lang/Object;"),
        ("size", "()I"),
        ("isEmpty", "()Z"),
        ("containsKey", "(Ljava/lang/Object;)Z"),
        (
            "getOrDefault",
            "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
        ),
    ] {
        let key = (
            vm.intern("Ljava/util/TreeMap;"),
            vm.intern(name),
            vm.intern(sig),
        );
        if !vm.natives.contains_key(&key) {
            alias(
                vm,
                ("Ljava/util/HashMap;", name, sig),
                ("Ljava/util/TreeMap;", leak(name), leak(sig)),
                true,
            )?;
        }
    }

    // Comparators.
    comparator_class(vm, REVERSED, reversed_compare)?;
    comparator_class(vm, SELECTORS, selectors_compare)?;
    register(
        vm,
        "Ljava/util/Comparator;",
        "reversed",
        "()Ljava/util/Comparator;",
        true,
        reversed,
    )?;
    register(
        vm,
        "Lkotlin/comparisons/ComparisonsKt;",
        "compareBy",
        "([Lkotlin/jvm/functions/Function1;)Ljava/util/Comparator;",
        false,
        compare_by,
    )?;
    // Kotlin's `as MutableCollection` and friends. They only reject Kotlin's
    // read-only collection classes, which this runtime backs with mutable
    // Java collections, so the value passes through; the bytecode's own
    // checkcast still checks the type.
    for (name, sig) in [
        (
            "asMutableCollection",
            "(Ljava/lang/Object;)Ljava/util/Collection;",
        ),
        ("asMutableList", "(Ljava/lang/Object;)Ljava/util/List;"),
        ("asMutableSet", "(Ljava/lang/Object;)Ljava/util/Set;"),
        ("asMutableMap", "(Ljava/lang/Object;)Ljava/util/Map;"),
        (
            "asMutableIterable",
            "(Ljava/lang/Object;)Ljava/lang/Iterable;",
        ),
        (
            "asMutableIterator",
            "(Ljava/lang/Object;)Ljava/util/Iterator;",
        ),
        (
            "asMutableListIterator",
            "(Ljava/lang/Object;)Ljava/util/ListIterator;",
        ),
        (
            "asMutableMapEntry",
            "(Ljava/lang/Object;)Ljava/util/Map$Entry;",
        ),
        (
            "castToCollection",
            "(Ljava/lang/Object;)Ljava/util/Collection;",
        ),
        ("castToList", "(Ljava/lang/Object;)Ljava/util/List;"),
        ("castToSet", "(Ljava/lang/Object;)Ljava/util/Set;"),
        ("castToMap", "(Ljava/lang/Object;)Ljava/util/Map;"),
        ("castToIterable", "(Ljava/lang/Object;)Ljava/lang/Iterable;"),
        // Kotlin's `as (A) -> B` check before a cast to a function type
        // (VIZ details). Lambdas here are real functions; a wrong type still
        // fails at the cast that follows.
        (
            "beforeCheckcastToFunctionOfArity",
            "(Ljava/lang/Object;I)Ljava/lang/Object;",
        ),
    ] {
        register(
            vm,
            "Lkotlin/jvm/internal/TypeIntrinsics;",
            name,
            sig,
            false,
            as_mutable,
        )?;
    }
    // Kotlin's compareValues puts null first; the interpreter's version
    // called compareTo on it (Tidal Scans and Infinite-Scan sort header
    // pairs with it).
    register(
        vm,
        "Lkotlin/comparisons/ComparisonsKt;",
        "compareValues",
        "(Ljava/lang/Comparable;Ljava/lang/Comparable;)I",
        false,
        compare_values_native,
    )?;
    // maxOf is native in the interpreter; Cubari 1.6.3 also calls minOf.
    register(
        vm,
        "Lkotlin/comparisons/ComparisonsKt;",
        "minOf",
        "(Ljava/lang/Comparable;Ljava/lang/Comparable;)Ljava/lang/Comparable;",
        false,
        min_of,
    )?;
    register(
        vm,
        "Lkotlin/comparisons/ComparisonsKt;",
        "minOf",
        "(Ljava/lang/Comparable;Ljava/lang/Comparable;Ljava/lang/Comparable;)Ljava/lang/Comparable;",
        false,
        min_of3,
    )?;

    alias(
        vm,
        (
            "Landroid/icu/text/Collator;",
            "getInstance",
            "()Landroid/icu/text/Collator;",
        ),
        (
            "Landroid/icu/text/Collator;",
            "getInstance",
            "(Ljava/util/Locale;)Landroid/icu/text/Collator;",
        ),
        false,
    )?;
    register(
        vm,
        "Lkotlin/random/Random$Default;",
        "nextLong",
        "()J",
        true,
        next_long,
    )?;
    // Comix picks a random delay with nextLong(from, until).
    for class in ["Lkotlin/random/Random$Default;", "Lkotlin/random/Random;"] {
        register(vm, class, "nextLong", "(J)J", true, next_long_until)?;
        register(vm, class, "nextLong", "(JJ)J", true, next_long_range)?;
    }
    install_json_guards(vm)?;
    Ok(())
}

const SERIALIZATION_EXCEPTION: &str = "Lkotlinx/serialization/SerializationException;";

fn json_failure(vm: &mut Vm, result: R) -> R {
    match result {
        Err(NatErr::Fatal(JvmError::Resolution(message))) if message.starts_with("json: ") => {
            let text = format!("Unexpected JSON input: {}", &message["json: ".len()..]);
            Err(NatErr::Throw(
                vm.throwable_of(SERIALIZATION_EXCEPTION, text),
            ))
        }
        other => other,
    }
}

/// Whether a decoder's input is the JSON literal `null` and nothing else.
fn is_json_null(vm: &Vm, input: JValue) -> bool {
    fn null(bytes: &[u8]) -> bool {
        // Only a short input can be it; a page is not copied to find out.
        bytes.len() <= 64 && bytes.trim_ascii() == b"null"
    }
    let JValue::Obj(id) = input else {
        return false;
    };
    match &vm.arena.objects[id as usize].native {
        Some(Native::Json(value)) => matches!(value, JsonVal::Null),
        Some(Native::OkioBuf { bytes, pos } | Native::ByteArrayInputStream { bytes, pos }) => {
            bytes.get(*pos..).is_some_and(null)
        }
        Some(Native::Str(text)) => null(text.as_bytes()),
        _ => false,
    }
}

/// Wraps the runtime's JSON decoders: each guard keeps the decoder it
/// replaced and converts its parse failure into a thrown exception.
macro_rules! json_guards {
    ($($guard:ident => ($class:literal, $method:literal, $sig:literal, $instance:literal)),* $(,)?) => {
        $(
            mod $guard {
                use super::*;
                pub(super) static ORIGINAL: std::sync::OnceLock<NativeFn> = std::sync::OnceLock::new();
                pub(super) fn call(vm: &mut Vm, args: &[JValue]) -> R {
                    let Some(original) = ORIGINAL.get().copied() else {
                        return Err(NatErr::Fatal(JvmError::Resolution(format!("no method {}.{}{}", $class, $method, $sig))));
                    };
                    // `"null".parseAs<T?>()`: a script in a web page answers
                    // that while the page is still loading (Temple Scan).
                    if args.len() >= 2
                        && super::super::serialization_compat::reads_null(args[args.len() - 2])
                        && is_json_null(vm, args[args.len() - 1])
                    {
                        return Ok(JValue::Null);
                    }
                    let result = original(vm, args);
                    let value = json_failure(vm, result)?;
                    // The result is an Object, and collections hold objects:
                    // `parseAs<Int>()`, `parseAs<Map<String, Int>>()`.
                    super::super::serialization_elements_compat::box_contents(vm, value, 0)?;
                    super::super::serialization_elements_compat::wrap(vm, value)
                }
            }
        )*
        fn install_json_guards(vm: &mut Vm) -> Result<(), JvmError> {
            $(
                let key = (vm.intern($class), vm.intern($method), vm.intern($sig));
                if let Some(current) = vm.natives.get(&key).copied() {
                    if current as usize != $guard::call as NativeFn as usize {
                        let _ = $guard::ORIGINAL.set(current);
                    }
                    if $guard::ORIGINAL.get().is_some() {
                        register(vm, $class, $method, $sig, $instance, $guard::call)?;
                    }
                }
            )*
            Ok(())
        }
    };
}

json_guards! {
    json_decode_string => ("Lkotlinx/serialization/json/Json;", "decodeFromString",
        "(Lkotlinx/serialization/DeserializationStrategy;Ljava/lang/String;)Ljava/lang/Object;", true),
    json_default_decode_string => ("Lkotlinx/serialization/json/Json$Default;", "decodeFromString",
        "(Lkotlinx/serialization/DeserializationStrategy;Ljava/lang/String;)Ljava/lang/Object;", true),
    json_decode_okio => ("Lkotlinx/serialization/json/okio/OkioStreamsKt;", "decodeFromBufferedSource",
        "(Lkotlinx/serialization/json/Json;Lkotlinx/serialization/DeserializationStrategy;Lokio/BufferedSource;)Ljava/lang/Object;", false),
    json_decode_bytes => ("Lkotlinx/serialization/BinaryFormat;", "decodeFromByteArray",
        "(Lkotlinx/serialization/DeserializationStrategy;[B)Ljava/lang/Object;", true),
    json_decode_stream => ("Lkotlinx/serialization/json/JvmStreamsKt;", "decodeFromStream",
        "(Lkotlinx/serialization/json/Json;Lkotlinx/serialization/DeserializationStrategy;Ljava/io/InputStream;)Ljava/lang/Object;", false),
    json_decode_element => ("Lkotlinx/serialization/json/Json;", "decodeFromJsonElement",
        "(Lkotlinx/serialization/DeserializationStrategy;Lkotlinx/serialization/json/JsonElement;)Ljava/lang/Object;", true),
}

fn leak(text: &str) -> &'static str {
    // Bounded: a fixed list of method names and signatures, once per process.
    static NAMES: std::sync::OnceLock<
        std::sync::Mutex<std::collections::HashMap<String, &'static str>>,
    > = std::sync::OnceLock::new();
    let mut names = NAMES.get_or_init(Default::default).lock().unwrap();
    if let Some(value) = names.get(text) {
        return value;
    }
    let value: &'static str = Box::leak(text.to_owned().into_boxed_str());
    names.insert(text.to_owned(), value);
    value
}

#[cfg(test)]
mod tests {
    #[test]
    fn random_long_ranges_stay_in_bounds() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let random = vm
            .alloc_native("Lkotlin/random/Random$Default;", Native::Opaque)
            .unwrap();
        for _ in 0..50 {
            let value = vm
                .invoke_virtual_args(
                    random,
                    "nextLong",
                    "(JJ)J",
                    vec![JValue::Long(-5), JValue::Long(7)],
                )
                .unwrap()
                .as_long();
            assert!((-5..7).contains(&value), "{value}");
            let value = vm
                .invoke_virtual_args(random, "nextLong", "(J)J", vec![JValue::Long(3)])
                .unwrap()
                .as_long();
            assert!((0..3).contains(&value), "{value}");
        }
        let wide = vm
            .invoke_virtual_args(
                random,
                "nextLong",
                "(JJ)J",
                vec![JValue::Long(i64::MIN), JValue::Long(i64::MAX)],
            )
            .unwrap()
            .as_long();
        assert!(wide < i64::MAX);
        assert!(vm
            .invoke_virtual_args(
                random,
                "nextLong",
                "(JJ)J",
                vec![JValue::Long(4), JValue::Long(4)]
            )
            .is_err());
    }
    use super::*;

    #[test]
    fn properties_remove_pairs_only_when_the_value_matches() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        super::super::keiyoushi_runtime_compat::install(&mut vm).unwrap();
        let map = properties(&mut vm, &[]).unwrap();
        let key = vm.alloc_string("k");
        let value = vm.alloc_string("v");
        let other = vm.alloc_string("w");
        vm.arena.objects[map.as_obj() as usize].native = Some(Native::Map(vec![(key, value)]));
        let lookup = vm.alloc_string("k");
        assert_eq!(
            remove_pair(&mut vm, &[map, lookup, other]).unwrap(),
            JValue::Int(0)
        );
        assert_eq!(
            remove_pair(&mut vm, &[map, lookup, value]).unwrap(),
            JValue::Int(1)
        );
        assert!(matches!(vm.payload_of(map), Some(Native::Map(entries)) if entries.is_empty()));
    }

    #[test]
    fn compare_values_puts_null_first_and_a_null_receiver_throws() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let key = (
            vm.intern("Lkotlin/comparisons/ComparisonsKt;"),
            vm.intern("compareValues"),
            vm.intern("(Ljava/lang/Comparable;Ljava/lang/Comparable;)I"),
        );
        let compare = *vm.natives.get(&key).unwrap();
        let a = vm.alloc_string("a");
        let b = vm.alloc_string("b");
        for (left, right, sign) in [
            (JValue::Null, JValue::Null, 0),
            (JValue::Null, a, -1),
            (a, JValue::Null, 1),
            (a, b, -1),
            (b, a, 1),
        ] {
            let JValue::Int(order) = compare(&mut vm, &[left, right]).unwrap() else {
                panic!("compareValues returned a non-int");
            };
            assert_eq!(order.signum(), sign);
        }
        // A virtual call on null is a Java NullPointerException, not a
        // host panic or an aborted run.
        assert!(matches!(
            vm.invoke_virtual(JValue::Null, "toString", "()Ljava/lang/String;"),
            Err(JvmError::Uncaught(_))
        ));
    }

    #[test]
    fn protocols_resolve_by_name() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let name = vm.alloc_string("h2");
        let protocol = protocol_get(&mut vm, &[name]).unwrap();
        let text = protocol_name(&mut vm, &[protocol]).unwrap();
        assert_eq!(vm.str_of_jvalue(text).as_deref(), Some("h2"));
    }

    #[test]
    fn non_json_bodies_throw_a_serialization_exception() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let key = (
            vm.intern("Lkotlinx/serialization/json/Json;"),
            vm.intern("decodeFromString"),
            vm.intern("(Lkotlinx/serialization/DeserializationStrategy;Ljava/lang/String;)Ljava/lang/Object;"),
        );
        let decode = vm.natives.get(&key).copied().expect("decoder registered");
        let json = vm
            .ensure_class_by_desc("Lkotlinx/serialization/json/Json$Default;")
            .unwrap();
        let json = JValue::Obj(vm.alloc_instance(json).unwrap());
        let body = vm.alloc_string("<!DOCTYPE html><html>Just a moment...</html>");
        let Err(NatErr::Throw(thrown)) = decode(&mut vm, &[json, JValue::Null, body]) else {
            panic!("expected a thrown exception");
        };
        let class = vm.arena.objects[thrown as usize].class;
        assert_eq!(
            vm.class_desc_str(class),
            "kotlinx.serialization.SerializationException"
        );
        // Installing again (a second source in the same VM) keeps the guard.
        install(&mut vm).unwrap();
        let decode = vm.natives.get(&key).copied().unwrap();
        assert!(matches!(
            decode(&mut vm, &[json, JValue::Null, body]),
            Err(NatErr::Throw(_))
        ));
    }
}
