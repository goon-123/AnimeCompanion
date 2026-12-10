//! Big responses earn the instructions it takes to read them. The fixed
//! budget stops runaway loops, but some sources legitimately chew through a
//! large download: Kemono's popular list fetches every creator on the site
//! (tens of megabytes) and sorts them in the extension, about 400
//! instructions per creator. Each byte a website sends grants the operation
//! `PER_BYTE` more instructions, up to `CAP` in all, so a loop that receives
//! nothing still stops at the base budget.
//!
//! The host transport counts bytes as they arrive (`received`); the credit
//! is added to the VM's budget the next time the extension reaches for a
//! response's body, or a call returns, which always happens before it reads
//! the data.

use dexvm::vm::error::JvmError;
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::cell::Cell;
use std::sync::OnceLock;

type R = Result<JValue, NatErr>;

/// Instructions granted per byte received. Decoding and sorting a 31 MB
/// list of 160,000 creators took more than 8. Next.js pages take far more:
/// Keiyoushi's shared reader for them (Toonkotsu 1.6.8, Toon Hub) expands
/// every `$id` reference to a shared row again. Toonkotsu's 292 KB series
/// page ran out at about 115 per byte; 160 gives it 2.3 times what it had.
/// Pages that share rows heavily can need more than any linear grant (a
/// synthetic 50 KB page whose chapters each point back to the series took
/// over 600 per byte), so `CAP` stays the bound.
const PER_BYTE: i64 = 160;
/// The most an operation can earn in all, beyond its base budget: about
/// 15 seconds of guest code on a phone.
const CAP: i64 = 600_000_000;

thread_local! {
    /// Bytes received and not yet turned into budget.
    static PENDING: Cell<u64> = const { Cell::new(0) };
    /// Budget granted so far in this operation.
    static GRANTED: Cell<i64> = const { Cell::new(0) };
}

/// Starts an operation with no credit (each operation runs on one thread).
pub(crate) fn begin() {
    PENDING.with(|pending| pending.set(0));
    GRANTED.with(|granted| granted.set(0));
}

/// The host transport received `bytes` of a website's response.
pub(crate) fn received(bytes: usize) {
    PENDING.with(|pending| pending.set(pending.get().saturating_add(bytes as u64)));
}

/// Adds the credit earned since the last call to the VM's budget.
pub(crate) fn settle(vm: &mut Vm) {
    let bytes = PENDING.with(|pending| pending.replace(0));
    if bytes == 0 {
        return;
    }
    let granted = GRANTED.with(Cell::get);
    let grant = (bytes.min(i64::MAX as u64) as i64)
        .saturating_mul(PER_BYTE)
        .min(CAP - granted)
        .max(0);
    GRANTED.with(|total| total.set(granted + grant));
    vm.budget = vm.budget.saturating_add(grant);
}

static BODY: OnceLock<NativeFn> = OnceLock::new();
static EXECUTE: OnceLock<NativeFn> = OnceLock::new();
static ENQUEUE: OnceLock<NativeFn> = OnceLock::new();
static PROCEED: OnceLock<NativeFn> = OnceLock::new();

const WRAPPED: [(&str, &str, &str); 4] = [
    ("Lokhttp3/Response;", "body", "()Lokhttp3/ResponseBody;"),
    ("Lokhttp3/Call;", "execute", "()Lokhttp3/Response;"),
    ("Lokhttp3/Call;", "enqueue", "(Lokhttp3/Callback;)V"),
    (
        "Lokhttp3/Interceptor$Chain;",
        "proceed",
        "(Lokhttp3/Request;)Lokhttp3/Response;",
    ),
];

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let wrappers: [(&OnceLock<NativeFn>, NativeFn); 4] = [
        (&BODY, body),
        (&EXECUTE, execute),
        (&ENQUEUE, enqueue),
        (&PROCEED, proceed),
    ];
    for ((class, name, sig), (original, wrapper)) in WRAPPED.into_iter().zip(wrappers) {
        let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
        let Some(existing) = vm.natives.get(&key).copied() else {
            continue;
        };
        if existing as usize == wrapper as usize {
            continue;
        }
        let _ = original.set(existing);
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance: true,
            f: wrapper,
        })?;
    }
    Ok(())
}

fn call(vm: &mut Vm, original: &OnceLock<NativeFn>, args: &[JValue]) -> R {
    settle(vm);
    let original = original.get().ok_or(NatErr::Fatal(JvmError::Resolution(
        "Missing HTTP native".into(),
    )))?;
    let result = original(vm, args);
    settle(vm);
    result
}

fn body(vm: &mut Vm, args: &[JValue]) -> R {
    call(vm, &BODY, args)
}
fn execute(vm: &mut Vm, args: &[JValue]) -> R {
    call(vm, &EXECUTE, args)
}
fn enqueue(vm: &mut Vm, args: &[JValue]) -> R {
    call(vm, &ENQUEUE, args)
}
fn proceed(vm: &mut Vm, args: &[JValue]) -> R {
    call(vm, &PROCEED, args)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn received_bytes_grant_budget_once_and_up_to_the_cap() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.budget = 10;
        begin();
        settle(&mut vm);
        assert_eq!(vm.budget, 10);
        received(1_000);
        settle(&mut vm);
        assert_eq!(vm.budget, 10 + 1_000 * PER_BYTE);
        settle(&mut vm);
        assert_eq!(vm.budget, 10 + 1_000 * PER_BYTE);
        received(usize::MAX);
        settle(&mut vm);
        assert_eq!(vm.budget, 10 + CAP);
        received(1);
        settle(&mut vm);
        assert_eq!(vm.budget, 10 + CAP);
        // A new operation starts without the old one's credit.
        begin();
        vm.budget = 5;
        received(2);
        settle(&mut vm);
        assert_eq!(vm.budget, 5 + 2 * PER_BYTE);
    }
}
