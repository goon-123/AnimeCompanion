//! Actual requested APKs, neutral owned catalog-to-image responses, fresh VMs.
use super::*;
fn fixture(name: &str) -> String {
    std::fs::read_to_string(format!(
        "{}/../../Tests/MangaRuntimeTests/OwnedFixtures/{name}",
        env!("CARGO_MANIFEST_DIR")
    ))
    .unwrap()
}
fn run(
    apk: &[u8],
    mut command: Value,
    source: usize,
    http: impl Fn(&HttpData) -> HttpResp + 'static,
) -> Value {
    command["modern"] = json!(true);
    command["source"] = json!(source);
    command["timeZoneID"] = json!("UTC");
    execute(apk, serde_json::from_value(command).unwrap(), http).unwrap()
}
fn respond(prefix: &str, request: &HttpData) -> HttpResp {
    eprintln!("{prefix}: {} {}", request.method, request.url);
    let file = if request.url.contains("search-advanced")
        || request.url.contains("api.omegascans.org/query?")
        || request.url.ends_with("/wp-admin/admin-ajax.php")
        || request.url.ends_with("/serie/?m_orderby=views")
    {
        "catalog"
    } else if request.url.contains("chapter/query")
        || request.url.contains("chapter-listing-by-title-id")
        || request.url.ends_with("/ajax/chapters/")
    {
        "chapters"
    } else if request.url.contains("chapter-detail?")
        || request.url.contains("/chapter/owned/")
        || request.url.ends_with("/chapter-3/")
    {
        "pages"
    } else if request.url.ends_with("/views/update") {
        return HttpResp::ok("{}");
    } else if request.url.contains("/series/owned")
        || request.url.contains("/title/detail/owned-id")
        || request.url.trim_end_matches('/').ends_with("/serie/owned")
    {
        "book"
    } else {
        panic!("Unexpected {prefix} request: {}", request.url)
    };
    if prefix == "mangaball" && file == "chapters" {
        assert_eq!(request.method, "POST");
        assert_eq!(request.body.as_deref(), Some("{\"title_id\":\"owned-id\"}"));
        assert!(request
            .headers
            .iter()
            .any(|(k, v)| k.eq_ignore_ascii_case("Content-Type") && v == "application/json"));
    }
    HttpResp::ok(fixture(&format!(
        "{prefix}-{file}.{}",
        if prefix == "toonily" { "html" } else { "json" }
    )))
}
fn flow(name: &str, prefix: &'static str, source: usize) {
    let apk = std::fs::read(format!(
        "{}/{name}",
        std::env::var("MANGA_TEST_APK_DIR").unwrap()
    ))
    .unwrap();
    for op in ["inspect", "settings"] {
        run(&apk, json!({"op":op}), source, |_| {
            panic!("Metadata must not network")
        });
    }
    let catalog = run(&apk, json!({"op":"popular"}), source, move |r| {
        respond(prefix, r)
    });
    assert_eq!(catalog["mangas"][0]["title"], "Owned story");
    assert_eq!(catalog["hasNext"], false);
    let title = &catalog["mangas"][0];
    assert!(title["memo"].as_str().is_some());
    let book = run(&apk, json!({"op":"book","manga":title}), source, move |r| {
        respond(prefix, r)
    });
    assert_eq!(book["manga"]["description"], "Owned description");
    assert_eq!(book["chapters"].as_array().unwrap().len(), 2);
    assert_eq!(
        book["chapters"][0]["uploadedAt"],
        if prefix == "toonily" {
            1_709_164_800_000_i64
        } else {
            1_709_210_096_123_i64
        }
    );
    let pages = run(
        &apk,
        json!({"op":"pages","chapter":book["chapters"][0]}),
        source,
        move |r| respond(prefix, r),
    );
    assert_eq!(
        pages[0]["imageURL"],
        "https://images.example/owned-page-2.webp"
    );
    assert_eq!(
        pages[1]["imageURL"],
        "https://images.example/owned-page-1.webp"
    );
    let image = run(&apk, json!({"op":"image","image":pages[0]}), source, |r| {
        assert_eq!(r.url, "https://images.example/owned-page-2.webp");
        HttpResp {
            code: 200,
            message: "OK".into(),
            headers: vec![],
            body: Some(vec![0, 255, 23, 128]),
        }
    });
    assert_eq!(
        STANDARD
            .decode(image["bodyBase64"].as_str().unwrap())
            .unwrap(),
        [0, 255, 23, 128]
    );
    // Separate refresh operations must receive the same opaque title metadata.
    run(
        &apk,
        json!({"op":"details","manga":title}),
        source,
        move |r| respond(prefix, r),
    );
    run(
        &apk,
        json!({"op":"chapters","manga":title}),
        source,
        move |r| respond(prefix, r),
    );
}
#[test]
fn omega_owned_reading_flow() {
    flow("tachiyomi-en.omegascans-v1.6.53.apk", "omega", 0)
}
#[test]
fn toonily_owned_reading_flow() {
    flow("tachiyomi-en.toonily-v1.6.81.apk", "toonily", 0)
}
#[test]
fn mangaball_owned_reading_flow() {
    flow("tachiyomi-all.mangaball-v1.6.8.apk", "mangaball", 8)
}
/// 1.6.8 parses through Keiyoushi's `parseAs`, i.e. Mihon's injected
/// `Json { explicitNulls = false }`. Its ImageDto declares nullable CDN and
/// cover members without defaults that the owned catalog omits; they must
/// decode as null instead of failing the whole catalog.
#[test]
fn mangaball_absent_nullable_fields_reading_flow() {
    flow("tachiyomi-all.mangaball-v1.6.8.apk", "mangaball", 8)
}
#[test]
fn invalid_title_metadata_is_rejected_before_any_source_request() {
    let apk = std::fs::read(format!(
        "{}/tachiyomi-all.mangaball-v1.6.8.apk",
        std::env::var("MANGA_TEST_APK_DIR").unwrap()
    ))
    .unwrap();
    for memo in [
        "[]".to_owned(),
        "invalid".into(),
        format!("{{\"large\":\"{}\"}}", "x".repeat(65_536)),
        format!("{{\"deep\":{}0{}}}", "[".repeat(33), "]".repeat(33)),
        "{\"id\":18446744073709551615}".into(),
    ] {
        let command = serde_json::from_value(
            json!({"op":"book","source":8,"modern":true,"manga":{"url":"owned","memo":memo}}),
        )
        .unwrap();
        let result = execute(&apk, command, |_| {
            panic!("Invalid metadata must not network")
        });
        assert!(result.is_err(), "Invalid metadata was accepted");
    }
}
/// Keiyoushi's shared MarkdownDescription rounds a rating with
/// `BigDecimal.setScale(2, RoundingMode.HALF_UP)`. Every source that shows a
/// rating stopped at RoundingMode in 0.62.16's catalog check.
#[test]
fn mangaball_rating_rounds_half_up_in_the_description() {
    let apk = std::fs::read(format!(
        "{}/tachiyomi-all.mangaball-v1.6.8.apk",
        std::env::var("MANGA_TEST_APK_DIR").unwrap()
    ))
    .unwrap();
    let catalog = run(&apk, json!({"op":"popular"}), 8, |r| {
        respond("mangaball", r)
    });
    let title = catalog["mangas"][0].clone();
    let book = run(&apk, json!({"op":"book","manga":title}), 8, |r| {
        if r.url.contains("/title/detail/owned-id") {
            let mut book: Value = serde_json::from_str(&fixture("mangaball-book.json")).unwrap();
            book["data"]["ratings"] = json!({"rating_average": 8.455, "total_rating": 12});
            return HttpResp::ok(book.to_string());
        }
        respond("mangaball", r)
    });
    let description = book["manga"]["description"].as_str().unwrap();
    assert!(description.contains("8.46 (12)"), "{description}");
    assert!(description.contains("Owned description"), "{description}");
}
/// MangaDex 1.6.6 reuses an MD@Home host while it is fresh, comparing
/// `Clock.System.now()` with `Instant.fromEpochMilliseconds(fetchedAt)`; the
/// unmangled factory was missing, so every first page image failed.
#[test]
fn mangadex_image_reuses_a_fresh_at_home_host() {
    let apk = std::fs::read(format!(
        "{}/tachiyomi-all.mangadex-v1.6.6.apk",
        std::env::var("MANGA_TEST_APK_DIR").unwrap()
    ))
    .unwrap();
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_millis();
    let page = json!({
        "index": 0,
        "url": format!("https://uploads.example,https://api.mangadex.org/at-home/server/owned,{now}"),
        "imageURL": "/data/owned-hash/1.png"
    });
    let image = run(&apk, json!({"op":"image","image":page}), 0, |r| {
        assert_eq!(r.url, "https://uploads.example/data/owned-hash/1.png");
        HttpResp {
            code: 200,
            message: "OK".into(),
            headers: vec![],
            body: Some(vec![137, 80, 78, 71]),
        }
    });
    assert_eq!(image["bodyBase64"], "iVBORw==");
}

