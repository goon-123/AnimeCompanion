//! Only bounded host identifiers cross into user-visible errors. Guest exception
//! messages may contain request URLs, cookies or tokens and stay out of this
//! data, except a short plain sentence an extension wrote for its readers
//! ("Log in to read this chapter"), which carries no address or token.
use serde_json::{json, Value};

pub(super) fn diagnostic(error: &str) -> Option<Value> {
    let kind = if error.starts_with("resolution error: class not found:")
        || error.starts_with("resolution error: no method ")
        || error.starts_with("resolution error: no static field ")
    {
        "unsupportedAPI"
    } else if matches!(error, "instruction budget exceeded" | "stack overflow") {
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
        return Some(json!({"kind":"runtimeGap","api":null}));
    } else {
        return guest_failure(error);
    };
    let api = error.split_whitespace().find_map(|word| {
        let class = word.strip_prefix('L')?.strip_suffix(';')?;
        if class.len() > 180
            || ![
                "java/",
                "kotlin/",
                "kotlinx/",
                "android/",
                "androidx/",
                "okhttp3/",
                "okio/",
                "org/jsoup/",
            ]
            .iter()
            .any(|prefix| class.starts_with(prefix))
            || !class
                .bytes()
                .all(|c| c.is_ascii_alphanumeric() || b"/_$".contains(&c))
            || class.split('/').any(str::is_empty)
        {
            return None;
        }
        Some(class.replace('/', "."))
    });
    Some(json!({"kind":kind,"api":api}))
}

/// An exception the extension did not catch, sorted by who can fix it: the
/// runtime (a Java API it lacks), the website (an HTTP error status, the
/// network) or the source (its own code stopped on what the site sent).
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
    let Some(message) = error.strip_prefix("uncaught java.io.IOException:") else {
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
    fn only_host_api_names_are_disclosed() {
        let value = diagnostic("resolution error: no method parseCaseInsensitive () in Ljava/time/format/DateTimeFormatterBuilder;").unwrap();
        assert_eq!(value["kind"], "unsupportedAPI");
        assert_eq!(value["api"], "java.time.format.DateTimeFormatterBuilder");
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
