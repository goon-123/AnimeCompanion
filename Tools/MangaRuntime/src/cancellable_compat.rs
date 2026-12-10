//! Keiyoushi's 7 December 2026 rebuild sends every request through its own
//! `Call.await`: `suspendCancellableCoroutine { enqueue(callback) }`, which
//! compiles to kotlinx's `CancellableContinuationImpl` (constructor,
//! `initCancellability`, `invokeOnCancellation`, `resume`, `resumeWith`,
//! `getResult`), and stamps the caller's stack on failures with
//! `Throwable.setStackTrace`. Requests here run on one thread and are never
//! cancelled, so the continuation behaves like `SafeContinuation`: resumed
//! before `getResult` (OkHttp's `enqueue` answers at once) it returns the
//! value; otherwise it suspends and resumes its delegate later.
use super::continuation_compat::{safe_context, safe_init, safe_result, safe_resume};
use dexvm::vm::{error::JvmError, NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
type R = Result<JValue, NatErr>;

const CANCELLABLE: &str = "Lkotlinx/coroutines/CancellableContinuationImpl;";

fn init(vm: &mut Vm, args: &[JValue]) -> R {
    // The resume mode (args[2]) only matters to dispatchers this runtime lacks.
    safe_init(vm, &args[..2])
}
fn ignore(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Null)
}
fn no(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Int(0))
}
fn state(vm: &Vm, receiver: JValue) -> i32 {
    match vm.arena.objects[receiver.as_obj() as usize].fields.get(1) {
        Some(JValue::Int(state)) => *state,
        _ => 0,
    }
}
/// 0 and 1 are waiting for a value (1 after `getResult` suspended); 2 and 3
/// hold one.
fn is_active(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(state(vm, args[0]) < 2)))
}
fn is_completed(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(state(vm, args[0]) >= 2)))
}
/// `resume(value, onCancellation)`: nothing is cancelled, so only the value
/// counts.
fn resume(vm: &mut Vm, args: &[JValue]) -> R {
    safe_resume(vm, &args[..2])
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let entries: [(&'static str, &'static str, &'static str, NativeFn); 13] = [
        (
            CANCELLABLE,
            "<init>",
            "(Lkotlin/coroutines/Continuation;I)V",
            init,
        ),
        (CANCELLABLE, "initCancellability", "()V", ignore),
        (
            CANCELLABLE,
            "invokeOnCancellation",
            "(Lkotlin/jvm/functions/Function1;)V",
            ignore,
        ),
        (CANCELLABLE, "isCancelled", "()Z", no),
        (CANCELLABLE, "isActive", "()Z", is_active),
        (CANCELLABLE, "isCompleted", "()Z", is_completed),
        (
            CANCELLABLE,
            "resume",
            "(Ljava/lang/Object;Lkotlin/jvm/functions/Function3;)V",
            resume,
        ),
        (
            CANCELLABLE,
            "resume",
            "(Ljava/lang/Object;Lkotlin/jvm/functions/Function1;)V",
            resume,
        ),
        (
            CANCELLABLE,
            "resumeWith",
            "(Ljava/lang/Object;)V",
            safe_resume,
        ),
        (
            CANCELLABLE,
            "getResult",
            "()Ljava/lang/Object;",
            safe_result,
        ),
        (
            CANCELLABLE,
            "getContext",
            "()Lkotlin/coroutines/CoroutineContext;",
            safe_context,
        ),
        (CANCELLABLE, "cancel", "(Ljava/lang/Throwable;)Z", no),
        (
            "Ljava/lang/Throwable;",
            "setStackTrace",
            "([Ljava/lang/StackTraceElement;)V",
            ignore,
        ),
    ];
    for (class, name, sig, f) in entries {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    let id = vm.ensure_class_by_desc(CANCELLABLE)?;
    for interface in [
        "Lkotlin/coroutines/Continuation;",
        "Lkotlinx/coroutines/CancellableContinuation;",
    ] {
        let Ok(interface) = vm.ensure_class_by_desc(interface) else {
            continue;
        };
        if !vm.classes[id as usize].interfaces.contains(&interface) {
            vm.classes[id as usize].interfaces.push(interface);
        }
    }
    Ok(())
}
