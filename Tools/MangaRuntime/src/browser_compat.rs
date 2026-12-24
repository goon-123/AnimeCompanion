//! Android browser contracts backed by the host's private WebKit session.
//! Keep callbacks as guest objects: R8 may rename the extension's entire DSL.
use base64::{engine::general_purpose::STANDARD, Engine};
use dexvm::keiyoushi::{HttpData, HttpResp};
use dexvm::vm::error::JvmError;
use dexvm::vm::object::Native;
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;
use serde_json::{json, Value};
use std::rc::Rc;
use std::time::{SystemTime, UNIX_EPOCH};

type R = Result<JValue, NatErr>;
const ROOT: &str = "Lcom/animecompanion/manga/BrowserState;";
const WEB: &str = "Landroid/webkit/WebView;";
const DEFERRED: &str = "Lkotlinx/coroutines/CompletableDeferred;";
const TIMEOUT_COMPLETION: &str = "Lapp/animecompanion/TimeoutCompletion;";

fn err(vm: &mut Vm, message: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/io/IOException;", message))
}
fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as i64
}
fn noop(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Null)
}
fn log_suppressed(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Int(0))
}
fn duration_int(vm: &mut Vm, args: &[JValue]) -> R {
    duration(vm, i64::from(args[0].as_int()), args[1])
}
fn duration_long(vm: &mut Vm, args: &[JValue]) -> R {
    duration(vm, args[0].as_long(), args[1])
}
fn duration(vm: &mut Vm, value: i64, unit: JValue) -> R {
    let nanos: i128 = match vm.payload_of(unit) {
        Some(Native::Enum { name, .. }) => match name.as_str() {
            "NANOSECONDS" => 1,
            "MICROSECONDS" => 1_000,
            "MILLISECONDS" => 1_000_000,
            "SECONDS" => 1_000_000_000,
            "MINUTES" => 60_000_000_000,
            "HOURS" => 3_600_000_000_000,
            "DAYS" => 86_400_000_000_000,
            _ => return Err(err(vm, "Invalid duration unit")),
        },
        _ => return Err(err(vm, "Invalid duration unit")),
    };
    Ok(JValue::Long(
        (i128::from(value) * nanos / 1_000_000).clamp(i128::from(i64::MIN), i128::from(i64::MAX))
            as i64,
    ))
}
fn set_init(vm: &mut Vm, args: &[JValue]) -> R {
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::Set(vec![]));
    Ok(JValue::Null)
}
fn field(vm: &Vm, object: JValue, index: usize) -> JValue {
    vm.arena.objects[object.as_obj() as usize]
        .fields
        .get(index)
        .copied()
        .unwrap_or(JValue::Null)
}
fn set(vm: &mut Vm, object: JValue, index: usize, value: JValue) {
    let fields = &mut vm.arena.objects[object.as_obj() as usize].fields;
    fields.resize(fields.len().max(index + 1), JValue::Null);
    fields[index] = value;
}
fn root(vm: &mut Vm) -> Result<JValue, NatErr> {
    let class = vm.ensure_class_by_desc(ROOT).map_err(NatErr::Fatal)?;
    Ok(vm.classes[class as usize].statics[0])
}
fn list(vm: &Vm, value: JValue) -> Vec<JValue> {
    match vm.payload_of(value) {
        Some(Native::List(v)) => v,
        _ => Vec::new(),
    }
}
fn append(vm: &mut Vm, collection: JValue, value: JValue) -> Result<(), NatErr> {
    let Some(Native::List(mut values)) = vm.payload_of(collection) else {
        return Err(err(vm, "Invalid browser queue"));
    };
    if values.len() >= 256 {
        return Err(err(vm, "Browser event limit exceeded"));
    }
    values.push(value);
    vm.arena.objects[collection.as_obj() as usize].native = Some(Native::List(values));
    Ok(())
}
fn text(vm: &Vm, value: JValue) -> String {
    vm.str_of_jvalue(value).unwrap_or_default()
}
fn invoke(vm: &mut Vm, receiver: JValue, name: &str, sig: &str, args: Vec<JValue>) -> R {
    vm.invoke_virtual_args(receiver, name, sig, args)
        .map_err(|error| match error {
            JvmError::Uncaught(object) => NatErr::Throw(object),
            other => NatErr::Fatal(other),
        })
}

/// One command or answer. A site's page handed over by an extension that
/// loaded it itself is 1 to 3 MB of HTML on Next.js sites, and base64 adds a
/// third.
const COMMAND_LIMIT: usize = 8_000_000;
/// The longest page or response an extension hands the browser.
const RESPONSE_LIMIT: usize = 5_000_000;
/// The longest one operation waits for web pages. Extensions give a page two
/// minutes; the app stops an operation at that point.
const OPERATION_LIMIT: i64 = 110_000;

/// Internal messages use the existing owned C callback, never a socket or URLSession URL.
fn host(vm: &mut Vm, input: Value) -> Result<Value, NatErr> {
    let Some(callback) = vm.http.clone() else {
        return Err(err(vm, "Browser host unavailable"));
    };
    let input = input.to_string();
    if input.len() > COMMAND_LIMIT {
        return Err(err(vm, "Browser command is too large"));
    }
    let response = callback(&HttpData {
        url: "ac-manga-browser://command".into(),
        method: "AC_BROWSER".into(),
        headers: vec![],
        body: Some(input),
        body_bytes: None,
    });
    let bytes = response.body.unwrap_or_default();
    if response.code != 200 || bytes.len() > COMMAND_LIMIT {
        return Err(err(vm, "Browser operation failed"));
    }
    let value: Value =
        serde_json::from_slice(&bytes).map_err(|_| err(vm, "Invalid browser response"))?;
    if value.get("error").is_some() {
        return Err(err(
            vm,
            "The source browser could not finish this operation",
        ));
    }
    Ok(value)
}

