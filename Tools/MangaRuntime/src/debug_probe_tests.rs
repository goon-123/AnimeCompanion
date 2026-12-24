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
    command
        .as_object_mut()
        .unwrap()
        .entry("timeZoneID")
        .or_insert(json!("UTC"));
    // MANGA_DEBUG_CACHE=/tmp/dir gives the source the cache folder the app
    // does; KeiSource keeps its filters there.
    if let Ok(cache) = std::env::var("MANGA_DEBUG_CACHE") {
        std::fs::create_dir_all(&cache).unwrap();
        command["cacheDirectory"] = json!(cache);
    }
    let body = std::env::var("MANGA_DEBUG_BODY")
        .ok()
        .map(|p| std::fs::read(p).unwrap())
        .unwrap_or_default();
    // MANGA_DEBUG_HEADERS='Set-Cookie: a=; Path=/|X-Other: 1' adds response headers.
    let extra: Vec<(String, String)> = std::env::var("MANGA_DEBUG_HEADERS")
        .unwrap_or_default()
        .split('|')
        .filter_map(|h| h.split_once(": "))
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect();
    // MANGA_DEBUG_BROWSER='[{"type":"started","url":"$URL"}]' scripts the
    // in-app browser: events queued on each load ($URL is the loaded URL),
    // then idle. MANGA_DEBUG_HEADERS_ONCE adds the headers to the first
    // response only.
    // MANGA_DEBUG_ROUTES='last_updated=/tmp/a.txt|episodes=/tmp/b.json' serves
    // the first file whose key the URL contains, else MANGA_DEBUG_BODY.
    let routes: Vec<(String, Vec<u8>)> = std::env::var("MANGA_DEBUG_ROUTES")
        .unwrap_or_default()
        .split('|')
        .filter_map(|r| r.split_once('='))
        .map(|(k, f)| (k.to_string(), std::fs::read(f).unwrap()))
        .collect();
    let routes_status: Vec<(String, i32)> = std::env::var("MANGA_DEBUG_ROUTES")
        .unwrap_or_default()
        .split('|')
        .filter_map(|r| r.split_once('='))
        .filter_map(|(k, f)| {
            let code = f
                .split('.')
                .filter_map(|part| part.parse::<i32>().ok())
                .next_back()?;
            Some((k.to_string(), code))
        })
        .collect();
    let script = std::env::var("MANGA_DEBUG_BROWSER").unwrap_or_else(|_| "[]".into());
    // MANGA_DEBUG_EVAL='"text"' is the JSON value every browser evaluation
    // returns (default null).
    let evaluated = std::env::var("MANGA_DEBUG_EVAL").unwrap_or_else(|_| "null".into());
    // MANGA_DEBUG_REDIRECT='api/v1=https://site/landed' reports that a request
    // whose URL contains the key landed on another address. A key ending in
    // `$` matches only URLs that end with it (`comix.to/$` is the home page).
    let redirects: Vec<(String, String)> = std::env::var("MANGA_DEBUG_REDIRECT")
        .unwrap_or_default()
        .split('|')
        .filter_map(|r| r.split_once('='))
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect();
    let once = std::env::var_os("MANGA_DEBUG_HEADERS_ONCE").is_some();
    let events = std::cell::RefCell::new(std::collections::VecDeque::<Value>::new());
    let served = std::cell::Cell::new(0);
    let host = std::rc::Rc::new(move |r: &HttpData| {
        if r.method == "AC_BROWSER" {
            let input: Value = serde_json::from_str(r.body.as_deref().unwrap()).unwrap();
            let op = input["op"].as_str().unwrap_or_default();
            if op != "next" {
                eprintln!(
                    "  BROWSER {}",
                    input.to_string().chars().take(300).collect::<String>()
                );
            }
            let output = match op {
                "load" => {
                    let url = input["url"].as_str().unwrap_or_default();
                    let queued: Vec<Value> =
                        serde_json::from_str(&script.replace("$URL", url)).unwrap();
                    events.borrow_mut().extend(queued);
                    json!({})
                }
                "next" => events
                    .borrow_mut()
                    .pop_front()
                    .inspect(|e| eprintln!("  EVENT {e}"))
                    .unwrap_or_else(|| {
                        // The app's browser waits before it reports nothing
                        // new; without that, a source polling the page runs
                        // out of events before its own delay ends.
                        std::thread::sleep(std::time::Duration::from_millis(20));
                        json!({"type":"idle"})
                    }),
                "evaluate" => json!({"value":evaluated}),
                _ => json!({}),
            };
            return HttpResp::ok(output.to_string());
        }
        served.set(served.get() + 1);
        eprintln!("  {} {} headers={:?}", r.method, r.url, r.headers);
        if let Some(b) = &r.body_bytes {
            eprintln!("  body: {}", String::from_utf8_lossy(b));
        }
        let mut headers = vec![("Content-Type".into(), "text/html; charset=utf-8".into())];
        if !once || served.get() == 1 {
            headers.extend(extra.iter().cloned());
        }
        if let Some((_, landed)) = redirects
            .iter()
            .find(|(key, _)| match key.strip_suffix('$') {
                Some(end) => r.url.ends_with(end),
                None => r.url.contains(key.as_str()),
            })
        {
            headers.push((redirect_compat::FINAL_URL_HEADER.into(), landed.clone()));
        }
        let routed = routes.iter().find(|(key, _)| r.url.contains(key.as_str()));
        // A route whose file is named *.json answers as JSON.
        let json_route = routed.is_some_and(|(key, _)| {
            std::env::var("MANGA_DEBUG_ROUTES")
                .unwrap_or_default()
                .split('|')
                .any(|r| {
                    r.split_once('=')
                        .is_some_and(|(k, f)| k == key && f.ends_with(".json"))
                })
        });
        if json_route {
            headers[0].1 = "application/json".into();
        }
        // A route whose file is named *.404 answers that status.
        let code = routed
            .and_then(|(key, _)| {
                routes_status
                    .iter()
                    .find(|(k, _)| k == key)
                    .map(|(_, c)| *c)
            })
            .unwrap_or(200);
        HttpResp {
            code,
            message: if code == 200 { "OK" } else { "Error" }.into(),
            headers,
            body: Some(routed.map_or_else(|| body.clone(), |(_, file)| file.clone())),
        }
    });
    // MANGA_DEBUG_KEEP=3 runs the operation that many times on one kept
    // source (session_cache), as the app does while someone reads.
    let runs: usize = std::env::var("MANGA_DEBUG_KEEP")
        .ok()
        .and_then(|n| n.parse().ok())
        .unwrap_or(0);
    let mut sessions = super::session_cache::Sessions::default();
    let mut result = Err(String::new());
    for run in 0..runs.max(1) {
        let started = std::time::Instant::now();
        let shared = host.clone();
        let call = move |r: &HttpData| shared(r);
        let command = serde_json::from_value(command.clone()).unwrap();
        result = if runs == 0 {
            execute(&apk, command, call)
        } else {
            super::session_cache::execute(&mut sessions, &apk, command, call)
        };
        eprintln!(
            "RUN {run}: {:?} {}",
            started.elapsed(),
            if result.is_ok() { "ok" } else { "error" }
        );
    }
    // MANGA_DEBUG_SAVE=/tmp/out.json writes the whole result, which OK: cuts.
    if let (Ok(path), Ok(v)) = (std::env::var("MANGA_DEBUG_SAVE"), &result) {
        std::fs::write(path, serde_json::to_string(v).unwrap()).unwrap();
    }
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
            failure_diagnostic(&e.to_string()).unwrap_or_default()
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

