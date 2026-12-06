//! Java URI and form-encoding contracts operate on data without networking.
use dexvm::vm::object::Native;
use dexvm::vm::{error::JvmError, NatErr, NativeEntry, Vm};
use dexvm::JValue;
static ORIGINAL_FORM: std::sync::OnceLock<[dexvm::vm::NativeFn; 2]> = std::sync::OnceLock::new();
fn form(vm: &mut Vm, args: &[JValue], decode: bool) -> Result<JValue, NatErr> {
    let text = vm
        .str_of_jvalue(args[0])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    let charset = vm
        .str_of_jvalue(args[1])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    let cost = text.len().saturating_mul(12).saturating_add(12);
    if text.len() > 256_000 || charset.len() > 64 || vm.budget <= cost as i64 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost as i64;
    if decode {
        let bytes = text.as_bytes();
        for (i, &b) in bytes.iter().enumerate() {
            if b == b'%'
                && (i + 2 >= bytes.len()
                    || !bytes[i + 1].is_ascii_hexdigit()
                    || !bytes[i + 2].is_ascii_hexdigit())
            {
                return Err(NatErr::Throw(vm.err_iae("Malformed form escape")));
            }
        }
    }
    // The pinned helper expects an instance slot even though both Java APIs
    // are static. Adapt that private calling convention, retaining charsets.
    // The pinned charset normalizer accepts UTF8 but omits the canonical
    // UTF-8 spelling. Both names designate the same charset in Java.
    let charset = if charset.eq_ignore_ascii_case("UTF-8") {
        vm.alloc_string("UTF8")
    } else {
        args[1]
    };
    ORIGINAL_FORM
        .get()
        .ok_or_else(|| NatErr::Fatal(JvmError::Resolution("Missing form encoder".into())))?
        [usize::from(decode)](vm, &[JValue::Null, args[0], charset])
}
fn form_encode(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    form(vm, args, false)
}
fn form_decode(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    form(vm, args, true)
}

struct Parts<'a> {
    scheme: Option<&'a str>,
    authority: Option<&'a str>,
    path: &'a str,
    suffix: &'a str,
    opaque: bool,
}
fn parts(text: &str) -> Parts<'_> {
    let cut = text.find(['?', '#']).unwrap_or(text.len());
    let (head, suffix) = text.split_at(cut);
    let (scheme, mut path) = match head.find(':') {
        Some(i)
            if i > 0
                && head.as_bytes()[0].is_ascii_alphabetic()
                && head[..i]
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || b"+-.".contains(&c)) =>
        {
            (Some(&head[..i]), &head[i + 1..])
        }
        _ => (None, head),
    };
    let opaque = scheme.is_some() && !path.starts_with('/');
    let authority = if let Some(rest) = path.strip_prefix("//") {
        let cut = rest.find('/').unwrap_or(rest.len());
        let authority = &rest[..cut];
        path = &rest[cut..];
        Some(authority)
    } else {
        None
    };
    Parts {
        scheme,
        authority,
        path,
        suffix,
        opaque,
    }
}
fn normalized(path: &str) -> String {
    let mut out = vec![];
    for part in path.split('/') {
        match part {
            "" | "." => {}
            ".." if out.last().is_some_and(|last| *last != "..") => {
                out.pop();
            }
            _ => out.push(part),
        }
    }
    let mut result = out.join("/");
    if path.starts_with('/') {
        result.insert(0, '/');
    }
    if (path.ends_with('/') || path.ends_with("/.") || path.ends_with("/.."))
        && !result.is_empty()
        && !result.ends_with('/')
    {
        result.push('/');
    }
    result
}
fn relative(base: &str, target: &str) -> Option<String> {
    let base = parts(base);
    let target = parts(target);
    if base.opaque
        || target.opaque
        || base.authority != target.authority
        || !match (base.scheme, target.scheme) {
            (Some(a), Some(b)) => a.eq_ignore_ascii_case(b),
            (None, None) => true,
            _ => false,
        }
    {
        return None;
    }
    let mut base_path = normalized(base.path);
    let target_path = normalized(target.path);
    let tail = if base_path == target_path {
        ""
    } else {
        if !base_path.ends_with('/') {
            base_path.push('/');
        }
        target_path.strip_prefix(&base_path)?
    };
    let mut result = String::new();
    if tail
        .split('/')
        .next()
        .is_some_and(|part| part.contains(':'))
    {
        result.push_str("./");
    }
    result.push_str(tail);
    result.push_str(target.suffix);
    Some(result)
}
fn relativize(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let (Some(Native::URI(base)), Some(Native::URI(target))) =
        (vm.payload_of(args[0]), vm.payload_of(args[1]))
    else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    vm.budget -= (base.len() + target.len()) as i64;
    if vm.budget <= 0 || base.len() + target.len() > 32_768 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    match relative(&base, &target) {
        Some(value) => vm
            .alloc_native("Ljava/net/URI;", Native::URI(value))
            .map_err(NatErr::Fatal),
        None => Ok(args[1]),
    }
}
/// A URI split as `java.net.URI` splits it (RFC 2396): `None` where the
/// component is absent. Opaque URIs such as `mailto:x` have no path.
#[derive(Default, Debug, PartialEq)]
struct UriParts<'a> {
    scheme: Option<&'a str>,
    authority: Option<&'a str>,
    path: Option<&'a str>,
    query: Option<&'a str>,
    fragment: Option<&'a str>,
}

