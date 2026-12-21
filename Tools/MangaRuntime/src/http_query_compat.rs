//! OkHttp query components are data, not preassembled URL delimiters. A bare
//! builder retains empty scheme/authority components until they are supplied.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::Native;
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;
type R = Result<JValue, NatErr>;
fn url_equals(vm: &mut Vm, args: &[JValue]) -> R {
    if !vm.object_class(args[1]).is_some_and(|class| {
        vm.str_of(vm.classes[class as usize].descriptor) == "Lokhttp3/HttpUrl;"
    }) {
        return Ok(JValue::Int(0));
    }
    let equal = matches!((vm.payload_of(args[0]),vm.payload_of(args[1])),
        (Some(Native::HttpUrl(a)),Some(Native::HttpUrl(b))) if a==b);
    Ok(JValue::Int(i32::from(equal)))
}
fn url_hash(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::HttpUrl(url)) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    Ok(JValue::Int(url.encode_utf16().fold(0i32, |h, c| {
        h.wrapping_mul(31).wrapping_add(i32::from(c))
    })))
}

fn builder_init(vm: &mut Vm, args: &[JValue]) -> R {
    // The core mutators operate on serialized components. Both required
    // components are empty here; build must never expose this as an HttpUrl.
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::HttpUrl(":///".into()));
    Ok(JValue::Null)
}
fn builder_build(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::HttpUrl(url)) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let Some((scheme, rest)) = url.split_once("://") else {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IllegalStateException;",
            "scheme == null",
        )));
    };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or_default();
    if !matches!(scheme, "http" | "https") || authority.is_empty() || authority.starts_with(':') {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IllegalStateException;",
            "Missing URL scheme or host",
        )));
    }
    vm.alloc_native("Lokhttp3/HttpUrl;", Native::HttpUrl(url))
        .map_err(NatErr::Fatal)
}
fn builder_string(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::HttpUrl(url)) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    Ok(vm.alloc_string(url.strip_prefix(':').unwrap_or(&url)))
}

