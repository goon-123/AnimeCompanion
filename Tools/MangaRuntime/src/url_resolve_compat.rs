//! One RFC 3986 resolver for relative links, used by OkHttp's
//! `HttpUrl.resolve`/`newBuilder(String)` and jsoup's `abs:`/`absUrl`.
//!
//! The VM's own joiners dropped empty path segments (`/serie/` became
//! `/serie`, which WordPress answers with a redirect or a 404), resolved
//! `?page=2` against the directory instead of the page, and treated
//! `data:`/`javascript:` values as relative paths.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::Native;
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::sync::OnceLock;

type R = Result<JValue, NatErr>;

const URL: &str = "Lokhttp3/HttpUrl;";
const ELEMENT: &str = "Lorg/jsoup/nodes/Element;";
const ELEMENTS: &str = "Lorg/jsoup/select/Elements;";
const STRING_TO_STRING: &str = "(Ljava/lang/String;)Ljava/lang/String;";
/// The VM's own natives stay reachable under these names.
const RAW_ATTR: &str = "ac$rawAttr";
const RAW_ELEMENTS_ATTR: &str = "ac$rawElementsAttr";

/// A URL split at its delimiters; `authority` is `None` for `mailto:`-like forms.
struct Parts<'a> {
    scheme: &'a str,
    authority: Option<&'a str>,
    path: &'a str,
    query: Option<&'a str>,
    fragment: Option<&'a str>,
}

fn scheme_of(text: &str) -> Option<&str> {
    let colon = text.find(':')?;
    let scheme = &text[..colon];
    let mut chars = scheme.chars();
    let valid = chars.next().is_some_and(|c| c.is_ascii_alphabetic())
        && chars.all(|c| c.is_ascii_alphanumeric() || matches!(c, '+' | '-' | '.'));
    valid.then_some(scheme)
}

fn split(text: &str) -> Parts<'_> {
    let (scheme, rest) = match scheme_of(text) {
        Some(scheme) => (scheme, &text[scheme.len() + 1..]),
        None => ("", text),
    };
    let (rest, fragment) = match rest.split_once('#') {
        Some((rest, fragment)) => (rest, Some(fragment)),
        None => (rest, None),
    };
    let (rest, query) = match rest.split_once('?') {
        Some((rest, query)) => (rest, Some(query)),
        None => (rest, None),
    };
    let (authority, path) = match rest.strip_prefix("//") {
        Some(rest) => {
            let end = rest.find('/').unwrap_or(rest.len());
            (Some(&rest[..end]), &rest[end..])
        }
        None => (None, rest),
    };
    Parts {
        scheme,
        authority,
        path,
        query,
        fragment,
    }
}

/// RFC 3986 5.2.4: empty segments and a trailing slash survive.
fn remove_dot_segments(path: &str) -> String {
    let mut output: Vec<&str> = Vec::new();
    let absolute = path.starts_with('/');
    let segments: Vec<&str> = path.split('/').collect();
    let start = usize::from(absolute);
    let last = segments.len().saturating_sub(1);
    let mut trailing = false;
    for (index, segment) in segments.iter().enumerate().skip(start) {
        match *segment {
            "." => trailing = index == last,
            ".." => {
                output.pop();
                trailing = index == last;
            }
            segment => {
                output.push(segment);
                trailing = false;
            }
        }
    }
    let mut joined = if absolute {
        "/".to_owned()
    } else {
        String::new()
    };
    joined.push_str(&output.join("/"));
    if trailing && !joined.ends_with('/') {
        joined.push('/');
    }
    joined
}

fn merge(base: &Parts, path: &str) -> String {
    if base.authority.is_some() && base.path.is_empty() {
        return format!("/{path}");
    }
    match base.path.rfind('/') {
        Some(slash) => format!("{}{path}", &base.path[..=slash]),
        None => path.to_owned(),
    }
}

