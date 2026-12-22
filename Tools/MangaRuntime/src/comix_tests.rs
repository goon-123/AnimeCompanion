//! Comix 1.6.71 on owned data: browse, search, a series with its chapters, and
//! a chapter's pages. This version writes a series description through
//! Keiyoushi's shared `NumberFormat` code, which 550 current packages carry.
use super::*;

const APK: &str = "tachiyomi-en.comix-v1.6.71.apk";
const HOME: &str =
    r#"<html><head><script type="module" src="/dist/main-a1-b2.js"></script></head></html>"#;
const LIST: &str = r#"{"status":200,"result":{"items":[{"hid":"own1","url":"/title/own1-owned-story","title":"Owned story","poster":{"large":"https://images.example/cover.webp"}}],"meta":{"page":1,"lastPage":2}}}"#;
const SERIES: &str = r#"{"status":200,"result":{"hid":"own1","url":"/title/own1-owned-story","title":"Owned story","synopsis":"An owned synopsis.","type":"manga","poster":{"large":"https://images.example/cover.webp"},"status":"releasing","contentRating":"safe","authors":[{"title":"An Author"}],"artists":[],"genres":[{"title":"Action"}],"ratedAvg":9.41,"ratedCount":12034,"followsTotal":98000,"rank":3,"year":2020,"originalLanguage":"ja"}}"#;
const CHAPTERS: &str = r#"{"status":200,"result":{"items":[{"id":7,"url":"/title/own1-owned-story/7-chapter-2","number":2,"volume":"1","name":"The Second","votes":3,"createdAtFormatted":"2 days ago","group":{"id":9,"name":"Owned Group"},"isOfficial":false}],"meta":{"page":1,"lastPage":1}}}"#;
const PAGES: &str = r#"{"status":200,"result":{"id":7,"pages":{"baseUrl":"https://images.example/","items":[{"url":"https://images.example/1.webp","width":800,"height":1200},{"url":"https://images.example/2.webp","width":800,"height":1200}]}}}"#;
const IMAGE: &[u8] = &[0, 255, 23, 128];

fn run(command: Value, locale: &str) -> Value {
    let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
    let apk = std::fs::read(format!("{dir}/{APK}")).unwrap();
    let mut command = command;
    command["modern"] = json!(true);
    command["localeID"] = json!(locale);
    let events = std::cell::RefCell::new(std::collections::VecDeque::<Value>::new());
    // What the site's own script keeps: a name, four byte tables and a key.
    let tables = (0..4 * 256 + 64).map(|index| (index % 256).to_string());
    let keys = std::iter::once("kid1".to_owned())
        .chain(tables)
        .collect::<Vec<_>>()
        .join(",");
    execute(
        &apk,
        serde_json::from_value(command.clone()).unwrap(),
        move |request| {
            if request.method == "AC_BROWSER" {
                let value: Value = serde_json::from_str(request.body.as_deref().unwrap()).unwrap();
                let answer = match value["op"].as_str().unwrap() {
                    "load" => {
                        let url = &value["url"];
                        events.borrow_mut().extend([
                            json!({"type":"started","url":url}),
                            json!({"type":"finished","url":url}),
                        ]);
                        json!({})
                    }
                    "evaluate" => json!({"value": json!(keys).to_string()}),
                    "next" => events.borrow_mut().pop_front().unwrap_or_else(|| {
                        std::thread::sleep(std::time::Duration::from_millis(20));
                        json!({"type":"idle"})
                    }),
                    _ => json!({}),
                };
                return HttpResp::ok(answer.to_string());
            }
            let body = match request.url.as_str() {
                url if url.contains("/chapters/7?") => PAGES,
                url if url.contains("/chapters?") => CHAPTERS,
                url if url.contains("/manga/") => SERIES,
                url if url.contains("/manga?") => LIST,
                url if url.contains("/main-") => r#"import("./secure-c3.js");"#,
                url if url.contains("/secure-") => "export const k=1;",
                url if url.ends_with('/') => HOME,
                "https://images.example/1.webp" => {
                    return HttpResp {
                        code: 200,
                        message: "OK".into(),
                        headers: vec![("Content-Type".into(), "image/webp".into())],
                        body: Some(IMAGE.to_vec()),
                    }
                }
                url => panic!("Unexpected request {url}"),
            };
            HttpResp::ok(body)
        },
    )
    .unwrap_or_else(|error| panic!("{command}: {error}"))
}

#[test]
fn comix_browses_and_searches() {
    for command in [
        json!({"op":"popular"}),
        json!({"op":"latest"}),
        json!({"op":"search","query":"owned"}),
    ] {
        let page = run(command, "en_US");
        assert_eq!(page["mangas"][0]["title"], "Owned story");
        assert_eq!(page["hasNext"], true);
        assert_eq!(
            page["mangas"][0]["thumbnailURL"],
            "https://images.example/cover.webp"
        );
    }
}

#[test]
fn comix_opens_a_series_in_any_device_language() {
    // The formatter is made for the device's language, so each must have one.
    for locale in ["en_US", "de_DE", "ar_EG", "hi_IN", "fr_CA"] {
        let manga = json!({"url":"/own1-owned-story","title":"Owned story"});
        let book = run(json!({"op":"book","manga":manga}), locale);
        let description = book["manga"]["description"].as_str().unwrap();
        assert!(description.contains("An owned synopsis."), "{locale}");
        assert!(description.contains("9.41"), "{locale}: {description}");
        assert_eq!(book["manga"]["author"], "An Author");
        assert_eq!(book["chapters"][0]["scanlator"], "Owned Group");
        assert_eq!(book["chapters"][0]["chapterNumber"], 2.0);
    }
}

#[test]
fn comix_lists_a_chapters_pages() {
    let pages = run(
        json!({"op":"pages","chapter":{"url":"title/own1-owned-story/7-chapter-2","name":"Chapter 2","memo":"{\"chapterId\":7}"}}),
        "en_US",
    );
    let images: Vec<_> = pages
        .as_array()
        .unwrap()
        .iter()
        .map(|page| page["imageURL"].as_str().unwrap())
        .collect();
    assert_eq!(
        images,
        [
            "https://images.example/1.webp",
            "https://images.example/2.webp"
        ]
    );
    let image = run(json!({"op":"image","image":pages[0]}), "en_US");
    let bytes = image["bodyBase64"].as_str().unwrap();
    assert_eq!(STANDARD.decode(bytes).unwrap(), IMAGE);
}
