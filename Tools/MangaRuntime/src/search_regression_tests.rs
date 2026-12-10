//! MangaKatana 1.6.2 and Submanhwa 1.6.5 against owned pages: searches carry
//! the source's default filters (as Mihon passes them), single-result
//! redirects report where they landed, and the reading flow completes.
use super::*;

fn apk(name: &str) -> Vec<u8> {
    std::fs::read(format!(
        "{}/{name}",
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

fn html(body: &str) -> HttpResp {
    HttpResp {
        code: 200,
        message: "OK".into(),
        headers: vec![("Content-Type".into(), "text/html; charset=utf-8".into())],
        body: Some(
            format!("<!DOCTYPE html><html><head><title>t</title></head><body>{body}</body></html>")
                .into_bytes(),
        ),
    }
}

const KATANA: &str = "tachiyomi-en.mangakatana-v1.6.2.apk";
const KATANA_LIST: &str = r#"<div id="book_list"><div class="item"><div class="media"><div class="wrap_img"><a href="https://mangakatana.com/manga/owned-story.101"><img src="https://mangakatana.com/imgs/owned.jpg"></a></div></div><div class="text"><h3 class="title"><a href="https://mangakatana.com/manga/owned-story.101">Owned Story</a></h3></div></div></div><a class="next page-numbers" href="https://mangakatana.com/page/2?search=owned">Next</a>"#;
const KATANA_SERIES: &str = r#"<div class="media"><div class="cover"><img src="https://mangakatana.com/imgs/owned.jpg"></div></div><h1 class="heading">Owned Story</h1><div class="alt_name">Owned Alt</div><a class="author" href="/author/a">Owned Author</a><div class="value status">Ongoing</div><div class="genres"><a href="/genre/action">Action</a></div><div class="summary"><p>Owned summary.</p></div><table><tr><td><div class="chapter"><a href="https://mangakatana.com/manga/owned-story.101/c2">Chapter 2</a></div></td><td><div class="update_time">Mar-01-2024</div></td></tr><tr><td><div class="chapter"><a href="https://mangakatana.com/manga/owned-story.101/c1">Chapter 1</a></div></td><td><div class="update_time">Feb-01-2024</div></td></tr></table>"#;

#[test]
fn mangakatana_search_passes_its_default_filters() {
    let apk = apk(KATANA);
    let search = run(&apk, json!({"op":"search","query":"owned"}), |r| {
        eprintln!("mangakatana: {} {}", r.method, r.url);
        assert!(
            r.url
                .starts_with("https://mangakatana.com/page/1?search=owned&search_by="),
            "{}",
            r.url
        );
        html(KATANA_LIST)
    })
    .unwrap();
    assert_eq!(search["mangas"][0]["title"], "Owned Story");
    assert_eq!(search["mangas"][0]["url"], "/manga/owned-story.101");
    assert_eq!(search["hasNext"], true);
}

#[test]
fn mangakatana_single_result_search_follows_the_redirect() {
    let apk = apk(KATANA);
    let search = run(&apk, json!({"op":"search","query":"owned story"}), |_| {
        let mut response = html(KATANA_SERIES);
        response.headers.extend(redirect_compat::final_url_header(
            "https://mangakatana.com/page/1?search=owned%20story&search_by=book_name",
            Some("https://mangakatana.com/manga/owned-story.101"),
        ));
        response
    })
    .unwrap();
    assert_eq!(search["mangas"].as_array().unwrap().len(), 1, "{search}");
    assert_eq!(search["mangas"][0]["title"], "Owned Story");
    assert_eq!(search["mangas"][0]["url"], "/manga/owned-story.101");
    assert_eq!(
        search["mangas"][0]["thumbnailURL"],
        "https://mangakatana.com/imgs/owned.jpg"
    );
}

#[test]
fn mangakatana_reading_flow() {
    let apk = apk(KATANA);
    let title = json!({"url":"/manga/owned-story.101","title":"Owned Story"});
    let book = run(&apk, json!({"op":"book","manga":title}), |r| {
        assert_eq!(r.url, "https://mangakatana.com/manga/owned-story.101");
        html(KATANA_SERIES)
    })
    .unwrap();
    assert_eq!(book["manga"]["author"], "Owned Author");
    assert_eq!(book["manga"]["status"], 1);
    let chapters = book["chapters"].as_array().unwrap();
    assert_eq!(chapters.len(), 2);
    assert_eq!(chapters[0]["name"], "Chapter 2");
    let pages = run(&apk, json!({"op":"pages","chapter":chapters[0]}), |r| {
        assert_eq!(r.url, "https://mangakatana.com/manga/owned-story.101/c2");
        html(r#"<script>var thzq=['https://i1.example/p1.jpg','https://i1.example/p2.jpg',];function f(){ $(x).attr('data-src', thzq[i]); }</script>"#)
    })
    .unwrap();
    assert_eq!(pages[0]["imageURL"], "https://i1.example/p1.jpg");
    assert_eq!(pages[1]["imageURL"], "https://i1.example/p2.jpg");
}

const SUBMANHWA: &str = "tachiyomi-es.submanhwa-v1.6.5.apk";

#[test]
fn submanhwa_search_and_reading_flow() {
    let apk = apk(SUBMANHWA);
    let search = run(&apk, json!({"op":"search","query":"solo"}), |r| {
        eprintln!("submanhwa: {} {}", r.method, r.url);
        assert!(r.url.starts_with("https://submanhwa.com/biblioteca?search=solo"), "{}", r.url);
        html(r#"<a class="lib-card" href="https://submanhwa.com/serie/owned-story"><img src="https://submanhwa.com/c/owned.webp"><div class="lib-title">Owned Story</div></a><div class="lib-pages"><a aria-label="Siguiente" href="?page=2">›</a></div>"#)
    })
    .unwrap();
    assert_eq!(search["mangas"][0]["title"], "Owned Story");
    assert_eq!(search["mangas"][0]["url"], "/serie/owned-story");
    assert_eq!(search["hasNext"], true);
    let title = search["mangas"][0].clone();
    let book = run(&apk, json!({"op":"book","manga":title}), |r| {
        eprintln!("submanhwa: {} {}", r.method, r.url);
        if r.url.contains("/lista-capitulos/") {
            let fragment = r#"<div id="chapter-card-2"><a class="lc-t" href="https://submanhwa.com/serie/owned-story/2">Capítulo 2</a><span class="lc-d">🕒 1 Mar. 2024</span></div>"#;
            return HttpResp::ok(json!({"html": fragment, "mas": false}).to_string());
        }
        html(r#"<img class="sr-cover" src="https://submanhwa.com/c/owned.webp"><div class="sr-info"><h1>Owned Story</h1><span class="ongoing">En curso</span><dl class="sr-meta"><dt>Autor(es)</dt><dd><a>Owned Author</a></dd></dl></div><div class="sr-summary"><p>Resumen.</p></div><div id="item-rating" data-item="77"></div>"#)
    })
    .unwrap();
    assert_eq!(book["manga"]["author"], "Owned Author");
    let chapters = book["chapters"].as_array().unwrap();
    assert_eq!(chapters[0]["name"], "Capítulo 2");
    assert_eq!(chapters[0]["uploadedAt"], 1_709_251_200_000_i64);
    let pages = run(&apk, json!({"op":"pages","chapter":chapters[0]}), |_| {
        html(r#"<div id="all"><img data-src="https://img.example/1.webp"><img src="https://img.example/2.webp"></div>"#)
    })
    .unwrap();
    assert_eq!(pages[0]["imageURL"], "https://img.example/1.webp");
    assert_eq!(pages[1]["imageURL"], "https://img.example/2.webp");
}

/// Mangakakalot 1.6.32 (MangaBox) numbers its CDN pages with
/// `Sequence.mapIndexed`, whose Function2 lambda takes a boxed index.
#[test]
fn mangakakalot_chapter_pages_and_images() {
    let apk = apk("tachiyomi-en.mangakakalot-v1.6.32.apk");
    let chapter =
        json!({"url":"https://www.mangakakalot.gg/manga/owned/chapter-106","name":"Chapter 106"});
    let pages = run(&apk, json!({"op":"pages","chapter":chapter}), |r| {
        assert_eq!(r.url, "https://www.mangakakalot.gg/manga/owned/chapter-106");
        html(r#"<div class="container-chapter-reader"><img src="https://img.example/x.jpg"></div><script>var cdns = ["https:\/\/imgs-2.cdn.example\/"]; var backupImage = ["https:\/\/backup.cdn.example\/"]; var chapterImages = ["thumb\/owned\/chapter-106\/1.webp","thumb\/owned\/chapter-106\/2.webp"];</script>"#)
    })
    .unwrap();
    let pages = pages.as_array().unwrap();
    assert_eq!(pages.len(), 2);
    assert_eq!(pages[0]["index"], 0);
    assert_eq!(pages[1]["index"], 1);
    assert_eq!(
        pages[1]["imageURL"],
        "https://imgs-2.cdn.example/thumb/owned/chapter-106/2.webp"
    );
    let image = run(&apk, json!({"op":"image","image":pages[0]}), |r| {
        assert_eq!(
            r.url,
            "https://imgs-2.cdn.example/thumb/owned/chapter-106/1.webp"
        );
        HttpResp {
            code: 200,
            message: "OK".into(),
            headers: vec![("Content-Type".into(), "image/webp".into())],
            body: Some(vec![82, 73, 70, 70]),
        }
    })
    .unwrap();
    assert_eq!(
        STANDARD
            .decode(image["bodyBase64"].as_str().unwrap())
            .unwrap(),
        [82, 73, 70, 70]
    );
}