fn assemble(
    scheme: &str,
    authority: Option<&str>,
    path: &str,
    query: Option<&str>,
    fragment: Option<&str>,
) -> String {
    let mut out = String::new();
    if !scheme.is_empty() {
        out.push_str(&scheme.to_ascii_lowercase());
        out.push(':');
    }
    if let Some(authority) = authority {
        out.push_str("//");
        out.push_str(&lowercase_host(authority));
        if !path.is_empty() && !path.starts_with('/') {
            out.push('/');
        }
        out.push_str(if path.is_empty() { "/" } else { path });
    } else {
        out.push_str(path);
    }
    if let Some(query) = query {
        out.push('?');
        out.push_str(query);
    }
    if let Some(fragment) = fragment {
        out.push('#');
        out.push_str(fragment);
    }
    out
}

fn lowercase_host(authority: &str) -> String {
    let (userinfo, host) = match authority.rsplit_once('@') {
        Some((userinfo, host)) => (Some(userinfo), host),
        None => (None, authority),
    };
    let host = host.to_ascii_lowercase();
    match userinfo {
        Some(userinfo) => format!("{userinfo}@{host}"),
        None => host,
    }
}

fn hierarchical(scheme: &str) -> bool {
    scheme.eq_ignore_ascii_case("http") || scheme.eq_ignore_ascii_case("https")
}

/// Resolves `link` against an absolute http(s) `base`. A link with another
/// scheme comes back as written; `None` means there is no usable base.
pub(super) fn resolve(base: &str, link: &str) -> Option<String> {
    let link = link.trim().replace(['\t', '\n', '\r'], "");
    let base_parts = split(base);
    if let Some(scheme) = scheme_of(&link) {
        let parts = split(&link);
        if !hierarchical(scheme) {
            return Some(link.clone());
        }
        // `http:path` with the base's own scheme is relative (RFC 3986 5.2.2).
        if parts.authority.is_some() || !scheme.eq_ignore_ascii_case(base_parts.scheme) {
            let path = remove_dot_segments(&parts.path.replace('\\', "/"));
            return Some(assemble(
                scheme,
                parts.authority,
                &path,
                parts.query,
                parts.fragment,
            ));
        }
        return resolve(base, &link[scheme.len() + 1..]);
    }
    if !hierarchical(base_parts.scheme) || base_parts.authority.is_none() {
        return None;
    }
    let link = if link.starts_with('/') || link.starts_with('\\') {
        let end = link.find(['?', '#']).unwrap_or(link.len());
        format!("{}{}", link[..end].replace('\\', "/"), &link[end..])
    } else {
        link
    };
    let parts = split(&link);
    if let Some(authority) = parts.authority {
        let path = remove_dot_segments(parts.path);
        return Some(assemble(
            base_parts.scheme,
            Some(authority),
            &path,
            parts.query,
            parts.fragment,
        ));
    }
    let (path, query) = if parts.path.is_empty() {
        (base_parts.path.to_owned(), parts.query.or(base_parts.query))
    } else if parts.path.starts_with('/') {
        (remove_dot_segments(parts.path), parts.query)
    } else {
        (
            remove_dot_segments(&merge(&base_parts, parts.path)),
            parts.query,
        )
    };
    Some(assemble(
        base_parts.scheme,
        base_parts.authority,
        &path,
        query,
        parts.fragment,
    ))
}

/// OkHttp percent-encodes what a request line cannot carry; `%` stays as
/// written because sources pass pre-encoded paths.
fn okhttp_encode(url: &str) -> String {
    let (head, fragment) = match url.split_once('#') {
        Some((head, fragment)) => (head, Some(fragment)),
        None => (url, None),
    };
    let (path, query) = match head.split_once('?') {
        Some((path, query)) => (path, Some(query)),
        None => (head, None),
    };
    let encode = |text: &str, set: &[char]| {
        let mut out = String::with_capacity(text.len());
        for c in text.chars() {
            if c.is_ascii() && !c.is_ascii_control() && !set.contains(&c) {
                out.push(c);
            } else {
                let mut buffer = [0u8; 4];
                for byte in c.encode_utf8(&mut buffer).bytes() {
                    out.push_str(&format!("%{byte:02X}"));
                }
            }
        }
        out
    };
    let mut out = encode(path, &[' ', '"', '<', '>', '^', '`', '{', '}', '|']);
    if let Some(query) = query {
        out.push('?');
        out.push_str(&encode(query, &[' ', '"', '\'', '<', '>']));
    }
    if let Some(fragment) = fragment {
        out.push('#');
        out.push_str(&encode(fragment, &[' ', '"', '<', '>', '`']));
    }
    out
}

