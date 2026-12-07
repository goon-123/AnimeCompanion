//! OkHttp hands out one body per response and one source per body, so a
//! source read in steps (`response.body.source().skip(8)`, then
//! `response.body.source().readByteArray(16)`) keeps its place. The
//! interpreter built a fresh object on every call; the first one is now kept
//! in its owner's fields, where the collector traces it.
use dexvm::vm::{error::JvmError, NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::sync::OnceLock;
type R = Result<JValue, NatErr>;
const RESPONSE: &str = "Lokhttp3/Response;";
const BODY: &str = "Lokhttp3/ResponseBody;";
const SOURCE: &str = "Lokio/BufferedSource;";
static RESPONSE_BODY: OnceLock<NativeFn> = OnceLock::new();
static BODY_SOURCE: OnceLock<NativeFn> = OnceLock::new();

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
            fields.is_empty() || kept(vm, owner, class).is_some()
        };
    if !ours {
        return original(vm, args);
    }
    if let Some(value) = kept(vm, owner, class) {
        return Ok(value);
    }
    let value = original(vm, args)?;
    if matches!(value, JValue::Obj(_)) && descriptor(vm, value).as_deref() == Some(class) {
        vm.arena.objects[owner.as_obj() as usize].fields = vec![value];
    }
    Ok(value)
}
fn response_body(vm: &mut Vm, args: &[JValue]) -> R {
    keep_first(vm, args, RESPONSE, BODY, &RESPONSE_BODY)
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
}
