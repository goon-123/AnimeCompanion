//! OkHttp hands out one body per response and one source per body, so a
//! source read in steps (`response.body.source().skip(8)`, then
//! `response.body.source().readByteArray(16)`) keeps its place. The
//! interpreter built a fresh object on every call; the first one is now kept
//! in its owner's fields, where the collector traces it.
//!
//! A body also keeps its media type. The interpreter's
//! `ResponseBody.contentType()` always answered null, so an extension that
//! reads JSON errors only when `contentType()?.subtype == "json"` (Comix
//! spotting `captcha_required`) never saw them. A response's body now takes
//! the type its `Content-Type` header names, or the one it was built with
//! (`ResponseBody.create(text, mediaType)`). `Response.newBuilder()` keeps
//! the body, as OkHttp does: it started empty, so an interceptor answering
//! `chain.proceed(request).newBuilder().request(request).build()` handed back
//! an empty response. `MediaType.type()` and `subtype()` leave out
//! parameters (`application/json; charset=utf-8` is subtype `json`) and are
//! lower case.
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::sync::OnceLock;
type R = Result<JValue, NatErr>;
const RESPONSE: &str = "Lokhttp3/Response;";
const BODY: &str = "Lokhttp3/ResponseBody;";
const SOURCE: &str = "Lokio/BufferedSource;";
const BUILDER: &str = "Lokhttp3/Response$Builder;";
const MEDIA: &str = "Lokhttp3/MediaType;";
const COMPANION: &str = "Lokhttp3/ResponseBody$Companion;";
/// Slot 0 of a response holds its body and slot 0 of a body its source;
/// slot 1 of either holds the body's media type.
const MEDIA_SLOT: usize = 1;
static RESPONSE_BODY: OnceLock<NativeFn> = OnceLock::new();
static BODY_SOURCE: OnceLock<NativeFn> = OnceLock::new();
static BODY_CONTENT_TYPE: OnceLock<NativeFn> = OnceLock::new();
static NEW_BUILDER: OnceLock<NativeFn> = OnceLock::new();
static BUILD: OnceLock<NativeFn> = OnceLock::new();
static CREATE_SOURCE: OnceLock<NativeFn> = OnceLock::new();
static CREATE_BYTES: OnceLock<NativeFn> = OnceLock::new();
static CREATE_STRING: OnceLock<NativeFn> = OnceLock::new();
static CREATE_DEFAULT: OnceLock<NativeFn> = OnceLock::new();