fn okhttp_resolved(vm: &mut Vm, args: &[JValue], class: &str) -> R {
    let Some(Native::HttpUrl(base)) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let Some(link) = vm.str_of_jvalue(args[1]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    match resolve(&base, &link) {
        Some(url)
            if hierarchical(split(&url).scheme)
                && split(&url).authority.is_some_and(|a| !a.is_empty()) =>
        {
            vm.alloc_native(class, Native::HttpUrl(okhttp_encode(&url)))
                .map_err(NatErr::Fatal)
        }
        _ => Ok(JValue::Null),
    }
}

fn url_resolve(vm: &mut Vm, args: &[JValue]) -> R {
    okhttp_resolved(vm, args, URL)
}

fn url_new_builder(vm: &mut Vm, args: &[JValue]) -> R {
    okhttp_resolved(vm, args, "Lokhttp3/HttpUrl$Builder;")
}

fn original(vm: &mut Vm, class: &str, name: &str, sig: &str) -> Result<NativeFn, NatErr> {
    let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
    vm.natives
        .get(&key)
        .copied()
        .ok_or_else(|| NatErr::Fatal(JvmError::Resolution(format!("no method {class}.{name}"))))
}

fn string_result(vm: &mut Vm, value: JValue) -> String {
    vm.str_of_jvalue(value).unwrap_or_default()
}

/// jsoup's `absUrl`: a link it cannot make absolute is empty.
fn absolute(base: &str, raw: &str) -> String {
    if raw.trim().is_empty() {
        return String::new();
    }
    resolve(base, raw).unwrap_or_default()
}

fn base_uri(vm: &mut Vm, element: JValue) -> Result<String, NatErr> {
    let f = original(vm, ELEMENT, "baseUri", "()Ljava/lang/String;")?;
    let value = f(vm, &[element])?;
    Ok(string_result(vm, value))
}

fn element_abs(vm: &mut Vm, element: JValue, key: &str) -> R {
    let raw_attr = original(vm, ELEMENT, RAW_ATTR, STRING_TO_STRING)?;
    let key = vm.alloc_string(key);
    let raw = raw_attr(vm, &[element, key])?;
    let raw = string_result(vm, raw);
    let base = base_uri(vm, element)?;
    let resolved = absolute(&base, &raw);
    Ok(vm.alloc_string(&resolved))
}

fn element_attr(vm: &mut Vm, args: &[JValue]) -> R {
    let name = vm.str_of_jvalue(args[1]);
    match name.as_deref().and_then(|name| name.strip_prefix("abs:")) {
        Some(key) => {
            let key = key.to_owned();
            element_abs(vm, args[0], &key)
        }
        None => original(vm, ELEMENT, RAW_ATTR, STRING_TO_STRING)?(vm, args),
    }
}

fn element_abs_url(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(key) = vm.str_of_jvalue(args[1]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    element_abs(vm, args[0], &key)
}

fn elements_attr(vm: &mut Vm, args: &[JValue]) -> R {
    let name = vm.str_of_jvalue(args[1]);
    let raw_attr = original(vm, ELEMENTS, RAW_ELEMENTS_ATTR, STRING_TO_STRING)?;
    let Some(key) = name
        .as_deref()
        .and_then(|name| name.strip_prefix("abs:"))
        .map(str::to_owned)
    else {
        return raw_attr(vm, args);
    };
    let key_value = vm.alloc_string(&key);
    let raw = raw_attr(vm, &[args[0], key_value])?;
    let raw = string_result(vm, raw);
    let first = original(vm, ELEMENTS, "first", "()Lorg/jsoup/nodes/Element;")?;
    let element = first(vm, &[args[0]])?;
    let base = if element.is_null_ref() {
        String::new()
    } else {
        base_uri(vm, element)?
    };
    let resolved = absolute(&base, &raw);
    Ok(vm.alloc_string(&resolved))
}

fn register(
    vm: &mut Vm,
    class: &'static str,
    name: &'static str,
    sig: &'static str,
    f: NativeFn,
) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class,
        name,
        sig,
        instance: true,
        f,
    })
}