#[test]
fn toonz_popular_moves_a_streamed_card_into_its_placeholder() {
    let apk = std::fs::read(
        std::path::Path::new(&std::env::var("MANGA_TEST_APK_DIR").unwrap())
            .join("tachiyomi-en.toonz-v1.6.8.apk"),
    )
    .unwrap();
    let result = run(&apk, json!({"op":"popular"}), 0, |_| {
        HttpResp::ok(
            r#"<main>before<!--slot--><span id="P:0"></span></main><div hidden id="S:0"><article><a href="/manga/owned"><img data-cover alt="Owned" src="/owned.png"></a></article></div>"#,
        )
    });
    assert_eq!(result["mangas"].as_array().unwrap().len(), 1);
    assert_eq!(result["mangas"][0]["url"], "/manga/owned");
    assert_eq!(result["mangas"][0]["title"], "Owned");
}

#[test]
fn draw_play_hover_text_adds_an_escaped_caption_page() {
    let apk = std::fs::read(
        std::path::Path::new(&std::env::var("MANGA_TEST_APK_DIR").unwrap())
            .join("tachiyomi-en.thedrawplay-v1.6.0.apk"),
    )
    .unwrap();
    let pages = run(
        &apk,
        json!({"op":"pages","chapter":{"url":"/owned","name":"Owned"}}),
        0,
        |_| {
            HttpResp::ok(
                r#"<section id="comic"><img src="/owned.png" title="Owned &amp; caption"></section>"#,
            )
        },
    );
    assert_eq!(pages.as_array().unwrap().len(), 2);
    assert!(pages[0]["imageURL"]
        .as_str()
        .unwrap()
        .ends_with("/owned.png"));
    assert!(pages[1]["imageURL"]
        .as_str()
        .unwrap()
        .ends_with("/Owned%20%26amp%3B%20caption"));
}

