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

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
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
