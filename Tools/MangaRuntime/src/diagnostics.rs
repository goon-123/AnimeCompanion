//! Only bounded host identifiers cross into user-visible errors. Guest exception
//! messages may contain request URLs, cookies or tokens and stay out of this
//! data, except a short plain sentence an extension wrote for its readers
//! ("Log in to read this chapter"), which carries no address or token.
use serde_json::{json, Value};

/// A page the extension listed without any image to load.
pub(super) const NO_PAGE_IMAGE: &str = "page has no image: the extension found none on the site";
pub(super) fn diagnostic(error: &str) -> Option<Value> {
    if error == NO_PAGE_IMAGE {
        return Some(json!({"kind":"sourceError","api":null}));
    }
    let kind = if error.starts_with("resolution error: class not found:")
        || error.starts_with("resolution error: no method ")
        || error.starts_with("resolution error: no static field ")
    {
        "unsupportedAPI"
    } else if matches!(
        error,
        "instruction budget exceeded"
            | "stack overflow"
            | "fatal: interpreter budget exhausted (possible infinite loop)"
    ) {
        "executionLimit"
    } else if error.starts_with("resolution error: json:")
        || error.starts_with("uncaught kotlinx.serialization.SerializationException:")
    {
        "sourceResponse"
    } else if asks_for_website_check(error) {
        return Some(json!({"kind":"websiteVerification","api":null}));
    } else if error.starts_with("resolution error: ")
        || error.starts_with("decode error: ")
        || error.starts_with("fatal: ")
    {
        "runtimeGap"
    } else {
        return guest_failure(error);
    };
    Some(json!({"kind":kind,"api":platform_api(error)}))
}

/// A readable place for a throw site from the VM (the thrower as
/// "pkg.Owner.method", then " via Lnative;.name"; either form for either
/// part): code identifiers only, packages dropped
/// ("VizManga.chapterListParse via Intrinsics.checkNotNull").
pub(super) fn throw_location(site: &str) -> Option<String> {
    fn part(text: &str) -> Option<String> {
        let (owner, method) = match text.rsplit_once(';') {
            Some((owner, method)) => (owner.strip_prefix('L')?, method.strip_prefix('.')?),
            None => text.rsplit_once('.')?,
        };
        let short = owner.rsplit(['/', '.']).next()?;
        let name = format!("{short}.{method}");
        let valid = name.len() <= 90
            && name
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_$.<>".contains(&c));
        valid.then_some(name)
    }
    let (thrower, native) = match site.split_once(" via ") {
        Some((thrower, native)) => (thrower, Some(native)),
        None => (site, None),
    };
    let mut text = part(thrower)?;
    if let Some(native) = native.and_then(part) {
        text.push_str(" via ");
        text.push_str(&native);
    }
    Some(text)
}

/// Source API methods an extension overrides; their names survive
/// minifying ("searchManga" covers searchMangaRequest, searchMangaParse…).
const SOURCE_API: [&str; 18] = [
    "getSearchManga",
    "fetchSearchManga",
    "searchManga",
    "getPopularManga",
    "fetchPopularManga",
    "popularManga",
    "getLatestUpdates",
    "fetchLatestUpdates",
    "latestUpdates",
    "getMangaDetails",
    "fetchMangaDetails",
    "mangaDetails",
    "getChapterList",
    "fetchChapterList",
    "chapterList",
    "getPageList",
    "fetchPageList",
    "pageList",
];

/// The extension's own code refused the operation right in the Source API
/// method (`throw UnsupportedOperationException()`, Kotlin's `TODO()`), as
/// webcomics with one series do for text search: the source does not offer
/// it, in Mihon too. A throw from a native ("… via …") or from library code
/// bundled in the package (AndroidX's feature checks) stays AniNext's.
pub(super) fn refused_by_extension(error: &str, site: &str) -> bool {
    let refusal = error.starts_with("uncaught java.lang.UnsupportedOperationException:")
        || error.starts_with("uncaught kotlin.NotImplementedError:");
    if !refusal || site.contains(" via ") {
        return false;
    }
    // "pkg.Owner.method" from the VM, or "Lpkg/Owner;.method".
    let (owner, method) = match site.rsplit_once(";.") {
        Some((owner, method)) => (owner.strip_prefix('L').unwrap_or(owner), method),
        None => match site.rsplit_once('.') {
            Some(parts) => parts,
            None => return false,
        },
    };
    let owner = owner.replace('.', "/");
    !PLATFORM.iter().any(|package| owner.starts_with(package))
        && SOURCE_API.iter().any(|api| method.starts_with(api))
}

