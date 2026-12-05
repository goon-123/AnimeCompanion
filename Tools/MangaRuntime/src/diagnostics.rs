//! Only bounded host identifiers cross into user-visible errors. Guest exception
//! messages may contain request URLs, cookies or tokens and stay out of this data.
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
    } else {
        return None;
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
            "uncaught Ljava/lang/Exception;: https://private.example/?token=secret",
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
        assert!(diagnostic("uncaught java.io.IOException: HTTP error 500").is_none());
        assert!(diagnostic("uncaught java.lang.IllegalStateException: captcha").is_none());
    }
}
