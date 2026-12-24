//! `Response.request` after redirects. The host follows redirects itself and
//! reports where the chain ended; extensions such as MangaKatana read
//! `response.request.url` to tell a single-result redirect (straight to a
//! series page) from a result list.
//!
//! A client built with `followRedirects(false)` gets the redirect itself: an
//! interceptor closest to the network marks its requests, and the host then
//! hands back the 3xx answer. Keiyoushi's web view code needs it to send the
//! view to the page's new address (Temple Scan's `/challenge`).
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

/// Internal request header asking the host not to follow a redirect. It never
/// leaves the device (`http_wire`).
pub(crate) const STAY_HEADER: &str = "X-AniNext-Stay";
const STAY: &str = "Lapp/animecompanion/runtime/StayInterceptor;";

fn is_stay(vm: &Vm, value: &JValue) -> bool {
    matches!(value, JValue::Obj(id)
        if vm.str_of(vm.classes[vm.arena.objects[*id as usize].class as usize].descriptor) == STAY)
}
fn follow_redirects(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::OkHttpBuilder {
        interceptors,
        mut network_interceptors,
    }) = vm.payload_of(args[0])
    else {
        return Err(NatErr::Throw(vm.err_iae("Expected an HTTP client builder")));
    };
    network_interceptors.retain(|value| !is_stay(vm, value));
    if args[1].is_zero() {
        let stay = vm
            .alloc_native(STAY, Native::Opaque)
            .map_err(NatErr::Fatal)?;
        network_interceptors.push(stay);
    }
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::OkHttpBuilder {
        interceptors,
        network_interceptors,
    });
    Ok(args[0])
}
fn invoke(vm: &mut Vm, value: JValue, name: &str, sig: &str, args: Vec<JValue>) -> R {
    vm.invoke_virtual_args(value, name, sig, args)
        .map_err(|error| match error {
            JvmError::Uncaught(id) => NatErr::Throw(id),
            error => NatErr::Fatal(error),
        })
}
fn stay(vm: &mut Vm, args: &[JValue]) -> R {
    let asked = invoke(vm, args[1], "request", "()Lokhttp3/Request;", vec![])?;
    let Some(Native::Request {
        url,
        method,
        mut headers,
        body,
    }) = vm.payload_of(asked)
    else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    headers.push((STAY_HEADER.into(), "1".into()));
    let marked = vm
        .alloc_native(
            "Lokhttp3/Request;",
            Native::Request {
                url,
                method,
                headers,
                body,
            },
        )
        .map_err(NatErr::Fatal)?;
    let response = invoke(
        vm,
        args[1],
        "proceed",
        "(Lokhttp3/Request;)Lokhttp3/Response;",
        vec![marked],
    )?;
    // The extension sees the request it made.
    if let JValue::Obj(id) = response {
        if let Some(Native::Response { request, .. }) = &mut vm.arena.objects[id as usize].native {
            *request = asked;
        }
    }
    Ok(response)
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class: "Lokhttp3/OkHttpClient$Builder;",
        name: "followRedirects",
        sig: "(Z)Lokhttp3/OkHttpClient$Builder;",
        instance: true,
        f: follow_redirects,
    })?;
    vm.register_native(NativeEntry {
        class: STAY,
        name: "intercept",
        sig: "(Lokhttp3/Interceptor$Chain;)Lokhttp3/Response;",
        instance: true,
        f: stay,
    })?;
    let class = vm.ensure_class_by_desc(STAY)?;
    let interceptor = vm.ensure_class_by_desc("Lokhttp3/Interceptor;")?;
    vm.classes[class as usize].interfaces.push(interceptor);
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