/// Where a host panic happened ("coroutine_compat.rs:613"): the file's name
/// and line only, never a build path.
pub(super) fn panic_location(file: &str, line: u32) -> Option<String> {
    let name = file.rsplit(['/', '\\']).next()?;
    let valid = !name.is_empty()
        && name.len() <= 60
        && name
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"_.-".contains(&c));
    valid.then(|| format!("{name}:{line}"))
}

const PLATFORM: [&str; 9] = [
    "eu/kanade/tachiyomi/source/",
    "java/",
    "kotlin/",
    "kotlinx/",
    "android/",
    "androidx/",
    "okhttp3/",
    "okio/",
    "org/jsoup/",
];

/// The first Java, Kotlin, Android or library class the error names, with
/// the method when the error says which ("no method x", "no native for
/// (class, x, sig)"): code identifiers only, never guest strings.
fn platform_api(error: &str) -> Option<String> {
    // "no method name (sig) in Lowner;": the owner, not a parameter type.
    // "no static field NAME TYPE in Lowner;": the owner and field, not the type.
    if let Some(after) = error.strip_prefix("resolution error: no static field ") {
        let name = after.split_whitespace().next()?;
        let owner = platform_api(&format!(
            "resolution error: x {}",
            after.rsplit(" in ").next()?
        ))?;
        let valid = !name.is_empty()
            && name.len() <= 80
            && name
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_$".contains(&c));
        return Some(if valid {
            format!("{owner}.{name}")
        } else {
            owner
        });
    }
    let skip = if error.starts_with("resolution error: no method ") {
        error
            .find("(on L")
            .map(|at| at + 4)
            .or_else(|| error.rfind(" in L").map(|at| at + 4))
            .unwrap_or(0)
    } else {
        0
    };
    let bytes = error.as_bytes();
    let (class, end) = bytes
        .iter()
        .enumerate()
        .skip(skip)
        .find_map(|(start, &c)| {
            if c != b'L'
                || (start > 0
                    && (bytes[start - 1].is_ascii_alphanumeric() || bytes[start - 1] == b'/'))
            {
                return None;
            }
            let rest = &error[start + 1..];
            let len = rest.find(';')?;
            let class = &rest[..len];
            let valid = class.len() <= 180
                && PLATFORM.iter().any(|prefix| class.starts_with(prefix))
                && class
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || b"/_$".contains(&c))
                && !class.split('/').any(str::is_empty);
            valid.then(|| (class.replace('/', "."), start + 1 + len + 1))
        })?;
    let method = if let Some(after) = error.strip_prefix("resolution error: no method ") {
        after.split_whitespace().next()
    } else if error.starts_with("fatal: no native for ") {
        // Debug form: ("Lclass;", "name", "sig")
        error[end..].split('"').nth(2)
    } else {
        None
    };
    let method = method.and_then(|name| {
        let name = match name {
            "<init>" => "init",
            "<clinit>" => "clinit",
            other => other.split('-').next().unwrap_or(""),
        };
        (!name.is_empty()
            && name.len() <= 80
            && name
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"_$".contains(&c)))
        .then_some(name)
    });
    Some(match method {
        Some(method) => format!("{class}.{method}"),
        None => class,
    })
}

