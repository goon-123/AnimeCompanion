//! java.lang.reflect.Proxy and the few reflection questions its users ask.
//! A proxy is a real object of a generated class: every abstract method of its
//! interfaces calls the extension's own InvocationHandler, and nothing else.
use super::executable_reflection_compat as executables;
use super::method_reflection_compat as methods;
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::collections::{HashMap, HashSet};
use std::sync::{Mutex, OnceLock};

type R = Result<JValue, NatErr>;
const PROXY: &str = "Ljava/lang/reflect/Proxy;";
const HANDLER: &str = "Ljava/lang/reflect/InvocationHandler;";
const METHOD: &str = "Ljava/lang/reflect/Method;";
const MODIFIER: &str = "Ljava/lang/reflect/Modifier;";
const INVOKE: &str =
    "(Ljava/lang/Object;Ljava/lang/reflect/Method;[Ljava/lang/Object;)Ljava/lang/Object;";
/// Methods one proxy can have, the three of Object included.
const SLOTS: usize = 64;
const OBJECT_METHODS: [(&str, &str); 3] = [
    ("equals", "(Ljava/lang/Object;)Z"),
    ("hashCode", "()I"),
    ("toString", "()Ljava/lang/String;"),
];

/// Names the interpreter keeps for good. Only class, method and signature
/// names of installed extensions get here, each once per process.
fn leak(text: &str) -> &'static str {
    static NAMES: OnceLock<Mutex<HashMap<String, &'static str>>> = OnceLock::new();
    let mut names = NAMES.get_or_init(Default::default).lock().unwrap();
    if let Some(name) = names.get(text) {
        return name;
    }
    let name: &'static str = Box::leak(text.to_owned().into_boxed_str());
    names.insert(text.to_owned(), name);
    name
}

/// Calls the handler for the method in this slot of the proxy.
fn slot<const N: usize>(vm: &mut Vm, args: &[JValue]) -> R {
    methods::charge(vm, args.len())?;
    let fields = &vm.arena.objects[args[0].as_obj() as usize].fields;
    let (Some(&handler), Some(&method)) = (fields.first(), fields.get(N + 1)) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let (target, _) = methods::method(vm, method)?;
    let supplied = if target.args.is_empty() {
        JValue::Null
    } else {
        let mut boxed = Vec::with_capacity(target.args.len());
        for (value, ty) in args[1..].iter().zip(&target.args) {
            let ty = vm.str_of(*ty).to_owned();
            boxed.push(methods::boxed(vm, *value, &ty)?);
        }
        vm.alloc_native("[Ljava/lang/Object;", Native::Array(ArrayData::Obj(boxed)))
            .map_err(NatErr::Fatal)?
    };
    // Whatever the handler throws reaches the caller as thrown.
    let result = vm
        .invoke_virtual_args(handler, "invoke", INVOKE, vec![args[0], method, supplied])
        .map_err(|error| match error {
            JvmError::Uncaught(object) => NatErr::Throw(object),
            other => NatErr::Fatal(other),
        })?;
    let ty = vm.str_of(target.ret).to_owned();
    if ty == "V" {
        return Ok(JValue::Null);
    }
    methods::unbox(vm, result, &ty)
}
macro_rules! slots {
    ($($n:literal)*) => { [$(slot::<$n>),*] };
}
const CALLS: [NativeFn; SLOTS] = slots!(
    0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31
    32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63
);

