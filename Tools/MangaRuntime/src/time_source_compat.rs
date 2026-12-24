//! Steady-clock readings are nanoseconds; elapsed durations follow the pinned
//! runtime's millisecond ABI. No wall clock or guest environment is involved.
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, Vm};
use dexvm::JValue;
use std::{sync::OnceLock, time::Instant};
type R = Result<JValue, NatErr>;
const SOURCE: &str = "Lkotlin/time/TimeSource$Monotonic;";
const MARK: &str = "Lkotlin/time/TimeSource$Monotonic$ValueTimeMark;";
static ORIGIN: OnceLock<Instant> = OnceLock::new();
fn charge(vm: &mut Vm) -> Result<(), NatErr> {
    if vm.budget <= 0 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= 1;
    Ok(())
}
fn now() -> i64 {
    ORIGIN
        .get_or_init(Instant::now)
        .elapsed()
        .as_nanos()
        .min(i64::MAX as u128) as i64
}
/// Milliseconds since the device started, counting the time it was asleep.
/// Rust's `Instant` stops while an iPhone sleeps, so a source that keeps a
/// website's clock as an offset from this one (MangaFire) would fall behind.
pub(super) fn since_boot() -> i64 {
    #[cfg(target_vendor = "apple")]
    const CLOCK: libc::clockid_t = libc::CLOCK_MONOTONIC_RAW;
    #[cfg(not(target_vendor = "apple"))]
    const CLOCK: libc::clockid_t = libc::CLOCK_BOOTTIME;
    let mut time = libc::timespec {
        tv_sec: 0,
        tv_nsec: 0,
    };
    // SAFETY: `time` is a valid, exclusive timespec for the call to fill in.
    if unsafe { libc::clock_gettime(CLOCK, &mut time) } != 0 {
        return now() / 1_000_000;
    }
    time.tv_sec * 1_000 + time.tv_nsec / 1_000_000
}
fn elapsed_realtime(vm: &mut Vm, _: &[JValue]) -> R {
    charge(vm)?;
    Ok(JValue::Long(since_boot()))
}
fn reading(vm: &mut Vm, _: &[JValue]) -> R {
    charge(vm)?;
    Ok(JValue::Long(now()))
}
fn boxed(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm)?;
    vm.alloc_native(MARK, Native::LongBox(args[0].as_long()))
        .map_err(NatErr::Fatal)
}
fn unboxed(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm)?;
    match vm.payload_of(args[0]) {
        Some(Native::LongBox(v)) => Ok(JValue::Long(v)),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
fn elapsed(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm)?;
    let mark = if matches!(args[0], JValue::Long(_)) {
        args[0].as_long()
    } else {
        unboxed(vm, args)?.as_long()
    };
    Ok(JValue::Long(now().saturating_sub(mark) / 1_000_000))
}
/// `ValueTimeMark + Duration`: nanosecond reading plus a millisecond duration.
fn mark_plus(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm)?;
    Ok(JValue::Long(args[0].as_long().saturating_add(
        args[1].as_long().saturating_mul(1_000_000),
    )))
}
fn mark_minus(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm)?;
    Ok(JValue::Long(args[0].as_long().saturating_sub(
        args[1].as_long().saturating_mul(1_000_000),
    )))
}
/// The mark's nanosecond reading, from the inline value or its box.
fn mark_value(vm: &mut Vm, args: &[JValue]) -> Result<i64, NatErr> {
    if matches!(args[0], JValue::Long(_)) {
        return Ok(args[0].as_long());
    }
    Ok(unboxed(vm, args)?.as_long())
}
/// `hasPassedNow`: Kotlin's `!elapsedNow().isNegative()`, at nanosecond precision.
fn has_passed(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm)?;
    let mark = mark_value(vm, args)?;
    Ok(JValue::Int(i32::from(now() >= mark)))
}
fn has_not_passed(vm: &mut Vm, args: &[JValue]) -> R {
    let passed = has_passed(vm, args)?.as_int();
    Ok(JValue::Int(1 - passed))
}
/// `mark - otherMark`: the duration between two readings, in milliseconds.
fn mark_difference(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm)?;
    Ok(JValue::Long(
        args[0].as_long().saturating_sub(args[1].as_long()) / 1_000_000,
    ))
}
/// Durations use the runtime's millisecond ABI.
fn duration_positive(_: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(args[0].as_long() > 0)))
}
fn duration_negative(_: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(args[0].as_long() < 0)))
}
fn duration_negate(_: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(args[0].as_long().saturating_neg()))
}
fn mark(vm: &mut Vm, _: &[JValue]) -> R {
    let v = reading(vm, &[])?;
    boxed(vm, &[v])
}
fn cancellation_init(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm)?;
    let message = args.get(1).and_then(|v| vm.str_of_jvalue(*v));
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::Throwable {
        message,
        cause: JValue::Null,
    });
    Ok(JValue::Null)
}
pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for sig in ["()V", "(Ljava/lang/String;)V"] {
        vm.register_native(NativeEntry {
            class: "Ljava/util/concurrent/CancellationException;",
            name: "<init>",
            sig,
            instance: true,
            f: cancellation_init,
        })?;
    }
    let cancellation = vm.ensure_class_by_desc("Ljava/util/concurrent/CancellationException;")?;
    vm.classes[cancellation as usize].superclass =
        Some(vm.ensure_class_by_desc("Ljava/lang/IllegalStateException;")?);
    for (class, name, sig, instance, f) in [
        (
            SOURCE,
            "markNow-z9LOYto",
            "()J",
            true,
            reading as dexvm::vm::NativeFn,
        ),
        (SOURCE, "markNow", "()Lkotlin/time/TimeMark;", true, mark),
        (
            MARK,
            "box-impl",
            "(J)Lkotlin/time/TimeSource$Monotonic$ValueTimeMark;",
            false,
            boxed,
        ),
        (MARK, "unbox-impl", "()J", true, unboxed),
        (MARK, "elapsedNow-UwyO8pc", "()J", true, elapsed),
        (MARK, "elapsedNow-UwyO8pc", "(J)J", false, elapsed),
        (MARK, "plus-LRDsOJo", "(JJ)J", false, mark_plus),
        (MARK, "minus-LRDsOJo", "(JJ)J", false, mark_minus),
        (MARK, "minus-6eNON_k", "(JJ)J", false, mark_difference),
        (MARK, "hasPassedNow-impl", "(J)Z", false, has_passed),
        (MARK, "hasNotPassedNow-impl", "(J)Z", false, has_not_passed),
        (MARK, "hasPassedNow", "()Z", true, has_passed),
        (MARK, "hasNotPassedNow", "()Z", true, has_not_passed),
        (
            "Lkotlin/time/Duration;",
            "isPositive-impl",
            "(J)Z",
            false,
            duration_positive,
        ),
        (
            "Lkotlin/time/Duration;",
            "isNegative-impl",
            "(J)Z",
            false,
            duration_negative,
        ),
        (
            "Lkotlin/time/Duration;",
            "unaryMinus-UwyO8pc",
            "(J)J",
            false,
            duration_negate,
        ),
    ] {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })?;
    }
    vm.register_native(NativeEntry {
        class: "Landroid/os/SystemClock;",
        name: "elapsedRealtime",
        sig: "()J",
        instance: false,
        f: elapsed_realtime,
    })?;
    let source = super::kotlin_type_compat::marker(vm, "Lkotlin/time/TimeSource;");
    let mark = super::kotlin_type_compat::marker(vm, "Lkotlin/time/TimeMark;");
    let class = vm.ensure_class_by_desc(SOURCE)?;
    vm.classes[class as usize].interfaces.push(source);
    let class = vm.ensure_class_by_desc(MARK)?;
    vm.classes[class as usize].interfaces.push(mark);
    let value = vm.alloc_native(SOURCE, Native::Opaque)?;
    super::multipart_compat::static_value(vm, SOURCE, "INSTANCE", SOURCE, value)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn elapsed_realtime_counts_from_boot_in_milliseconds() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let mut read = || {
            vm.invoke_static("Landroid/os/SystemClock;", "elapsedRealtime", "()J", vec![])
                .unwrap()
                .as_long()
        };
        let before = read();
        std::thread::sleep(std::time::Duration::from_millis(20));
        let passed = read() - before;
        assert!((20..5_000).contains(&passed), "{passed}");
        assert!((read() - since_boot()).abs() < 5_000);
    }
    #[test]
    fn monotonic_boxed_marks_preserve_milliseconds_negative_elapsed_and_limits() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let before = reading(&mut vm, &[]).unwrap().as_long();
        let after = reading(&mut vm, &[]).unwrap().as_long();
        assert!(after >= before);
        let past = boxed(&mut vm, &[JValue::Long(after - 2_000_000_000)]).unwrap();
        vm.gc(&[past.as_obj()]);
        let duration = vm
            .invoke_virtual_args(past, "elapsedNow-UwyO8pc", "()J", vec![])
            .unwrap()
            .as_long();
        assert!((2000..3000).contains(&duration));
        let future = JValue::Long(now() + 2_000_000_000);
        assert_eq!(has_passed(&mut vm, &[future]).unwrap().as_int(), 0);
        assert_eq!(has_not_passed(&mut vm, &[future]).unwrap().as_int(), 1);
        assert_eq!(
            vm.invoke_virtual_args(past, "hasPassedNow", "()Z", vec![])
                .unwrap()
                .as_int(),
            1
        );
        assert_eq!(
            mark_difference(&mut vm, &[future, JValue::Long(after)])
                .unwrap()
                .as_long()
                / 1000,
            2
        );
        assert!((-2000..=-1000).contains(&elapsed(&mut vm, &[future]).unwrap().as_long()));
        vm.budget = 0;
        assert!(matches!(
            elapsed(&mut vm, &[future]),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
    }
    #[test]
    fn marks_add_millisecond_durations_and_durations_negate() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        assert_eq!(
            mark_plus(&mut vm, &[JValue::Long(5), JValue::Long(2)])
                .unwrap()
                .as_long(),
            2_000_005
        );
        assert_eq!(
            mark_minus(&mut vm, &[JValue::Long(5), JValue::Long(2)])
                .unwrap()
                .as_long(),
            -1_999_995
        );
        assert_eq!(
            mark_plus(&mut vm, &[JValue::Long(i64::MAX), JValue::Long(1)])
                .unwrap()
                .as_long(),
            i64::MAX
        );
        assert_eq!(
            duration_positive(&mut vm, &[JValue::Long(1)])
                .unwrap()
                .as_int(),
            1
        );
        assert_eq!(
            duration_positive(&mut vm, &[JValue::Long(0)])
                .unwrap()
                .as_int(),
            0
        );
        assert_eq!(
            duration_negative(&mut vm, &[JValue::Long(-1)])
                .unwrap()
                .as_int(),
            1
        );
        assert_eq!(
            duration_negate(&mut vm, &[JValue::Long(30_000)])
                .unwrap()
                .as_long(),
            -30_000
        );
    }
}