/// An exception the extension did not catch, sorted by who can fix it: the
/// runtime (a Java API it lacks), the website (an HTTP error status, the
/// network) or the source (its own code stopped on what the site sent).
const RUNTIME_LIMITS: [&str; 9] = [
    "Jsoup data exceeds text limit",
    "Jsoup selector exceeds size limit",
    "Jsoup selection exceeds text limit",
    "not a collection",
    "Unsupported charset",
    "Unsupported date pattern",
    "Unsupported date representation",
    "required serialized field is missing",
    "AES input is not block-aligned",
];
fn guest_failure(error: &str) -> Option<Value> {
    let rest = error.strip_prefix("uncaught ")?;
    let (class, message) = rest.split_once(": ").unwrap_or((rest, ""));
    let class = class
        .strip_prefix('L')
        .and_then(|c| c.strip_suffix(';'))
        .unwrap_or(class)
        .replace('/', ".");
    let class = (class.len() <= 180
        && !class.is_empty()
        && class
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"._$".contains(&c))
        && !class.split('.').any(str::is_empty))
    .then_some(class)?;
    let simple = class.rsplit('.').next().unwrap_or(&class);
    if [
        "NoSuchMethodError",
        "NoSuchFieldError",
        "AbstractMethodError",
        "NoClassDefFoundError",
        "ClassNotFoundException",
        "UnsatisfiedLinkError",
        "IncompatibleClassChangeError",
        "VerifyError",
        "UnsupportedOperationException",
    ]
    .contains(&simple)
    {
        return Some(json!({"kind":"runtimeGap","api":class}));
    }
    // The decoder met JSON of another shape than the extension's model:
    // kotlinx reports that as a SerializationException.
    if message.starts_with("Expected a JSON object and descriptor") {
        return Some(json!({"kind":"sourceResponse","api":null}));
    }
    // Our own natives raise these for features or limits the runtime lacks;
    // they say nothing about the website or the extension.
    // Kotlin code creates typed arrays (`toTypedArray()`, `arrayOf`), so an
    // untyped Object[] where it expects its own array type came from one of
    // the runtime's natives, not from the website or the extension.
    let untyped_array = simple == "ClassCastException"
        && message.starts_with("java.lang.Object[] cannot be cast to [");
    if untyped_array
        || RUNTIME_LIMITS
            .iter()
            .any(|prefix| message.starts_with(prefix))
    {
        return Some(json!({"kind":"runtimeGap","api":class}));
    }
    if let Some(code) = message
        .strip_prefix("HTTP error ")
        .and_then(|code| code.trim().parse::<u16>().ok())
        .filter(|code| (100..600).contains(code))
    {
        return Some(json!({"kind":"httpStatus","api":null,"status":code}));
    }
    if [
        "SocketTimeoutException",
        "UnknownHostException",
        "ConnectException",
        "SSLException",
        "SSLHandshakeException",
        "InterruptedIOException",
    ]
    .contains(&simple)
    {
        return Some(json!({"kind":"network","api":class}));
    }
    let mut value = json!({"kind":"sourceError","api":class});
    if let Some(text) = reader_message(message) {
        value["message"] = json!(text);
    }
    Some(value)
}

/// A message an extension wrote for its readers: one short line of words,
/// with nothing that looks like an address, a query or a token.
fn reader_message(message: &str) -> Option<String> {
    let text = message.trim();
    let long_run = text
        .split(|c: char| !c.is_ascii_alphanumeric())
        .any(|run| run.len() >= 20);
    (!text.is_empty()
        && text.chars().count() <= 160
        && !text.contains("://")
        && !text.contains(['?', '=', '&', '@', '/', '\\', '{', '<', '\n', '\r'])
        && !text.to_ascii_lowercase().contains("token")
        && !long_run
        && !text.chars().any(char::is_control))
    .then(|| text.to_string())
}