/// Keeps the VM's native under an alias before replacing it.
fn wrap(
    vm: &mut Vm,
    class: &'static str,
    name: &'static str,
    alias: &'static str,
    f: NativeFn,
) -> Result<(), JvmError> {
    let key = (
        vm.intern(class),
        vm.intern(name),
        vm.intern(STRING_TO_STRING),
    );
    let Some(raw) = vm.natives.get(&key).copied() else {
        return Ok(());
    };
    let alias_key = (vm.intern(class), vm.intern(alias), key.2);
    if vm.natives.contains_key(&alias_key) {
        return Ok(());
    }
    register(vm, class, alias, STRING_TO_STRING, raw)?;
    register(vm, class, name, STRING_TO_STRING, f)
}

/// OkHttp's `removePathSegment`: segments keep the empty one a trailing slash
/// makes, so "/a/b/" without segment 0 is "/b/", and no segments is "/".
fn remove_path_segment(vm: &mut Vm, args: &[JValue]) -> R {
    let index = args[1].as_int();
    let Some(Native::HttpUrl(url)) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let parts = split(&url);
    let mut segments: Vec<&str> = parts
        .path
        .strip_prefix('/')
        .unwrap_or(parts.path)
        .split('/')
        .collect();
    if index < 0 || index as usize >= segments.len() {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IndexOutOfBoundsException;",
            format!("Index: {index}, Size: {}", segments.len()),
        )));
    }
    segments.remove(index as usize);
    let path = format!("/{}", segments.join("/"));
    let updated = assemble(
        parts.scheme,
        parts.authority,
        &path,
        parts.query,
        parts.fragment,
    );
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::HttpUrl(updated));
    Ok(args[0])
}

static PARSE_URL: OnceLock<NativeFn> = OnceLock::new();
const COMPANION: &str = "Lokhttp3/HttpUrl$Companion;";
const STRING_TO_URL: &str = "(Ljava/lang/String;)Lokhttp3/HttpUrl;";