fn descriptor(vm: &Vm, value: JValue) -> Option<String> {
    let class = vm.object_class(value)?;
    Some(vm.str_of(vm.classes[class as usize].descriptor).to_owned())
}
/// The object `owner` already handed out, if it is still of that class.
fn kept(vm: &Vm, owner: JValue, class: &str) -> Option<JValue> {
    let value = vm.arena.objects[owner.as_obj() as usize]
        .fields
        .first()
        .copied()?;
    (matches!(value, JValue::Obj(_)) && descriptor(vm, value).as_deref() == Some(class))
        .then_some(value)
}
fn keep_first(
    vm: &mut Vm,
    args: &[JValue],
    expected_owner: &str,
    class: &str,
    slot: &OnceLock<NativeFn>,
) -> R {
    let original = slot
        .get()
        .ok_or_else(|| NatErr::Fatal(JvmError::Resolution(format!("no {class} native"))))?;
    let owner = args[0];
    // Objects of other shapes (a guest subclass with its own fields) are left alone.
    let ours =
        !owner.is_null_ref() && descriptor(vm, owner).as_deref() == Some(expected_owner) && {
            let fields = &vm.arena.objects[owner.as_obj() as usize].fields;
            fields.is_empty() || fields[0].is_null_ref() || kept(vm, owner, class).is_some()
        };
    if !ours {
        return original(vm, args);
    }
    if let Some(value) = kept(vm, owner, class) {
        return Ok(value);
    }
    let value = original(vm, args)?;
    if matches!(value, JValue::Obj(_)) && descriptor(vm, value).as_deref() == Some(class) {
        set_slot(vm, owner, 0, value);
    }
    Ok(value)
}
fn original(slot: &OnceLock<NativeFn>, what: &str) -> Result<NativeFn, NatErr> {
    slot.get()
        .copied()
        .ok_or_else(|| NatErr::Fatal(JvmError::Resolution(format!("no {what} native"))))
}
fn is(vm: &Vm, value: JValue, class: &str) -> bool {
    !value.is_null_ref() && descriptor(vm, value).as_deref() == Some(class)
}
fn slot(vm: &Vm, owner: JValue, index: usize) -> JValue {
    vm.arena.objects[owner.as_obj() as usize]
        .fields
        .get(index)
        .copied()
        .unwrap_or(JValue::Null)
}
fn set_slot(vm: &mut Vm, owner: JValue, index: usize, value: JValue) {
    let fields = &mut vm.arena.objects[owner.as_obj() as usize].fields;
    if fields.len() <= index {
        fields.resize(index + 1, JValue::Null);
    }
    fields[index] = value;
}
/// The media type `owner` (a response or body of ours) was given, if any.
fn kept_media(vm: &Vm, owner: JValue, class: &str) -> Option<JValue> {
    if !is(vm, owner, class) {
        return None;
    }
    let media = slot(vm, owner, MEDIA_SLOT);
    is(vm, media, MEDIA).then_some(media)
}
fn keep_media(vm: &mut Vm, owner: JValue, class: &str, media: JValue) {
    if is(vm, owner, class) && is(vm, media, MEDIA) {
        set_slot(vm, owner, MEDIA_SLOT, media);
    }
}
/// A response's media type: the one its body was built with, else the one
/// its `Content-Type` header names.
fn response_media(vm: &mut Vm, response: JValue) -> R {
    if let Some(media) = kept_media(vm, response, RESPONSE) {
        return Ok(media);
    }
    if !is(vm, response, RESPONSE) {
        return Ok(JValue::Null);
    }
    let header = match vm.arena.objects[response.as_obj() as usize].native.as_ref() {
        Some(Native::Response { headers, .. }) => headers
            .iter()
            .rev()
            .find(|(name, _)| name.eq_ignore_ascii_case("content-type"))
            .map(|(_, value)| value.trim().to_owned()),
        _ => None,
    };
    match header {
        Some(value) if !value.is_empty() => Ok(vm
            .alloc_native(MEDIA, Native::Str(value))
            .map_err(NatErr::Fatal)?),
        _ => Ok(JValue::Null),
    }
}
fn response_body(vm: &mut Vm, args: &[JValue]) -> R {
    let body = keep_first(vm, args, RESPONSE, BODY, &RESPONSE_BODY)?;
    if is(vm, body, BODY) && kept_media(vm, body, BODY).is_none() {
        let media = response_media(vm, args[0])?;
        keep_media(vm, body, BODY, media);
    }
    Ok(body)
}
fn body_content_type(vm: &mut Vm, args: &[JValue]) -> R {
    if let Some(media) = kept_media(vm, args[0], BODY) {
        return Ok(media);
    }
    original(&BODY_CONTENT_TYPE, "ResponseBody.contentType")?(vm, args)
}
/// `ResponseBody.create(content, mediaType…)`: the new body keeps the type.
fn created(vm: &mut Vm, args: &[JValue], slot: &OnceLock<NativeFn>) -> R {
    let body = original(slot, "ResponseBody.create")?(vm, args)?;
    if let Some(&media) = args.get(2) {
        keep_media(vm, body, BODY, media);
    }
    Ok(body)
}
fn create_source(vm: &mut Vm, args: &[JValue]) -> R {
    created(vm, args, &CREATE_SOURCE)
}
fn create_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    created(vm, args, &CREATE_BYTES)
}
fn create_string(vm: &mut Vm, args: &[JValue]) -> R {
    created(vm, args, &CREATE_STRING)
}
fn create_default(vm: &mut Vm, args: &[JValue]) -> R {
    created(vm, args, &CREATE_DEFAULT)
}
/// `Response.newBuilder()` starts from the response's own body (and the
/// responses before it), as OkHttp's does.
fn new_builder(vm: &mut Vm, args: &[JValue]) -> R {
    let builder = original(&NEW_BUILDER, "Response.newBuilder")?(vm, args)?;
    if !is(vm, args[0], RESPONSE) || !is(vm, builder, BUILDER) {
        return Ok(builder);
    }
    let prior = match vm.arena.objects[args[0].as_obj() as usize].native.as_ref() {
        Some(Native::Response { prior, .. }) => *prior,
        _ => JValue::Null,
    };
    let body = response_body(vm, &[args[0]])?;
    if let Some(Native::ResponseBuilder {
        body: kept,
        prior: before,
        ..
    }) = vm.arena.objects[builder.as_obj() as usize].native.as_mut()
    {
        if kept.is_none() && !body.is_null_ref() {
            *kept = Some(body);
        }
        if before.is_none() && !prior.is_null_ref() {
            *before = Some(prior);
        }
    }
    Ok(builder)
}
/// `Response.Builder.build()`: the response keeps its body's media type.
fn build(vm: &mut Vm, args: &[JValue]) -> R {
    let response = original(&BUILD, "Response.Builder.build")?(vm, args)?;
    let body = match vm.arena.objects[args[0].as_obj() as usize].native.as_ref() {
        Some(Native::ResponseBuilder {
            body: Some(body), ..
        }) => *body,
        _ => JValue::Null,
    };
    if let Some(media) = kept_media(vm, body, BODY) {
        keep_media(vm, response, RESPONSE, media);
    }
    Ok(response)
}
/// The type and subtype of a media type, lower case and without parameters.
fn media_parts(vm: &mut Vm, media: JValue) -> Result<(String, String), NatErr> {
    let text = match (!media.is_null_ref())
        .then(|| vm.arena.objects[media.as_obj() as usize].native.as_ref())
        .flatten()
    {
        Some(Native::Str(text)) => text.clone(),
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    let essence = text.split(';').next().unwrap_or_default().trim();
    let (kind, subtype) = essence.split_once('/').unwrap_or((essence, ""));
    Ok((
        kind.trim().to_ascii_lowercase(),
        subtype.trim().to_ascii_lowercase(),
    ))
}
fn media_type(vm: &mut Vm, args: &[JValue]) -> R {
    let (kind, _) = media_parts(vm, args[0])?;
    Ok(vm.alloc_string(&kind))
}
fn media_subtype(vm: &mut Vm, args: &[JValue]) -> R {
    let (_, subtype) = media_parts(vm, args[0])?;
    Ok(vm.alloc_string(&subtype))
}
fn body_source(vm: &mut Vm, args: &[JValue]) -> R {
    keep_first(vm, args, BODY, SOURCE, &BODY_SOURCE)
}

/// `Response.Builder()`: interceptors that answer without the network
/// (keiyoushi's text-to-image pages in Broccoli Soup) build a response from
/// scratch, and the interpreter gave the new builder no state, so its first
/// setter threw NullPointerException.
fn response_builder_new(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.arena.objects[args[0].as_obj() as usize].native =
        Some(dexvm::vm::object::Native::ResponseBuilder {
            code: -1,
            message: String::new(),
            headers: Vec::new(),
            body: None,
            request: None,
            prior: None,
        });
    Ok(JValue::Null)
}
pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class: "Lokhttp3/Response$Builder;",
        name: "<init>",
        sig: "()V",
        instance: true,
        f: response_builder_new,
    })?;
    for (class, name, sig, slot, f) in [
        (
            RESPONSE,
            "body",
            "()Lokhttp3/ResponseBody;",
            &RESPONSE_BODY,
            response_body as NativeFn,
        ),
        (
            BODY,
            "source",
            "()Lokio/BufferedSource;",
            &BODY_SOURCE,
            body_source,
        ),
        (
            BODY,
            "contentType",
            "()Lokhttp3/MediaType;",
            &BODY_CONTENT_TYPE,
            body_content_type,
        ),
        (
            RESPONSE,
            "newBuilder",
            "()Lokhttp3/Response$Builder;",
            &NEW_BUILDER,
            new_builder,
        ),
        (BUILDER, "build", "()Lokhttp3/Response;", &BUILD, build),
        (
            COMPANION,
            "create",
            "(Lokio/BufferedSource;Lokhttp3/MediaType;J)Lokhttp3/ResponseBody;",
            &CREATE_SOURCE,
            create_source,
        ),
        (
            COMPANION,
            "create",
            "([BLokhttp3/MediaType;)Lokhttp3/ResponseBody;",
            &CREATE_BYTES,
            create_bytes,
        ),
        (
            COMPANION,
            "create",
            "(Ljava/lang/String;Lokhttp3/MediaType;)Lokhttp3/ResponseBody;",
            &CREATE_STRING,
            create_string,
        ),
        (
            COMPANION,
            "create$default",
            "(Lokhttp3/ResponseBody$Companion;Lokio/BufferedSource;Lokhttp3/MediaType;JILjava/lang/Object;)Lokhttp3/ResponseBody;",
            &CREATE_DEFAULT,
            create_default,
        ),
    ] {
        let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
        let Some(current) = vm.natives.get(&key).copied() else {
            continue;
        };
        if current as usize != f as usize {
            let _ = slot.set(current);
        }
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            // `create$default` is the static helper for default arguments.
            instance: !name.ends_with("$default"),
            f,
        })?;
    }
    for (name, f) in [("type", media_type as NativeFn), ("subtype", media_subtype)] {
        vm.register_native(NativeEntry {
            class: MEDIA,
            name,
            sig: "()Ljava/lang/String;",
            instance: true,
            f,
        })?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use dexvm::vm::object::Native;
    #[test]
    fn a_new_response_builder_takes_settings_and_builds() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let builder = vm
            .alloc_native("Lokhttp3/Response$Builder;", Native::Opaque)
            .unwrap();
        vm.arena.objects[builder.as_obj() as usize].native = None;
        response_builder_new(&mut vm, &[builder]).unwrap();
        let built = vm
            .invoke_virtual_args(
                builder,
                "code",
                "(I)Lokhttp3/Response$Builder;",
                vec![JValue::Int(200)],
            )
            .unwrap();
        assert_eq!(built, builder);
        let response = vm
            .invoke_virtual_args(builder, "build", "()Lokhttp3/Response;", vec![])
            .unwrap();
        assert!(matches!(
            vm.payload_of(response),
            Some(Native::Response { code: 200, .. })
        ));
    }
    #[test]
    fn a_response_keeps_one_body_and_the_body_one_source() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let response = vm
            .alloc_native(
                RESPONSE,
                Native::Response {
                    code: 200,
                    message: "OK".into(),
                    headers: vec![],
                    body: Some((0u8..40).collect()),
                    request: JValue::Null,
                    prior: JValue::Null,
                },
            )
            .unwrap();
        let body = vm
            .invoke_virtual(response, "body", "()Lokhttp3/ResponseBody;")
            .unwrap();
        let again = vm
            .invoke_virtual(response, "body", "()Lokhttp3/ResponseBody;")
            .unwrap();
        assert_eq!(body, again);
        let source = vm
            .invoke_virtual(body, "source", "()Lokio/BufferedSource;")
            .unwrap();
        // Consume part of it, as `skip(8)` would.
        if let Some(Native::OkioBuf { pos, .. }) =
            vm.arena.objects[source.as_obj() as usize].native.as_mut()
        {
            *pos = 8;
        }
        let same = vm
            .invoke_virtual(again, "source", "()Lokio/BufferedSource;")
            .unwrap();
        assert_eq!(source, same);
        assert!(matches!(
            vm.payload_of(same),
            Some(Native::OkioBuf { pos: 8, .. })
        ));
    }

    fn ready() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        vm
    }
    fn response(vm: &mut Vm, headers: &[(&str, &str)], body: &str) -> JValue {
        vm.alloc_native(
            RESPONSE,
            Native::Response {
                code: 403,
                message: "Forbidden".into(),
                headers: headers
                    .iter()
                    .map(|(k, v)| (k.to_string(), v.to_string()))
                    .collect(),
                body: Some(body.as_bytes().to_vec()),
                request: JValue::Null,
                prior: JValue::Null,
            },
        )
        .unwrap()
    }
    fn text(vm: &mut Vm, value: JValue, method: &str) -> Option<String> {
        let out = vm
            .invoke_virtual(value, method, "()Ljava/lang/String;")
            .unwrap();
        vm.str_of_jvalue(out)
    }
    fn content_type(vm: &mut Vm, response: JValue) -> JValue {
        let body = vm
            .invoke_virtual(response, "body", "()Lokhttp3/ResponseBody;")
            .unwrap();
        vm.invoke_virtual(body, "contentType", "()Lokhttp3/MediaType;")
            .unwrap()
    }
    #[test]
    fn a_body_takes_its_media_type_from_the_content_type_header() {
        let mut vm = ready();
        let reply = response(
            &mut vm,
            &[("content-type", "Application/JSON; charset=utf-8")],
            r#"{"code":"captcha_required"}"#,
        );
        let media = content_type(&mut vm, reply);
        assert_eq!(text(&mut vm, media, "subtype").as_deref(), Some("json"));
        assert_eq!(text(&mut vm, media, "type").as_deref(), Some("application"));
        let bare = response(&mut vm, &[], "");
        assert!(content_type(&mut vm, bare).is_null_ref());
    }
    #[test]
    fn new_builder_keeps_the_body_and_its_media_type() {
        let mut vm = ready();
        let reply = response(&mut vm, &[("Content-Type", "application/json")], "{}");
        let builder = vm
            .invoke_virtual(reply, "newBuilder", "()Lokhttp3/Response$Builder;")
            .unwrap();
        let rebuilt = vm
            .invoke_virtual_args(builder, "build", "()Lokhttp3/Response;", vec![])
            .unwrap();
        let body = vm
            .invoke_virtual(rebuilt, "body", "()Lokhttp3/ResponseBody;")
            .unwrap();
        assert_eq!(text(&mut vm, body, "string").as_deref(), Some("{}"));
        let media = content_type(&mut vm, rebuilt);
        assert_eq!(text(&mut vm, media, "subtype").as_deref(), Some("json"));
    }
    #[test]
    fn a_created_body_keeps_its_media_type_through_a_built_response() {
        let mut vm = ready();
        let companion = vm.alloc_native(COMPANION, Native::Opaque).unwrap();
        let media = vm
            .alloc_native(MEDIA, Native::Str("text/plain".into()))
            .unwrap();
        let content = vm.alloc_string("hello");
        let body = vm
            .invoke_virtual_args(
                companion,
                "create",
                "(Ljava/lang/String;Lokhttp3/MediaType;)Lokhttp3/ResponseBody;",
                vec![content, media],
            )
            .unwrap();
        assert_eq!(
            vm.invoke_virtual(body, "contentType", "()Lokhttp3/MediaType;")
                .unwrap(),
            media
        );
        let builder = vm.alloc_native(BUILDER, Native::Opaque).unwrap();
        response_builder_new(&mut vm, &[builder]).unwrap();
        vm.invoke_virtual_args(
            builder,
            "body",
            "(Lokhttp3/ResponseBody;)Lokhttp3/Response$Builder;",
            vec![body],
        )
        .unwrap();
        let built = vm
            .invoke_virtual_args(builder, "build", "()Lokhttp3/Response;", vec![])
            .unwrap();
        assert_eq!(content_type(&mut vm, built), media);
    }
}
