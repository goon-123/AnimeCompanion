//! The "Keiyoushi Runtime" module some extensions wait for before they open a
//! website (keiyoushi/lib/webviewpatch), android.os.Bundle and
//! android.os.Process.
//!
//! On Android that module is a separate app. It changes how Android's WebView
//! behaves and publishes itself in the system properties. The one change
//! extensions ask for today, `requested-with`, stops Android WebView from
//! adding an `X-Requested-With` header naming the app. WebKit never adds that
//! header, so the honest answer here is that it is in effect. Nothing about
//! the requests, the user agent or the page is altered; any other patch is
//! answered as unknown or unsupported.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::Native;
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;
const BUNDLE: &str = "Landroid/os/Bundle;";
const PROCESS: &str = "Landroid/os/Process;";
const PATCHES: &str = "Lapp/animecompanion/runtime/WebViewPatches;";
const MODULE: &str = "webviewpatch";
/// The property the module publishes itself under.
const PROPERTY: &str = "keiyoushi.runtime.v1";
const API: i32 = 2;
/// How long the app has been running when an extension asks. The runtime is
/// ready before any extension starts, so nobody has to wait for it.
const RUNNING_FOR: i64 = 60_000;
const ENTRIES: usize = 10_000;

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}
fn charge(vm: &mut Vm, units: usize) -> Result<(), NatErr> {
    let cost = 1 + units as i64 / 8;
    if vm.budget < cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}
fn map(vm: &mut Vm, class: &str, entries: Vec<(JValue, JValue)>) -> R {
    vm.alloc_native(class, Native::Map(entries))
        .map_err(NatErr::Fatal)
}
fn integer(vm: &mut Vm, value: i32) -> R {
    vm.alloc_native("Ljava/lang/Integer;", Native::IntBox(value))
        .map_err(NatErr::Fatal)
}

// MARK: Bundle