#[test]
fn rebuilt_sources_copy_the_default_update_strategy_and_keep_the_title_url() {
    let apk = std::fs::read(
        std::path::Path::new(&std::env::var("MANGA_TEST_APK_DIR").unwrap())
            .join("tachiyomi-en.onemangaco-v1.6.41.apk"),
    )
    .unwrap();
    let book = run(
        &apk,
        json!({"op":"book","manga":{"url":"/manga/owned","title":"Owned"}}),
        0,
        |_| {
            HttpResp::ok(
                r#"{"data":{"manga":{"title":"Owned Story","slug":"owned","status":"ongoing","image":null,"author":"Owner","artist":null,"genres":"Owned","description":"Owned text.","alternativeTitle":null,"chapters":[{"number":1,"title":"","date":"2024-01-01T00:00:00.000Z"}]}}}"#,
            )
        },
    );
    assert_eq!(book["manga"]["title"], "Owned Story");
    assert_eq!(book["manga"]["url"], "/manga/owned");
    assert_eq!(book["manga"]["status"], 1);
    assert_eq!(book["chapters"].as_array().unwrap().len(), 1);
    assert_eq!(book["chapters"][0]["name"], "Chapter 1");
}

fn pinned(file: &str) -> Vec<u8> {
    std::fs::read(std::path::Path::new(&std::env::var("MANGA_TEST_APK_DIR").unwrap()).join(file))
        .unwrap()
}

#[test]
fn rebuilt_sources_decode_kotlin_instants_with_the_instant_serializer() {
    let apk = pinned("tachiyomi-en.schalescans-v1.6.1.apk");
    let popular = run(&apk, json!({"op":"popular","page":1}), 0, |_| {
        HttpResp::ok(
            r#"[{"id":1,"title":"Owned Story","slug":"owned","cover_url":"https://cdn.example/c.jpg","is_r18":false,"created_at":"2025-01-02T03:04:05.678+00:00","chapters":[{"published_at":"2025-01-03T00:00:00+00:00","created_at":"2025-01-03T00:00:00.123456Z"}]}]"#,
        )
    });
    assert_eq!(popular["mangas"][0]["title"], "Owned Story");
    assert_eq!(popular["mangas"][0]["url"], "1");
}

