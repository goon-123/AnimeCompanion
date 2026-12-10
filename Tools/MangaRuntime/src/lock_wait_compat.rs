//! `Condition.awaitNanos` waits for real. Keiyoushi's rate limiters hold a
//! `ReentrantLock` and wait on its condition until the oldest request leaves
//! the window. The interpreter's default returned at once, so the limiter
//! spun through the whole window re-reading the clock: a second of CPU per
//! MangaCloud request, and enough instructions to stop KillSixBillionDemons
//! and Tailspace with "execution limit". Only one guest thread runs, so no
//! one can signal the condition: the wait always lasts its full time, within
//! the operation's deadline, and reports the time as used up, as Java does
//! when a wait times out.

use dexvm::vm::error::JvmError;
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;
use std::time::{Duration, Instant};

type R = Result<JValue, NatErr>;

/// The longest single wait; the app's limit for the whole operation (two
/// minutes on a screen) still ends it sooner when that comes first.
const LONGEST: Duration = Duration::from_secs(60);
/// How often a wait checks the operation's deadline.
const SLICE: Duration = Duration::from_millis(20);

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class: "Ljava/util/concurrent/locks/Condition;",
        name: "awaitNanos",
        sig: "(J)J",
        instance: true,
        f: await_nanos,
    })
}

fn await_nanos(vm: &mut Vm, args: &[JValue]) -> R {
    let nanos = args.get(1).map_or(0, |value| value.as_long());
    if nanos > 0 {
        wait(vm, Duration::from_nanos(nanos as u64).min(LONGEST))?;
    }
    Ok(JValue::Long(0))
}

fn wait(vm: &mut Vm, length: Duration) -> Result<(), NatErr> {
    let until = Instant::now() + length;
    loop {
        super::browser_compat::check_deadline(vm)?;
        let left = until.saturating_duration_since(Instant::now());
        if left.is_zero() {
            return Ok(());
        }
        std::thread::sleep(left.min(SLICE));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_timed_condition_wait_sleeps_instead_of_returning_at_once() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let started = Instant::now();
        let left = await_nanos(&mut vm, &[JValue::Null, JValue::Long(120_000_000)]).unwrap();
        assert!(started.elapsed() >= Duration::from_millis(120));
        assert_eq!(left, JValue::Long(0), "a timed-out wait has no time left");
        let started = Instant::now();
        await_nanos(&mut vm, &[JValue::Null, JValue::Long(-5)]).unwrap();
        assert!(
            started.elapsed() < Duration::from_millis(20),
            "nothing to wait for"
        );
    }
}