fn entries(vm: &mut Vm, bundle: JValue) -> Result<Vec<(JValue, JValue)>, NatErr> {
    if bundle.is_null_ref() {
        return Err(npe(vm));
    }
    match vm.payload_of(bundle) {
        Some(Native::Map(entries)) => {
            charge(vm, entries.len())?;
            Ok(entries)
        }
        _ => Ok(vec![]),
    }
}
fn position(vm: &Vm, entries: &[(JValue, JValue)], key: JValue) -> Option<usize> {
    let key = vm.str_of_jvalue(key);
    entries
        .iter()
        .position(|(name, _)| vm.str_of_jvalue(*name) == key)
}
fn store(vm: &mut Vm, bundle: JValue, entries: Vec<(JValue, JValue)>) {
    vm.arena.objects[bundle.as_obj() as usize].native = Some(Native::Map(entries));
}
fn put(vm: &mut Vm, bundle: JValue, key: JValue, value: JValue) -> R {
    let mut values = entries(vm, bundle)?;
    match position(vm, &values, key) {
        Some(index) => values[index].1 = value,
        None if values.len() >= ENTRIES => return Err(NatErr::Fatal(JvmError::BudgetExceeded)),
        None => values.push((key, value)),
    }
    store(vm, bundle, values);
    Ok(JValue::Null)
}
fn get(vm: &mut Vm, bundle: JValue, key: JValue) -> R {
    let values = entries(vm, bundle)?;
    Ok(position(vm, &values, key).map_or(JValue::Null, |index| values[index].1))
}
fn bundle_new(vm: &mut Vm, args: &[JValue]) -> R {
    let values = match args.get(1) {
        Some(source) if matches!(source, JValue::Obj(_)) => entries(vm, *source)?,
        _ => vec![],
    };
    store(vm, args[0], values);
    Ok(JValue::Null)
}
fn put_object(vm: &mut Vm, args: &[JValue]) -> R {
    put(vm, args[0], args[1], args[2])
}
fn put_int(vm: &mut Vm, args: &[JValue]) -> R {
    let value = integer(vm, args[2].as_int())?;
    put(vm, args[0], args[1], value)
}
fn put_bool(vm: &mut Vm, args: &[JValue]) -> R {
    let value = vm
        .alloc_native(
            "Ljava/lang/Boolean;",
            Native::BoolBox(args[2].as_int() != 0),
        )
        .map_err(NatErr::Fatal)?;
    put(vm, args[0], args[1], value)
}
fn put_long(vm: &mut Vm, args: &[JValue]) -> R {
    let value = vm
        .alloc_native("Ljava/lang/Long;", Native::LongBox(args[2].as_long()))
        .map_err(NatErr::Fatal)?;
    put(vm, args[0], args[1], value)
}
/// A value of another type reads as the default, as Android's Bundle does.
fn get_int(vm: &mut Vm, args: &[JValue]) -> R {
    let value = get(vm, args[0], args[1])?;
    Ok(match vm.payload_of(value) {
        Some(Native::IntBox(value)) => JValue::Int(value),
        _ => args.get(2).copied().unwrap_or(JValue::Int(0)),
    })
}
fn get_bool(vm: &mut Vm, args: &[JValue]) -> R {
    let value = get(vm, args[0], args[1])?;
    Ok(match vm.payload_of(value) {
        Some(Native::BoolBox(value)) => JValue::Int(i32::from(value)),
        _ => args.get(2).copied().unwrap_or(JValue::Int(0)),
    })
}
fn get_long(vm: &mut Vm, args: &[JValue]) -> R {
    let value = get(vm, args[0], args[1])?;
    Ok(match vm.payload_of(value) {
        Some(Native::LongBox(value)) => JValue::Long(value),
        _ => args.get(2).copied().unwrap_or(JValue::Long(0)),
    })
}
fn get_string(vm: &mut Vm, args: &[JValue]) -> R {
    let value = get(vm, args[0], args[1])?;
    if !value.is_null_ref() && vm.str_of_jvalue(value).is_some() {
        return Ok(value);
    }
    Ok(args.get(2).copied().unwrap_or(JValue::Null))
}
fn get_bundle(vm: &mut Vm, args: &[JValue]) -> R {
    let value = get(vm, args[0], args[1])?;
    let bundle = vm
        .object_class(value)
        .is_some_and(|class| vm.str_of(vm.classes[class as usize].descriptor) == BUNDLE);
    Ok(if bundle { value } else { JValue::Null })
}
fn contains(vm: &mut Vm, args: &[JValue]) -> R {
    let values = entries(vm, args[0])?;
    Ok(JValue::Int(i32::from(
        position(vm, &values, args[1]).is_some(),
    )))
}
fn remove(vm: &mut Vm, args: &[JValue]) -> R {
    let mut values = entries(vm, args[0])?;
    if let Some(index) = position(vm, &values, args[1]) {
        values.remove(index);
        store(vm, args[0], values);
    }
    Ok(JValue::Null)
}
fn size(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(entries(vm, args[0])?.len() as i32))
}
fn is_empty(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(entries(vm, args[0])?.is_empty())))
}
fn key_set(vm: &mut Vm, args: &[JValue]) -> R {
    let values = entries(vm, args[0])?;
    let copy = map(vm, "Ljava/util/HashMap;", values)?;
    vm.invoke_virtual_args(copy, "keySet", "()Ljava/util/Set;", vec![])
        .map_err(|error| match error {
            JvmError::Uncaught(object) => NatErr::Throw(object),
            other => NatErr::Fatal(other),
        })
}

// MARK: The module

/// `applyAll(request, context, job)`: one state for each patch asked for.
fn apply_all(vm: &mut Vm, args: &[JValue]) -> R {
    let asked = entries(vm, args[1])?;
    let mut answer = vec![];
    for (key, value) in asked {
        let Some(id) = vm.str_of_jvalue(key) else {
            continue;
        };
        if id == "schema" || value.is_null_ref() {
            continue;
        }
        let (state, detail) = match id.as_str() {
            "requested-with" => ("applied", None),
            "native-web-apis" => ("unsupported", Some("WebKit has its own web APIs")),
            _ => ("unknown", None),
        };
        let mut fields = vec![];
        let name = vm.alloc_string("state");
        fields.push((name, vm.alloc_string(state)));
        if let Some(detail) = detail {
            let name = vm.alloc_string("detail");
            fields.push((name, vm.alloc_string(detail)));
        }
        answer.push((key, map(vm, BUNDLE, fields)?));
    }
    map(vm, BUNDLE, answer)
}

