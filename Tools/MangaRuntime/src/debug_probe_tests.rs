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
    let mut command: Value =
        serde_json::from_str(&std::env::var("MANGA_DEBUG_OP").unwrap()).unwrap();
    command["modern"] = json!(true);
    command
        .as_object_mut()
        .unwrap()
        .entry("source")
        .or_insert(json!(0));
    command["timeZoneID"] = json!("UTC");
    let body = std::env::var("MANGA_DEBUG_BODY")
        .ok()
        .map(|p| std::fs::read(p).unwrap())
        .unwrap_or_default();
    let result = execute(
        &apk,
        serde_json::from_value(command).unwrap(),
        move |r: &HttpData| {
            eprintln!("  {} {} headers={:?}", r.method, r.url, r.headers);
            if let Some(b) = &r.body_bytes {
                eprintln!("  body: {}", String::from_utf8_lossy(b));
            }
            HttpResp {
                code: 200,
                message: "OK".into(),
                headers: vec![("Content-Type".into(), "text/html; charset=utf-8".into())],
                body: Some(body.clone()),
            }
        },
    );
    match result {
        Ok(v) => eprintln!(
            "OK: {}",
            serde_json::to_string(&v)
                .unwrap()
                .chars()
                .take(3000)
                .collect::<String>()
        ),
        Err(e) => eprintln!(
            "ERROR: {e}\nDIAG: {}",
            diagnostics::diagnostic(&e.to_string()).unwrap_or_default()
        ),
    }
}

/// Every APK in MANGA_DEBUG_DIR through each operation with an empty page,
/// printing the first error per operation (offline, opt-in).
#[test]
#[ignore]
fn debug_directory_probe() {
    let dir = std::env::var("MANGA_DEBUG_DIR").unwrap();
    let mut paths: Vec<_> = std::fs::read_dir(&dir)
        .unwrap()
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.extension().is_some_and(|x| x == "apk"))
        .collect();
    paths.sort();
    let body: Vec<u8> = std::env::var("MANGA_DEBUG_BODY")
        .ok()
        .map(|p| std::fs::read(p).unwrap())
        .unwrap_or_else(|| b"<html><body></body></html>".to_vec());
    let ops = [
        json!({"op":"popular"}),
        json!({"op":"latest"}),
        json!({"op":"search","query":"one"}),
        json!({"op":"book","manga":{"url":"/manga/one","title":"One"}}),
        json!({"op":"pages","chapter":{"url":"/manga/one/chapter-1","name":"Chapter 1"}}),
        json!({"op":"settings"}),
    ];
    for path in paths {
        let apk = std::fs::read(&path).unwrap();
        let name = path.file_name().unwrap().to_string_lossy().to_string();
        for op in &ops {
            let mut command = op.clone();
            command["modern"] = json!(true);
            command["source"] = json!(0);
            command["timeZoneID"] = json!("UTC");
            if let Ok(cache) = std::env::var("MANGA_DEBUG_CACHE") {
                command["cacheDirectory"] = json!(format!("{cache}/{name}"));
            }
            let body = body.clone();
            let label = command["op"].as_str().unwrap().to_owned();
            let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
                execute(
                    &apk,
                    serde_json::from_value(command).unwrap(),
                    move |r: &HttpData| {
                        if std::env::var_os("MANGA_DEBUG_REQUESTS").is_some() {
                            let hex: String = r
                                .body_bytes
                                .iter()
                                .flatten()
                                .map(|b| format!("{b:02x}"))
                                .collect();
                            eprintln!("REQUEST {} {} body={hex}", r.method, r.url);
                        }
                        HttpResp {
                            code: 200,
                            message: "OK".into(),
                            headers: vec![(
                                "Content-Type".into(),
                                "text/html; charset=utf-8".into(),
                            )],
                            body: Some(body.clone()),
                        }
                    },
                )
            }));
            match result {
                Ok(Ok(_)) => eprintln!("PROBE {name} {label}: ok"),
                Ok(Err(e)) => eprintln!(
                    "PROBE {name} {label}: {}",
                    e.to_string().chars().take(400).collect::<String>()
                ),
                Err(_) => eprintln!("PROBE {name} {label}: panic"),
            }
        }
    }
}
