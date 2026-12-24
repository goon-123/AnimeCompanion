//! The extensions the 0.62.80 catalog check listed as unreadable, against
//! owned pages (OwnedFixtures/listed-sources.json) in each website's shape.
use super::*;
use serde_json::{json, Value};
use std::cell::RefCell;
use std::collections::VecDeque;

fn apk(file: &str) -> Vec<u8> {
    let folder = std::env::var("MANGA_TEST_APK_DIR")
        .expect("Run scripts/test-manga-runtime.sh to prepare pinned fixtures");
    std::fs::read(std::path::Path::new(&folder).join(file)).unwrap()
}
/// Answers a case's requests from its routes, and its web view from its
/// queued events and the one value every evaluation returns.
fn run(case: &Value) -> Result<Value, String> {
    let name = case["apk"].as_str().unwrap();
    let mut command = case["command"].clone();
    command["modern"] = json!(true);
    command["source"] = json!(0);
    command["timeZoneID"] = json!("UTC");
    let cache = std::env::temp_dir().join(format!(
        "manga-listed-{}-{:?}",
        std::process::id(),
        std::thread::current().id()
    ));
    std::fs::create_dir_all(&cache).unwrap();
    command["cacheDirectory"] = json!(cache.to_string_lossy());
    let case = case.clone();
    let events = RefCell::new(VecDeque::<Value>::new());
    let result = execute(
        &apk(name),
        serde_json::from_value(command).unwrap(),
        move |request: &HttpData| {
            if request.method == "AC_BROWSER" {
                let input: Value = serde_json::from_str(request.body.as_deref().unwrap()).unwrap();
                let output = match input["op"].as_str().unwrap() {
                    "load" => {
                        let url = input["url"].as_str().unwrap();
                        let queued = case["browser"]["events"].to_string().replace("$URL", url);
                        *events.borrow_mut() = serde_json::from_str(&queued).unwrap();
                        json!({})
                    }
                    "next" => events.borrow_mut().pop_front().unwrap_or_else(|| {
                        std::thread::sleep(std::time::Duration::from_millis(10));
                        json!({"type":"idle"})
                    }),
                    "evaluate" => json!({"value": case["browser"]["value"].to_string()}),
                    _ => json!({}),
                };
                return HttpResp::ok(output.to_string());
            }
            let route = case["routes"]
                .as_array()
                .unwrap()
                .iter()
                .find(|route| request.url.contains(route[0].as_str().unwrap()))
                .unwrap_or_else(|| panic!("No owned page for {}", request.url));
            HttpResp {
                code: 200,
                message: "OK".into(),
                headers: vec![("Content-Type".into(), route[1].as_str().unwrap().into())],
                body: Some(route[2].as_str().unwrap().into()),
            }
        },
    );
    let _ = std::fs::remove_dir_all(&cache);
    result
        .map(|value| serde_json::to_value(value).unwrap())
        .map_err(|error| error.to_string())
}

#[test]
fn every_listed_extension_reads_its_website() {
    let cases: Vec<Value> = serde_json::from_str(include_str!(
        "../../../Tests/MangaRuntimeTests/OwnedFixtures/listed-sources.json"
    ))
    .unwrap();
    // Each extension waits out its own delays, so they run side by side.
    let failures: Vec<String> = std::thread::scope(|scope| {
        let runs: Vec<_> = cases
            .iter()
            .map(|case| scope.spawn(move || check(case)))
            .collect();
        runs.into_iter()
            .filter_map(|run| run.join().unwrap())
            .collect()
    });
    assert!(failures.is_empty(), "{}", failures.join("\n"));
}
fn check(case: &Value) -> Option<String> {
    let label = format!("{} {}", case["apk"], case["command"]["op"]);
    let result = match run(case) {
        Ok(result) => result,
        Err(error) => return Some(format!("{label}: {error}")),
    };
    case["expect"]
        .as_object()
        .unwrap()
        .iter()
        .find(|(path, value)| result.pointer(path).unwrap_or(&Value::Null) != *value)
        .map(|(path, value)| format!("{label}: {path} is not {value} in {result}"))
}

/// Temple Scan sends the page itself and hands the web view what came back.
/// A redirect must arrive as one, so the page ends up at its own address
/// (the website's check lives at `/challenge`), and requests the page has
/// already sent are shown to the extension without being sent again.
#[test]
fn a_redirected_page_moves_the_web_view_on() {
    let sent = std::rc::Rc::new(RefCell::new(Vec::<String>::new()));
    let moved = std::rc::Rc::new(RefCell::new(None::<String>));
    let (log, page) = (sent.clone(), moved.clone());
    let events = RefCell::new(VecDeque::<Value>::new());
    let result = execute(
        &apk("tachiyomi-en.templescan-v1.6.73.apk"),
        serde_json::from_value(json!({"op":"popular","page":1,"modern":true,"source":0})).unwrap(),
        move |request: &HttpData| {
            if request.method != "AC_BROWSER" {
                let stays = request
                    .headers
                    .iter()
                    .any(|(name, _)| name == redirect_compat::STAY_HEADER);
                log.borrow_mut().push(format!("{} {stays}", request.url));
                return HttpResp {
                    code: 302,
                    message: "Found".into(),
                    headers: vec![("Location".into(), "/challenge?next=/comics".into())],
                    body: Some(vec![]),
                };
            }
            let input: Value = serde_json::from_str(request.body.as_deref().unwrap()).unwrap();
            HttpResp::ok(
                match input["op"].as_str().unwrap() {
                    "load" => {
                        let url = input["url"].as_str().unwrap();
                        events.borrow_mut().extend([
                            json!({"type":"request","requestID":1,"url":url,"method":"GET","headers":[["Accept","text/html"]],"mainFrame":true}),
                            json!({"type":"request","requestID":0,"observed":true,"url":"https://templecomic.com/_next/static/a.js","method":"GET","headers":[["Accept","*/*"]],"mainFrame":false}),
                            json!({"type":"error"}),
                        ]);
                        json!({})
                    }
                    "decision" => {
                        use base64::Engine;
                        let body = input["response"]["bodyBase64"].as_str().unwrap();
                        let body = base64::engine::general_purpose::STANDARD.decode(body);
                        *page.borrow_mut() = Some(String::from_utf8(body.unwrap()).unwrap());
                        json!({})
                    }
                    "next" => events.borrow_mut().pop_front().unwrap_or(json!({"type":"idle"})),
                    _ => json!({}),
                }
                .to_string(),
            )
        },
    );
    // The owned web view fails the page once the redirect has been handed on.
    assert!(result.is_err());
    assert_eq!(*sent.borrow(), ["https://templecomic.com/comics true"]);
    let page = moved.borrow().clone().expect("The page was handed over");
    assert!(
        page.contains("0;url=https://templecomic.com/challenge?next=/comics"),
        "{page}"
    );
}
