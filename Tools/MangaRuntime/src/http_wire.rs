//! Binary-safe request payloads for the existing synchronous C callback.
use super::*;

pub(crate) fn request_json(request: &HttpData) -> Value {
    let stay = |(name, _): &&(String, String)| name == redirect_compat::STAY_HEADER;
    let headers: Vec<_> = request.headers.iter().filter(|h| !stay(h)).collect();
    json!({
        "url": request.url,
        "method": request.method,
        "headers": headers,
        // Absent unless the extension's client stops at redirects.
        "stay": request.headers.iter().any(|h| stay(&h)).then_some(true),
        "body": request.body,
        "bodyBase64": request.body_bytes.as_ref().map(|bytes| STANDARD.encode(bytes)),
    })
}
