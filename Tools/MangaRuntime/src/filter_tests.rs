//! Search filters against real extensions: the sheet lists a source's own
//! `getFilterList()`, and the reader's choices reach its search request.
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
    // Madara sources keep their genre list in the source's cache folder.
    let cache = std::env::temp_dir().join(format!(
        "manga-filter-tests-{}-{:?}",
        std::process::id(),
        std::thread::current().id()
    ));
    std::fs::create_dir_all(&cache).unwrap();
    command["cacheDirectory"] = json!(cache.to_string_lossy());
    execute(apk, serde_json::from_value(command).unwrap(), http).map_err(|e| e.to_string())
}

fn empty() -> HttpResp {
    HttpResp {
        code: 404,
        message: "Not Found".into(),
        headers: vec![],
        body: Some(Vec::new()),
    }
}

#[test]
#[ignore]
fn print_filter_sheets() {
    for name in std::env::var("MANGA_FILTER_APKS").unwrap().split(',') {
        let sheet = run(&apk(name), json!({"op":"filters"}), |r| {
            eprintln!("REQUEST {} {}", r.method, r.url);
            empty()
        });
        println!("{name}: {}", serde_json::to_string(&sheet).unwrap());
    }
}

fn choose(sheet: &Value, path: &[&str], state: Value) -> Value {
    let mut sheet = sheet.clone();
    let mut list = &mut sheet["filters"];
    for (depth, name) in path.iter().enumerate() {
        let index = list
            .as_array()
            .unwrap()
            .iter()
            .position(|f| f["name"] == *name)
            .unwrap_or_else(|| panic!("no filter {name}"));
        if depth + 1 == path.len() {
            list[index]["state"] = state.clone();
        } else {
            list = &mut list[index]["filters"];
        }
    }
    sheet
}

/// The first request a search with these choices sends.
fn searched(apk: &[u8], query: &str, filters: Value) -> String {
    let seen = std::rc::Rc::new(std::cell::RefCell::new(Vec::new()));
    let log = seen.clone();
    let _ = run(
        apk,
        json!({"op":"search","query":query,"filters":filters}),
        move |r| {
            log.borrow_mut().push(r.url.clone());
            empty()
        },
    );
    let first = seen.borrow().first().cloned();
    first.expect("the search sent a request")
}

fn sheet(apk: &[u8]) -> Value {
    run(apk, json!({"op":"filters"}), |_| empty()).unwrap()
}

#[test]
fn mangakatana_lists_its_filters_and_applies_select_and_tristate_choices() {
    let apk = apk("tachiyomi-en.mangakatana-v1.6.2.apk");
    let sheet = sheet(&apk);
    let filters = sheet["filters"].as_array().unwrap();
    assert_eq!(filters[0]["type"], "header");
    assert_eq!(filters[1]["type"], "select");
    assert_eq!(filters[1]["name"], "Text search by");
    assert_eq!(filters[1]["options"], json!(["Title", "Author"]));
    assert_eq!(filters[2]["type"], "separator");
    let genres = &filters[3];
    assert_eq!(genres["type"], "group");
    assert!(genres["filters"]
        .as_array()
        .unwrap()
        .iter()
        .any(|g| g["type"] == "tristate" && g["name"] == "Action" && g["state"] == 0));

    let author = choose(&sheet, &["Text search by"], json!(1));
    assert!(searched(&apk, "owned", author["filters"].clone()).contains("search_by=author"));
    let include = choose(&sheet, &["Genres", "Action"], json!(1));
    assert!(searched(&apk, "", include["filters"].clone()).contains("include=action"));
    let exclude = choose(&sheet, &["Genres", "Action"], json!(2));
    let url = searched(&apk, "", exclude["filters"].clone());
    assert!(
        url.contains("exclude=action") && !url.contains("include=action"),
        "{url}"
    );
}

#[test]
fn choices_that_no_longer_line_up_keep_the_source_defaults() {
    let apk = apk("tachiyomi-en.mangakatana-v1.6.2.apk");
    let sheet = sheet(&apk);
    // A renamed filter, an out-of-range option and a wrong kind are ignored.
    let mut filters = choose(&sheet, &["Text search by"], json!(1))["filters"].clone();
    filters[1]["name"] = json!("Search by");
    assert!(searched(&apk, "owned", filters).contains("search_by=book_name"));
    let filters = choose(&sheet, &["Text search by"], json!(9))["filters"].clone();
    assert!(searched(&apk, "owned", filters).contains("search_by=book_name"));
    let mut filters = choose(&sheet, &["Text search by"], json!(1))["filters"].clone();
    filters[1]["type"] = json!("text");
    assert!(searched(&apk, "owned", filters).contains("search_by=book_name"));
    // An option that moved is followed by its label.
    let mut filters = choose(&sheet, &["Text search by"], json!(0))["filters"].clone();
    filters[1]["value"] = json!("Author");
    assert!(searched(&apk, "owned", filters).contains("search_by=author"));
}

