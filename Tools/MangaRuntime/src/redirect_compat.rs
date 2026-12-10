//! `Response.request` after redirects. The host follows redirects itself and
//! reports where the chain ended; extensions such as MangaKatana read
//! `response.request.url` to tell a single-result redirect (straight to a
//! series page) from a result list.
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, Vm};
use dexvm::JValue;
type R = Result<JValue, NatErr>;

/// Internal header the bridge attaches when the final URL differs.
pub(crate) const FINAL_URL_HEADER: &str = "X-AniNext-Final-URL";

fn request(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Response {
        request, headers, ..
    }) = vm.payload_of(args[0])
    else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let Some(final_url) = headers
        .iter()
        .find(|(k, _)| k.eq_ignore_ascii_case(FINAL_URL_HEADER))
        .map(|(_, v)| v.clone())
    else {
        return Ok(request);
    };
    let Some(Native::Request {
        url,
        method,
        headers,
        body,
    }) = vm.payload_of(request)
    else {
        return Ok(request);
    };
    if url == final_url {
        return Ok(request);
    }
    // Only the URL changes; the extension reads it to see where it landed.
    let landed = vm
        .alloc_native(
            "Lokhttp3/Request;",
            Native::Request {
                url: final_url,
                method,
                headers,
                body,
            },
        )
        .map_err(NatErr::Fatal)?;
    crate::request_tag_compat::copy_tags(vm, request, landed);
    Ok(landed)
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class: "Lokhttp3/Response;",
        name: "request",
        sig: "()Lokhttp3/Request;",
        instance: true,
        f: request,
    })
}

/// Bridge side: keep the redirect's end point only when it is a plain
/// http(s) URL that differs from the request.
pub(crate) fn final_url_header(
    requested: &str,
    reported: Option<&str>,
) -> Option<(String, String)> {
    let reported = reported?.trim();
    let valid = (reported.starts_with("https://") || reported.starts_with("http://"))
        && reported.len() <= 8192
        && reported.bytes().all(|b| (33..127).contains(&b));
    (valid && reported != requested).then(|| (FINAL_URL_HEADER.to_owned(), reported.to_owned()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_differing_web_urls_become_final_urls() {
        assert_eq!(final_url_header("https://a/x", Some("https://a/x")), None);
        assert_eq!(final_url_header("https://a/x", None), None);
        assert_eq!(
            final_url_header("https://a/x", Some("javascript:alert(1)")),
            None
        );
        assert_eq!(final_url_header("https://a/x", Some("https://a/y z")), None);
        assert_eq!(
            final_url_header("https://a/page/1?search=x", Some("https://a/manga/one.123")),
            Some((
                FINAL_URL_HEADER.to_owned(),
                "https://a/manga/one.123".to_owned()
            ))
        );
    }
}