/// Prints one method's decoded instructions, with method, field and string
/// references named (offline, opt-in):
/// MANGA_DEBUG_APK=/path.apk MANGA_DEBUG_METHOD='Lpkg/Cls;.name' cargo test debug_disassemble -- --ignored --nocapture
#[test]
#[ignore]
fn debug_disassemble() {
    use std::io::Read as _;
    let apk = std::fs::read(std::env::var("MANGA_DEBUG_APK").unwrap()).unwrap();
    let target = std::env::var("MANGA_DEBUG_METHOD").unwrap();
    let (class, method) = target.split_once('.').unwrap();
    let mut zip = zip::ZipArchive::new(std::io::Cursor::new(apk)).unwrap();
    for index in 0..zip.len() {
        let mut file = zip.by_index(index).unwrap();
        if !file.name().ends_with(".dex") {
            continue;
        }
        let mut data = vec![];
        file.read_to_end(&mut data).unwrap();
        let dex = dexvm::dex::DexFile::parse(&data).unwrap();
        let Some(def) = dex.class_by_descriptor(class) else {
            continue;
        };
        let def = &dex.classes[def];
        let data = def.class_data.as_ref().unwrap();
        let name = |m: u32| {
            let id = &dex.methods[m as usize];
            let proto = &dex.protos[id.proto as usize];
            format!(
                "{}.{}({}){}",
                dex.type_descriptor(id.class),
                dex.strings[id.name as usize],
                proto
                    .params
                    .iter()
                    .map(|t| dex.type_descriptor(*t))
                    .collect::<String>(),
                dex.type_descriptor(proto.return_type)
            )
        };
        for encoded in data.direct_methods.iter().chain(&data.virtual_methods) {
            let id = &dex.methods[encoded.method_idx as usize];
            if dex.strings[id.name as usize].as_ref() != method {
                continue;
            }
            eprintln!("== {}", name(encoded.method_idx));
            let Some(code) = &encoded.code else { continue };
            let decoded = dexvm::dex::insn::decode_all(&code.insns).unwrap();
            for (pc, insn) in decoded.units.iter().zip(decoded.insns.iter()) {
                let text = format!("{insn:?}");
                let detail = match insn {
                    dexvm::dex::insn::Insn::Invoke(_, m, _) => name(*m),
                    dexvm::dex::insn::Insn::ConstString(_, s)
                    | dexvm::dex::insn::Insn::ConstStringJumbo(_, s) => {
                        format!("{:?}", dex.strings[*s as usize])
                    }
                    _ => String::new(),
                };
                eprintln!("{pc:5}: {text} {detail}");
            }
            for item in &code.tries {
                eprintln!("try {item:?}");
            }
        }
    }
}