fn web_init(vm: &mut Vm, args: &[JValue]) -> R {
    let state = root(vm)?;
    let webs = field(vm, state, 0);
    let count = list(vm, webs).len();
    if count >= 8 {
        return Err(err(vm, "Too many source browser sessions"));
    }
    let bridges = vm
        .alloc_native("Ljava/util/HashMap;", Native::Map(vec![]))
        .map_err(NatErr::Fatal)?;
    let settings = vm
        .alloc_native("Landroid/webkit/WebSettings;", Native::Opaque)
        .map_err(NatErr::Fatal)?;
    set(vm, settings, 0, args[0]);
    for index in 1..=4 {
        set(vm, settings, index, JValue::Int(0));
    }
    vm.arena.objects[args[0].as_obj() as usize].fields = vec![
        JValue::Int(count as i32 + 1),
        JValue::Null,
        JValue::Null,
        bridges,
        settings,
        JValue::Int(0),
        JValue::Int(0),
        // A site check the person sees (set by `load`).
        JValue::Int(0),
        // The guest is hearing that the page started (`dispatch`).
        JValue::Int(0),
    ];
    append(vm, webs, args[0])?;
    Ok(JValue::Null)
}
fn web_client(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], 1, args[1]);
    Ok(JValue::Null)
}
fn web_settings(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(field(vm, args[0], 4))
}
fn user_agent_set(vm: &mut Vm, args: &[JValue]) -> R {
    let web = field(vm, args[0], 0);
    set(vm, web, 2, args[1]);
    Ok(JValue::Null)
}
/// `postVisualStateCallback(id, callback)`: the host's page is already
/// committed when the guest asks, so the callback completes right away.
fn visual_state(vm: &mut Vm, args: &[JValue]) -> R {
    if !args[2].is_null_ref() {
        invoke(
            vm,
            args[2],
            "onComplete",
            "(J)V",
            vec![JValue::Long(args[1].as_long())],
        )?;
    }
    Ok(JValue::Null)
}
fn resource_error_description(vm: &mut Vm, args: &[JValue]) -> R {
    let message = vm
        .str_of_jvalue(args[0])
        .unwrap_or_else(|| "net::ERR_FAILED".into());
    Ok(vm.alloc_string(&message))
}
fn multiple_windows(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], 1, args[1]);
    // WebKit's navigation delegate refuses new ad windows for this source.
    Ok(JValue::Null)
}
/// WebKit never loads insecure subresources on HTTPS pages; the mode is accepted and ignored.
fn mixed_content(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Null)
}
fn javascript_enabled(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], 2, args[1]);
    Ok(JValue::Null)
}
fn storage_enabled(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], 3, args[1]);
    Ok(JValue::Null)
}
fn images_blocked(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], 4, args[1]);
    Ok(JValue::Null)
}
fn resource_url(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(field(vm, args[0], 0))
}
fn uri_string(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.payload_of(args[0]) {
        Some(Native::URI(value)) => Ok(vm.alloc_string(&value)),
        _ => Err(err(vm, "Invalid Android URI")),
    }
}
fn resource_method(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(field(vm, args[0], 1))
}
fn resource_headers(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(field(vm, args[0], 2))
}
fn resource_main(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(field(vm, args[0], 3))
}
fn resource_response(vm: &mut Vm, args: &[JValue]) -> R {
    let fields = if args.len() == 4 {
        vec![args[1], args[2], JValue::Int(200), JValue::Null, args[3]]
    } else {
        vec![args[1], args[2], args[3], args[5], args[6]]
    };
    vm.arena.objects[args[0].as_obj() as usize].fields = fields;
    Ok(JValue::Null)
}
fn resource_status(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(field(vm, args[0], 2))
}
fn unanswered() -> HttpResp {
    HttpResp {
        code: 599,
        message: "Already sent by the browser".into(),
        headers: vec![],
        body: None,
    }
}
fn intercept(vm: &mut Vm, web: JValue, event: &Value) -> Result<(), NatErr> {
    let uri = vm
        .alloc_native(
            "Landroid/net/Uri;",
            Native::URI(event["url"].as_str().unwrap_or_default().into()),
        )
        .map_err(NatErr::Fatal)?;
    let method = vm.alloc_string(event["method"].as_str().unwrap_or("GET"));
    let mut pairs = vec![];
    for pair in event["headers"].as_array().into_iter().flatten() {
        if let (Some(k), Some(v)) = (pair[0].as_str(), pair[1].as_str()) {
            pairs.push((vm.alloc_string(k), vm.alloc_string(v)));
        }
    }
    let headers = vm
        .alloc_native("Ljava/util/HashMap;", Native::Map(pairs))
        .map_err(NatErr::Fatal)?;
    let request = vm
        .alloc_native("Landroid/webkit/WebResourceRequest;", Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[request.as_obj() as usize].fields = vec![
        uri,
        method,
        headers,
        JValue::Int(i32::from(event["mainFrame"].as_bool().unwrap_or(false))),
    ];
    let client = field(vm, web, 1);
    // A request WebKit already sent by itself, which the extension only gets
    // to see. What it would answer goes nowhere, so it can't use the network
    // for it: an extension that sends pages' requests through its own client
    // would download every script a second time.
    let observed = event["observed"].as_bool().unwrap_or(false);
    let network = observed.then(|| vm.http.replace(Rc::new(|_: &HttpData| unanswered())));
    let answer = if client.is_null_ref() {
        Ok(JValue::Null)
    } else {
        invoke(vm,client,"shouldInterceptRequest","(Landroid/webkit/WebView;Landroid/webkit/WebResourceRequest;)Landroid/webkit/WebResourceResponse;",vec![web,request])
    };
    if let Some(network) = network {
        vm.http = network;
    }
    let response = answer?;
    if observed {
        return Ok(());
    }
    let mut output = json!({"op":"decision","id":field(vm,web,0).as_int(),"requestID":event["requestID"],"allow":response.is_null_ref()});
    if !response.is_null_ref() {
        let data = field(vm, response, 4);
        let bytes = match vm.payload_of(data) {
            Some(Native::ByteArrayInputStream { bytes, pos }) => {
                bytes.get(pos..).unwrap_or_default().to_vec()
            }
            Some(Native::OkioBuf { bytes, pos }) => bytes.get(pos..).unwrap_or_default().to_vec(),
            _ if data.is_null() => vec![],
            _ => return Err(err(vm, "Unsupported browser response stream")),
        };
        if bytes.len() > RESPONSE_LIMIT {
            return Err(err(vm, "Browser response is too large"));
        }
        let headers = match vm.payload_of(field(vm, response, 3)) {
            Some(Native::Map(items)) => items
                .into_iter()
                .map(|(k, v)| (text(vm, k), text(vm, v)))
                .collect::<Vec<_>>(),
            _ => vec![],
        };
        output["response"] = json!({"mimeType":text(vm,field(vm,response,0)),"encoding":text(vm,field(vm,response,1)),"status":field(vm,response,2).as_int(),"headers":headers,"bodyBase64":STANDARD.encode(bytes)});
    }
    host(vm, output)?;
    Ok(())
}
fn user_agent_get(vm: &mut Vm, args: &[JValue]) -> R {
    let value = field(vm, field(vm, args[0], 0), 2);
    if value.is_null() {
        Ok(vm.alloc_string("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"))
    } else {
        Ok(value)
    }
}
fn web_bridge(vm: &mut Vm, args: &[JValue]) -> R {
    let bridges = field(vm, args[0], 3);
    invoke(
        vm,
        bridges,
        "put",
        "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
        vec![args[2], args[1]],
    )?;
    Ok(JValue::Null)
}
fn web_load(vm: &mut Vm, args: &[JValue]) -> R {
    load(vm, args, false)
}
fn web_data(vm: &mut Vm, args: &[JValue]) -> R {
    load(vm, args, true)
}
/// Script addresses of captcha widgets. A source never runs one in a hidden
/// page: the person completes captchas, in a page they can see.
const CAPTCHA_SCRIPTS: [&str; 5] = [
    "challenges.cloudflare.com/turnstile",
    "hcaptcha.com/1/api.js",
    "google.com/recaptcha",
    "gstatic.com/recaptcha",
    "recaptcha.net/recaptcha",
];
const CAPTCHA_HOSTS: [&str; 3] = ["challenges.cloudflare.com", "hcaptcha.com", "recaptcha.net"];
pub(crate) const HIDDEN_CAPTCHA: &str =
    "The site asks for a captcha check; open in WebView to pass it yourself";
/// The person closed a site check before it finished. Worded without
/// "captcha" so the app does not answer by opening the website instead.
pub(crate) const CHECK_CLOSED: &str =
    "The site check was closed before it finished. Try again to reopen it";
/// The longest the person's time on site checks can hold the op's deadlines.
const CHECK_PAUSE_LIMIT: i64 = 180_000;

/// Keiyoushi's Turnstile code (MangaCloud, Comix) renders Cloudflare's widget
/// in a page of its own and shows it only when Cloudflare wants a tap; run
/// hidden, that would pass a captcha out of sight. Such a page is a site
/// check: the host puts it on screen for the person (`"check": true`), and
/// the source gets its token only when the person completes it. Page HTML is
/// a check when it loads a captcha script and talks to one of the source's
/// own JavaScript bridges: a page built to hand a token back. Site pages that
/// only carry a comment-form reCAPTCHA load as before.
fn hidden_captcha(url: &str, html: Option<&str>, bridges: &[String]) -> bool {
    captcha_host(url)
        || html.is_some_and(|html| {
            let lower = html.to_ascii_lowercase();
            CAPTCHA_SCRIPTS.iter().any(|script| lower.contains(script))
                && bridges
                    .iter()
                    .any(|bridge| !bridge.is_empty() && html.contains(bridge.as_str()))
        })
}
/// A captcha provider's own address is refused: it is no page of the
/// source's, and nothing in it would reach the source.
fn captcha_host(url: &str) -> bool {
    let host = url
        .split_once("://")
        .map_or("", |(_, rest)| rest)
        .split(['/', '?', '#'])
        .next()
        .unwrap_or_default()
        .rsplit('@')
        .next()
        .unwrap_or_default()
        .split(':')
        .next()
        .unwrap_or_default()
        .to_ascii_lowercase();
    CAPTCHA_HOSTS
        .iter()
        .any(|known| host == *known || host.ends_with(&format!(".{known}")))
}

fn load(vm: &mut Vm, args: &[JValue], data: bool) -> R {
    let web = args[0];
    if !field(vm, web, 5).is_zero() {
        return Err(err(vm, "Browser has already been destroyed"));
    }
    let html = data.then(|| text(vm, args[2]));
    let bridges = match vm.payload_of(field(vm, web, 3)) {
        Some(Native::Map(values)) => values
            .into_iter()
            .map(|(name, _)| text(vm, name))
            .collect::<Vec<_>>(),
        _ => vec![],
    };
    let url = text(vm, args[1]);
    let check = hidden_captcha(&url, html.as_deref(), &bridges);
    if check && captcha_host(&url) {
        return Err(err(vm, HIDDEN_CAPTCHA));
    }
    let headers = if !data && args.len() > 2 {
        match vm.payload_of(args[2]) {
            Some(Native::Map(values)) => values
                .into_iter()
                .map(|(k, v)| (text(vm, k), text(vm, v)))
                .collect::<Vec<_>>(),
            _ => vec![],
        }
    } else {
        vec![]
    };
    let settings = field(vm, web, 4);
    let loaded = host(
        vm,
        json!({"op":"load", "id":field(vm,web,0).as_int(), "url":url, "html":html, "headers":headers, "userAgent":text(vm,field(vm,web,2)), "bridges":bridges,"javaScriptEnabled":!field(vm,settings,2).is_zero(),"domStorageEnabled":!field(vm,settings,3).is_zero(),"blockImages":!field(vm,settings,4).is_zero(),"check":check}),
    );
    if check && loaded.is_err() {
        // The host could not put the check on screen (no one to see it).
        return Err(err(vm, HIDDEN_CAPTCHA));
    }
    loaded?;
    set(vm, web, 6, JValue::Int(1));
    if check {
        set(vm, web, 7, JValue::Int(1));
        let state = root(vm)?;
        if long(field(vm, state, 7)) == 0 {
            set(vm, state, 7, JValue::Long(now()));
        }
    }
    Ok(JValue::Null)
}
fn long(value: JValue) -> i64 {
    match value {
        JValue::Long(value) => value,
        _ => 0,
    }
}
/// The clock deadlines run on. It stops while a site check is on screen, so
/// the person's time on the check does not count against the op's limits
/// (at most `CHECK_PAUSE_LIMIT` in all); delays still run on real time.
fn deadline_now(vm: &Vm, state: JValue) -> i64 {
    let now = now();
    let since = long(field(vm, state, 7));
    let open = if since > 0 {
        now.saturating_sub(since)
    } else {
        0
    };
    now - long(field(vm, state, 6))
        .saturating_add(open)
        .clamp(0, CHECK_PAUSE_LIMIT)
}
/// A check page went away: its time on screen joins the paused total once
/// no other check is open.
fn end_check(vm: &mut Vm, web: JValue) -> Result<(), NatErr> {
    if field(vm, web, 7).is_zero() {
        return Ok(());
    }
    set(vm, web, 7, JValue::Int(0));
    let state = root(vm)?;
    let open = list(vm, field(vm, state, 0))
        .into_iter()
        .any(|other| !field(vm, other, 7).is_zero() && field(vm, other, 5).is_zero());
    let since = long(field(vm, state, 7));
    if !open && since > 0 {
        let paused = long(field(vm, state, 6)).saturating_add(now().saturating_sub(since));
        set(vm, state, 6, JValue::Long(paused.min(CHECK_PAUSE_LIMIT)));
        set(vm, state, 7, JValue::Long(0));
    }
    Ok(())
}
fn web_eval(vm: &mut Vm, args: &[JValue]) -> R {
    let result = host(
        vm,
        json!({"op":"evaluate", "id":field(vm,args[0],0).as_int(), "script":text(vm,args[1]), "start":!field(vm,args[0],8).is_zero()}),
    )?;
    if args.len() > 2 && !args[2].is_null() {
        let value = vm.alloc_string(result["value"].as_str().unwrap_or("null"));
        invoke(
            vm,
            args[2],
            "onReceiveValue",
            "(Ljava/lang/Object;)V",
            vec![value],
        )?;
    }
    Ok(JValue::Null)
}
fn web_destroy(vm: &mut Vm, args: &[JValue]) -> R {
    if field(vm, args[0], 5).is_zero() {
        set(vm, args[0], 5, JValue::Int(1));
        end_check(vm, args[0])?;
        if !field(vm, args[0], 6).is_zero() {
            host(vm, json!({"op":"close","id":field(vm,args[0],0).as_int()}))?;
        }
    }
    Ok(JValue::Null)
}
fn web_stop(vm: &mut Vm, args: &[JValue]) -> R {
    if !field(vm, args[0], 6).is_zero() {
        host(vm, json!({"op":"stop","id":field(vm,args[0],0).as_int()}))?;
    }
    Ok(JValue::Null)
}

fn deferred_new(vm: &mut Vm, _: &[JValue]) -> R {
    let value = vm
        .alloc_native(
            DEFERRED,
            Native::Deferred {
                value: JValue::Null,
                error: JValue::Null,
            },
        )
        .map_err(NatErr::Fatal)?;
    set(vm, value, 0, JValue::Int(0));
    Ok(value)
}
fn deferred_completed(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(field(vm, args[0], 0))
}
fn complete(vm: &mut Vm, args: &[JValue], failed: bool) -> R {
    if !field(vm, args[0], 0).is_zero() {
        return Ok(JValue::Int(0));
    }
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::Deferred {
        value: if failed { JValue::Null } else { args[1] },
        error: if failed { args[1] } else { JValue::Null },
    });
    set(vm, args[0], 0, JValue::Int(1));
    Ok(JValue::Int(1))
}
fn deferred_complete(vm: &mut Vm, args: &[JValue]) -> R {
    complete(vm, args, false)
}
fn deferred_fail(vm: &mut Vm, args: &[JValue]) -> R {
    complete(vm, args, true)
}
/// `withTimeoutOrNull`: `withTimeout` whose own expiry returns null. An
/// outer timeout that has also passed still propagates, as in kotlinx.
fn with_timeout_or_null(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].as_long() <= 0 {
        return Ok(JValue::Null);
    }
    let state = root(vm)?;
    let outer = field(vm, state, 2).as_long();
    match timed_block(vm, args, true) {
        Err(NatErr::Throw(error)) if deadline_now(vm, state) < outer && is_timeout(vm, error)? => {
            Ok(JValue::Null)
        }
        other => other,
    }
}
/// The caller's continuation, wrapped for a timed block that suspends: once
/// the block finishes later, the caller resumes under its own deadline, not
/// the block's, and `withTimeoutOrNull` turns its own expiry into null there
/// as it does for a block that finishes at once.
/// Fields: caller, the caller's deadline, whether expiry becomes null.
fn timeout_completion_resume(vm: &mut Vm, args: &[JValue]) -> R {
    let fields = vm.arena.objects[args[0].as_obj() as usize].fields.clone();
    let (caller, outer, or_null) = (fields[0], fields[1], !fields[2].is_zero());
    let mut result = args[1];
    let state = root(vm)?;
    if let Some(Native::ResultFailure(JValue::Obj(error))) = vm.payload_of(result) {
        if or_null && deadline_now(vm, state) < outer.as_long() && is_timeout(vm, error)? {
            result = JValue::Null;
        }
    }
    let previous = field(vm, state, 2);
    set(vm, state, 2, outer);
    let resumed = super::continuation_compat::resume_value(vm, caller, result);
    set(vm, state, 2, previous);
    resumed
}
fn timeout_completion_context(vm: &mut Vm, args: &[JValue]) -> R {
    let caller = field(vm, args[0], 0);
    invoke(
        vm,
        caller,
        "getContext",
        "()Lkotlin/coroutines/CoroutineContext;",
        vec![],
    )
}
fn is_timeout(vm: &mut Vm, error: u32) -> Result<bool, NatErr> {
    let timeout = vm
        .ensure_class_by_desc("Lkotlinx/coroutines/TimeoutCancellationException;")
        .map_err(NatErr::Fatal)?;
    let class = vm.arena.objects[error as usize].class;
    vm.is_assignable(class, timeout).map_err(NatErr::Fatal)
}
fn with_timeout(vm: &mut Vm, args: &[JValue]) -> R {
    timed_block(vm, args, false)
}
fn timed_block(vm: &mut Vm, args: &[JValue], or_null: bool) -> R {
    let state = root(vm)?;
    let previous = field(vm, state, 2);
    let raw = args[0].as_long();
    if raw <= 0 {
        return Err(NatErr::Throw(vm.throwable_of(
            "Lkotlinx/coroutines/TimeoutCancellationException;",
            "Coroutine timed out",
        )));
    }
    // The pinned Kotlin host represents Duration values as milliseconds.
    let millis = raw.clamp(0, 120_000);
    let deadline = previous
        .as_long()
        .min(deadline_now(vm, state).saturating_add(millis));
    set(vm, state, 2, JValue::Long(deadline));
    let completion = if args[2].is_null_ref() {
        JValue::Null
    } else {
        let completion = vm
            .alloc_native(TIMEOUT_COMPLETION, Native::Opaque)
            .map_err(NatErr::Fatal)?;
        vm.arena.objects[completion.as_obj() as usize].fields =
            vec![args[2], previous, JValue::Int(i32::from(or_null))];
        completion
    };
    let result = invoke(
        vm,
        args[1],
        "invoke",
        "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
        vec![JValue::Null, completion],
    );
    set(vm, state, 2, previous);
    result
}
fn with_context(vm: &mut Vm, args: &[JValue]) -> R {
    let state = root(vm)?;
    let previous = field(vm, state, 3);
    let context = super::coroutine_compat::merged_current(vm, args[0])?;
    let main = if context.is_null() {
        false
    } else {
        super::coroutine_compat::contains_main(vm, context)?
    };
    let scope = super::coroutine_compat::scope(vm, context)?;
    super::coroutine_compat::ensure_active(vm, scope)?;
    let previous_context = super::coroutine_compat::enter(vm, context)?;
    set(vm, state, 3, JValue::Int(i32::from(main)));
    let result = invoke(
        vm,
        args[1],
        "invoke",
        "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
        vec![scope, args[2]],
    );
    super::coroutine_compat::restore(vm, previous_context)?;
    set(vm, state, 3, previous);
    result
}
fn main_looper(vm: &mut Vm, _: &[JValue]) -> R {
    let state = root(vm)?;
    Ok(field(vm, state, 4))
}
fn my_looper(vm: &mut Vm, _: &[JValue]) -> R {
    let state = root(vm)?;
    Ok(field(
        vm,
        state,
        if field(vm, state, 3).is_zero() { 5 } else { 4 },
    ))
}
fn post_delayed(vm: &mut Vm, args: &[JValue]) -> R {
    let state = root(vm)?;
    let record = vm
        .alloc_native(ROOT, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    set(vm, record, 0, args[1]);
    set(
        vm,
        record,
        1,
        JValue::Long(
            now().saturating_add(
                args.get(2)
                    .copied()
                    .unwrap_or(JValue::Long(0))
                    .as_long()
                    .max(1),
            ),
        ),
    );
    append(vm, field(vm, state, 1), record)?;
    Ok(JValue::Int(1))
}
fn run_due(vm: &mut Vm) -> Result<(), NatErr> {
    let state = root(vm)?;
    let queue = field(vm, state, 1);
    let (due, rest): (Vec<_>, Vec<_>) = list(vm, queue)
        .into_iter()
        .partition(|v| field(vm, *v, 1).as_long() <= now());
    vm.arena.objects[queue.as_obj() as usize].native = Some(Native::List(rest));
    for record in due {
        invoke(vm, field(vm, record, 0), "run", "()V", vec![])?;
    }
    Ok(())
}
fn deferred_await(vm: &mut Vm, args: &[JValue]) -> R {
    if super::coroutine_compat::is_app_task(vm, args[0]) {
        return super::coroutine_compat::await_task(vm, args);
    }
    if args.get(1).is_some_and(|value| !value.is_null_ref())
        && field(vm, args[0], 0).is_zero()
        && super::coroutine_event_compat::driving(vm)?
    {
        return super::coroutine_compat::await_task(vm, args);
    }
    let state = root(vm)?;
    // Ordinary inline async results have no pending-state field.
    for _ in 0..4096 {
        let pending = vm.arena.objects[args[0].as_obj() as usize]
            .fields
            .first()
            .copied()
            == Some(JValue::Int(0));
        if !pending {
            break;
        }
        if deadline_now(vm, state) >= field(vm, state, 2).as_long() {
            return Err(NatErr::Throw(vm.throwable_of(
                "Lkotlinx/coroutines/TimeoutCancellationException;",
                "Browser timed out",
            )));
        }
        run_due(vm)?;
        let webs = list(vm, field(vm, state, 0));
        let active: Vec<_> = webs
            .into_iter()
            .filter(|w| field(vm, *w, 5).is_zero() && !field(vm, *w, 6).is_zero())
            .collect();
        if active.is_empty() && list(vm, field(vm, state, 1)).is_empty() {
            return Err(err(vm, "Deferred has no event source"));
        }
        for web in active {
            let event = host(vm, json!({"op":"next","id":field(vm,web,0).as_int()}))?;
            dispatch(vm, web, &event)?;
        }
    }
    if field(vm, args[0], 0) == JValue::Int(0) {
        return Err(err(vm, "Browser event limit exceeded"));
    }
    match vm.payload_of(args[0]) {
        Some(Native::Deferred { value, error }) if error.is_null() => Ok(value),
        Some(Native::Deferred { error, .. }) => Err(NatErr::Throw(error.as_obj())),
        _ => Err(err(vm, "Invalid deferred result")),
    }
}
/// `Job.join()` on a deferred: waits as `await` does, but a deferred that
/// failed completes the join normally; kotlinx's join does not rethrow it.
fn deferred_join(vm: &mut Vm, args: &[JValue]) -> R {
    // Launched and async tasks are joined by the coroutine scheduler.
    if super::coroutine_compat::is_app_task(vm, args[0]) {
        return super::coroutine_compat::join(vm, args);
    }
    // A driven coroutine suspends until the deferred completes. The join
    // must hand back the suspension itself, not Unit, or the caller runs on
    // while its continuation is still queued.
    if args.get(1).is_some_and(|value| !value.is_null_ref())
        && field(vm, args[0], 0).is_zero()
        && super::coroutine_event_compat::driving(vm)?
    {
        return super::coroutine_event_compat::schedule(
            vm,
            args[1],
            super::coroutine_event_compat::JOIN,
            args[0],
            0,
        );
    }
    match deferred_await(vm, args) {
        Ok(_) => super::coroutine_compat::unit(vm),
        Err(NatErr::Throw(thrown))
            if matches!(vm.payload_of(args[0]),
                Some(Native::Deferred { error, .. }) if !error.is_null() && error.as_obj() == thrown) =>
        {
            super::coroutine_compat::unit(vm)
        }
        Err(other) => Err(other),
    }
}
pub(super) fn check_deadline(vm: &mut Vm) -> Result<(), NatErr> {
    // Browser-free unit VMs also use coroutine natives.
    let descriptor = vm.intern(ROOT);
    let Some(&owner) = vm.class_by_desc.get(&descriptor) else {
        return Ok(());
    };
    if vm.classes[owner as usize].statics.is_empty() {
        return Ok(());
    }
    let state = root(vm)?;
    if deadline_now(vm, state) >= field(vm, state, 2).as_long() {
        return Err(NatErr::Throw(vm.throwable_of(
            "Lkotlinx/coroutines/TimeoutCancellationException;",
            "Coroutine timed out",
        )));
    }
    Ok(())
}
// Suspensions must retain timeout/dispatcher state after withTimeout/withContext
// restore their caller's state. Browser-free VMs deliberately have no such root.
pub(super) fn coroutine_event_state(vm: &mut Vm) -> Result<(JValue, JValue), NatErr> {
    let descriptor = vm.intern(ROOT);
    if !vm
        .class_by_desc
        .get(&descriptor)
        .is_some_and(|id| !vm.classes[*id as usize].statics.is_empty())
    {
        return Ok((JValue::Long(i64::MAX), JValue::Int(0)));
    }
    let state = root(vm)?;
    Ok((field(vm, state, 2), field(vm, state, 3)))
}
pub(super) fn poll_coroutine_events(vm: &mut Vm) -> Result<bool, NatErr> {
    let descriptor = vm.intern(ROOT);
    if !vm
        .class_by_desc
        .get(&descriptor)
        .is_some_and(|id| !vm.classes[*id as usize].statics.is_empty())
    {
        return Ok(false);
    }
    let state = root(vm)?;
    check_deadline(vm)?;
    let had_handlers = !list(vm, field(vm, state, 1)).is_empty();
    run_due(vm)?;
    let active: Vec<_> = list(vm, field(vm, state, 0))
        .into_iter()
        .filter(|web| field(vm, *web, 5).is_zero() && !field(vm, *web, 6).is_zero())
        .collect();
    let had_webs = !active.is_empty();
    for web in active {
        let event = host(vm, json!({"op":"next","id":field(vm,web,0).as_int()}))?;
        dispatch(vm, web, &event)?;
    }
    Ok(had_handlers || had_webs)
}
pub(super) fn replace_coroutine_event_state(
    vm: &mut Vm,
    values: (JValue, JValue),
) -> Result<(JValue, JValue), NatErr> {
    let previous = coroutine_event_state(vm)?;
    let descriptor = vm.intern(ROOT);
    if vm
        .class_by_desc
        .get(&descriptor)
        .is_some_and(|id| !vm.classes[*id as usize].statics.is_empty())
    {
        let state = root(vm)?;
        set(vm, state, 2, values.0);
        set(vm, state, 3, values.1);
    }
    Ok(previous)
}
fn dispatch(vm: &mut Vm, web: JValue, event: &Value) -> Result<(), NatErr> {
    let url = vm.alloc_string(event["url"].as_str().unwrap_or_default());
    let client = field(vm, web, 1);
    match event["type"].as_str().unwrap_or("idle") {
        "started" if !client.is_null() => {
            // What it evaluates now runs before the page's own scripts.
            set(vm, web, 8, JValue::Int(1));
            let heard = invoke(
                vm,
                client,
                "onPageStarted",
                "(Landroid/webkit/WebView;Ljava/lang/String;Landroid/graphics/Bitmap;)V",
                vec![web, url, JValue::Null],
            );
            set(vm, web, 8, JValue::Int(0));
            heard?;
        }
        "finished" if !client.is_null() => {
            invoke(
                vm,
                client,
                "onPageFinished",
                "(Landroid/webkit/WebView;Ljava/lang/String;)V",
                vec![web, url],
            )?;
        }
        "message" => {
            let name = vm.alloc_string(event["name"].as_str().unwrap_or_default());
            let receiver = invoke(
                vm,
                field(vm, web, 3),
                "get",
                "(Ljava/lang/Object;)Ljava/lang/Object;",
                vec![name],
            )?;
            if !receiver.is_null() {
                let message = vm.alloc_string(event["message"].as_str().unwrap_or_default());
                let method = if event["method"].as_str() == Some("postMessage") {
                    "postMessage"
                } else {
                    "post"
                };
                invoke(vm, receiver, method, "(Ljava/lang/String;)V", vec![message])?;
            }
        }
        "request" => intercept(vm, web, event)?,
        "error" => return Err(err(vm, "Website navigation or JavaScript failed")),
        // The person closed the check page (only a check page can be closed).
        "cancelled" => {
            end_check(vm, web)?;
            return Err(err(vm, CHECK_CLOSED));
        }
        "idle" => {}
        _ => return Err(err(vm, "Unsupported browser event")),
    }
    Ok(())
}
fn metrics(vm: &mut Vm, _: &[JValue]) -> R {
    let cid = vm
        .ensure_class_by_desc("Landroid/util/DisplayMetrics;")
        .map_err(NatErr::Fatal)?;
    let id = vm.alloc_instance(cid).map_err(NatErr::Fatal)?;
    // Logical CSS viewport; WebKit supplies actual display dimensions in JS.
    vm.instance_field_set(id, "widthPixels", JValue::Int(390));
    vm.instance_field_set(id, "heightPixels", JValue::Int(844));
    vm.instance_field_set(id, "density", JValue::Float(1.0));
    Ok(JValue::Obj(id))
}

macro_rules! n {
    ($c:expr,$name:expr,$sig:expr,$instance:expr,$f:ident) => {
        NativeEntry {
            class: $c,
            name: $name,
            sig: $sig,
            instance: $instance,
            f: $f,
        }
    };
}
pub fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for entry in [
        n!(ROOT,"unused","()V",false,noop),
        n!("Landroid/net/Uri;","toString","()Ljava/lang/String;",true,uri_string),
        n!("Landroid/os/Looper;","getMainLooper","()Landroid/os/Looper;",false,main_looper),
        n!("Landroid/os/Looper;","myLooper","()Landroid/os/Looper;",false,my_looper),
        n!("Lkotlinx/coroutines/BuildersKt;","withContext","(Lkotlin/coroutines/CoroutineContext;Lkotlin/jvm/functions/Function2;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",false,with_context),
        n!("Ljava/lang/Runnable;","run","()V",true,abstract_property),
        n!("Landroid/webkit/ValueCallback;","onReceiveValue","(Ljava/lang/Object;)V",true,abstract_property),
        n!("Landroid/webkit/WebResourceRequest;","getUrl","()Landroid/net/Uri;",true,resource_url),
        n!("Landroid/webkit/WebResourceRequest;","getMethod","()Ljava/lang/String;",true,resource_method),
        n!("Landroid/webkit/WebResourceRequest;","getRequestHeaders","()Ljava/util/Map;",true,resource_headers),
        n!("Landroid/webkit/WebResourceRequest;","isForMainFrame","()Z",true,resource_main),
        n!("Landroid/webkit/WebResourceResponse;","<init>","(Ljava/lang/String;Ljava/lang/String;Ljava/io/InputStream;)V",true,resource_response),
        n!("Landroid/webkit/WebResourceResponse;","<init>","(Ljava/lang/String;Ljava/lang/String;ILjava/lang/String;Ljava/util/Map;Ljava/io/InputStream;)V",true,resource_response),
        n!("Landroid/webkit/WebResourceResponse;","getStatusCode","()I",true,resource_status),
        n!("Lkotlin/time/DurationKt;","toDuration","(ILkotlin/time/DurationUnit;)J",false,duration_int),
        n!("Lkotlin/time/DurationKt;","toDuration","(JLkotlin/time/DurationUnit;)J",false,duration_long),
        n!("Lkotlinx/coroutines/TimeoutCancellationException;","unused","()V",false,noop),
        n!("Ljava/util/concurrent/CopyOnWriteArraySet;","<init>","()V",true,set_init),
        n!("Landroid/os/Build;","unused","()V",false,noop),
        n!("Lkotlin/properties/ReadWriteProperty;","getValue","(Ljava/lang/Object;Lkotlin/reflect/KProperty;)Ljava/lang/Object;",true,abstract_property),
        n!("Lkotlin/properties/ReadWriteProperty;","setValue","(Ljava/lang/Object;Lkotlin/reflect/KProperty;Ljava/lang/Object;)V",true,abstract_property),
        n!("Landroid/util/DisplayMetrics;","<init>","()V",true,noop),
        n!("Landroid/content/res/Resources;","getDisplayMetrics","()Landroid/util/DisplayMetrics;",true,metrics),
        n!(WEB,"<init>","(Landroid/content/Context;)V",true,web_init),
        n!(WEB,"setWebViewClient","(Landroid/webkit/WebViewClient;)V",true,web_client),
        n!(WEB,"getSettings","()Landroid/webkit/WebSettings;",true,web_settings),
        n!(WEB,"loadUrl","(Ljava/lang/String;)V",true,web_load),
        n!(WEB,"loadUrl","(Ljava/lang/String;Ljava/util/Map;)V",true,web_load),
        n!(WEB,"loadDataWithBaseURL","(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V",true,web_data),
        n!(WEB,"evaluateJavascript","(Ljava/lang/String;Landroid/webkit/ValueCallback;)V",true,web_eval),
        n!(WEB,"addJavascriptInterface","(Ljava/lang/Object;Ljava/lang/String;)V",true,web_bridge),
        n!(WEB,"destroy","()V",true,web_destroy),
        n!(WEB,"stopLoading","()V",true,web_stop),
        n!("Landroid/webkit/WebSettings;","setUserAgentString","(Ljava/lang/String;)V",true,user_agent_set),
        n!("Landroid/webkit/WebSettings;","setSupportMultipleWindows","(Z)V",true,multiple_windows),
        // WebKit's navigation delegate already refuses script-opened windows.
        n!("Landroid/webkit/WebSettings;","setJavaScriptCanOpenWindowsAutomatically","(Z)V",true,noop),
        n!(WEB,"postVisualStateCallback","(JLandroid/webkit/WebView$VisualStateCallback;)V",true,visual_state),
        n!("Landroid/webkit/WebView$VisualStateCallback;","<init>","()V",true,noop),
        n!("Landroid/webkit/WebResourceError;","getDescription","()Ljava/lang/CharSequence;",true,resource_error_description),
        n!("Landroid/webkit/WebSettings;","setMixedContentMode","(I)V",true,mixed_content),
        n!("Landroid/webkit/WebSettings;","setJavaScriptEnabled","(Z)V",true,javascript_enabled),
        n!("Landroid/webkit/WebSettings;","setDomStorageEnabled","(Z)V",true,storage_enabled),
        n!("Landroid/webkit/WebSettings;","setBlockNetworkImage","(Z)V",true,images_blocked),
        n!("Landroid/webkit/WebSettings;","getUserAgentString","()Ljava/lang/String;",true,user_agent_get),
        n!("Landroid/os/Handler;","post","(Ljava/lang/Runnable;)Z",true,post_delayed),
        n!("Landroid/os/Handler;","postDelayed","(Ljava/lang/Runnable;J)Z",true,post_delayed),
        n!("Lkotlinx/coroutines/CompletableDeferredKt;","CompletableDeferred$default","(Lkotlinx/coroutines/Job;ILjava/lang/Object;)Lkotlinx/coroutines/CompletableDeferred;",false,deferred_new),
        n!(DEFERRED,"complete","(Ljava/lang/Object;)Z",true,deferred_complete),
        n!(DEFERRED,"completeExceptionally","(Ljava/lang/Throwable;)Z",true,deferred_fail),
        n!(DEFERRED,"isCompleted","()Z",true,deferred_completed),
        n!(DEFERRED,"await","(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",true,deferred_await),
        n!("Lkotlinx/coroutines/Deferred;","await","(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",true,deferred_await),
        n!(DEFERRED,"join","(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",true,deferred_join),
        n!("Lkotlinx/coroutines/Deferred;","join","(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",true,deferred_join),
        n!("Lkotlinx/coroutines/TimeoutKt;","withTimeout-KLykuaI","(JLkotlin/jvm/functions/Function2;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",false,with_timeout),
        n!("Lkotlinx/coroutines/TimeoutKt;","withTimeout","(JLkotlin/jvm/functions/Function2;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",false,with_timeout),
        n!("Lkotlinx/coroutines/TimeoutKt;","withTimeoutOrNull-KLykuaI","(JLkotlin/jvm/functions/Function2;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",false,with_timeout_or_null),
        n!("Lkotlinx/coroutines/TimeoutKt;","withTimeoutOrNull","(JLkotlin/jvm/functions/Function2;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",false,with_timeout_or_null),
        n!(TIMEOUT_COMPLETION,"resumeWith","(Ljava/lang/Object;)V",true,timeout_completion_resume),
        n!(TIMEOUT_COMPLETION,"getContext","()Lkotlin/coroutines/CoroutineContext;",true,timeout_completion_context),
    ] { vm.register_native(entry)?; }
    for name in ["v", "d", "i", "w", "e"] {
        vm.register_native(NativeEntry {
            class: "Landroid/util/Log;",
            name,
            sig: "(Ljava/lang/String;Ljava/lang/String;)I",
            instance: false,
            f: log_suppressed,
        })?;
        vm.register_native(NativeEntry {
            class: "Landroid/util/Log;",
            name,
            sig: "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/Throwable;)I",
            instance: false,
            f: log_suppressed,
        })?;
    }
    let view = vm.ensure_class_by_desc("Landroid/view/ViewGroup;")?;
    let web = vm.ensure_class_by_desc(WEB)?;
    vm.classes[web as usize].superclass = Some(view);
    let set = vm.ensure_class_by_desc("Ljava/util/concurrent/CopyOnWriteArraySet;")?;
    let parent = vm.ensure_class_by_desc("Ljava/util/HashSet;")?;
    vm.classes[set as usize].superclass = Some(parent);
    let continuation = vm.ensure_class_by_desc("Lkotlin/coroutines/Continuation;")?;
    let suspend = vm.ensure_class_by_desc("Lkotlin/coroutines/jvm/internal/SuspendLambda;")?;
    vm.classes[suspend as usize].interfaces.push(continuation);
    let completion = vm.ensure_class_by_desc(TIMEOUT_COMPLETION)?;
    vm.classes[completion as usize]
        .interfaces
        .push(continuation);
    let timeout = vm.ensure_class_by_desc("Lkotlinx/coroutines/TimeoutCancellationException;")?;
    vm.classes[timeout as usize].superclass =
        Some(vm.ensure_class_by_desc("Ljava/lang/Exception;")?);
    for (ordinal, name) in [
        "NANOSECONDS",
        "MICROSECONDS",
        "MILLISECONDS",
        "SECONDS",
        "MINUTES",
        "HOURS",
        "DAYS",
    ]
    .into_iter()
    .enumerate()
    {
        let value = vm.alloc_native(
            "Lkotlin/time/DurationUnit;",
            Native::Enum {
                name: name.into(),
                ordinal: ordinal as i32,
            },
        )?;
        let field = dexvm::vm::FieldRef {
            class_desc: vm.intern("Lkotlin/time/DurationUnit;"),
            name: vm.intern(name),
            ty: vm.intern("Lkotlin/time/DurationUnit;"),
        };
        vm.static_field_put(field, value)?;
    }
    let build = vm.ensure_class_by_desc("Landroid/os/Build;")?;
    for (name, value) in [
        ("MANUFACTURER", "Apple"),
        ("MODEL", "iPhone"),
        ("ID", "AnimeCompanion"),
    ] {
        let value = vm.alloc_string(value);
        let key = (vm.intern(name), vm.intern("Ljava/lang/String;"));
        let class = &mut vm.classes[build as usize];
        let offset = class.statics.len() as u32;
        class.static_fields.insert(key, (build, offset));
        class.statics.push(value);
        class.statics_lazy.push(None);
    }
    let metrics = vm.ensure_class_by_desc("Landroid/util/DisplayMetrics;")?;
    for (name, ty) in [
        ("widthPixels", "I"),
        ("heightPixels", "I"),
        ("density", "F"),
    ] {
        let name = vm.intern(name);
        let ty = vm.intern(ty);
        let class = &mut vm.classes[metrics as usize];
        let offset = class.instance_fields.len() as u32;
        class.instance_fields.push((name, ty, 1));
        class.field_offsets.insert((name, ty), offset);
    }
    let webs = vm.alloc_native("Ljava/util/ArrayList;", Native::List(vec![]))?;
    let queue = vm.alloc_native("Ljava/util/ArrayList;", Native::List(vec![]))?;
    let main = vm.alloc_native("Landroid/os/Looper;", Native::Opaque)?;
    let worker = vm.alloc_native("Landroid/os/Looper;", Native::Opaque)?;
    let state = vm.alloc_native(ROOT, Native::Opaque)?;
    vm.arena.objects[state.as_obj() as usize].fields = vec![
        webs,
        queue,
        JValue::Long(now() + OPERATION_LIMIT),
        JValue::Int(0),
        main,
        worker,
        // Time spent on site checks so far, and when the open one appeared.
        JValue::Long(0),
        JValue::Long(0),
    ];
    let cid = vm.ensure_class_by_desc(ROOT)?;
    vm.classes[cid as usize].statics.push(state);
    vm.classes[cid as usize].statics_lazy.push(None);
    Ok(())
}
/// The next operation of a kept session (`session_cache`). Its host browser
/// and time limit are new: pages an earlier operation opened are closed
/// there, and so are the callbacks it posted, as when Android destroys them.
pub(crate) fn begin_call(vm: &mut Vm) -> Result<(), NatErr> {
    let state = root(vm)?;
    for web in list(vm, field(vm, state, 0)) {
        set(vm, web, 5, JValue::Int(1));
        set(vm, web, 7, JValue::Int(0));
    }
    for index in [0, 1] {
        let collection = field(vm, state, index);
        vm.arena.objects[collection.as_obj() as usize].native = Some(Native::List(vec![]));
    }
    set(vm, state, 2, JValue::Long(now() + OPERATION_LIMIT));
    set(vm, state, 6, JValue::Long(0));
    set(vm, state, 7, JValue::Long(0));
    Ok(())
}
fn abstract_property(vm: &mut Vm, _: &[JValue]) -> R {
    Err(err(vm, "Abstract delegated property"))
}