#[test]
fn scrambled_pages_fall_back_from_missing_native_decoders_and_reencode() {
    use image::ImageEncoder as _;
    let apk = pinned("tachiyomi-all.toonlook-v1.6.2.apk");
    let (width, height) = (16u32, 32u32);
    let pixels: Vec<u8> = (0..width * height)
        .flat_map(|i| [(i % 251) as u8, (i / 3 % 251) as u8, 90])
        .collect();
    let mut jpeg = Vec::new();
    image::codecs::jpeg::JpegEncoder::new_with_quality(&mut jpeg, 95)
        .write_image(&pixels, width, height, image::ExtendedColorType::Rgb8)
        .unwrap();
    let image = run(
        &apk,
        json!({"op":"image","image":{"index":0,"url":"","imageURL":"https://www.toonlook.com/img/1.jpg#scramble=4,4,7"}}),
        0,
        move |request| {
            assert_eq!(request.url, "https://www.toonlook.com/img/1.jpg");
            HttpResp {
                code: 200,
                message: "OK".into(),
                headers: vec![("Content-Type".into(), "image/jpeg".into())],
                body: Some(jpeg.clone()),
            }
        },
    );
    let bytes = base64::Engine::decode(
        &base64::engine::general_purpose::STANDARD,
        image["bodyBase64"].as_str().unwrap(),
    )
    .unwrap();
    let decoded = image::load_from_memory(&bytes).unwrap();
    assert_eq!((decoded.width(), decoded.height()), (width, height));
}

/// Serves the first body whose key ends the URL; any other request is a 404.
fn routed(routes: &'static [(&'static str, &'static str)]) -> impl Fn(&HttpData) -> HttpResp {
    move |request| match routes.iter().find(|(key, _)| request.url.ends_with(key)) {
        Some((_, body)) => HttpResp::ok(*body),
        None => HttpResp {
            code: 404,
            message: "Not Found".into(),
            headers: vec![],
            body: Some(b"not found".to_vec()),
        },
    }
}

const INFINITE_SCAN: &[(&str, &str)] = &[
    (
        "/assets/index-abc.js",
        r#"const a=["/gallery/owned-story.webp","/gallery/owned-story-thumb-small.webp","/gallery/second-tale.webp","/gallery/logo.webp"];const h="https://pub-0123abcd.r2.dev";"#,
    ),
    (
        "/json/owned-story.json",
        r#"{"owned-story":{"chapter_001":3,"chapter_002":4}}"#,
    ),
    (
        "/json/second-tale.json",
        r#"{"second-tale":{"chapter_001":2}}"#,
    ),
    (
        "infinite-scan.com/",
        r#"<html><head><script type="module" crossorigin src="/assets/index-abc.js"></script></head><body><div id="app"></div></body></html>"#,
    ),
];

#[test]
fn infinite_scan_reads_titles_from_the_site_script_and_skips_missing_books() {
    let apk = pinned("tachiyomi-en.infinitescan-v1.6.1.apk");
    let popular = run(
        &apk,
        json!({"op":"popular","page":1}),
        0,
        routed(INFINITE_SCAN),
    );
    let titles: Vec<_> = popular["mangas"]
        .as_array()
        .unwrap()
        .iter()
        .map(|m| m["title"].as_str().unwrap().to_string())
        .collect();
    assert_eq!(titles, ["Owned Story", "Second Tale"]);
    let book = run(
        &apk,
        json!({"op":"book","manga":{"url":"/owned-story","title":"Owned Story"}}),
        0,
        routed(INFINITE_SCAN),
    );
    assert_eq!(book["chapters"].as_array().unwrap().len(), 2);
    assert_eq!(book["chapters"][0]["url"], "/owned-story/2");
    let pages = run(
        &apk,
        json!({"op":"pages","chapter":{"url":"/owned-story/1","name":"Chapter 1"}}),
        0,
        routed(INFINITE_SCAN),
    );
    assert_eq!(pages.as_array().unwrap().len(), 3);
    assert_eq!(
        pages[2]["imageURL"],
        "https://pub-0123abcd.r2.dev/book/owned-story/Chapter_001/03.webp"
    );
}

