//! OkHttp's rooted Headers companion and bounded immutable factories.
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, IterKind, Native},
    NatErr, NativeEntry, Vm,
};
use dexvm::JValue;
type R = Result<JValue, NatErr>;
static ORIGINAL_PROPERTIES: std::sync::OnceLock<[dexvm::vm::NativeFn; 2]> =
    std::sync::OnceLock::new();
fn property(vm: &mut Vm, args: &[JValue]) -> R {
    if vm.str_of_jvalue(args[0]).as_deref() == Some("http.agent") {
        if vm.budget <= 0 {
            return Err(NatErr::Fatal(JvmError::BudgetExceeded));
        }
        vm.budget -= 1;
        let field = dexvm::vm::FieldRef {
            class_desc: vm.intern("Ljava/lang/System;"),
            name: vm.intern("$acHttpAgent"),
            ty: vm.intern("Ljava/lang/String;"),
        };
        return vm.static_field_get(field).map_err(|e| match e {
            JvmError::Uncaught(o) => NatErr::Throw(o),
            e => NatErr::Fatal(e),
        });
    }
    ORIGINAL_PROPERTIES.get().ok_or_else(|| {
        NatErr::Fatal(JvmError::Resolution(
            "Missing virtual property helper".into(),
        ))
    })?[args.len() - 1](vm, args)
}
fn string(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    vm.str_of_jvalue(value)
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))
}
fn headers(vm: &mut Vm, pairs: Vec<(JValue, JValue)>) -> R {
    if pairs.len() > 4096 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    let mut values = Vec::with_capacity(pairs.len());
    let mut total = 0_usize;
    for (name, value) in pairs {
        let name = string(vm, name)?.trim().to_owned();
        let value = string(vm, value)?.trim().to_owned();
        if name.is_empty()
            || !name.bytes().all(|b| b > 32 && b < 127)
            || !value.bytes().all(|b| b == b'\t' || (32..127).contains(&b))
        {
            return Err(NatErr::Throw(vm.err_iae("Invalid HTTP header")));
        }
        total = total.saturating_add(name.len()).saturating_add(value.len());
        if total > 256_000 || vm.budget <= total as i64 {
            return Err(NatErr::Fatal(JvmError::BudgetExceeded));
        }
        values.push((name, value));
    }
    if vm.budget <= 0 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= total as i64 + 1;
    vm.alloc_native("Lokhttp3/Headers;", Native::Headers(values))
        .map_err(NatErr::Fatal)
}
fn array(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Array(ArrayData::Obj(values))) = vm.payload_of(args[1]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    if values.len() % 2 != 0 {
        return Err(NatErr::Throw(
            vm.err_iae("Expected alternating header names and values"),
        ));
    }
    headers(
        vm,
        values
            .as_chunks::<2>()
            .0
            .iter()
            .map(|v| (v[0], v[1]))
            .collect(),
    )
}
fn map(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Map(values)) = vm.payload_of(args[1]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    headers(vm, values)
}
fn static_array(vm: &mut Vm, args: &[JValue]) -> R {
    array(vm, &[JValue::Null, args[0]])
}
fn static_map(vm: &mut Vm, args: &[JValue]) -> R {
    map(vm, &[JValue::Null, args[0]])
}
/// `Headers.Builder.get(name)`: the last value added for a name, case-insensitively.
fn builder_get(vm: &mut Vm, args: &[JValue]) -> R {
    let name = string(vm, args[1])?;
    let value = match vm.payload_of(args[0]) {
        Some(Native::Headers(pairs)) => pairs
            .iter()
            .rev()
            .find(|(key, _)| key.eq_ignore_ascii_case(&name))
            .map(|(_, v)| v.clone()),
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    match value {
        Some(value) => Ok(vm.alloc_string(&value)),
        None => Ok(JValue::Null),
    }
}
/// `Headers.values(name)`: every value for a name, case-insensitively, in order.
fn header_values(vm: &mut Vm, args: &[JValue]) -> R {
    let name = string(vm, args[1])?;
    let matching: Vec<String> = match vm.payload_of(args[0]) {
        Some(Native::Headers(pairs)) => pairs
            .into_iter()
            .filter(|(key, _)| key.eq_ignore_ascii_case(&name))
            .map(|(_, value)| value)
            .collect(),
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    let values = matching.iter().map(|v| vm.alloc_string(v)).collect();
    vm.alloc_native("Ljava/util/ArrayList;", Native::List(values))
        .map_err(NatErr::Fatal)
}
/// OkHttp's `toHttpDateOrNull`: the HTTP date form, then the older forms
/// websites still send (RFC 850, asctime, dashes). Milliseconds since 1970.
fn http_date(text: &str) -> Option<i64> {
    use chrono::NaiveDateTime;
    let text = text.trim();
    let bare = ["GMT", "UTC"]
        .iter()
        .find_map(|zone| text.strip_suffix(zone))
        .unwrap_or(text)
        .trim_end();
    // The weekday repeats the date and some websites get it wrong.
    let undated = bare.split_once(',').map_or(bare, |(_, rest)| rest).trim();
    let (undated, asctime) = match bare.split_once(' ') {
        Some((day, rest)) if !bare.contains(',') && day.len() == 3 => (rest.trim(), true),
        _ => (undated, false),
    };
    let formats: &[&str] = if asctime {
        &["%b %e %H:%M:%S %Y"]
    } else {
        // A two-digit year first: `%Y` would read `94` as the year 94.
        &[
            "%d-%b-%y %H:%M:%S",
            "%d %b %Y %H:%M:%S",
            "%d-%b-%Y %H:%M:%S",
        ]
    };
    formats
        .iter()
        .find_map(|format| NaiveDateTime::parse_from_str(undated, format).ok())
        .map(|value| value.and_utc().timestamp_millis())
        .or_else(|| {
            chrono::DateTime::parse_from_rfc2822(text)
                .ok()
                .map(|value| value.timestamp_millis())
        })
}
/// The last value of a header read as a date, as OkHttp's `Headers.get` does.
fn dated(vm: &mut Vm, args: &[JValue]) -> Result<Option<i64>, NatErr> {
    let name = string(vm, args[1])?;
    match vm.payload_of(args[0]) {
        Some(Native::Headers(pairs)) => Ok(pairs
            .iter()
            .rev()
            .find(|(key, _)| key.eq_ignore_ascii_case(&name))
            .and_then(|(_, value)| http_date(value))),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
/// `Headers.getDate(name)`: null when the header is missing or no date.
fn header_date(vm: &mut Vm, args: &[JValue]) -> R {
    match dated(vm, args)? {
        Some(millis) => vm
            .alloc_native("Ljava/util/Date;", Native::Date(millis))
            .map_err(NatErr::Fatal),
        None => Ok(JValue::Null),
    }
}
/// `Headers.getInstant(name)`, the same for java.time.
fn header_instant(vm: &mut Vm, args: &[JValue]) -> R {
    match dated(vm, args)? {
        Some(millis) => vm
            .invoke_static(
                "Ljava/time/Instant;",
                "ofEpochMilli",
                "(J)Ljava/time/Instant;",
                vec![JValue::Long(millis)],
            )
            .map_err(|e| match e {
                JvmError::Uncaught(o) => NatErr::Throw(o),
                e => NatErr::Fatal(e),
            }),
        None => Ok(JValue::Null),
    }
}
/// Client timeouts and pings are owned by the host's URLSession; builders keep chaining.
fn builder_self(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(args[0])
}
/// `HttpSource.headersBuilder()`: a builder holding the host's User-Agent.
fn default_headers(vm: &mut Vm, _args: &[JValue]) -> Result<JValue, NatErr> {
    let agent = host_agent(vm).unwrap_or_else(|| "Mozilla/5.0".to_string());
    vm.alloc_native(
        "Lokhttp3/Headers$Builder;",
        Native::Headers(vec![("User-Agent".to_string(), agent)]),
    )
    .map_err(NatErr::Fatal)
}

fn host_agent(vm: &mut Vm) -> Option<String> {
    let class = vm.ensure_class_by_desc("Ljava/lang/System;").ok()?;
    let key = (vm.intern("$acHttpAgent"), vm.intern("Ljava/lang/String;"));
    let (_, offset) = *vm.classes[class as usize].static_fields.get(&key)?;
    let value = vm.classes[class as usize].statics[offset as usize];
    vm.str_of_jvalue(value)
}

/// OkHttp's `Headers` is an `Iterable<Pair<String, String>>`, so
/// `headers.toMap()` and `for ((name, value) in headers)` see name/value pairs.
fn pairs_iterator(vm: &mut Vm, args: &[JValue]) -> R {
    let headers = match vm.payload_of(args[0]) {
        Some(Native::Headers(headers)) => headers,
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    let mut pairs = Vec::with_capacity(headers.len());
    for (name, value) in headers {
        let (name, value) = (vm.alloc_string(&name), vm.alloc_string(&value));
        pairs.push(
            vm.alloc_native("Lkotlin/Pair;", Native::Pair(name, value))
                .map_err(NatErr::Fatal)?,
        );
    }
    let list = vm
        .alloc_native("Ljava/util/ArrayList;", Native::List(pairs))
        .map_err(NatErr::Fatal)?;
    vm.alloc_native(
        "Ljava/util/Iterator;",
        Native::Iter(IterKind::List {
            list: list.as_obj(),
            idx: 0,
        }),
    )
    .map_err(NatErr::Fatal)
}
pub(super) fn install(vm: &mut Vm, user_agent: &str) -> Result<(), JvmError> {
    let headers = vm.ensure_class_by_desc("Lokhttp3/Headers;")?;
    let iterable = vm.ensure_class_by_desc("Ljava/lang/Iterable;")?;
    if !vm.classes[headers as usize].interfaces.contains(&iterable) {
        vm.classes[headers as usize].interfaces.push(iterable);
    }
    vm.register_native(NativeEntry {
        class: "Lokhttp3/Headers;",
        name: "iterator",
        sig: "()Ljava/util/Iterator;",
        instance: true,
        f: pairs_iterator,
    })?;
    vm.register_native(NativeEntry {
        class: "Lokhttp3/Headers;",
        name: "values",
        sig: "(Ljava/lang/String;)Ljava/util/List;",
        instance: true,
        f: header_values,
    })?;
    for (name, sig, f) in [
        (
            "getDate",
            "(Ljava/lang/String;)Ljava/util/Date;",
            header_date as dexvm::vm::NativeFn,
        ),
        (
            "getInstant",
            "(Ljava/lang/String;)Ljava/time/Instant;",
            header_instant,
        ),
    ] {
        vm.register_native(NativeEntry {
            class: "Lokhttp3/Headers;",
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    vm.register_native(NativeEntry {
        class: "Lokhttp3/Headers$Builder;",
        name: "get",
        sig: "(Ljava/lang/String;)Ljava/lang/String;",
        instance: true,
        f: builder_get,
    })?;
    for (name, sig) in [
        (
            "callTimeout",
            "(JLjava/util/concurrent/TimeUnit;)Lokhttp3/OkHttpClient$Builder;",
        ),
        (
            "connectTimeout",
            "(JLjava/util/concurrent/TimeUnit;)Lokhttp3/OkHttpClient$Builder;",
        ),
        (
            "readTimeout",
            "(JLjava/util/concurrent/TimeUnit;)Lokhttp3/OkHttpClient$Builder;",
        ),
        (
            "writeTimeout",
            "(JLjava/util/concurrent/TimeUnit;)Lokhttp3/OkHttpClient$Builder;",
        ),
        (
            "pingInterval",
            "(JLjava/util/concurrent/TimeUnit;)Lokhttp3/OkHttpClient$Builder;",
        ),
        ("pingInterval-LRDsOJo", "(J)Lokhttp3/OkHttpClient$Builder;"),
    ] {
        vm.register_native(NativeEntry {
            class: "Lokhttp3/OkHttpClient$Builder;",
            name,
            sig,
            instance: true,
            f: builder_self,
        })?;
    }
    // Default DNS is a configuration token. Swift still resolves and connects.
    super::kotlin_type_compat::marker(vm, "Lokhttp3/Dns;");
    let dns = vm.alloc_native("Lokhttp3/Dns;", Native::Opaque)?;
    super::multipart_compat::static_value(vm, "Lokhttp3/Dns;", "SYSTEM", "Lokhttp3/Dns;", dns)?;
    if user_agent.is_empty()
        || user_agent.len() > 2048
        || !user_agent.bytes().all(|b| (32..127).contains(&b))
    {
        return Err(JvmError::Resolution("Invalid host HTTP user agent".into()));
    }
    let signatures = [
        "(Ljava/lang/String;)Ljava/lang/String;",
        "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
    ];
    if ORIGINAL_PROPERTIES.get().is_none() {
        let mut functions = vec![];
        for sig in signatures {
            let key = (
                vm.intern("Ljava/lang/System;"),
                vm.intern("getProperty"),
                vm.intern(sig),
            );
            functions.push(
                *vm.natives.get(&key).ok_or_else(|| {
                    JvmError::Resolution("Missing virtual property helper".into())
                })?,
            );
        }
        let _ = ORIGINAL_PROPERTIES.set(
            functions
                .try_into()
                .map_err(|_| JvmError::Resolution("Invalid property helper table".into()))?,
        );
    }
    // Tachiyomi's HttpSource.headersBuilder() starts with the app's
    // User-Agent; sources copy it into WebViews and signed requests.
    vm.register_native(NativeEntry {
        class: "Leu/kanade/tachiyomi/source/online/HttpSource;",
        name: "headersBuilder",
        sig: "()Lokhttp3/Headers$Builder;",
        instance: true,
        f: default_headers,
    })?;
    let agent = vm.alloc_string(user_agent);
    super::multipart_compat::static_value(
        vm,
        "Ljava/lang/System;",
        "$acHttpAgent",
        "Ljava/lang/String;",
        agent,
    )?;
    for sig in signatures {
        vm.register_native(NativeEntry {
            class: "Ljava/lang/System;",
            name: "getProperty",
            sig,
            instance: false,
            f: property,
        })?;
    }
    let companion = vm.alloc_native("Lokhttp3/Headers$Companion;", Native::Opaque)?;
    super::multipart_compat::static_value(
        vm,
        "Lokhttp3/Headers;",
        "Companion",
        "Lokhttp3/Headers$Companion;",
        companion,
    )?;
    for (sig, f, sf) in [
        (
            "([Ljava/lang/String;)Lokhttp3/Headers;",
            array as dexvm::vm::NativeFn,
            static_array as dexvm::vm::NativeFn,
        ),
        ("(Ljava/util/Map;)Lokhttp3/Headers;", map, static_map),
    ] {
        vm.register_native(NativeEntry {
            class: "Lokhttp3/Headers$Companion;",
            name: "of",
            sig,
            instance: true,
            f,
        })?;
        vm.register_native(NativeEntry {
            class: "Lokhttp3/Headers;",
            name: "of",
            sig,
            instance: false,
            f: sf,
        })?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn header_values_collect_every_match_in_order() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm, "Owned runtime").unwrap();
        let headers = vm
            .alloc_native(
                "Lokhttp3/Headers;",
                Native::Headers(vec![
                    ("Set-Cookie".into(), "a=1".into()),
                    ("X-Owned".into(), "1".into()),
                    ("set-cookie".into(), "b=2".into()),
                ]),
            )
            .unwrap();
        let name = vm.alloc_string("SET-COOKIE");
        let list = header_values(&mut vm, &[headers, name]).unwrap();
        let Some(Native::List(items)) = vm.payload_of(list) else {
            panic!("Expected a list")
        };
        let items: Vec<_> = items
            .iter()
            .map(|v| vm.str_of_jvalue(*v).unwrap())
            .collect();
        assert_eq!(items, ["a=1", "b=2"]);
    }
    #[test]
    fn http_dates_read_every_form_websites_send() {
        // RFC 9110's own example, in its three forms, and Netscape's dashes.
        for text in [
            "Sun, 06 Nov 1994 08:49:37 GMT",
            "Sunday, 06-Nov-94 08:49:37 GMT",
            "Sun Nov  6 08:49:37 1994",
            "Sun, 06-Nov-1994 08:49:37 GMT",
            "Sun, 06 Nov 1994 09:49:37 +0100",
        ] {
            assert_eq!(http_date(text), Some(784_111_777_000), "{text}");
        }
        for text in ["", "0", "-1", "soon", "Sun, 99 Nov 1994 08:49:37 GMT"] {
            assert_eq!(http_date(text), None, "{text}");
        }
    }
    #[test]
    fn get_date_answers_a_date_or_null() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm, "Owned runtime").unwrap();
        let headers = vm
            .alloc_native(
                "Lokhttp3/Headers;",
                Native::Headers(vec![
                    ("Date".into(), "Sun, 06 Nov 1994 08:49:37 GMT".into()),
                    ("Expires".into(), "0".into()),
                ]),
            )
            .unwrap();
        for (name, expected) in [("date", true), ("Expires", false), ("Age", false)] {
            let key = vm.alloc_string(name);
            let date = vm
                .invoke_virtual_args(
                    headers,
                    "getDate",
                    "(Ljava/lang/String;)Ljava/util/Date;",
                    vec![key],
                )
                .unwrap();
            assert_eq!(
                matches!(vm.payload_of(date), Some(Native::Date(784_111_777_000))),
                expected,
                "{name}"
            );
            assert_eq!(date == JValue::Null, !expected, "{name}");
        }
    }
    #[test]
    fn headers_iterate_as_name_value_pairs() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm, "Owned runtime").unwrap();
        let headers = vm
            .alloc_native(
                "Lokhttp3/Headers;",
                Native::Headers(vec![
                    ("Referer".into(), "https://owned.example/".into()),
                    ("X-Owned".into(), "1".into()),
                ]),
            )
            .unwrap();
        let map = vm
            .invoke_static(
                "Lkotlin/collections/MapsKt;",
                "toMap",
                "(Ljava/lang/Iterable;)Ljava/util/Map;",
                vec![headers],
            )
            .unwrap();
        let Some(Native::Map(entries)) = vm.payload_of(map) else {
            panic!("Expected a map");
        };
        let entries: Vec<(String, String)> = entries
            .iter()
            .map(|(k, v)| (vm.str_of_jvalue(*k).unwrap(), vm.str_of_jvalue(*v).unwrap()))
            .collect();
        assert_eq!(
            entries,
            [
                ("Referer".to_owned(), "https://owned.example/".to_owned()),
                ("X-Owned".to_owned(), "1".to_owned())
            ]
        );
    }
    #[test]
    fn header_factories_keep_order_duplicates_gc_roots_and_validation() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm, "Owned runtime").unwrap();
        let field = dexvm::vm::FieldRef {
            class_desc: vm.intern("Lokhttp3/Headers;"),
            name: vm.intern("Companion"),
            ty: vm.intern("Lokhttp3/Headers$Companion;"),
        };
        let companion = vm.static_field_get(field).unwrap();
        vm.gc(&[]);
        assert_eq!(vm.static_field_get(field).unwrap(), companion);
        let key = vm.alloc_string("http.agent");
        let agent = property(&mut vm, &[key]).unwrap();
        assert_eq!(vm.str_of_jvalue(agent).as_deref(), Some("Owned runtime"));
        let key = vm.alloc_string("unavailable.private.property");
        let fallback = vm.alloc_string("owned fallback");
        assert_eq!(property(&mut vm, &[key, fallback]).unwrap(), fallback);
        assert_eq!(property(&mut vm, &[key]).unwrap(), JValue::Null);
        let values = ["X-Owned", "one", "X-Owned", "two"]
            .map(|s| vm.alloc_string(s))
            .to_vec();
        let input = vm
            .alloc_native("[Ljava/lang/String;", Native::Array(ArrayData::Obj(values)))
            .unwrap();
        let result = array(&mut vm, &[companion, input]).unwrap();
        assert!(
            matches!(vm.payload_of(result),Some(Native::Headers(v)) if v==vec![("X-Owned".into(),"one".into()),("X-Owned".into(),"two".into())])
        );
        let name = vm.alloc_string(" X-Owned ");
        let value = vm.alloc_string(" value ");
        let source = vm
            .alloc_native(
                "Ljava/util/LinkedHashMap;",
                Native::Map(vec![(name, value)]),
            )
            .unwrap();
        let result = map(&mut vm, &[companion, source]).unwrap();
        assert!(
            matches!(vm.payload_of(result),Some(Native::Headers(v)) if v==vec![("X-Owned".into(),"value".into())])
        );
        for strings in [
            vec!["odd"],
            vec!["Bad name", "value"],
            vec!["X-Owned", "value\r\ninjected"],
            vec!["X-Owned", "café"],
        ] {
            let values = strings.iter().map(|s| vm.alloc_string(s)).collect();
            let values = vm
                .alloc_native("[Ljava/lang/String;", Native::Array(ArrayData::Obj(values)))
                .unwrap();
            assert!(matches!(
                array(&mut vm, &[companion, values]),
                Err(NatErr::Throw(_))
            ));
        }
        vm.budget = 0;
        assert!(matches!(
            array(&mut vm, &[companion, input]),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
    }
    #[test]
    fn header_builder_get_returns_last_value_case_insensitively() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm, "Owned runtime").unwrap();
        let builder = vm
            .alloc_native(
                "Lokhttp3/Headers$Builder;",
                Native::Headers(vec![
                    ("Referer".into(), "a".into()),
                    ("referer".into(), "b".into()),
                ]),
            )
            .unwrap();
        let name = vm.alloc_string("REFERER");
        let value = builder_get(&mut vm, &[builder, name]).unwrap();
        assert_eq!(vm.str_of_jvalue(value).as_deref(), Some("b"));
        let missing = vm.alloc_string("Cookie");
        assert_eq!(
            builder_get(&mut vm, &[builder, missing]).unwrap(),
            JValue::Null
        );
        assert_eq!(
            builder_self(&mut vm, &[builder, JValue::Long(5), JValue::Null]).unwrap(),
            builder
        );
    }
}
