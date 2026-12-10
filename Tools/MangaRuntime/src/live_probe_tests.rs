//! Opt-in live diagnostics: runs an exact APK against its real website through
//! `curl`, printing each request and the first failing step. Never runs in CI.
//!
//! MANGA_LIVE_APK=/path/to.apk MANGA_LIVE_SOURCE=8 cargo test live_source_probe -- --ignored --nocapture
use super::*;
use std::process::Command as Process;

fn curl(request: &HttpData) -> HttpResp {
    let dir = std::env::temp_dir().join(format!("manga-live-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let (head, body, sent) = (dir.join("head"), dir.join("body"), dir.join("sent"));
    let mut cmd = Process::new("curl");
    cmd.args([
        "-sS",
        "--compressed",
        "--max-time",
        "30",
        "-X",
        &request.method,
        "-D",
    ])
    .arg(&head)
    .arg("-o")
    .arg(&body);
    for (k, v) in &request.headers {
        if !k.eq_ignore_ascii_case("accept-encoding") {
            cmd.arg("-H").arg(format!("{k}: {v}"));
        }
    }
    if let Some(bytes) = &request.body_bytes {
        std::fs::write(&sent, bytes).unwrap();
        cmd.arg("--data-binary").arg(format!("@{}", sent.display()));
    }
    cmd.arg(&request.url);
    let status = cmd.status().unwrap();
    let head_text = std::fs::read_to_string(&head).unwrap_or_default();
    let block = head_text
        .split("\r\n\r\n")
        .filter(|b| b.starts_with("HTTP/"))
        .last()
        .unwrap_or("")
        .to_owned();
    let mut lines = block.lines();
    let code = lines
        .next()
        .and_then(|l| l.split_whitespace().nth(1))
        .and_then(|c| c.parse().ok())
        .unwrap_or(599);
    let headers: Vec<(String, String)> = lines
        .filter_map(|l| l.split_once(':'))
        .filter(|(k, _)| {
            !k.eq_ignore_ascii_case("content-encoding") && !k.eq_ignore_ascii_case("content-length")
        })
        .map(|(k, v)| (k.trim().to_owned(), v.trim().to_owned()))
        .collect();
    let bytes = std::fs::read(&body).unwrap_or_default();
    eprintln!(
        "  {} {} -> {} ({} bytes){}",
        request.method,
        request.url,
        code,
        bytes.len(),
        if status.success() {
            String::new()
        } else {
            format!(" curl={status}")
        }
    );
    HttpResp {
        code,
        message: String::new(),
        headers,
        body: Some(bytes),
    }
}

fn step(apk: &[u8], name: &str, mut command: Value, source: usize) -> Option<Value> {
    command["modern"] = json!(true);
    command["source"] = json!(source);
    command["timeZoneID"] = json!("UTC");
    eprintln!("== {name}");
    match serde_json::from_value(command)
        .map_err(|e| e.to_string())
        .and_then(|c| execute(apk, c, curl))
    {
        Ok(value) => Some(value),
        Err(error) => {
            eprintln!("!! {name} failed: {error}");
            None
        }
    }
}

#[test]
#[ignore]
fn live_source_probe() {
    let apk = std::fs::read(std::env::var("MANGA_LIVE_APK").unwrap()).unwrap();
    let source: usize = std::env::var("MANGA_LIVE_SOURCE")
        .unwrap_or("0".into())
        .parse()
        .unwrap();
    let query = std::env::var("MANGA_LIVE_QUERY").ok();
    let catalog = match &query {
        Some(q) => step(&apk, "search", json!({"op":"search","query":q}), source),
        None => step(&apk, "popular", json!({"op":"popular"}), source),
    };
    let Some(catalog) = catalog else { return };
    let count = catalog["mangas"].as_array().map_or(0, |m| m.len());
    eprintln!("   {count} titles, hasNext={}", catalog["hasNext"]);
    let Some(title) = catalog["mangas"].get(0).cloned() else {
        return;
    };
    eprintln!("   first: {}", title["title"]);
    let Some(book) = step(&apk, "book", json!({"op":"book","manga":title}), source) else {
        return;
    };
    let chapters = book["chapters"].as_array().cloned().unwrap_or_default();
    eprintln!("   {} chapters", chapters.len());
    let Some(chapter) = chapters.last().cloned() else {
        return;
    };
    let Some(pages) = step(
        &apk,
        "pages",
        json!({"op":"pages","chapter":chapter}),
        source,
    ) else {
        return;
    };
    let pages = pages.as_array().cloned().unwrap_or_default();
    eprintln!("   {} pages", pages.len());
    let Some(page) = pages.first().cloned() else {
        return;
    };
    if let Some(image) = step(&apk, "image", json!({"op":"image","image":page}), source) {
        let size = image["bodyBase64"]
            .as_str()
            .map_or(0, |b| STANDARD.decode(b).map_or(0, |d| d.len()));
        eprintln!("   image bytes: {size}");
    }
}
