//! MangaFire 1.6.41 (KeiSource framework, suspend update lambdas, VRF signing
//! interceptor and a captcha-detecting interceptor) against owned API replies.
use super::*;

fn fixture(name: &str) -> String {
    std::fs::read_to_string(format!(
        "{}/../../Tests/MangaRuntimeTests/OwnedFixtures/{name}",
        env!("CARGO_MANIFEST_DIR")
    ))
    .unwrap()
}

fn apk() -> Vec<u8> {
    std::fs::read(format!(
        "{}/tachiyomi-all.mangafire-v1.6.41.apk",
        std::env::var("MANGA_TEST_APK_DIR").unwrap()
    ))
    .unwrap()
}

fn run(
    apk: &[u8],
    mut command: Value,
    http: impl Fn(&HttpData) -> HttpResp + 'static,
) -> Result<Value, String> {
    command["modern"] = json!(true);
    command["source"] = json!(0);
    command["timeZoneID"] = json!("UTC");
    execute(apk, serde_json::from_value(command).unwrap(), http).map_err(|e| e.to_string())
}

fn api(request: &HttpData) -> HttpResp {
    eprintln!("mangafire: {} {}", request.method, request.url);
    let path = request.url.split('?').next().unwrap();
    assert!(
        request.url.contains("vrf="),
        "API requests are signed: {}",
        request.url
    );
    let file = match path {
        "https://mangafire.to/api/titles" => "titles",
        "https://mangafire.to/api/titles/ownedid" => "details",
        "https://mangafire.to/api/titles/ownedid/chapters" => "chapters",
        "https://mangafire.to/api/chapters/202" => "pages",
        other => panic!("Unexpected MangaFire request: {other}"),
    };
    HttpResp::ok(fixture(&format!("mangafire-{file}.json")))
}

#[test]
fn mangafire_1_6_41_owned_reading_flow() {
    let apk = apk();
    let catalog = run(&apk, json!({"op":"popular"}), api).unwrap();
    assert_eq!(catalog["mangas"][0]["title"], "Owned story");
    assert_eq!(catalog["mangas"][0]["url"], "/title/ownedid-owned-story");
    let title = catalog["mangas"][0].clone();
    let book = run(&apk, json!({"op":"book","manga":title}), api).unwrap();
    let description = book["manga"]["description"].as_str().unwrap();
    eprintln!("description: {description:?}");
    // Keiyoushi's MarkdownDescription walks jsoup nodes (Element is a Node,
    // block tags become paragraphs).
    assert!(
        description.contains(
            "Owned **bold** description\n\nSecond [link](https://example.com/x)\n\n- One\n- Two"
        ),
        "{description}"
    );
    assert!(
        description.contains("[MangaBaka](https://mangabaka.org/1)"),
        "{description}"
    );
    assert_eq!(book["manga"]["author"], "Owned Author");
    let chapters = book["chapters"].as_array().unwrap();
    assert_eq!(chapters.len(), 2);
    assert_eq!(chapters[0]["name"], "Ch. 2 - Second");
    assert_eq!(chapters[0]["uploadedAt"], 1_709_210_096_000_i64);
    let pages = run(&apk, json!({"op":"pages","chapter":chapters[0]}), api).unwrap();
    assert_eq!(
        pages[0]["imageURL"],
        "https://images.example/owned-page-1.webp"
    );
    assert_eq!(
        pages[1]["imageURL"],
        "https://images.example/owned-page-2.webp"
    );
    let image = run(&apk, json!({"op":"image","image":pages[0]}), |r| {
        assert_eq!(r.url, "https://images.example/owned-page-1.webp");
        HttpResp {
            code: 200,
            message: "OK".into(),
            headers: vec![],
            body: Some(vec![0, 255, 23, 128]),
        }
    })
    .unwrap();
    assert_eq!(
        STANDARD
            .decode(image["bodyBase64"].as_str().unwrap())
            .unwrap(),
        [0, 255, 23, 128]
    );
    let search = run(&apk, json!({"op":"search","query":"owned"}), |r| {
        assert!(r.url.contains("keyword=owned"));
        api(r)
    })
    .unwrap();
    assert_eq!(search["mangas"][0]["title"], "Owned story");
}

/// MangaFire answers 403 `{"error":"captcha_required"}` until its shape
/// captcha is solved in a browser. With automatic solving off (the default),
/// the extension must surface its own message instead of a generic failure,
/// so the app can send the reader to the website.
#[test]
fn mangafire_1_6_41_reports_captcha_for_manual_verification() {
    let apk = apk();
    let error = run(&apk, json!({"op":"popular"}), |_| HttpResp {
        code: 403,
        message: "Forbidden".into(),
        headers: vec![("Content-Type".into(), "application/json".into())],
        body: Some(br#"{"error":"captcha_required"}"#.to_vec()),
    })
    .unwrap_err();
    assert!(error.contains("captcha"), "{error}");
    assert_eq!(
        crate::diagnostics::diagnostic(&error).unwrap()["kind"],
        "websiteVerification"
    );
}