#[test]
fn weebcentral_applies_sort_selects_and_excluded_tags() {
    let apk = apk("tachiyomi-en.weebcentral-v1.6.27.apk");
    let sheet = sheet(&apk);
    let sort = choose(&sheet, &["Sort"], json!(2));
    assert!(searched(&apk, "", sort["filters"].clone()).contains("sort=Popularity"));
    let tag = choose(&sheet, &["Tags", "Action"], json!(2));
    assert!(searched(&apk, "", tag["filters"].clone()).contains("excluded_tag=Action"));
    let author = choose(&sheet, &["Author (Case-sensitive)"], json!("Owned Author"));
    let url = searched(&apk, "", author["filters"].clone());
    assert!(url.contains("author=Owned%20Author"), "{url}");
}

#[test]
fn mangadex_applies_sort_direction_and_checkbox_groups() {
    let apk = apk("tachiyomi-all.mangadex-v1.6.6.apk");
    let sheet = sheet(&apk);
    let sort = sheet["filters"]
        .as_array()
        .unwrap()
        .iter()
        .find(|f| f["type"] == "sort")
        .unwrap();
    assert_eq!(sort["options"][2], "Number of follows");
    assert_eq!(sort["state"], json!({"index":5,"ascending":false}));
    let follows = choose(&sheet, &["Sort"], json!({"index":2,"ascending":true}));
    assert!(searched(&apk, "", follows["filters"].clone()).contains("order%5BfollowedCount%5D=asc"));
    let erotica = choose(&sheet, &["Content rating", "Erotica"], json!(true));
    assert!(searched(&apk, "", erotica["filters"].clone()).contains("contentRating%5B%5D=erotica"));
}

#[test]
fn madara_sheets_say_when_the_genre_list_could_not_load() {
    let apk = apk("tachiyomi-en.toonily-v1.6.81.apk");
    let sheet = sheet(&apk);
    let filters = sheet["filters"].as_array().unwrap();
    assert!(filters
        .iter()
        .any(|f| f["type"] == "select" && f["name"] == "Order By"));
    assert_eq!(filters.last().unwrap()["type"], "header");
}
#[test]
fn keiyoushi_fetched_filters_show_a_hint_then_load_from_the_cache_on_reset() {
    // KeiSource fetches the genre list in a background coroutine whose own
    // try/catch handles failures, then caches it (zstd over okio) for the
    // next getFilterList(): the sheet the app shows after Reset.
    let apk = apk("tachiyomi-en.toonily-v1.6.81.apk");
    let names = |sheet: &Value| -> Vec<String> {
        sheet["filters"]
            .as_array()
            .unwrap()
            .iter()
            .map(|f| f["name"].as_str().unwrap_or_default().to_owned())
            .collect()
    };
    let failed = run(&apk, json!({"op":"filters"}), |_| HttpResp {
        code: 404,
        message: "Not Found".into(),
        headers: vec![],
        body: Some(vec![]),
    })
    .unwrap();
    assert_eq!(
        names(&failed).last().map(String::as_str),
        Some("Tap 'Reset' to load filters")
    );
    let pages = |r: &HttpData| {
        if r.url.ends_with("/serie/") {
            HttpResp::ok(
                r#"<html><body><div class="genres"><a href="https://toonily.com/genre/action/">Action</a></div></body></html>"#,
            )
        } else {
            assert_eq!(r.url, "https://toonily.com/wp-manga-tag-sitemap.xml");
            HttpResp::ok(
                r#"<?xml version="1.0"?><urlset><url><loc>https://toonily.com/tag/owned-tag/</loc></url></urlset>"#,
            )
        }
    };
    let first = run(&apk, json!({"op":"filters"}), pages).unwrap();
    assert!(names(&first).contains(&"Tap 'Reset' to load filters".to_owned()));
    let reset = run(&apk, json!({"op":"filters"}), |_| {
        panic!("The cached list needs no request")
    })
    .unwrap();
    let genres = reset["filters"]
        .as_array()
        .unwrap()
        .iter()
        .find(|f| f["name"] == "Genres")
        .expect("Genres load from the cache");
    assert!(genres["filters"]
        .as_array()
        .unwrap()
        .iter()
        .any(|g| g["name"] == "Action"));
    assert!(names(&reset).contains(&"Tag".to_owned()));
}