/// OkHttp's `String.toHttpUrl()` (`HttpUrl.get`) rejects what it cannot
/// parse; only `toHttpUrlOrNull()` (`parse`) answers null. The VM shares one
/// lenient parser for both, so a bad URL surfaced later as an unrelated
/// NullPointerException instead of the IllegalArgumentException sources see.
fn url_get(vm: &mut Vm, args: &[JValue]) -> R {
    let parse = *PARSE_URL.get().ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    let url = parse(vm, args)?;
    if url != JValue::Null {
        return Ok(url);
    }
    let Some(Native::Str(text)) = vm.payload_of(args[1]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let message = if text.contains("://") {
        "Invalid URL host"
    } else {
        "Expected URL scheme 'http' or 'https' but no scheme was found"
    };
    Err(NatErr::Throw(vm.throwable_of(
        "Ljava/lang/IllegalArgumentException;",
        message,
    )))
}

pub fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let key = (
        vm.intern(COMPANION),
        vm.intern("parse"),
        vm.intern(STRING_TO_URL),
    );
    if let Some(parse) = vm.natives.get(&key).copied() {
        let _ = PARSE_URL.set(parse);
        register(vm, COMPANION, "get", STRING_TO_URL, url_get)?;
    }
    register(
        vm,
        "Lokhttp3/HttpUrl$Builder;",
        "removePathSegment",
        "(I)Lokhttp3/HttpUrl$Builder;",
        remove_path_segment,
    )?;
    register(
        vm,
        URL,
        "resolve",
        "(Ljava/lang/String;)Lokhttp3/HttpUrl;",
        url_resolve,
    )?;
    register(
        vm,
        URL,
        "newBuilder",
        "(Ljava/lang/String;)Lokhttp3/HttpUrl$Builder;",
        url_new_builder,
    )?;
    wrap(vm, ELEMENT, "attr", RAW_ATTR, element_attr)?;
    wrap(vm, ELEMENTS, "attr", RAW_ELEMENTS_ATTR, elements_attr)?;
    register(vm, ELEMENT, "absUrl", STRING_TO_STRING, element_abs_url)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn r(base: &str, link: &str) -> String {
        resolve(base, link).unwrap()
    }

    #[test]
    fn path_segments_keep_empty_segments_like_okhttp() {
        // Comix's rate limit filter calls `url.pathSegments.first()` on its
        // home page, which okhttp answers with [""].
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        for (url, method, expected) in [
            ("https://comix.to", "pathSegments", vec![""]),
            ("https://comix.to/?page=1", "pathSegments", vec![""]),
            ("https://a.example/b/", "pathSegments", vec!["b", ""]),
            ("https://a.example/b//c", "pathSegments", vec!["b", "", "c"]),
            (
                "https://a.example/a%20b/c",
                "pathSegments",
                vec!["a b", "c"],
            ),
            (
                "https://a.example/a%20b/c",
                "encodedPathSegments",
                vec!["a%20b", "c"],
            ),
        ] {
            let value = vm
                .alloc_native("Lokhttp3/HttpUrl;", Native::HttpUrl(url.into()))
                .unwrap();
            let list = vm
                .invoke_virtual_args(value, method, "()Ljava/util/List;", vec![])
                .unwrap();
            let Some(Native::List(items)) = vm.payload_of(list) else {
                panic!("{url}: not a list");
            };
            let segments: Vec<String> = items
                .into_iter()
                .map(|item| vm.str_of_jvalue(item).unwrap_or_default())
                .collect();
            assert_eq!(segments, expected, "{url} {method}");
            let size = vm
                .invoke_virtual_args(value, "pathSize", "()I", vec![])
                .unwrap();
            assert_eq!(size, JValue::Int(expected.len() as i32), "{url}");
        }
    }

    #[test]
    fn remove_path_segment_keeps_the_trailing_slash_like_okhttp() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        for (url, index, expected) in [
            (
                "https://kemono.cafe/owned/comic/owned-1/?a=1",
                0,
                "https://kemono.cafe/comic/owned-1/?a=1",
            ),
            (
                "https://kemono.cafe/owned/comic",
                1,
                "https://kemono.cafe/owned",
            ),
            ("https://kemono.cafe/owned/", 0, "https://kemono.cafe/"),
            ("https://kemono.cafe/owned", 0, "https://kemono.cafe/"),
        ] {
            let builder = vm
                .alloc_native("Lokhttp3/HttpUrl$Builder;", Native::HttpUrl(url.into()))
                .unwrap();
            remove_path_segment(&mut vm, &[builder, JValue::Int(index)]).unwrap();
            assert!(
                matches!(vm.payload_of(builder), Some(Native::HttpUrl(u)) if u == expected),
                "{url}"
            );
        }
        let builder = vm
            .alloc_native(
                "Lokhttp3/HttpUrl$Builder;",
                Native::HttpUrl("https://kemono.cafe/owned".into()),
            )
            .unwrap();
        assert!(remove_path_segment(&mut vm, &[builder, JValue::Int(1)]).is_err());
    }

    #[test]
    fn to_http_url_rejects_what_to_http_url_or_null_answers_null_for() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let companion = vm.alloc_native(COMPANION, Native::Opaque).unwrap();
        let call = |vm: &mut Vm, name: &str, text: &str| {
            let text = vm.alloc_string(text);
            let key = (
                vm.intern(COMPANION),
                vm.intern(name),
                vm.intern(STRING_TO_URL),
            );
            let f = vm.natives[&key];
            f(vm, &[companion, text])
        };
        let url = call(&mut vm, "get", "https://site.example/a b").unwrap();
        assert!(
            matches!(vm.payload_of(url), Some(Native::HttpUrl(u)) if u == "https://site.example/a%20b")
        );
        assert_eq!(call(&mut vm, "parse", "?order=ASC").unwrap(), JValue::Null);
        for bad in ["?order=ASC", "https://"] {
            let Err(NatErr::Throw(thrown)) = call(&mut vm, "get", bad) else {
                panic!("{bad} should throw");
            };
            let class = vm.arena.objects[thrown as usize].class;
            assert_eq!(
                vm.class_desc_str(class),
                "java.lang.IllegalArgumentException"
            );
        }
    }

    #[test]
    fn rfc_3986_reference_examples() {
        let base = "http://a/b/c/d;p?q";
        for (link, expected) in [
            ("g", "http://a/b/c/g"),
            ("./g", "http://a/b/c/g"),
            ("g/", "http://a/b/c/g/"),
            ("/g", "http://a/g"),
            ("//g", "http://g/"),
            ("?y", "http://a/b/c/d;p?y"),
            ("g?y", "http://a/b/c/g?y"),
            ("#s", "http://a/b/c/d;p?q#s"),
            ("g#s", "http://a/b/c/g#s"),
            ("", "http://a/b/c/d;p?q"),
            (".", "http://a/b/c/"),
            ("./", "http://a/b/c/"),
            ("..", "http://a/b/"),
            ("../", "http://a/b/"),
            ("../g", "http://a/b/g"),
            ("../..", "http://a/"),
            ("../../g", "http://a/g"),
            ("../../../g", "http://a/g"),
            ("/./g", "http://a/g"),
            ("/../g", "http://a/g"),
            ("g.", "http://a/b/c/g."),
            ("..g", "http://a/b/c/..g"),
            ("./g/.", "http://a/b/c/g/"),
            ("g/./h", "http://a/b/c/g/h"),
            ("g/../h", "http://a/b/c/h"),
            ("http:g", "http://a/b/c/g"),
        ] {
            assert_eq!(r(base, link), expected, "{link}");
        }
    }

    #[test]
    fn site_paths_keep_trailing_and_empty_segments() {
        assert_eq!(
            r("https://toonily.com", "/serie/"),
            "https://toonily.com/serie/"
        );
        assert_eq!(
            r("https://site.example/a/list", "?page=2"),
            "https://site.example/a/list?page=2"
        );
        assert_eq!(
            r("https://site.example/a/", "b//c/"),
            "https://site.example/a/b//c/"
        );
        assert_eq!(
            r("https://site.example", "chapter"),
            "https://site.example/chapter"
        );
        assert_eq!(
            r("https://Site.Example/a", "HTTPS://Other.Example/X/../y"),
            "https://other.example/y"
        );
        assert_eq!(
            r("https://site.example/a", "\\img\\1.webp"),
            "https://site.example/img/1.webp"
        );
    }

    #[test]
    fn other_schemes_are_returned_as_written_and_bases_must_be_absolute() {
        assert_eq!(
            r("https://site.example/a", "data:image/gif;base64,R0lGOD"),
            "data:image/gif;base64,R0lGOD"
        );
        assert_eq!(
            r("https://site.example/a", " javascript:void(0) "),
            "javascript:void(0)"
        );
        assert_eq!(resolve("", "/relative"), None);
        assert_eq!(absolute("", "/relative"), "");
        assert_eq!(absolute("https://site.example/a", "  "), "");
    }

    #[test]
    fn okhttp_encodes_spaces_and_unicode_but_keeps_escapes() {
        assert_eq!(
            okhttp_encode("https://site.example/a b/é%20?q=x y'#f g"),
            "https://site.example/a%20b/%C3%A9%20?q=x%20y%27#f%20g"
        );
    }
}
