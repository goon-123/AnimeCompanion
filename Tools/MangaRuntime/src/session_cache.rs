//! Keeps an extension loaded between operations, as Mihon keeps a source's
//! instance for as long as the app runs. Sources remember things in memory:
//! MangaCloud when it last passed its site check, Comix its signing key. A
//! fresh VM per operation forgot them, so MangaCloud asked for its check on
//! every screen and Comix fetched its key again for each one.
//!
//! A kept source is reused while its extension, settings and device context
//! are the same, and only after an operation that ended normally or with an
//! exception the extension threw (its `finally` blocks ran, so its locks are
//! free). A runtime stop (missing API, execution limit, panic) discards it.
//!
//! VMs are not `Send`, so every kept source lives on one worker thread and
//! each of its operations runs there; the host makes these calls one at a
//! time anyway. Unattended runs (Check sources, the catalog check) do not
//! ask to keep sources.

use super::{
    browser_compat, cache_trim, check_command, connect, diagnostics, locale_compat, open, perform,
    prepare, Command, Opened, BUDGET,
};
use dexvm::keiyoushi::{HttpData, HttpResp, Keiyoushi, Source};
use serde_json::Value;
use std::collections::hash_map::DefaultHasher;
use std::collections::BTreeMap;
use std::hash::{Hash, Hasher};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::{mpsc, Mutex, OnceLock, PoisonError};
use std::time::{Duration, Instant};

/// Sources kept at once (each holds its extension's heap).
const KEPT: usize = 3;
/// A source unused this long is released.
const IDLE: Duration = Duration::from_secs(600);

struct Kept {
    ext: Keiyoushi,
    opened: Opened,
    /// The extension, source and settings identity it was built for.
    slot: u64,
    /// `slot` plus the settings and device context it was built with.
    key: u64,
    used: Instant,
}

#[derive(Default)]
pub(super) struct Sessions {
    kept: Vec<Kept>,
}

type Job = Box<dyn FnOnce(&mut Sessions) + Send>;
static WORKER: OnceLock<Mutex<mpsc::Sender<Job>>> = OnceLock::new();

fn worker() -> mpsc::Sender<Job> {
    WORKER
        .get_or_init(|| {
            let (sender, receiver) = mpsc::channel::<Job>();
            // Extensions run deep call chains; give them a main thread's stack.
            let spawned = std::thread::Builder::new()
                .name("manga-runtime-sessions".into())
                .stack_size(16 << 20)
                .spawn(move || serve(&receiver));
            drop(spawned);
            Mutex::new(sender)
        })
        .lock()
        .unwrap_or_else(PoisonError::into_inner)
        .clone()
}

fn serve(receiver: &mpsc::Receiver<Job>) {
    let mut sessions = Sessions::default();
    loop {
        match receiver.recv_timeout(Duration::from_secs(60)) {
            Ok(job) => {
                // A job catches its own panics; this only keeps the thread.
                if catch_unwind(AssertUnwindSafe(|| job(&mut sessions))).is_err() {
                    sessions.kept.clear();
                }
            }
            Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(mpsc::RecvTimeoutError::Disconnected) => return,
        }
        sessions.kept.retain(|kept| kept.used.elapsed() < IDLE);
    }
}

/// Runs `job` on the session thread and waits for its answer; `None` when
/// that thread could not take it.
pub(super) fn on_worker<R: Send + 'static>(
    job: impl FnOnce(&mut Sessions) -> R + Send + 'static,
) -> Option<R> {
    let (answer, receiver) = mpsc::sync_channel(1);
    let job: Job = Box::new(move |sessions| {
        let _ = answer.send(job(sessions));
    });
    worker().send(job).ok()?;
    receiver.recv().ok()
}

/// Releases every kept source (memory warning, reset). Returns at once: the
/// session thread clears them when any operation it is running ends, that
/// operation's source included.
pub(super) fn release() {
    let _ = worker().send(Box::new(|sessions: &mut Sessions| sessions.kept.clear()));
}