/// Extensions report bot checks as IOExceptions telling the reader to open the
/// site in a WebView (Tachiyomi's convention), or naming the captcha or
/// Cloudflare. Only the kind is disclosed, never the message.
fn asks_for_website_check(error: &str) -> bool {
    // Keiyoushi's shared code throws a plain Exception for its own site check
    // (Comix: "Open in WebView to pass the site's check").
    let Some(message) = error
        .strip_prefix("uncaught java.io.IOException:")
        .or_else(|| error.strip_prefix("uncaught java.lang.Exception:"))
    else {
        return false;
    };
    let message = message.to_ascii_lowercase();
    [
        "captcha",
        "cloudflare",
        "open in webview",
        "solve the challenge",
        "bot verification",
    ]
    .iter()
    .any(|marker| message.contains(marker))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn an_extension_refusing_an_operation_is_not_offered() {
        let uoe = "uncaught java.lang.UnsupportedOperationException: ";
        assert!(refused_by_extension(uoe, "Li0;.getSearchManga"));
        assert!(refused_by_extension(uoe, "i0.getSearchManga"));
        assert!(refused_by_extension(
            uoe,
            "keiyoushi.source.Generated.getSearchManga"
        ));
        assert!(!refused_by_extension(
            uoe,
            "androidx.webkit.internal.X.getPageList"
        ));
        assert!(!refused_by_extension(
            uoe,
            "i0.getSearchManga via java.util.AbstractList.add"
        ));
        assert!(refused_by_extension(
            uoe,
            "Lkeiyoushi/source/Generated;.getSearchManga"
        ));
        assert!(refused_by_extension(
            "uncaught kotlin.NotImplementedError: An operation is not implemented.",
            "Leu/kanade/tachiyomi/extension/en/x/X;.latestUpdatesRequest"
        ));
        // A native raised it, or bundled library code, or outside the API.
        assert!(!refused_by_extension(
            uoe,
            "Li0;.getSearchManga via Ljava/util/AbstractList;.add"
        ));
        assert!(!refused_by_extension(
            uoe,
            "Landroidx/webkit/internal/ApiFeature;.getSearchManga"
        ));
        assert!(!refused_by_extension(uoe, "Li0;.b"));
        assert!(!refused_by_extension(
            "uncaught java.lang.IllegalStateException: x",
            "Li0;.getSearchManga"
        ));
    }

    #[test]
    fn throw_sites_read_as_short_code_names() {
        assert_eq!(
            throw_location(
                "Leu/kanade/tachiyomi/extension/en/vizmanga/VizManga;.chapterListParse via Lkotlin/jvm/internal/Intrinsics;.checkNotNull"
            )
            .as_deref(),
            Some("VizManga.chapterListParse via Intrinsics.checkNotNull")
        );
        assert_eq!(
            throw_location("Lx/Parser$parse$1;.invokeSuspend").as_deref(),
            Some("Parser$parse$1.invokeSuspend")
        );
        // The VM names the thrower in dotted form, the native it called raw.
        assert_eq!(
            throw_location(
                "eu.kanade.tachiyomi.extension.en.vizmanga.VizManga.chapterListParse via Lkotlin/jvm/internal/Intrinsics;.checkNotNull"
            )
            .as_deref(),
            Some("VizManga.chapterListParse via Intrinsics.checkNotNull")
        );
        assert_eq!(
            throw_location("p0.a via Lokhttp3/Request$Builder;.url").as_deref(),
            Some("p0.a via Request$Builder.url")
        );
        assert_eq!(
            throw_location("x.Parser$parse$1.invokeSuspend").as_deref(),
            Some("Parser$parse$1.invokeSuspend")
        );
        assert_eq!(throw_location("noowner"), None);
        assert_eq!(throw_location("https://a.b/c?token=1"), None);
        assert_eq!(throw_location("La/B;.has space"), None);
        assert_eq!(
            panic_location("/Users/runner/work/src/coroutine_compat.rs", 613).as_deref(),
            Some("coroutine_compat.rs:613")
        );
        assert_eq!(panic_location("", 1), None);
    }
    #[test]
    fn only_host_api_names_are_disclosed() {
        let value = diagnostic("resolution error: no method parseCaseInsensitive () in Ljava/time/format/DateTimeFormatterBuilder;").unwrap();
        assert_eq!(value["kind"], "unsupportedAPI");
        assert_eq!(
            value["api"],
            "java.time.format.DateTimeFormatterBuilder.parseCaseInsensitive"
        );
        let native = diagnostic(r#"fatal: no native for ("Lkotlin/time/Instant$Companion;", "fromEpochMilliseconds-x", "(J)Lkotlin/time/Instant;")"#).unwrap();
        assert_eq!(native["kind"], "runtimeGap");
        assert_eq!(
            native["api"],
            "kotlin.time.Instant$Companion.fromEpochMilliseconds"
        );
        let constructor = diagnostic("resolution error: no method <init> (Ljava/io/OutputStream;)V in Ljava/util/zip/GZIPOutputStream;").unwrap();
        assert_eq!(constructor["api"], "java.util.zip.GZIPOutputStream.init");
        let inherited = diagnostic("resolution error: no method fromEpochMilliseconds (J)Lkotlin/time/Instant; found (on Lkotlin/time/Instant$Companion; starting from Ljava/lang/Object;)").unwrap();
        assert_eq!(inherited["kind"], "unsupportedAPI");
        assert_eq!(
            inherited["api"],
            "kotlin.time.Instant$Companion.fromEpochMilliseconds"
        );
        let source_api = diagnostic("resolution error: no method values ()[Leu/kanade/tachiyomi/source/model/UpdateStrategy; found (on Leu/kanade/tachiyomi/source/model/UpdateStrategy; starting from Ljava/lang/Object;)").unwrap();
        assert_eq!(
            source_api["api"],
            "eu.kanade.tachiyomi.source.model.UpdateStrategy.values"
        );
        let field = diagnostic("resolution error: no static field CASE_INSENSITIVE_ORDER Ljava/util/Comparator; in Ljava/lang/String;").unwrap();
        assert_eq!(field["kind"], "unsupportedAPI");
        assert_eq!(field["api"], "java.lang.String.CASE_INSENSITIVE_ORDER");
        let class =
            diagnostic("resolution error: class not found: Ljava/math/RoundingMode;").unwrap();
        assert_eq!(class["api"], "java.math.RoundingMode");
        assert!(diagnostic("fatal: invoke_virtual on null").unwrap()["api"].is_null());
        assert!(
            diagnostic(r#"fatal: no native for ("Lprivate/Thing;", "token", "()V")"#).unwrap()
                ["api"]
                .is_null()
        );
        for error in [
            "resolution error: class not found: Lextension/private/token;",
            "resolution error: class not found: Ljava/private?token=secret;",
            "resolution error: class not found: Ljava//secret;",
        ] {
            assert!(diagnostic(error).is_none_or(|v| v["api"].is_null()));
        }
        assert_eq!(
            diagnostic("instruction budget exceeded").unwrap()["kind"],
            "executionLimit"
        );
        assert_eq!(
            diagnostic("fatal: interpreter budget exhausted (possible infinite loop)").unwrap()
                ["kind"],
            "executionLimit"
        );
        assert!(diagnostic("Invalid extension input.").is_none());
        let bad_json =
            diagnostic("resolution error: json: https://private.example/?token=secret").unwrap();
        assert_eq!(bad_json["kind"], "sourceResponse");
        let thrown = diagnostic(
            "uncaught kotlinx.serialization.SerializationException: Unexpected JSON input: <html>",
        )
        .unwrap();
        assert_eq!(thrown["kind"], "sourceResponse");
        assert!(!bad_json.to_string().contains("secret"));
    }
    #[test]
    fn runtime_limits_thrown_as_exceptions_are_aninext_gaps() {
        for error in [
            "uncaught java.lang.IllegalArgumentException: Jsoup data exceeds text limit",
            "uncaught java.nio.charset.UnsupportedCharsetException: Unsupported charset: MS932",
            "uncaught java.time.DateTimeException: Unsupported date pattern",
        ] {
            assert_eq!(diagnostic(error).unwrap()["kind"], "runtimeGap", "{error}");
        }
        let thrown = diagnostic("uncaught java.lang.Exception: Chapter not found").unwrap();
        assert_eq!(thrown["kind"], "sourceError");
        let untyped = diagnostic(
            "uncaught java.lang.ClassCastException: java.lang.Object[] cannot be cast to [Lc4;",
        )
        .unwrap();
        assert_eq!(untyped["kind"], "runtimeGap");
        // A JSON element of another shape than expected is what the site sent.
        let shape = diagnostic(
            "uncaught java.lang.ClassCastException: kotlinx.serialization.json.JsonArray cannot be cast to kotlinx.serialization.json.JsonObject",
        )
        .unwrap();
        assert_eq!(shape["kind"], "sourceError");
    }
    #[test]
    fn uncaught_exceptions_say_who_can_fix_them_without_private_text() {
        let gap = diagnostic("uncaught java.lang.NoSuchMethodError: no method x").unwrap();
        assert_eq!(gap["kind"], "runtimeGap");
        assert_eq!(gap["api"], "java.lang.NoSuchMethodError");
        assert_eq!(
            diagnostic("resolution error: no instance field x in Lfoo;").unwrap()["kind"],
            "runtimeGap"
        );
        let status =
            diagnostic("uncaught eu.kanade.tachiyomi.network.HttpException: HTTP error 503")
                .unwrap();
        assert_eq!(status["kind"], "httpStatus");
        assert_eq!(status["status"], 503);
        assert_eq!(
            diagnostic("uncaught java.io.IOException: HTTP error 404").unwrap()["status"],
            404
        );
        let slow =
            diagnostic("uncaught java.net.SocketTimeoutException: https://private.example/?t=1")
                .unwrap();
        assert_eq!(slow["kind"], "network");
        assert!(!slow.to_string().contains("private"));
        let npe = diagnostic("uncaught java.lang.NullPointerException: ").unwrap();
        assert_eq!(npe["kind"], "sourceError");
        assert_eq!(npe["api"], "java.lang.NullPointerException");
        assert!(npe.get("message").is_none());
        let locked =
            diagnostic("uncaught java.lang.Exception: Log in via WebView to read this chapter")
                .unwrap();
        assert_eq!(locked["message"], "Log in via WebView to read this chapter");
        assert_eq!(
            diagnostic("uncaught Leu/kanade/tachiyomi/extension/zh/x/LockedException;: 无法找到包含图片数据的脚本")
                .unwrap()["api"],
            "eu.kanade.tachiyomi.extension.zh.x.LockedException"
        );
        for private in [
            "uncaught java.lang.Exception: Failed https://private.example/x",
            "uncaught java.lang.Exception: bad session=abc",
            "uncaught java.lang.Exception: token expired",
            "uncaught java.lang.Exception: key a1b2c3d4e5f6a7b8c9d0e1f2 rejected",
            "uncaught java.lang.Exception: {\"error\":\"x\"}",
        ] {
            let value = diagnostic(private).unwrap();
            assert_eq!(value["kind"], "sourceError");
            assert!(value.get("message").is_none(), "{private}");
        }
        assert!(diagnostic("uncaught Ljava/private?token=secret;: x").is_none());
    }
    #[test]
    fn bot_checks_reported_by_extensions_ask_for_website_verification() {
        for error in [
            "uncaught java.io.IOException: Shape-selecting captcha detected. Open in WebView to solve manually or turn on the setting to solve automatically.",
            "uncaught java.io.IOException: Failed to bypass Cloudflare",
            "uncaught java.io.IOException: Open in WebView and retry https://private.example/?token=secret",
            "uncaught java.lang.Exception: Open in WebView to pass the site's check",
        ] {
            let value = diagnostic(error).unwrap();
            assert_eq!(value["kind"], "websiteVerification");
            assert!(value["api"].is_null());
            assert!(!value.to_string().contains("secret"));
        }
        assert_eq!(
            diagnostic("uncaught java.io.IOException: HTTP error 500").unwrap()["kind"],
            "httpStatus"
        );
        assert_eq!(
            diagnostic("uncaught java.lang.IllegalStateException: captcha").unwrap()["kind"],
            "sourceError"
        );
    }
}