fn split_uri(value: &str) -> UriParts<'_> {
    let mut parts = UriParts::default();
    let (rest, fragment) = match value.split_once('#') {
        Some((rest, fragment)) => (rest, Some(fragment)),
        None => (value, None),
    };
    parts.fragment = fragment;
    let mut rest = rest;
    if let Some((scheme, after)) = rest.split_once(':') {
        let valid = scheme
            .chars()
            .next()
            .is_some_and(|c| c.is_ascii_alphabetic())
            && scheme
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || "+-.".contains(c));
        if valid && !scheme.contains(['/', '?']) {
            parts.scheme = Some(scheme);
            rest = after;
            if !rest.starts_with('/') {
                // Opaque: everything up to the fragment is the scheme part.
                return parts;
            }
        }
    }
    let (rest, query) = match rest.split_once('?') {
        Some((rest, query)) => (rest, Some(query)),
        None => (rest, None),
    };
    parts.query = query;
    if let Some(after) = rest.strip_prefix("//") {
        let end = after.find('/').unwrap_or(after.len());
        parts.authority = Some(&after[..end]);
        parts.path = Some(&after[end..]);
    } else {
        parts.path = Some(rest);
    }
    parts
}

/// The host of an authority: no user information, no port; IPv6 literals
/// keep their brackets, as in Java.
fn authority_host(authority: &str) -> Option<&str> {
    let host = authority
        .rsplit_once('@')
        .map_or(authority, |(_, host)| host);
    let host = if host.starts_with('[') {
        &host[..host.find(']').map_or(host.len(), |end| end + 1)]
    } else {
        host.split(':').next().unwrap_or("")
    };
    (!host.is_empty()).then_some(host)
}

fn authority_port(authority: &str) -> i32 {
    let host = authority
        .rsplit_once('@')
        .map_or(authority, |(_, host)| host);
    let port = match host.rfind(']') {
        Some(end) => host[end + 1..].strip_prefix(':'),
        None => host.split_once(':').map(|(_, port)| port),
    };
    port.and_then(|port| port.parse().ok()).unwrap_or(-1)
}

fn percent_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut decoded = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        let escape = bytes
            .get(i + 1..i + 3)
            .and_then(|hex| std::str::from_utf8(hex).ok())
            .and_then(|hex| u8::from_str_radix(hex, 16).ok());
        match (bytes[i], escape) {
            (b'%', Some(byte)) => {
                decoded.push(byte);
                i += 3;
            }
            (byte, _) => {
                decoded.push(byte);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&decoded).into_owned()
}

const SCHEME: u8 = 0;
const QUERY: u8 = 1;
const FRAGMENT: u8 = 2;
const PATH: u8 = 3;
const HOST: u8 = 4;
const AUTHORITY: u8 = 5;

fn uri_text(value: &str, part: u8, raw: bool) -> Option<String> {
    let parts = split_uri(value);
    let text = match part {
        SCHEME => return parts.scheme.map(str::to_owned),
        HOST => return parts.authority.and_then(authority_host).map(str::to_owned),
        QUERY => parts.query?,
        FRAGMENT => parts.fragment?,
        PATH => parts.path?,
        _ => parts.authority?,
    };
    Some(if raw {
        text.to_owned()
    } else {
        percent_decode(text)
    })
}

fn uri_value(vm: &mut Vm, receiver: JValue) -> Result<String, NatErr> {
    let Some(Native::URI(value)) = vm.payload_of(receiver) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    vm.budget -= value.len() as i64 + 1;
    if vm.budget <= 0 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    Ok(value)
}