fn invalid(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/lang/IllegalArgumentException;", "Invalid URL query"))
}
fn encode(text: &str, encoded: bool) -> String {
    use std::fmt::Write;
    let mut result = String::new();
    for b in text.bytes() {
        if b.is_ascii_alphanumeric()
            || b"-._~".contains(&b)
            || (encoded && b"%+[]!$(),/:;?@".contains(&b))
        {
            result.push(char::from(b));
        } else {
            write!(result, "%{b:02X}").expect("String writes cannot fail");
        }
    }
    result
}
pub(super) fn decode(text: &str) -> String {
    let mut result = Vec::new();
    let bytes = text.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let (Some(a), Some(b)) = (
                (bytes[i + 1] as char).to_digit(16),
                (bytes[i + 2] as char).to_digit(16),
            ) {
                result.push((a * 16 + b) as u8);
                i += 3;
                continue;
            }
        }
        result.push(if bytes[i] == b'+' { b' ' } else { bytes[i] });
        i += 1;
    }
    String::from_utf8_lossy(&result).into_owned()
}
fn query(url: &str) -> impl Iterator<Item = (&str, Option<&str>)> {
    url.split('#')
        .next()
        .unwrap_or("")
        .split_once('?')
        .map(|(_, q)| q)
        .into_iter()
        .flat_map(|q| q.split('&'))
        .map(|q| {
            q.split_once('=')
                .map(|(k, v)| (k, Some(v)))
                .unwrap_or((q, None))
        })
}
fn change(vm: &mut Vm, args: &[JValue], encoded: bool, replace: bool, remove: bool) -> R {
    let name = vm.str_of_jvalue(args[1]).ok_or_else(|| invalid(vm))?;
    let value = if remove || args[2].is_null_ref() {
        None
    } else {
        Some(vm.str_of_jvalue(args[2]).ok_or_else(|| invalid(vm))?)
    };
    let Some(Native::HttpUrl(old)) = vm.payload_of(args[0]) else {
        return Err(invalid(vm));
    };
    let (without_fragment, fragment) = old
        .split_once('#')
        .map(|(a, b)| (a, Some(b)))
        .unwrap_or((&old, None));
    let base = without_fragment.split('?').next().unwrap_or("");
    let matching = if encoded { decode(&name) } else { name.clone() };
    let mut pairs: Vec<String> = query(&old)
        .filter(|(k, _)| !replace || decode(k) != matching)
        .map(|(k, v)| v.map(|v| format!("{k}={v}")).unwrap_or(k.into()))
        .collect();
    if !remove {
        let key = encode(&name, encoded);
        pairs.push(
            value
                .map(|v| format!("{key}={}", encode(&v, encoded)))
                .unwrap_or(key),
        );
    }
    let mut url = base.to_owned();
    if !pairs.is_empty() {
        url.push('?');
        url.push_str(&pairs.join("&"));
    }
    if let Some(fragment) = fragment {
        url.push('#');
        url.push_str(fragment);
    }
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::HttpUrl(url));
    Ok(args[0])
}
fn add(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, false, false, false)
}
fn add_encoded(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, true, false, false)
}
fn set(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, false, true, false)
}
fn set_encoded(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, true, true, false)
}
fn remove(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, &[args[0], args[1], JValue::Null], false, true, true)
}
fn remove_encoded(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, &[args[0], args[1], JValue::Null], true, true, true)
}
fn values(vm: &mut Vm, args: &[JValue]) -> Result<Vec<Option<String>>, NatErr> {
    let name = vm.str_of_jvalue(args[1]).ok_or_else(|| invalid(vm))?;
    let Some(Native::HttpUrl(url)) = vm.payload_of(args[0]) else {
        return Err(invalid(vm));
    };
    Ok(query(&url)
        .filter(|(k, _)| decode(k) == name)
        .map(|(_, v)| v.map(decode))
        .collect())
}
fn first(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(values(vm, args)?
        .into_iter()
        .next()
        .flatten()
        .map(|v| vm.alloc_string(&v))
        .unwrap_or(JValue::Null))
}
fn all(vm: &mut Vm, args: &[JValue]) -> R {
    let values = values(vm, args)?
        .into_iter()
        .map(|v| v.map(|v| vm.alloc_string(&v)).unwrap_or(JValue::Null))
        .collect();
    vm.alloc_native("Ljava/util/ArrayList;", Native::List(values))
        .map_err(NatErr::Fatal)
}
fn names(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::HttpUrl(url)) = vm.payload_of(args[0]) else {
        return Err(invalid(vm));
    };
    let mut names = Vec::<String>::new();
    for (name, _) in query(&url) {
        let name = decode(name);
        if !names.contains(&name) {
            names.push(name);
        }
    }
    let names = names.into_iter().map(|n| vm.alloc_string(&n)).collect();
    vm.alloc_native("Ljava/util/LinkedHashSet;", Native::Set(names))
        .map_err(NatErr::Fatal)
}
fn url_of(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    match vm.payload_of(value) {
        Some(Native::HttpUrl(url)) => Ok(url),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
/// `querySize()`: okhttp counts every `&`-separated entry, so "?" is one.
fn query_size(vm: &mut Vm, args: &[JValue]) -> R {
    let url = url_of(vm, args[0])?;
    Ok(JValue::Int(query(&url).count() as i32))
}
fn query_entry(vm: &mut Vm, args: &[JValue]) -> Result<(String, Option<String>), NatErr> {
    let url = url_of(vm, args[0])?;
    let index = args[1].as_int();
    usize::try_from(index)
        .ok()
        .and_then(|i| query(&url).nth(i))
        .map(|(k, v)| (decode(k), v.map(decode)))
        .ok_or_else(|| NatErr::Throw(vm.err_ioobe(index)))
}
fn query_name(vm: &mut Vm, args: &[JValue]) -> R {
    let (name, _) = query_entry(vm, args)?;
    Ok(vm.alloc_string(&name))
}
fn query_value(vm: &mut Vm, args: &[JValue]) -> R {
    let (_, value) = query_entry(vm, args)?;
    Ok(value.map_or(JValue::Null, |v| vm.alloc_string(&v)))
}
/// The authority's byte range: after "://", up to the path, query or fragment.
fn authority_range(url: &str) -> Option<(usize, usize)> {
    let start = url.find("://")? + 3;
    let end = url[start..]
        .find(['/', '?', '#'])
        .map_or(url.len(), |i| start + i);
    Some((start, end))
}
/// The encoded username and password in the authority, empty when absent.
fn userinfo(url: &str) -> (String, String) {
    let Some((start, end)) = authority_range(url) else {
        return Default::default();
    };
    let Some((info, _)) = url[start..end].rsplit_once('@') else {
        return Default::default();
    };
    let (user, pass) = info.split_once(':').unwrap_or((info, ""));
    (user.to_owned(), pass.to_owned())
}
/// okhttp leaves out the userinfo when both parts are empty, and the
/// colon when only the password is.
fn with_userinfo(url: &str, user: &str, pass: &str) -> String {
    let Some((start, end)) = authority_range(url) else {
        return url.to_owned();
    };
    let authority = &url[start..end];
    let host = authority.rsplit_once('@').map_or(authority, |(_, h)| h);
    let info = match (user.is_empty(), pass.is_empty()) {
        (true, true) => String::new(),
        (_, true) => format!("{user}@"),
        _ => format!("{user}:{pass}@"),
    };
    format!("{}{info}{host}{}", &url[..start], &url[end..])
}
/// Percent-decoding without okhttp's query rule that "+" is a space.
fn decode_component(text: &str) -> String {
    decode(&text.replace('+', "%2B"))
}
fn set_userinfo(vm: &mut Vm, args: &[JValue], password: bool, encoded: bool) -> R {
    let Some(text) = vm.str_of_jvalue(args[1]) else {
        return Err(NatErr::Throw(vm.err_npe_msg(if password {
            "password == null"
        } else {
            "username == null"
        })));
    };
    let url = url_of(vm, args[0])?;
    let value = if encoded { text } else { encode(&text, false) };
    let (user, pass) = userinfo(&url);
    let url = if password {
        with_userinfo(&url, &user, &value)
    } else {
        with_userinfo(&url, &value, &pass)
    };
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::HttpUrl(url));
    Ok(args[0])
}
fn builder_username(vm: &mut Vm, args: &[JValue]) -> R {
    set_userinfo(vm, args, false, false)
}
fn builder_encoded_username(vm: &mut Vm, args: &[JValue]) -> R {
    set_userinfo(vm, args, false, true)
}
fn builder_password(vm: &mut Vm, args: &[JValue]) -> R {
    set_userinfo(vm, args, true, false)
}
fn builder_encoded_password(vm: &mut Vm, args: &[JValue]) -> R {
    set_userinfo(vm, args, true, true)
}
fn get_userinfo(vm: &mut Vm, args: &[JValue], password: bool, encoded: bool) -> R {
    let url = url_of(vm, args[0])?;
    let (user, pass) = userinfo(&url);
    let value = if password { pass } else { user };
    let value = if encoded {
        value
    } else {
        decode_component(&value)
    };
    Ok(vm.alloc_string(&value))
}
fn url_username(vm: &mut Vm, args: &[JValue]) -> R {
    get_userinfo(vm, args, false, false)
}
fn url_encoded_username(vm: &mut Vm, args: &[JValue]) -> R {
    get_userinfo(vm, args, false, true)
}
fn url_password(vm: &mut Vm, args: &[JValue]) -> R {
    get_userinfo(vm, args, true, false)
}
fn url_encoded_password(vm: &mut Vm, args: &[JValue]) -> R {
    get_userinfo(vm, args, true, true)
}
/// `HttpUrl.fragment()` is the decoded fragment (encodedFragment keeps the
/// escapes). MangaMachina puts a page's overlay JSON there and read "%7B".
fn url_fragment(vm: &mut Vm, args: &[JValue]) -> R {
    let url = url_of(vm, args[0])?;
    Ok(match url.split_once('#') {
        Some((_, fragment)) => vm.alloc_string(&decode_component(fragment)),
        None => JValue::Null,
    })
}
/// `HttpUrl.encodedQuery` is `null` when the URL has no `?` at all and `""`
/// only for a bare `?`. MangaFire 1.6.44 signs `path + "?" + encodedQuery`
/// whenever it is non-null, so answering `""` for a query-less URL produced a
/// signature the site rejects.
fn url_encoded_query(vm: &mut Vm, args: &[JValue]) -> R {
    let url = url_of(vm, args[0])?;
    let before_fragment = url.split('#').next().unwrap_or_default();
    Ok(match before_fragment.split_once('?') {
        Some((_, query)) => vm.alloc_string(query),
        None => JValue::Null,
    })
}
/// `java.net.ProtocolException`, which okhttp-style redirect followers throw
/// after too many follow-ups (Comix's redirect interceptor).
fn protocol_exception_init(vm: &mut Vm, args: &[JValue]) -> R {
    let message = args.get(1).and_then(|value| vm.str_of_jvalue(*value));
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::Throwable {
        message,
        cause: JValue::Null,
    });
    Ok(JValue::Null)
}
pub fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // Indexed query access and URL credentials (Comix signs its API requests
    // from the indexed query and rebuilds its Referer without credentials).
    for (class, name, sig, f) in [
        (
            "Lokhttp3/HttpUrl;",
            "querySize",
            "()I",
            query_size as dexvm::vm::NativeFn,
        ),
        (
            "Lokhttp3/HttpUrl;",
            "queryParameterName",
            "(I)Ljava/lang/String;",
            query_name,
        ),
        (
            "Lokhttp3/HttpUrl;",
            "queryParameterValue",
            "(I)Ljava/lang/String;",
            query_value,
        ),
        (
            "Lokhttp3/HttpUrl;",
            "username",
            "()Ljava/lang/String;",
            url_username,
        ),
        (
            "Lokhttp3/HttpUrl;",
            "encodedUsername",
            "()Ljava/lang/String;",
            url_encoded_username,
        ),
        (
            "Lokhttp3/HttpUrl;",
            "password",
            "()Ljava/lang/String;",
            url_password,
        ),
        (
            "Lokhttp3/HttpUrl;",
            "encodedPassword",
            "()Ljava/lang/String;",
            url_encoded_password,
        ),
        (
            "Lokhttp3/HttpUrl;",
            "fragment",
            "()Ljava/lang/String;",
            url_fragment,
        ),
        (
            "Lokhttp3/HttpUrl;",
            "encodedQuery",
            "()Ljava/lang/String;",
            url_encoded_query,
        ),
        (
            "Lokhttp3/HttpUrl$Builder;",
            "username",
            "(Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
            builder_username,
        ),
        (
            "Lokhttp3/HttpUrl$Builder;",
            "encodedUsername",
            "(Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
            builder_encoded_username,
        ),
        (
            "Lokhttp3/HttpUrl$Builder;",
            "password",
            "(Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
            builder_password,
        ),
        (
            "Lokhttp3/HttpUrl$Builder;",
            "encodedPassword",
            "(Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
            builder_encoded_password,
        ),
        (
            "Ljava/net/ProtocolException;",
            "<init>",
            "()V",
            protocol_exception_init,
        ),
        (
            "Ljava/net/ProtocolException;",
            "<init>",
            "(Ljava/lang/String;)V",
            protocol_exception_init,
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
    let protocol = vm.ensure_class_by_desc("Ljava/net/ProtocolException;")?;
    vm.classes[protocol as usize].superclass =
        Some(vm.ensure_class_by_desc("Ljava/io/IOException;")?);
    for (name, sig, f) in [
        (
            "equals",
            "(Ljava/lang/Object;)Z",
            url_equals as dexvm::vm::NativeFn,
        ),
        ("hashCode", "()I", url_hash),
    ] {
        vm.register_native(NativeEntry {
            class: "Lokhttp3/HttpUrl;",
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    for (name, sig, f) in [
        ("<init>", "()V", builder_init as dexvm::vm::NativeFn),
        ("build", "()Lokhttp3/HttpUrl;", builder_build),
        ("toString", "()Ljava/lang/String;", builder_string),
    ] {
        vm.register_native(NativeEntry {
            class: "Lokhttp3/HttpUrl$Builder;",
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    for (name, f) in [
        ("addQueryParameter", add as dexvm::vm::NativeFn),
        ("addEncodedQueryParameter", add_encoded),
        ("setQueryParameter", set),
        ("setEncodedQueryParameter", set_encoded),
    ] {
        vm.register_native(NativeEntry {
            class: "Lokhttp3/HttpUrl$Builder;",
            name,
            sig: "(Ljava/lang/String;Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
            instance: true,
            f,
        })?;
    }
    for (name, f) in [
        ("removeAllQueryParameters", remove as dexvm::vm::NativeFn),
        ("removeAllEncodedQueryParameters", remove_encoded),
    ] {
        vm.register_native(NativeEntry {
            class: "Lokhttp3/HttpUrl$Builder;",
            name,
            sig: "(Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
            instance: true,
            f,
        })?;
    }
    for (name, sig, f) in [
        (
            "queryParameter",
            "(Ljava/lang/String;)Ljava/lang/String;",
            first as dexvm::vm::NativeFn,
        ),
        (
            "queryParameterValues",
            "(Ljava/lang/String;)Ljava/util/List;",
            all,
        ),
        ("queryParameterNames", "()Ljava/util/Set;", names),
    ] {
        vm.register_native(NativeEntry {
            class: "Lokhttp3/HttpUrl;",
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
    #[test]
    fn indexed_query_access_and_credentials_match_okhttp() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let url = vm
            .alloc_native(
                "Lokhttp3/HttpUrl;",
                Native::HttpUrl(
                    "https://u%40x:p@comix.to/api/v1/manga?page=2&a+b=c%20d&flag#top".into(),
                ),
            )
            .unwrap();
        let size = vm.invoke_virtual(url, "querySize", "()I").unwrap();
        assert_eq!(size, JValue::Int(3));
        let text = |vm: &mut Vm, name: &str, sig: &str, args: Vec<JValue>| {
            let value = vm.invoke_virtual_args(url, name, sig, args).unwrap();
            vm.str_of_jvalue(value)
        };
        assert_eq!(
            text(
                &mut vm,
                "queryParameterName",
                "(I)Ljava/lang/String;",
                vec![JValue::Int(1)]
            )
            .as_deref(),
            Some("a b")
        );
        assert_eq!(
            text(
                &mut vm,
                "queryParameterValue",
                "(I)Ljava/lang/String;",
                vec![JValue::Int(1)]
            )
            .as_deref(),
            Some("c d")
        );
        assert_eq!(
            text(
                &mut vm,
                "queryParameterValue",
                "(I)Ljava/lang/String;",
                vec![JValue::Int(2)]
            ),
            None
        );
        assert!(vm
            .invoke_virtual_args(
                url,
                "queryParameterName",
                "(I)Ljava/lang/String;",
                vec![JValue::Int(3)]
            )
            .is_err());
        assert_eq!(
            text(&mut vm, "username", "()Ljava/lang/String;", vec![]).as_deref(),
            Some("u@x")
        );
        assert_eq!(
            text(&mut vm, "encodedPassword", "()Ljava/lang/String;", vec![]).as_deref(),
            Some("p")
        );
        // MangaMachina's overlay JSON rides in the fragment, escaped.
        for (address, expected) in [
            (
                "https://m.com/i/a.webp#%7B%22w%22:1+2%7D",
                Some("{\"w\":1+2}"),
            ),
            ("https://m.com/i/a.webp#{\"w\":1}", Some("{\"w\":1}")),
            ("https://m.com/i/a.webp", None),
        ] {
            let url = vm
                .alloc_native("Lokhttp3/HttpUrl;", Native::HttpUrl(address.into()))
                .unwrap();
            let value = vm
                .invoke_virtual(url, "fragment", "()Ljava/lang/String;")
                .unwrap();
            assert_eq!(vm.str_of_jvalue(value).as_deref(), expected);
        }
        for (address, expected) in [("https://comix.to/", 0), ("https://comix.to/?", 1)] {
            let url = vm
                .alloc_native("Lokhttp3/HttpUrl;", Native::HttpUrl(address.into()))
                .unwrap();
            assert_eq!(
                vm.invoke_virtual(url, "querySize", "()I").unwrap(),
                JValue::Int(expected)
            );
        }
        // Comix's Referer: credentials cleared, then set again.
        let builder = vm
            .alloc_native(
                "Lokhttp3/HttpUrl$Builder;",
                Native::HttpUrl("https://u:p@comix.to/title/x?r=1#f".into()),
            )
            .unwrap();
        let empty = vm.alloc_string("");
        for name in ["username", "password"] {
            vm.invoke_virtual_args(
                builder,
                name,
                "(Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
                vec![empty],
            )
            .unwrap();
        }
        assert!(
            matches!(vm.payload_of(builder), Some(Native::HttpUrl(u)) if u == "https://comix.to/title/x?r=1#f")
        );
        let user = vm.alloc_string("a b");
        vm.invoke_virtual_args(
            builder,
            "username",
            "(Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
            vec![user],
        )
        .unwrap();
        assert!(
            matches!(vm.payload_of(builder), Some(Native::HttpUrl(u)) if u == "https://a%20b@comix.to/title/x?r=1#f")
        );
    }
    use super::*;
    #[test]
    fn encoded_query_is_null_without_a_question_mark() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        for (address, expected) in [
            ("https://owned.example/api/titles/ownedid", None),
            ("https://owned.example/api/titles/ownedid#part?not", None),
            ("https://owned.example/api/titles?", Some("")),
            (
                "https://owned.example/api/titles?a=b%20c&d#top",
                Some("a=b%20c&d"),
            ),
        ] {
            let url = vm
                .alloc_native("Lokhttp3/HttpUrl;", Native::HttpUrl(address.into()))
                .unwrap();
            let value = vm
                .invoke_virtual(url, "encodedQuery", "()Ljava/lang/String;")
                .unwrap();
            assert_eq!(vm.str_of_jvalue(value).as_deref(), expected, "{address}");
        }
    }
    #[test]
    fn separate_url_objects_compare_by_value_and_share_hashes() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let a = vm
            .alloc_native(
                "Lokhttp3/HttpUrl;",
                Native::HttpUrl("https://owned.example/story".into()),
            )
            .unwrap();
        let b = vm
            .alloc_native(
                "Lokhttp3/HttpUrl;",
                Native::HttpUrl("https://owned.example/story".into()),
            )
            .unwrap();
        let other = vm
            .alloc_native(
                "Lokhttp3/HttpUrl;",
                Native::HttpUrl("https://owned.example/other".into()),
            )
            .unwrap();
        let builder = vm
            .alloc_native(
                "Lokhttp3/HttpUrl$Builder;",
                Native::HttpUrl("https://owned.example/story".into()),
            )
            .unwrap();
        assert_eq!(
            vm.invoke_virtual_args(a, "equals", "(Ljava/lang/Object;)Z", vec![b])
                .unwrap()
                .as_int(),
            1
        );
        let ah = vm.invoke_virtual(a, "hashCode", "()I").unwrap();
        let bh = vm.invoke_virtual(b, "hashCode", "()I").unwrap();
        assert_eq!(ah.as_int(), bh.as_int());
        for value in [other, builder, JValue::Null] {
            assert_eq!(
                vm.invoke_virtual_args(a, "equals", "(Ljava/lang/Object;)Z", vec![value])
                    .unwrap()
                    .as_int(),
                0
            );
        }
    }
    #[test]
    fn fresh_builders_require_both_components_and_build_immutable_urls() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        for host_first in [false, true] {
            let class = vm
                .ensure_class_by_desc("Lokhttp3/HttpUrl$Builder;")
                .unwrap();
            let builder = JValue::Obj(vm.alloc_instance(class).unwrap());
            vm.invoke_virtual(builder, "<init>", "()V").unwrap();
            assert!(matches!(
                builder_build(&mut vm, &[builder]),
                Err(NatErr::Throw(_))
            ));
            let scheme = vm.alloc_string("https");
            let host = vm.alloc_string("owned.example");
            let steps = if host_first {
                [("host", host), ("scheme", scheme)]
            } else {
                [("scheme", scheme), ("host", host)]
            };
            for (i, (name, arg)) in steps.into_iter().enumerate() {
                vm.invoke_virtual_args(
                    builder,
                    name,
                    "(Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
                    vec![arg],
                )
                .unwrap();
                if i == 0 {
                    assert!(matches!(
                        builder_build(&mut vm, &[builder]),
                        Err(NatErr::Throw(_))
                    ));
                }
            }
            let snapshot = builder_build(&mut vm, &[builder]).unwrap();
            let key = vm.alloc_string("q");
            let value = vm.alloc_string("a&b");
            add(&mut vm, &[builder, key, value]).unwrap();
            assert!(
                matches!(vm.payload_of(snapshot), Some(Native::HttpUrl(url)) if url == "https://owned.example/")
            );
            let built = builder_build(&mut vm, &[builder]).unwrap();
            assert!(
                matches!(vm.payload_of(built), Some(Native::HttpUrl(url)) if url == "https://owned.example/?q=a%26b")
            );
        }
    }
    #[test]
    fn queries_round_trip_reserved_unicode_nullable_and_repeated_values() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let builder = vm
            .alloc_native(
                "Lokhttp3/HttpUrl$Builder;",
                Native::HttpUrl("https://owned.example/path#kept".into()),
            )
            .unwrap();
        let name = vm.alloc_string("filter[]");
        let value = vm.alloc_string("a&b=+ #日本");
        add(&mut vm, &[builder, name, value]).unwrap();
        let result = first(&mut vm, &[builder, name]).unwrap();
        assert_eq!(vm.str_of_jvalue(result), Some("a&b=+ #日本".into()));
        add(&mut vm, &[builder, name, JValue::Null]).unwrap();
        assert_eq!(
            values(&mut vm, &[builder, name]).unwrap(),
            vec![Some("a&b=+ #日本".into()), None]
        );
        set(&mut vm, &[builder, name, value]).unwrap();
        assert_eq!(values(&mut vm, &[builder, name]).unwrap().len(), 1);
        let raw = vm.alloc_string("already%20encoded%26");
        let key = vm.alloc_string("q");
        add_encoded(&mut vm, &[builder, key, raw]).unwrap();
        assert_eq!(
            values(&mut vm, &[builder, key]).unwrap(),
            vec![Some("already encoded&".into())]
        );
        remove(&mut vm, &[builder, name]).unwrap();
        assert!(values(&mut vm, &[builder, name]).unwrap().is_empty());
        assert!(
            matches!(vm.payload_of(builder),Some(Native::HttpUrl(s)) if s.ends_with("#kept") && !s.contains("filter"))
        );
    }
}