/// The system properties entry the module publishes: its version, the
/// contract versions it serves and the objects serving them.
pub(super) fn published(vm: &mut Vm) -> Result<(JValue, JValue), NatErr> {
    let entry = vm
        .alloc_native(PATCHES, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    let mut module = vec![];
    for (name, value) in [
        ("apis", integer(vm, API)?),
        ("minApis", integer(vm, 1)?),
        ("entries", entry),
    ] {
        let key = vm.alloc_string(MODULE);
        let values = map(vm, "Ljava/util/HashMap;", vec![(key, value)])?;
        module.push((vm.alloc_string(name), values));
    }
    let name = vm.alloc_string("versionName");
    module.push((name, vm.alloc_string("AniNext")));
    let module = map(vm, "Ljava/util/HashMap;", module)?;
    Ok((vm.alloc_string(PROPERTY), module))
}

fn started(vm: &mut Vm, _: &[JValue]) -> R {
    charge(vm, 1)?;
    Ok(JValue::Long(
        super::time_source_compat::since_boot().saturating_sub(RUNNING_FOR),
    ))
}
fn process_id(vm: &mut Vm, _: &[JValue]) -> R {
    charge(vm, 1)?;
    Ok(JValue::Int(1000))
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let methods: &[(&'static str, &'static str, &'static str, bool, NativeFn)] = &[
        (PROCESS, "getStartElapsedRealtime", "()J", false, started),
        (PROCESS, "myPid", "()I", false, process_id),
        (BUNDLE, "<init>", "()V", true, bundle_new),
        (BUNDLE, "<init>", "(I)V", true, bundle_new),
        (BUNDLE, "<init>", "(Landroid/os/Bundle;)V", true, bundle_new),
        (BUNDLE, "putInt", "(Ljava/lang/String;I)V", true, put_int),
        (BUNDLE, "putBoolean", "(Ljava/lang/String;Z)V", true, put_bool),
        (BUNDLE, "putLong", "(Ljava/lang/String;J)V", true, put_long),
        (BUNDLE, "putString", "(Ljava/lang/String;Ljava/lang/String;)V", true, put_object),
        (BUNDLE, "putBundle", "(Ljava/lang/String;Landroid/os/Bundle;)V", true, put_object),
        (BUNDLE, "getInt", "(Ljava/lang/String;)I", true, get_int),
        (BUNDLE, "getInt", "(Ljava/lang/String;I)I", true, get_int),
        (BUNDLE, "getBoolean", "(Ljava/lang/String;)Z", true, get_bool),
        (BUNDLE, "getBoolean", "(Ljava/lang/String;Z)Z", true, get_bool),
        (BUNDLE, "getLong", "(Ljava/lang/String;)J", true, get_long),
        (BUNDLE, "getLong", "(Ljava/lang/String;J)J", true, get_long),
        (BUNDLE, "getString", "(Ljava/lang/String;)Ljava/lang/String;", true, get_string),
        (BUNDLE, "getString", "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;", true, get_string),
        (BUNDLE, "getBundle", "(Ljava/lang/String;)Landroid/os/Bundle;", true, get_bundle),
        (BUNDLE, "containsKey", "(Ljava/lang/String;)Z", true, contains),
        (BUNDLE, "remove", "(Ljava/lang/String;)V", true, remove),
        (BUNDLE, "keySet", "()Ljava/util/Set;", true, key_set),
        (BUNDLE, "size", "()I", true, size),
        (BUNDLE, "isEmpty", "()Z", true, is_empty),
        (PATCHES, "applyAll", "(Landroid/os/Bundle;Landroid/content/Context;Lkotlinx/coroutines/Job;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;", true, apply_all),
    ];
    for &(class, name, sig, instance, f) in methods {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })?;
    }
    vm.ensure_class_by_desc(PATCHES)?;
    Ok(())
}