/// `execute`, reusing the source a previous operation kept.
pub(super) fn execute<F>(
    sessions: &mut Sessions,
    apk: &[u8],
    command: Command,
    http: F,
) -> Result<Value, String>
where
    F: Fn(&HttpData) -> HttpResp + 'static,
{
    if command.op == "inspect" {
        return super::execute(apk, command, http);
    }
    check_command(&command)?;
    let _trim = cache_trim(&command)?;
    let (slot, key) = identity(apk, &command);
    let found = sessions
        .kept
        .iter()
        .position(|kept| kept.slot == slot)
        .map(|index| sessions.kept.remove(index))
        .filter(|kept| kept.key == key)
        .and_then(|mut kept| kept.ext.ctx().vm().frames.is_empty().then_some(kept));
    let mut kept = match found {
        Some(mut kept) => {
            begin(&mut kept, &command)?;
            connect(&mut kept.ext, http);
            kept
        }
        _ => {
            let mut ext = prepare(apk, &command)?;
            connect(&mut ext, http);
            let opened = open(&mut ext, &command)?;
            Kept {
                ext,
                opened,
                slot,
                key,
                used: Instant::now(),
            }
        }
    };
    let result = perform(&mut kept.ext, &kept.opened, command);
    // The host callback is valid only during this call.
    connect(&mut kept.ext, |_: &HttpData| HttpResp {
        code: 599,
        message: "Source request failed".into(),
        headers: vec![],
        body: None,
    });
    if keeps(&result) {
        kept.used = Instant::now();
        sessions.kept.insert(0, kept);
        sessions.kept.truncate(KEPT);
    }
    result
}

/// Readies a kept source for its next operation: what earlier operations
/// left unreachable is collected, and the limits start over.
fn begin(kept: &mut Kept, command: &Command) -> Result<(), String> {
    let roots: Vec<u32> = kept
        .opened
        .sources
        .iter()
        .map(Source::inst)
        .chain(kept.ext.ctx().last_instance())
        .collect();
    let vm = kept.ext.ctx().vm();
    vm.gc(&roots);
    vm.budget = BUDGET;
    vm.recursion_depth = 0;
    vm.fatal_site = None;
    locale_compat::set_default(&command.locale_id);
    browser_compat::begin_call(vm).map_err(|_| "Could not reuse the source".to_string())
}

/// Whether the source is still sound after this result.
fn keeps(result: &Result<Value, String>) -> bool {
    let Err(error) = result else { return true };
    let kind =
        diagnostics::diagnostic(error).and_then(|value| value["kind"].as_str().map(str::to_owned));
    !matches!(
        kind.as_deref(),
        Some("unsupportedAPI" | "executionLimit" | "runtimeGap")
    )
}