/// `Proxy.newProxyInstance(loader, interfaces, handler)`.
fn new_proxy(vm: &mut Vm, args: &[JValue]) -> R {
    if args[2].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let mut interfaces = vec![];
    for value in methods::array(vm, args[1])? {
        let class = methods::class_id(vm, value)?;
        if !vm.classes[class as usize].is_interface {
            return Err(NatErr::Throw(vm.err_iae("not an interface")));
        }
        interfaces.push(class);
    }
    // Object's own methods first, then each abstract method once.
    let object = vm
        .ensure_class_by_desc("Ljava/lang/Object;")
        .map_err(NatErr::Fatal)?;
    let mut found = vec![];
    for (name, sig) in OBJECT_METHODS {
        let key = (vm.intern(name), vm.intern(sig));
        let Some(&index) = vm.classes[object as usize].dispatch.get(&key) else {
            return Err(NatErr::Fatal(JvmError::Resolution(format!(
                "no method {name} found (on Ljava/lang/Object;)"
            ))));
        };
        found.push((object, index));
    }
    let mut pending: Vec<u32> = interfaces.iter().rev().copied().collect();
    let mut seen = HashSet::new();
    let mut names: HashSet<(u32, u32)> = found
        .iter()
        .map(|&(class, index)| {
            let method = &vm.classes[class as usize].methods[index as usize];
            (method.name, method.sig)
        })
        .collect();
    while let Some(class) = pending.pop() {
        if !seen.insert(class) {
            continue;
        }
        methods::charge(vm, vm.classes[class as usize].methods.len() + 1)?;
        let mut indices: Vec<u32> = vm.classes[class as usize]
            .dispatch
            .values()
            .copied()
            .collect();
        indices.sort_unstable();
        for index in indices {
            let method = &vm.classes[class as usize].methods[index as usize];
            let key = (method.name, method.sig);
            let name = vm.str_of(method.name);
            if method.static_method
                || method.code.is_some()
                || name.starts_with('<')
                || name.starts_with("__")
                || !names.insert(key)
            {
                continue;
            }
            found.push((class, index));
        }
        pending.extend(vm.classes[class as usize].interfaces.iter().rev().copied());
    }
    if found.len() > SLOTS {
        return Err(NatErr::Throw(vm.err_iae("too many proxy methods")));
    }
    let descriptor = {
        let names: Vec<String> = interfaces
            .iter()
            .map(|&class| {
                vm.str_of(vm.classes[class as usize].descriptor)
                    .trim_matches(|c| matches!(c, 'L' | ';'))
                    .replace('/', "_")
            })
            .collect();
        leak(&format!(
            "Lapp/animecompanion/runtime/Proxy${};",
            names.join("$")
        ))
    };
    let known = vm.intern(descriptor);
    if !vm.class_by_desc.contains_key(&known) {
        for (index, &(class, method)) in found.iter().enumerate() {
            let method = &vm.classes[class as usize].methods[method as usize];
            let (name, sig) = (leak(vm.str_of(method.name)), leak(vm.str_of(method.sig)));
            vm.register_native(NativeEntry {
                class: descriptor,
                name,
                sig,
                instance: true,
                f: CALLS[index],
            })
            .map_err(NatErr::Fatal)?;
        }
        let parent = vm.ensure_class_by_desc(PROXY).map_err(NatErr::Fatal)?;
        let class = vm.ensure_class_by_desc(descriptor).map_err(NatErr::Fatal)?;
        vm.classes[class as usize].superclass = Some(parent);
        vm.classes[class as usize].interfaces = interfaces;
    }
    let mut fields = vec![args[2]];
    for (class, index) in found {
        fields.push(executables::member(vm, class, index, false)?);
    }
    let proxy = vm
        .alloc_native(descriptor, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[proxy.as_obj() as usize].fields = fields;
    Ok(proxy)
}

fn proxied(vm: &Vm, value: JValue) -> bool {
    vm.object_class(value).is_some_and(|class| {
        vm.str_of(vm.classes[class as usize].descriptor)
            .starts_with("Lapp/animecompanion/runtime/Proxy$")
    })
}
fn handler(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    if !proxied(vm, args[0]) {
        return Err(NatErr::Throw(vm.err_iae("not a proxy instance")));
    }
    Ok(vm.arena.objects[args[0].as_obj() as usize].fields[0])
}

/// A public instance method with a body, declared in an interface.
fn is_default(vm: &mut Vm, args: &[JValue]) -> R {
    let (method, _) = methods::method(vm, args[0])?;
    Ok(JValue::Int(i32::from(
        vm.classes[method.class as usize].is_interface
            && !method.static_method
            && method.access_flags & 0x401 == 1
            && method.code.is_some(),
    )))
}

fn modifier<const MASK: i32>(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(args[0].as_int() & MASK != 0)))
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    super::kotlin_type_compat::marker(vm, HANDLER);
    let entries: &[(&'static str, &'static str, &'static str, bool, NativeFn)] = &[
        (PROXY, "newProxyInstance", "(Ljava/lang/ClassLoader;[Ljava/lang/Class;Ljava/lang/reflect/InvocationHandler;)Ljava/lang/Object;", false, new_proxy),
        (PROXY, "getInvocationHandler", "(Ljava/lang/Object;)Ljava/lang/reflect/InvocationHandler;", false, handler),
        (METHOD, "isDefault", "()Z", true, is_default),
        (MODIFIER, "isPublic", "(I)Z", false, modifier::<0x1>),
        (MODIFIER, "isPrivate", "(I)Z", false, modifier::<0x2>),
        (MODIFIER, "isProtected", "(I)Z", false, modifier::<0x4>),
        (MODIFIER, "isStatic", "(I)Z", false, modifier::<0x8>),
        (MODIFIER, "isFinal", "(I)Z", false, modifier::<0x10>),
        (MODIFIER, "isInterface", "(I)Z", false, modifier::<0x200>),
        (MODIFIER, "isAbstract", "(I)Z", false, modifier::<0x400>),
    ];
    for &(class, name, sig, instance, f) in entries {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })?;
    }
    Ok(())
}
