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

/// MangaFire 1.6.44 signs every API request with an HMAC of the current
/// 10-minute period (`Clock.System.now().epochSeconds / 10.minutes.inWholeSeconds`),
/// reads its keys through a WebView message bridge, and gets some replies
/// AES-GCM encrypted over raw deflate. It is built against tachiyomix 1.7 and
/// probes the host's source model by reflection, so on this runtime it must
/// fall back to the joined `genre` and `scanlator` strings.
///
/// Owned data only: the keys are synthetic and the encrypted chapter list is
/// `mangafire-v2-chapters.json`, raw-deflated and sealed with `DATA_KEY` and
/// the 12-byte IV that starts `mangafire-v2-chapters.enc`.
mod v1_6_44 {
    use super::*;
    use hmac::{Hmac, KeyInit as _, Mac as _};
    use std::cell::{Cell, RefCell};
    use std::collections::VecDeque;
    use std::rc::Rc;

    const SIGN_KEY: &str = "6f776e65642d7369676e2d6b6579";
    const DATA_KEY: &str = "6f776e65642d6461746100000000000000000000000000000000000000000001";

    fn apk(version: &str) -> Vec<u8> {
        std::fs::read(format!(
            "{}/tachiyomi-all.mangafire-v{version}.apk",
            std::env::var("MANGA_TEST_APK_DIR").unwrap()
        ))
        .unwrap()
    }