#[cfg(test)]
mod tests {
    use super::*;
    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        super::super::coroutine_compat::install(&mut vm).unwrap();
        vm
    }
    fn throws(vm: &mut Vm, _: &[JValue]) -> R {
        Err(err(vm, "Owned callback failure"))
    }
    fn exceeds_budget(_: &mut Vm, _: &[JValue]) -> R {
        Err(NatErr::Fatal(JvmError::BudgetExceeded))
    }
    #[test]
    fn callbacks_keep_throwable_failures_catchable_and_vm_limits_fatal() {
        for (f, throwable) in [
            (throws as dexvm::vm::NativeFn, true),
            (exceeds_budget as dexvm::vm::NativeFn, false),
        ] {
            let mut vm = vm();
            vm.register_native(NativeEntry {
                class: "Lcom/example/Callback;",
                name: "invoke",
                sig: "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
                instance: true,
                f,
            })
            .unwrap();
            let callback = vm
                .alloc_native("Lcom/example/Callback;", Native::Opaque)
                .unwrap();
            let context = vm
                .alloc_native(
                    "Lkotlinx/coroutines/MainCoroutineDispatcher;",
                    Native::Opaque,
                )
                .unwrap();
            let result = with_context(&mut vm, &[context, callback, JValue::Null]);
            if throwable {
                assert!(matches!(result, Err(NatErr::Throw(_))));
            } else {
                assert!(matches!(
                    result,
                    Err(NatErr::Fatal(JvmError::BudgetExceeded))
                ));
            }
            assert_ne!(
                main_looper(&mut vm, &[]).unwrap(),
                my_looper(&mut vm, &[]).unwrap()
            );
        }
    }
    #[test]
    fn completed_null_is_distinct_from_a_pending_deferred_and_first_result_wins() {
        let mut vm = vm();
        let deferred = deferred_new(&mut vm, &[]).unwrap();
        assert_eq!(
            deferred_completed(&mut vm, &[deferred]).unwrap(),
            JValue::Int(0)
        );
        assert_eq!(
            deferred_complete(&mut vm, &[deferred, JValue::Null]).unwrap(),
            JValue::Int(1)
        );
        let failure = vm.alloc_string("late failure");
        assert_eq!(
            deferred_fail(&mut vm, &[deferred, failure]).unwrap(),
            JValue::Int(0)
        );
        assert_eq!(
            deferred_await(&mut vm, &[deferred, JValue::Null]).unwrap(),
            JValue::Null
        );
    }
    #[test]
    fn duration_units_do_not_turn_millisecond_polls_into_seconds() {
        let mut vm = vm();
        for (name, expected) in [
            ("MILLISECONDS", 500),
            ("SECONDS", 500_000),
            ("MINUTES", 30_000_000),
        ] {
            let field = dexvm::vm::FieldRef {
                class_desc: vm.intern("Lkotlin/time/DurationUnit;"),
                name: vm.intern(name),
                ty: vm.intern("Lkotlin/time/DurationUnit;"),
            };
            let unit = vm.static_field_get(field).unwrap();
            assert_eq!(
                duration_int(&mut vm, &[JValue::Int(500), unit]).unwrap(),
                JValue::Long(expected)
            );
        }
    }

    /// A kept source starts each call with no browsers: earlier ones are
    /// destroyed (their ids may not reach the host's new sessions), so ids
    /// restart at 1 and old queued callbacks and site-check time are dropped.
    #[test]
    fn a_new_call_starts_without_the_last_calls_browsers() {
        let mut vm = vm();
        let web = |vm: &mut Vm| {
            let web = vm
                .alloc_native("Landroid/webkit/WebView;", Native::Opaque)
                .unwrap();
            web_init(vm, &[web, JValue::Null]).map(|_| web)
        };
        let mut old = Vec::new();
        for _ in 0..8 {
            old.push(web(&mut vm).unwrap());
        }
        assert!(web(&mut vm).is_err());
        let state = root(&mut vm).unwrap();
        set(&mut vm, state, 7, JValue::Long(now() - 30_000));
        set(&mut vm, old[0], 7, JValue::Int(1));
        begin_call(&mut vm).unwrap();
        for web in &old {
            assert_eq!(field(&vm, *web, 5), JValue::Int(1));
            assert_eq!(field(&vm, *web, 7), JValue::Int(0));
        }
        assert_eq!(field(&vm, state, 7), JValue::Long(0));
        assert!(list(&vm, field(&vm, state, 1)).is_empty());
        let fresh = web(&mut vm).unwrap();
        assert_eq!(field(&vm, fresh, 0), JValue::Int(1));
    }

    /// The person's time on a site check does not count against the op's
    /// deadlines, up to a limit, and a closed check banks its time.
    #[test]
    fn time_on_a_site_check_does_not_count_against_deadlines() {
        let mut vm = vm();
        let state = root(&mut vm).unwrap();
        assert!((deadline_now(&vm, state) - now()).abs() < 1_000);
        // A check that has been open for half a minute holds the clock back.
        set(&mut vm, state, 7, JValue::Long(now() - 30_000));
        let held = now() - deadline_now(&vm, state);
        assert!((29_000..32_000).contains(&held), "{held}");
        // Destroying the check page keeps that time and stops the hold.
        let web = vm.alloc_native(WEB, Native::Opaque).unwrap();
        web_init(&mut vm, &[web, JValue::Null]).unwrap();
        set(&mut vm, web, 7, JValue::Int(1));
        web_destroy(&mut vm, &[web]).unwrap();
        assert_eq!(long(field(&vm, state, 7)), 0);
        let banked = long(field(&vm, state, 6));
        assert!((29_000..32_000).contains(&banked), "{banked}");
        assert!(field(&vm, web, 7).is_zero());
        // However long checks stay open, deadlines move by three minutes at most.
        set(&mut vm, state, 6, JValue::Long(600_000));
        let capped = now() - deadline_now(&vm, state);
        assert!((CHECK_PAUSE_LIMIT - 1_000..CHECK_PAUSE_LIMIT + 1_000).contains(&capped));
        // The closed check reads as the person's own action, not a website check.
        let message = format!("uncaught java.io.IOException: {CHECK_CLOSED}");
        assert_ne!(
            super::super::diagnostics::diagnostic(&message).unwrap()["kind"],
            "websiteVerification"
        );
    }

    /// Captchas stay with the person: a page that would render one for the
    /// source (Comix's and MangaCloud's Turnstile page) is a site check the
    /// host shows; a captcha provider's own address is refused.
    #[test]
    fn hidden_pages_never_render_captcha_widgets() {
        let bridge = ["turnstileBridge".to_string()];
        let turnstile = r#"<div id="challenge"></div><script src="https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit&amp;onload=onTurnstileLoad"></script><script>function done(t){window.turnstileBridge.postMessage('token:'+t)}</script>"#;
        assert!(hidden_captcha(
            "https://comix.example/",
            Some(turnstile),
            &bridge
        ));
        let hcaptcha = ["captcha".to_string()];
        assert!(hidden_captcha(
            "about:blank",
            Some(
                r#"<script src="https://js.hCaptcha.com/1/api.js"></script><script>captcha.done(x)</script>"#
            ),
            &hcaptcha
        ));
        assert!(hidden_captcha(
            "https://site.example/",
            Some(
                r#"<script src="https://www.google.com/recaptcha/api.js"></script><script>Android.token(t)</script>"#
            ),
            &["Android".to_string()]
        ));
        assert!(hidden_captcha(
            "https://challenges.cloudflare.com/cdn-cgi/challenge-platform/h/b/turnstile",
            None,
            &[]
        ));
        assert!(hidden_captcha(
            "https://user@newassets.hcaptcha.com:443/x",
            None,
            &[]
        ));
        // Ordinary pages, sites that merely mention the words, and site pages
        // with a comment-form captcha that the source does not talk to all load.
        assert!(!hidden_captcha("https://comix.example/", None, &bridge));
        assert!(!hidden_captcha(
            "https://comix.example/",
            Some("<script src=\"/dist/main-abc.js\"></script><p>Cloudflare and captcha FAQ</p>"),
            &bridge
        ));
        assert!(!hidden_captcha(
            "https://madara.example/manga/one/",
            Some(
                r#"<form id="comment"><script src="https://www.google.com/recaptcha/api.js"></script></form>"#
            ),
            &["decoder".to_string()]
        ));
        assert!(!hidden_captcha(
            "https://wp.example/",
            Some(
                r#"<script src="https://challenges.cloudflare.com/turnstile/v0/api.js"></script>"#
            ),
            &[]
        ));
        assert!(!hidden_captcha(
            "https://notchallenges.cloudflare.com.example/",
            None,
            &[]
        ));
        assert!(captcha_host("https://challenges.cloudflare.com/x"));
        assert!(!captcha_host("https://comix.example/"));

        // The refusal reads as a website check, so the app offers verification.
        let message = format!("uncaught java.io.IOException: {HIDDEN_CAPTCHA}");
        assert_eq!(
            super::super::diagnostics::diagnostic(&message).unwrap()["kind"],
            "websiteVerification"
        );
    }
}