fn uri_component<const PART: u8, const RAW: bool>(
    vm: &mut Vm,
    args: &[JValue],
) -> Result<JValue, NatErr> {
    let value = uri_value(vm, args[0])?;
    Ok(match uri_text(&value, PART, RAW) {
        Some(text) => vm.alloc_string(&text),
        None => JValue::Null,
    })
}

fn uri_port(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let value = uri_value(vm, args[0])?;
    Ok(JValue::Int(
        split_uri(&value).authority.map_or(-1, authority_port),
    ))
}

fn uri_absolute(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let value = uri_value(vm, args[0])?;
    Ok(JValue::Int(i32::from(split_uri(&value).scheme.is_some())))
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // The pinned getHost/getPath treated everything after "://" as the
    // path. Rebuilt extensions strip domains with URI.getPath, so a link
    // kept its host and the next request went to "hosthost/...".
    for (name, sig, f) in [
        (
            "getScheme",
            "()Ljava/lang/String;",
            uri_component::<SCHEME, true> as dexvm::vm::NativeFn,
        ),
        (
            "getQuery",
            "()Ljava/lang/String;",
            uri_component::<QUERY, false>,
        ),
        (
            "getRawQuery",
            "()Ljava/lang/String;",
            uri_component::<QUERY, true>,
        ),
        (
            "getFragment",
            "()Ljava/lang/String;",
            uri_component::<FRAGMENT, false>,
        ),
        (
            "getRawFragment",
            "()Ljava/lang/String;",
            uri_component::<FRAGMENT, true>,
        ),
        (
            "getPath",
            "()Ljava/lang/String;",
            uri_component::<PATH, false>,
        ),
        (
            "getRawPath",
            "()Ljava/lang/String;",
            uri_component::<PATH, true>,
        ),
        (
            "getHost",
            "()Ljava/lang/String;",
            uri_component::<HOST, true>,
        ),
        (
            "getAuthority",
            "()Ljava/lang/String;",
            uri_component::<AUTHORITY, false>,
        ),
        (
            "getRawAuthority",
            "()Ljava/lang/String;",
            uri_component::<AUTHORITY, true>,
        ),
        ("getPort", "()I", uri_port),
        ("isAbsolute", "()Z", uri_absolute),
    ] {
        vm.register_native(NativeEntry {
            class: "Ljava/net/URI;",
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    let entries = [
        (
            "Ljava/net/URLEncoder;",
            "encode",
            form_encode as dexvm::vm::NativeFn,
        ),
        ("Ljava/net/URLDecoder;", "decode", form_decode),
    ];
    const SIG: &str = "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;";
    if ORIGINAL_FORM.get().is_none() {
        let mut functions = Vec::new();
        for (class, name, _) in entries {
            let key = (vm.intern(class), vm.intern(name), vm.intern(SIG));
            functions.push(
                *vm.natives
                    .get(&key)
                    .ok_or_else(|| JvmError::Resolution("Missing form native".into()))?,
            );
        }
        let _ = ORIGINAL_FORM.set(
            functions
                .try_into()
                .map_err(|_| JvmError::Resolution("Invalid form native table".into()))?,
        );
    }
    for (class, name, f) in entries {
        vm.register_native(NativeEntry {
            class,
            name,
            sig: SIG,
            instance: false,
            f,
        })?;
    }
    vm.register_native(NativeEntry {
        class: "Ljava/net/URI;",
        name: "relativize",
        sig: "(Ljava/net/URI;)Ljava/net/URI;",
        instance: true,
        f: relativize,
    })
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn static_form_encoding_round_trips_unicode_and_keeps_errors_bounded() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let input = vm.alloc_string("é space+/?&=~*");
        let charset = vm.alloc_string("utf-8");
        let sig = "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;";
        let encoded = vm
            .invoke_static("Ljava/net/URLEncoder;", "encode", sig, vec![input, charset])
            .unwrap();
        assert_eq!(
            vm.str_of_jvalue(encoded).as_deref(),
            Some("%C3%A9+space%2B%2F%3F%26%3D%7E*")
        );
        let decoded = vm
            .invoke_static(
                "Ljava/net/URLDecoder;",
                "decode",
                sig,
                vec![encoded, charset],
            )
            .unwrap();
        assert_eq!(vm.str_of_jvalue(decoded), vm.str_of_jvalue(input));
        let latin = vm.alloc_string("ISO-8859-1");
        let accent = vm.alloc_string("é");
        let encoded = form_encode(&mut vm, &[accent, latin]).unwrap();
        assert_eq!(vm.str_of_jvalue(encoded).as_deref(), Some("%E9"));
        for value in ["%", "%A", "%GG", "%0+"] {
            let malformed = vm.alloc_string(value);
            assert!(matches!(
                form_decode(&mut vm, &[malformed, charset]),
                Err(NatErr::Throw(_))
            ));
        }
        assert!(matches!(
            form_encode(&mut vm, &[JValue::Null, charset]),
            Err(NatErr::Throw(_))
        ));
        vm.budget = 0;
        assert!(matches!(
            form_encode(&mut vm, &[input, charset]),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
    }
    #[test]
    fn uri_query_and_fragment_are_split_and_decoded_like_java() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let uri = vm
            .alloc_native(
                "Ljava/net/URI;",
                Native::URI("https://owned.example/a?q=one%20two&x=%C3%A9#p%2F1".into()),
            )
            .unwrap();
        let bare = vm
            .alloc_native("Ljava/net/URI;", Native::URI("/owned/path".into()))
            .unwrap();
        for (receiver, name, expected) in [
            (uri, "getScheme", Some("https")),
            (uri, "getQuery", Some("q=one two&x=é")),
            (uri, "getRawQuery", Some("q=one%20two&x=%C3%A9")),
            (uri, "getFragment", Some("p/1")),
            (uri, "getRawFragment", Some("p%2F1")),
            (uri, "getHost", Some("owned.example")),
            (uri, "getPath", Some("/a")),
            (bare, "getScheme", None),
            (bare, "getHost", None),
            (bare, "getPath", Some("/owned/path")),
            (bare, "getQuery", None),
            (bare, "getFragment", None),
        ] {
            let value = vm
                .invoke_virtual(receiver, name, "()Ljava/lang/String;")
                .unwrap();
            assert_eq!(vm.str_of_jvalue(value).as_deref(), expected, "{name}");
        }
    }
    #[test]
    fn uri_split_matches_java_for_absolute_relative_and_opaque_uris() {
        let full = split_uri("https://user@owned.example:8443/a%20b/c?x=1#top");
        assert_eq!(full.scheme, Some("https"));
        assert_eq!(full.authority, Some("user@owned.example:8443"));
        assert_eq!(full.path, Some("/a%20b/c"));
        assert_eq!(full.query, Some("x=1"));
        assert_eq!(full.fragment, Some("top"));
        assert_eq!(
            authority_host("user@owned.example:8443"),
            Some("owned.example")
        );
        assert_eq!(authority_port("user@owned.example:8443"), 8443);
        assert_eq!(authority_host("[::1]:80"), Some("[::1]"));
        assert_eq!(
            uri_text("https://owned.example", PATH, false).as_deref(),
            Some("")
        );
        assert_eq!(
            uri_text("https://owned.example/comic/", PATH, false).as_deref(),
            Some("/comic/")
        );
        assert_eq!(
            uri_text("//owned.example/p", HOST, true).as_deref(),
            Some("owned.example")
        );
        assert_eq!(
            uri_text("comic/1?x", PATH, false).as_deref(),
            Some("comic/1")
        );
        assert_eq!(uri_text("mailto:owned@example.com", PATH, false), None);
        assert_eq!(
            uri_text("mailto:owned@example.com", SCHEME, true).as_deref(),
            Some("mailto")
        );
    }
    #[test]
    fn relativize_preserves_boundaries_queries_fragments_and_unchanged_identity() {
        for (base, target, expected) in [
            (
                "https://owned.example/",
                "https://owned.example/book/42",
                "book/42",
            ),
            (
                "https://owned.example/a",
                "https://owned.example/a/b?x=%2F#p",
                "b?x=%2F#p",
            ),
            (
                "https://owned.example/a/./",
                "https://owned.example/a/b/../c",
                "c",
            ),
            (
                "https://owned.example/a",
                "https://owned.example/a?x=1",
                "?x=1",
            ),
        ] {
            assert_eq!(relative(base, target).as_deref(), Some(expected));
        }
        for target in [
            "https://other.example/a/b",
            "http://owned.example/a/b",
            "https://owned.example/ab/c",
            "mailto:owned@example.com",
        ] {
            assert!(relative("https://owned.example/a", target).is_none());
        }
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let a = vm
            .alloc_native(
                "Ljava/net/URI;",
                Native::URI("https://owned.example/".into()),
            )
            .unwrap();
        let b = vm
            .alloc_native(
                "Ljava/net/URI;",
                Native::URI("https://other.example/book".into()),
            )
            .unwrap();
        assert_eq!(relativize(&mut vm, &[a, b]).unwrap(), b);
    }
}
