//! Opt-in offline diagnostics: runs one operation of an exact APK against a
//! local HTML/JSON file and prints every request and the exact error.
//! Never runs in CI.
//!
//! MANGA_DEBUG_APK=/path.apk MANGA_DEBUG_OP='{"op":"search","query":"one"}' \
//! MANGA_DEBUG_BODY=/path/page.html cargo test debug_source_probe -- --ignored --nocapture
use super::*;

#[test]
#[ignore]
fn debug_source_probe() {
    let apk = std::fs::read(std::env::var("MANGA_DEBUG_APK").unwrap()).unwrap();
    let mut command: Value = serde_json::from_str(&std::env::var("MANGA_DEBUG_OP").unwrap()).unwrap();
    command["modern"] = json!(true);
    command.as_object_mut().unwrap().entry("source").or_insert(json!(0));
    command["timeZoneID"] = json!("UTC");
    let body = std::env::var("MANGA_DEBUG_BODY").ok().map(|p| std::fs::read(p).unwrap()).unwrap_or_default();
    let result = execute(&apk, serde_json::from_value(command).unwrap(), move |r: &HttpData| {
        eprintln!("  {} {} headers={:?}", r.method, r.url, r.headers);
        if let Some(b) = &r.body_bytes { eprintln!("  body: {}", String::from_utf8_lossy(b)); }
        HttpResp { code: 200, message: "OK".into(), headers: vec![("Content-Type".into(), "text/html; charset=utf-8".into())], body: Some(body.clone()) }
    });
    match result {
        Ok(v) => eprintln!("OK: {}", serde_json::to_string(&v).unwrap().chars().take(3000).collect::<String>()),
        Err(e) => eprintln!("ERROR: {e}\nDIAG: {}", diagnostics::diagnostic(&e.to_string()).unwrap_or_default()),
    }
}