    fn hex(text: &str) -> Vec<u8> {
        (0..text.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&text[i..i + 2], 16).unwrap())
            .collect()
    }

    fn base36(mut value: u64) -> String {
        let digits = b"0123456789abcdefghijklmnopqrstuvwxyz";
        let mut out = Vec::new();
        loop {
            out.push(digits[(value % 36) as usize]);
            value /= 36;
            if value == 0 {
                break;
            }
        }
        out.reverse();
        String::from_utf8(out).unwrap()
    }

    /// The site's clock, `ahead` seconds before the phone's.
    fn site_seconds(ahead: u64) -> u64 {
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs()
            + ahead
    }

    /// The vrf the site expects: `prefix.period.` and the first 16 URL-safe
    /// Base64 characters of HMAC-SHA256(period + "\n" + path?query).
    fn check_signature(url: &str, now: u64) {
        let (base, vrf) = url
            .rsplit_once("&vrf=")
            .or_else(|| url.rsplit_once("?vrf="))
            .unwrap_or_else(|| panic!("unsigned: {url}"));
        let target = &base[base.find("/api/").unwrap()..];
        let mut parts = vrf.splitn(3, '.');
        assert_eq!(parts.next(), Some("ownedprefix"), "{url}");
        let period = parts.next().unwrap();
        // 10 minutes, so `inWholeSeconds` must have answered 600.
        assert!(
            [base36(now / 600), base36(now / 600 - 1)].contains(&period.to_owned()),
            "period {period} for {now}"
        );
        let mut mac = <Hmac<sha2::Sha256>>::new_from_slice(&hex(SIGN_KEY)).unwrap();
        mac.update(format!("{period}\n{target}").as_bytes());
        let expected =
            base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(mac.finalize().into_bytes());
        assert_eq!(parts.next(), Some(&expected[..16]), "{url}");
    }

    fn fixture_bytes(name: &str) -> Vec<u8> {
        std::fs::read(format!(
            "{}/../../Tests/MangaRuntimeTests/OwnedFixtures/{name}",
            env!("CARGO_MANIFEST_DIR")
        ))
        .unwrap()
    }

    /// Serves the home page, a scripted browser that posts the synthetic keys
    /// over the extension's bridge, and the owned API replies.
    fn host(ahead: u64) -> impl Fn(&HttpData) -> HttpResp {
        let events = Rc::new(RefCell::new(VecDeque::<Value>::new()));
        let bridges = Rc::new(RefCell::new(Vec::<String>::new()));
        let signed = Rc::new(Cell::new(0));
        move |request: &HttpData| {
            if request.method == "AC_BROWSER" {
                let value: Value = serde_json::from_str(request.body.as_deref().unwrap()).unwrap();
                eprintln!("mangafire browser: {}", value["op"]);
                let reply = match value["op"].as_str().unwrap() {
                    "load" => {
                        *bridges.borrow_mut() = value["bridges"]
                            .as_array()
                            .map(|names| {
                                names
                                    .iter()
                                    .map(|v| v.as_str().unwrap().to_owned())
                                    .collect()
                            })
                            .unwrap_or_default();
                        let html = value.to_string();
                        assert!(
                            html.contains("https://cdn.example/assets/polyfill-owned.js"),
                            "{html}"
                        );
                        let bridge = bridges
                            .borrow()
                            .first()
                            .cloned()
                            .unwrap_or_else(|| "bridge".into());
                        events.borrow_mut().extend([
                            json!({"type":"started","url":value["url"]}),
                            json!({"type":"finished","url":value["url"]}),
                            json!({"type":"message","name":bridge,"method":"postMessage","message":json!({"prefix":"ownedprefix","sign":SIGN_KEY,"data":DATA_KEY}).to_string()}),
                        ]);
                        json!({})
                    }
                    "next" => events
                        .borrow_mut()
                        .pop_front()
                        .expect("Browser must resolve from owned data"),
                    "close" | "stop" | "decision" => json!({}),
                    "evaluate" => json!({"value":"null"}),
                    other => panic!("Unexpected browser command {other}: {value}"),
                };
                return HttpResp::ok(reply.to_string());
            }
            eprintln!("mangafire: {} {}", request.method, request.url);
            if request.url == "https://mangafire.to/" {
                let mut home = HttpResp::ok(
                    r#"<html><script type="module" src="https://cdn.example/assets/polyfill-owned.js"></script></html>"#,
                );
                let now = chrono::DateTime::from_timestamp(site_seconds(ahead) as i64, 0).unwrap();
                home.headers.push((
                    "date".into(),
                    now.format("%a, %d %b %Y %H:%M:%S GMT").to_string(),
                ));
                return home;
            }
            check_signature(&request.url, site_seconds(ahead));
            signed.set(signed.get() + 1);
            let path = request.url.split('?').next().unwrap();
            let json = |name: &str| HttpResp {
                code: 200,
                message: "OK".into(),
                headers: vec![("Content-Type".into(), "application/json".into())],
                body: Some(fixture_bytes(name)),
            };
            match path {
                "https://mangafire.to/api/v2/titles" => json("mangafire-v2-titles.json"),
                "https://mangafire.to/api/v2/titles/ownedid" => json("mangafire-v2-details.json"),
                "https://mangafire.to/api/v2/titles/ownedid/chapters" => HttpResp {
                    code: 200,
                    message: "OK".into(),
                    headers: vec![
                        ("Content-Type".into(), "application/octet-stream".into()),
                        ("x-enc".into(), "1".into()),
                    ],
                    body: Some(fixture_bytes("mangafire-v2-chapters.enc")),
                },
                "https://mangafire.to/api/v2/chapters/202" => json("mangafire-v2-pages.json"),
                other => panic!("Unexpected MangaFire request: {other}"),
            }
        }
    }

    #[test]
    fn mangafire_1_6_44_owned_reading_flow() {
        reading_flow(&apk("1.6.44"), 0);
    }

    /// 1.6.45 signs with the site's own clock, read from its `Date` header
    /// (`Headers.getDate`), so a phone whose clock is an hour off still works.
    #[test]
    fn mangafire_1_6_45_owned_reading_flow() {
        reading_flow(&apk("1.6.45"), 3_600);
    }

    fn reading_flow(apk: &[u8], ahead: u64) {
        let catalog = run(apk, json!({"op":"popular"}), host(ahead)).unwrap();
        assert_eq!(catalog["mangas"][0]["title"], "Owned story");
        assert_eq!(catalog["mangas"][0]["url"], "/title/ownedid-owned-story");
        assert_eq!(
            catalog["mangas"][0]["thumbnailURL"],
            "https://images.example/owned-cover.webp"
        );
        assert_eq!(catalog["hasNext"], true);

        let search = run(apk, json!({"op":"search","query":"owned"}), {
            let inner = host(ahead);
            move |r: &HttpData| {
                if r.method != "AC_BROWSER" && r.url.contains("/api/v2/titles?") {
                    assert!(r.url.contains("keyword=owned"), "{}", r.url);
                }
                inner(r)
            }
        })
        .unwrap();
        assert_eq!(search["mangas"][0]["title"], "Owned story");

        let title = catalog["mangas"][0].clone();
        let book = run(apk, json!({"op":"book","manga":title}), host(ahead)).unwrap();
        let manga = &book["manga"];
        assert_eq!(manga["author"], "Owned Author");
        assert_eq!(manga["artist"], "Owned Artist");
        // tachiyomix 1.7 genres, joined for a host without SManga.setGenres.
        assert_eq!(manga["genre"], "Manga, Action, Drama, Seinen, Time Loop");
        let description = manga["description"].as_str().unwrap();
        assert!(
            description.contains("Owned **bold** description"),
            "{description}"
        );
        assert!(description.contains("Owned alternate"), "{description}");

        // The chapter list arrived encrypted.
        let chapters = book["chapters"].as_array().unwrap();
        assert_eq!(chapters.len(), 2);
        assert_eq!(chapters[0]["name"], "Ch. 2 - Second");
        assert_eq!(chapters[0]["scanlator"], "official");
        assert_eq!(chapters[0]["uploadedAt"], 1_709_210_096_000_i64);
        assert_eq!(chapters[1]["name"], "Ch. 1");

        let pages = run(
            apk,
            json!({"op":"pages","chapter":chapters[0]}),
            host(ahead),
        )
        .unwrap();
        assert_eq!(
            pages[0]["imageURL"],
            "https://images.example/owned-page-1.webp"
        );
        assert_eq!(
            pages[1]["imageURL"],
            "https://images.example/owned-page-2.webp"
        );
    }
}