fn identity(apk: &[u8], command: &Command) -> (u64, u64) {
    let mut hasher = DefaultHasher::new();
    apk.hash(&mut hasher);
    command.source.hash(&mut hasher);
    command.settings_source_id.hash(&mut hasher);
    let slot = hasher.finish();
    let settings: BTreeMap<_, _> = command.settings.iter().collect();
    serde_json::to_string(&settings)
        .unwrap_or_default()
        .hash(&mut hasher);
    command.locale_id.hash(&mut hasher);
    command.time_zone_id.hash(&mut hasher);
    command.http_user_agent.hash(&mut hasher);
    command.cache_directory.hash(&mut hasher);
    (slot, hasher.finish())
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn command(op: Value) -> Command {
        let mut op = op;
        op["modern"] = json!(true);
        op["timeZoneID"] = json!("UTC");
        serde_json::from_value(op).unwrap()
    }
    fn page(_: &HttpData) -> HttpResp {
        HttpResp::ok("<html><body><div class=\"item\"><a href=\"/a\">A</a></div></body></html>")
    }
    fn outcome(result: Result<Value, String>) -> String {
        match result {
            Ok(value) => value.to_string(),
            Err(error) => format!("error: {error}"),
        }
    }

    /// A source that ran out of room, or hit an API AniNext lacks, may be
    /// stopped half way through its own code: it starts again from scratch.
    /// Errors the extension raised itself leave it in a state it handles.
    #[test]
    fn sources_stopped_by_the_runtime_are_not_kept() {
        assert!(keeps(&Ok(json!({}))));
        assert!(keeps(&Err("uncaught java.io.IOException: HTTP 500".into())));
        for error in [
            "instruction budget exceeded",
            "stack overflow",
            "resolution error: class not found: Lcom/example/Owned;",
        ] {
            assert!(!keeps(&Err(error.into())), "{error}");
        }
    }

    /// MangaCloud runs its Turnstile check, then remembers in memory when it
    /// last shook hands with the site. A fresh source per screen forgot that,
    /// so the check reopened on Popular, Latest, a series and a chapter. A
    /// kept source checks once and goes straight to the catalog afterwards.
    #[test]
    fn mangacloud_checks_the_site_once_per_kept_session() {
        use std::cell::RefCell;
        use std::collections::VecDeque;
        use std::rc::Rc;
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        let apk = std::fs::read(format!("{dir}/tachiyomi-en.mangacloud-v1.6.2.apk")).unwrap();
        let catalog = r#"{"data":{"list":[{"id":"abc","title":"Owned story","cover":{"id":"c1","f":"webp"}}]}}"#;
        let host = |log: Rc<RefCell<Vec<String>>>| {
            let events = RefCell::new(VecDeque::<Value>::new());
            move |request: &HttpData| {
                if request.method == "AC_BROWSER" {
                    let body: Value =
                        serde_json::from_str(request.body.as_deref().unwrap()).unwrap();
                    let response = match body["op"].as_str().unwrap() {
                        "load" => {
                            log.borrow_mut().push("check".into());
                            let url = &body["url"];
                            events.borrow_mut().extend([
                                json!({"type":"started","url":url}),
                                json!({"type":"finished","url":url}),
                                json!({"type":"message","name":"turnstileBridge","method":"postMessage","message":"token:owned"}),
                            ]);
                            json!({})
                        }
                        "next" => events
                            .borrow_mut()
                            .pop_front()
                            .unwrap_or_else(|| json!({"type":"idle"})),
                        _ => json!({}),
                    };
                    return HttpResp::ok(response.to_string());
                }
                log.borrow_mut()
                    .push(format!("{} {}", request.method, request.url));
                if request.url.ends_with("/auth/handshake") {
                    return HttpResp::ok("{}");
                }
                HttpResp::ok(catalog)
            }
        };
        let handshakes = |log: &[String]| {
            log.iter()
                .filter(|line| line.as_str() == "POST https://api.mangacloud.org/auth/handshake")
                .count()
        };
        let first = |result: Value| result["mangas"][0]["title"].as_str().map(str::to_owned);

        let log = Rc::new(RefCell::new(Vec::new()));
        let mut sessions = Sessions::default();
        for op in ["popular", "latest", "popular"] {
            let result = execute(
                &mut sessions,
                &apk,
                command(json!({"op":op,"page":1})),
                host(log.clone()),
            )
            .unwrap();
            assert_eq!(first(result).as_deref(), Some("Owned story"), "{op}");
        }
        let kept = log.borrow().clone();
        assert_eq!(
            kept.iter().filter(|line| *line == "check").count(),
            1,
            "{kept:?}"
        );
        assert_eq!(handshakes(&kept), 1, "{kept:?}");
        assert_eq!(kept.len(), 1 + 1 + 3, "{kept:?}");

        // The same screens without a kept source check the site every time.
        let log = Rc::new(RefCell::new(Vec::new()));
        for op in ["popular", "latest"] {
            let result =
                super::super::execute(&apk, command(json!({"op":op,"page":1})), host(log.clone()))
                    .unwrap();
            assert_eq!(first(result).as_deref(), Some("Owned story"), "{op}");
        }
        assert_eq!(handshakes(&log.borrow()), 2, "{:?}", log.borrow());
    }

    /// Every pinned extension answers the same from a kept source as from a
    /// fresh one: collecting between operations and the per-call resets
    /// lose nothing an operation needs.
    #[test]
    #[ignore]
    fn kept_sources_answer_like_fresh_ones() {
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        let mut paths: Vec<_> = std::fs::read_dir(&dir)
            .unwrap()
            .filter_map(|entry| entry.ok().map(|entry| entry.path()))
            .filter(|path| path.extension().is_some_and(|x| x == "apk"))
            .collect();
        paths.sort();
        let mut different = Vec::new();
        for path in paths {
            let apk = std::fs::read(&path).unwrap();
            let op = json!({"op":"popular","page":1});
            let fresh = outcome(super::super::execute(&apk, command(op.clone()), page));
            let mut sessions = Sessions::default();
            let first = outcome(execute(&mut sessions, &apk, command(op.clone()), page));
            let again = outcome(execute(&mut sessions, &apk, command(op), page));
            let kept = sessions.kept.len();
            if first != fresh || again != fresh {
                different.push(format!(
                    "{}: kept={kept}\n  fresh {}\n  again {}",
                    path.display(),
                    fresh.chars().take(200).collect::<String>(),
                    again.chars().take(200).collect::<String>()
                ));
            }
        }
        assert!(different.is_empty(), "{}", different.join("\n"));
    }
}
