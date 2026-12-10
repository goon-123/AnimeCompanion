//! `java.security.MessageDigest` subclasses. An extension can bundle its own
//! digest (J-Novel 1.6.3 ships a BLAKE2b-256 class) and pass its name to the
//! protected `MessageDigest(String)` constructor, which Java does not check.
//! The base class's own methods then run the subclass's `engine*` methods.
//! Digests from `getInstance` keep dexvm's built-in natives.
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::collections::HashMap;
use std::sync::OnceLock;

type R = Result<JValue, NatErr>;

const DIGEST: &str = "Ljava/security/MessageDigest;";

/// dexvm's natives for the built-in digests, by method name and signature.
static BUILT_IN: OnceLock<HashMap<(&'static str, &'static str), NativeFn>> = OnceLock::new();

fn built_in(name: &'static str, sig: &'static str) -> Option<NativeFn> {
    BUILT_IN.get()?.get(&(name, sig)).copied()
}

/// A subclass's digest keeps only its algorithm's name, as Java does.
fn subclass_name(vm: &Vm, this: JValue) -> Option<JValue> {
    match vm.payload_of(this) {
        Some(Native::List(values)) if values.len() == 1 => Some(values[0]),
        _ => None,
    }
}

fn is_built_in(vm: &Vm, this: JValue) -> bool {
    matches!(vm.payload_of(this), Some(Native::MessageDigest { .. }))
}

fn fallback(vm: &mut Vm, name: &'static str, sig: &'static str, args: &[JValue]) -> R {
    match built_in(name, sig) {
        Some(f) => f(vm, args),
        None => Err(NatErr::Fatal(JvmError::Resolution(format!(
            "no method {name} {sig} in {DIGEST}"
        )))),
    }
}

/// `MessageDigest(algorithm)`: the built-in digest for the names dexvm
/// knows; otherwise, for a subclass, only the name.
fn init(vm: &mut Vm, args: &[JValue]) -> R {
    const SIG: &str = "(Ljava/lang/String;)V";
    let JValue::Obj(this) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let digest_class = vm.ensure_class_by_desc(DIGEST).map_err(NatErr::Fatal)?;
    let subclass = vm.arena.objects[this as usize].class != digest_class;
    match fallback(vm, "<init>", SIG, args) {
        Err(NatErr::Throw(_)) if subclass && !args[1].is_null_ref() => {
            vm.arena.objects[this as usize].native = Some(Native::List(vec![args[1]]));
            Ok(JValue::Null)
        }
        other => other,
    }
}

fn invoke(vm: &mut Vm, this: JValue, name: &str, sig: &str, args: Vec<JValue>) -> R {
    super::continuation_compat::invoke(vm, this, name, sig, args)
}

fn get_algorithm(vm: &mut Vm, args: &[JValue]) -> R {
    match subclass_name(vm, args[0]) {
        Some(name) => Ok(name),
        None => fallback(vm, "getAlgorithm", "()Ljava/lang/String;", args),
    }
}

fn get_digest_length(vm: &mut Vm, args: &[JValue]) -> R {
    if is_built_in(vm, args[0]) {
        return fallback(vm, "getDigestLength", "()I", args);
    }
    invoke(vm, args[0], "engineGetDigestLength", "()I", vec![])
}

fn update_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    if is_built_in(vm, args[0]) {
        return fallback(vm, "update", "([B)V", args);
    }
    let length = match vm.payload_of(args[1]) {
        Some(Native::Array(data)) => data.len() as i32,
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    invoke(
        vm,
        args[0],
        "engineUpdate",
        "([BII)V",
        vec![args[1], JValue::Int(0), JValue::Int(length)],
    )
}

fn update_range(vm: &mut Vm, args: &[JValue]) -> R {
    if is_built_in(vm, args[0]) {
        return fallback(vm, "update", "([BII)V", args);
    }
    invoke(vm, args[0], "engineUpdate", "([BII)V", args[1..4].to_vec())
}

fn update_byte(vm: &mut Vm, args: &[JValue]) -> R {
    if is_built_in(vm, args[0]) {
        return fallback(vm, "update", "(B)V", args);
    }
    invoke(vm, args[0], "engineUpdate", "(B)V", vec![args[1]])
}

fn digest(vm: &mut Vm, args: &[JValue]) -> R {
    if is_built_in(vm, args[0]) {
        return fallback(vm, "digest", "()[B", args);
    }
    invoke(vm, args[0], "engineDigest", "()[B", vec![])
}

fn digest_input(vm: &mut Vm, args: &[JValue]) -> R {
    if is_built_in(vm, args[0]) {
        return fallback(vm, "digest", "([B)[B", args);
    }
    update_bytes(vm, args)?;
    invoke(vm, args[0], "engineDigest", "()[B", vec![])
}

fn reset(vm: &mut Vm, args: &[JValue]) -> R {
    if is_built_in(vm, args[0]) {
        return fallback(vm, "reset", "()V", args);
    }
    invoke(vm, args[0], "engineReset", "()V", vec![])
}

const METHODS: [(&str, &str, NativeFn); 8] = [
    ("<init>", "(Ljava/lang/String;)V", init),
    ("getAlgorithm", "()Ljava/lang/String;", get_algorithm),
    ("getDigestLength", "()I", get_digest_length),
    ("update", "([B)V", update_bytes),
    ("update", "([BII)V", update_range),
    ("update", "(B)V", update_byte),
    ("digest", "()[B", digest),
    ("digest", "([B)[B", digest_input),
];

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let methods = METHODS
        .iter()
        .map(|&(name, sig, _)| (name, sig))
        .chain([("reset", "()V")]);
    let mut originals = HashMap::new();
    for (name, sig) in methods {
        let key = (vm.intern(DIGEST), vm.intern(name), vm.intern(sig));
        if let Some(f) = vm.natives.get(&key).copied() {
            originals.insert((name, sig), f);
        }
    }
    let _ = BUILT_IN.set(originals);
    for (name, sig, f) in METHODS
        .into_iter()
        .chain([("reset", "()V", reset as NativeFn)])
    {
        vm.register_native(NativeEntry {
            class: DIGEST,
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

    #[test]
    fn a_subclass_names_its_own_algorithm_and_built_ins_still_check_theirs() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        // Stands in for an extension's subclass: any class but MessageDigest.
        let own = vm
            .alloc_native("Ljava/lang/Object;", Native::Opaque)
            .unwrap();
        let name = vm.alloc_string("BLAKE2b-256");
        init(&mut vm, &[own, name]).unwrap();
        let algorithm = get_algorithm(&mut vm, &[own]).unwrap();
        assert_eq!(vm.str_of_jvalue(algorithm).as_deref(), Some("BLAKE2b-256"));

        let plain = vm.alloc_native(DIGEST, Native::Opaque).unwrap();
        assert!(matches!(
            init(&mut vm, &[plain, name]),
            Err(NatErr::Throw(_))
        ));
        let sha = vm.alloc_string("SHA-256");
        let digest_object = vm
            .alloc_native("Ljava/lang/Object;", Native::Opaque)
            .unwrap();
        init(&mut vm, &[digest_object, sha]).unwrap();
        let input = vm.alloc_string("abc");
        let bytes = vm.invoke_virtual(input, "getBytes", "()[B").unwrap();
        let out = digest_input(&mut vm, &[digest_object, bytes]).unwrap();
        let Some(Native::Array(dexvm::vm::object::ArrayData::Byte(out))) = vm.payload_of(out)
        else {
            panic!("no digest");
        };
        assert_eq!(out[0] as u8, 0xba, "SHA-256 of abc starts with ba");
    }
}