const PEPPER_CARROT: &[(&str, &str)] = &[
    ("last_updated.txt", "1733000000\n"),
    (
        "episodes.json",
        r#"[{"translated_languages":["en","fr"]},{"translated_languages":["en"]}]"#,
    ),
    (
        "langs.json",
        r#"{"en":{"translators":["Ann"],"local_name":"English","iso_code":"en"},"fr":{"translators":["Bo","Cy"],"local_name":"Français","iso_code":"fr"},"de":{"translators":[],"local_name":"Deutsch","iso_code":""}}"#,
    ),
    ("search=core/mod-header.php:4", "{}"),
];

#[test]
fn pepper_carrot_lists_the_comic_in_the_device_language() {
    let apk = pinned("tachiyomi-all.peppercarrot-v1.6.1.apk");
    let english = run(
        &apk,
        json!({"op":"popular","page":1}),
        0,
        routed(PEPPER_CARROT),
    );
    assert_eq!(english["mangas"][0]["url"], "en");
    assert_eq!(english["mangas"][0]["title"], "Pepper&Carrot");
    assert_eq!(
        english["mangas"][0]["description"],
        "Language: English\nTranslators: Ann"
    );
    let french = run(
        &apk,
        json!({"op":"popular","page":1,"localeID":"fr_FR"}),
        0,
        routed(PEPPER_CARROT),
    );
    assert_eq!(french["mangas"][0]["url"], "fr");
    assert_eq!(french["mangas"][0]["title"], "Pepper&Carrot (FR)");
}

const LESLIE_VICTIMS: &[(&str, &str)] = &[(
    "/manga.json",
    r#"[{"id":"owned","title":"Owned Story","cover":"covers/owned.webp","chapters":["1","2","3 Extra"],"chapter_roots":{"2":{"url":"https://cdn.example.org/owned/2","mode":"count","data":3},"3 Extra":{"url":"https://cdn.example.org/owned/3","mode":"list","data":["a.webp","b.webp"]}}}]"#,
)];

#[test]
fn leslie_victims_builds_pages_from_counted_and_listed_chapter_roots() {
    let apk = pinned("tachiyomi-en.leslievictims-v1.6.1.apk");
    let book = run(
        &apk,
        json!({"op":"book","manga":{"url":"/?series=owned","title":"Owned Story"}}),
        0,
        routed(LESLIE_VICTIMS),
    );
    assert_eq!(book["chapters"][0]["url"], "/?series=owned&ch=3%20Extra");
    let counted = run(
        &apk,
        json!({"op":"pages","chapter":{"url":"/?series=owned&ch=2","name":"Chapter 2"}}),
        0,
        routed(LESLIE_VICTIMS),
    );
    assert_eq!(counted.as_array().unwrap().len(), 3);
    assert_eq!(
        counted[0]["imageURL"],
        "https://cdn.example.org/owned/2/01.webp"
    );
    let listed = run(
        &apk,
        json!({"op":"pages","chapter":{"url":"/?series=owned&ch=3%20Extra","name":"Chapter 3 Extra"}}),
        0,
        routed(LESLIE_VICTIMS),
    );
    assert_eq!(
        listed[1]["imageURL"],
        "https://cdn.example.org/owned/3/b.webp"
    );
}

#[test]
fn dc_universe_pages_decrypt_after_the_size_header_on_one_body_stream() {
    // 8-byte size, 16-byte IV, then AES/CBC/NoPadding keyed by SHA-256 of the
    // URL fragment ("book1page1job1fmt"); the plain page is 32 owned bytes.
    let page = (0..56)
        .map(|i| u8::from_str_radix(&"000000000000002000112233445566778899aabbccddeeff69ed3319590d5680ea8dccadbf708b08eb42585d97c0632a5210617b96bf3fef"[i * 2..i * 2 + 2], 16).unwrap())
        .collect::<Vec<u8>>();
    let apk = pinned("tachiyomi-en.dcuniverseinfinite-v1.6.2.apk");
    let image = run(
        &apk,
        json!({"op":"image","image":{"index":0,"url":"","imageURL":"https://cdn.example.org/p1.jpg?sig=1#book1page1job1fmt"}}),
        0,
        move |request| {
            assert!(!request.url.contains('#'));
            HttpResp {
                code: 200,
                message: "OK".into(),
                headers: vec![],
                body: Some(page.clone()),
            }
        },
    );
    let mut plain = vec![b'A'; 32];
    plain[..4].copy_from_slice(&[0xff, 0xd8, 0xff, 0xe0]);
    assert_eq!(image["bodyBase64"], STANDARD.encode(plain));
}