/// Prints which calls of `MANGA_DEBUG_REFS` (one `class name signature` a
/// line) the finished runtime can't resolve, looking through superclasses and
/// static methods as an `invoke` does. The catalog scan compares names only,
/// so it also lists calls that a parent class answers.
#[test]
#[ignore = "manual: MANGA_DEBUG_REFS=<file>"]
fn debug_unresolved_references() {
    fn hook(vm: &mut dexvm::vm::Vm) {
        use dexvm::dex::insn::InvokeKind;
        use dexvm::vm::MethodRef;
        let refs = std::fs::read_to_string(std::env::var("MANGA_DEBUG_REFS").unwrap()).unwrap();
        for line in refs.lines() {
            let mut parts = line.splitn(3, ' ');
            let (class, name, sig) = (
                parts.next().unwrap(),
                parts.next().unwrap(),
                parts.next().unwrap(),
            );
            let Ok(id) = vm.ensure_class_by_desc(class) else {
                println!("NOCLASS {line}");
                continue;
            };
            let mref = MethodRef {
                name: vm.intern(name),
                sig: vm.intern(sig),
                ret: 0,
                args: Vec::new(),
                class_desc: vm.intern(class),
            };
            let object = vm.alloc_instance(id).ok();
            let found = vm
                .resolve_target(InvokeKind::Virtual, &mref, object, 0)
                .is_ok()
                || vm
                    .resolve_target(InvokeKind::Static, &mref, None, 0)
                    .is_ok();
            if !found {
                println!("MISSING {line}");
            }
        }
    }
    let root = std::env::var("MANGA_TEST_APK_DIR").unwrap();
    let apk = std::fs::read(format!("{root}/tachiyomi-en.mangapill-v1.4.9.apk")).unwrap();
    super::TEST_VM_HOOK.with(|slot| slot.set(Some(hook)));
    let command = serde_json::from_value(json!({"op":"settings"})).unwrap();
    let _ = execute(&apk, command, |_| panic!("no network"));
    super::TEST_VM_HOOK.with(|slot| slot.set(None));
}
