//! The rest of `kotlin.time.Duration`'s compiled API, in the pinned runtime's
//! millisecond ABI: a Duration is its whole milliseconds as a `long`, and
//! `Long.MAX_VALUE` / `Long.MIN_VALUE` stand for the infinite durations (see
//! `Duration.Companion.getINFINITE` and `DurationKt.toDuration`).
//!
//! Kotlin compiles `duration.inWholeSeconds` to the static
//! `Duration.getInWholeSeconds-impl(J)J`; MangaFire's chapter and image
//! requests use it, and the runtime reported it missing. The conversions,
//! arithmetic and checks around it are here too, so the next extension that
//! uses them doesn't fail the same way.
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;
const DURATION: &str = "Lkotlin/time/Duration;";
const INFINITE: i64 = i64::MAX;
const NEGATIVE_INFINITE: i64 = i64::MIN;

/// A Duration argument: the raw `long`, or a boxed Duration.
fn raw(vm: &Vm, value: JValue) -> i64 {
    match value {
        JValue::Long(v) => v,
        JValue::Int(v) => i64::from(v),
        JValue::Obj(_) => match vm.payload_of(value) {
            Some(Native::Duration(v)) | Some(Native::LongBox(v)) => v,
            _ => 0,
        },
        _ => 0,
    }
}
fn infinite(millis: i64) -> bool {
    millis == INFINITE || millis == NEGATIVE_INFINITE
}
/// Milliseconds in one `DurationUnit`, as a fraction for the units below a millisecond.
fn unit(vm: &mut Vm, value: JValue) -> Result<(i64, i64), NatErr> {
    // (numerator, denominator): millis = count * numerator / denominator
    let name = match vm.payload_of(value) {
        Some(Native::Enum { name, .. }) => name,
        _ => String::new(),
    };
    Ok(match name.as_str() {
        "NANOSECONDS" => (1, 1_000_000),
        "MICROSECONDS" => (1, 1_000),
        "MILLISECONDS" => (1, 1),
        "SECONDS" => (1_000, 1),
        "MINUTES" => (60_000, 1),
        "HOURS" => (3_600_000, 1),
        "DAYS" => (86_400_000, 1),
        _ => {
            return Err(NatErr::Throw(vm.throwable_of(
                "Ljava/lang/IllegalArgumentException;",
                "Unknown duration unit",
            )))
        }
    })
}
/// Whole units in a duration, truncated toward zero; infinite stays at the limit.
fn whole(millis: i64, per_unit: i64) -> i64 {
    if infinite(millis) {
        millis
    } else {
        millis / per_unit
    }
}
fn in_whole_seconds(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(whole(raw(vm, args[0]), 1_000)))
}
fn in_whole_minutes(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(whole(raw(vm, args[0]), 60_000)))
}
fn in_whole_hours(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(whole(raw(vm, args[0]), 3_600_000)))
}
fn in_whole_days(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(whole(raw(vm, args[0]), 86_400_000)))
}
fn in_whole_microseconds(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = raw(vm, args[0]);
    Ok(JValue::Long(if infinite(millis) {
        millis
    } else {
        millis.saturating_mul(1_000)
    }))
}
/// `toLong(unit)`: whole units, truncated toward zero, clamped.
fn to_long_in(vm: &mut Vm, millis: i64, unit_value: JValue) -> Result<i64, NatErr> {
    let (numerator, denominator) = unit(vm, unit_value)?;
    if infinite(millis) {
        return Ok(millis);
    }
    let value = i128::from(millis) * i128::from(denominator) / i128::from(numerator);
    Ok(value.clamp(i128::from(i64::MIN), i128::from(i64::MAX)) as i64)
}
fn to_long(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = raw(vm, args[0]);
    Ok(JValue::Long(to_long_in(vm, millis, args[1])?))
}
fn to_int(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = raw(vm, args[0]);
    let value = to_long_in(vm, millis, args[1])?;
    Ok(JValue::Int(
        value.clamp(i64::from(i32::MIN), i64::from(i32::MAX)) as i32,
    ))
}
fn to_double(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = raw(vm, args[0]);
    let (numerator, denominator) = unit(vm, args[1])?;
    Ok(JValue::Double(match millis {
        INFINITE => f64::INFINITY,
        NEGATIVE_INFINITE => f64::NEG_INFINITY,
        _ => millis as f64 * denominator as f64 / numerator as f64,
    }))
}
/// `a + b`: infinities win; opposite infinities are undefined in Kotlin, which throws.
fn plus(vm: &mut Vm, args: &[JValue]) -> R {
    let (a, b) = (raw(vm, args[0]), raw(vm, args[1]));
    if infinite(a) || infinite(b) {
        if infinite(a) && infinite(b) && a != b {
            return Err(NatErr::Throw(vm.throwable_of(
                "Ljava/lang/IllegalArgumentException;",
                "Summing infinite durations of different signs yields an undefined result.",
            )));
        }
        return Ok(JValue::Long(if infinite(a) { a } else { b }));
    }
    // A finite sum that overflows is out of range: Kotlin makes it infinite.
    Ok(JValue::Long(a.checked_add(b).unwrap_or(if a > 0 {
        INFINITE
    } else {
        NEGATIVE_INFINITE
    })))
}
fn absolute(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = raw(vm, args[0]);
    Ok(JValue::Long(if millis == NEGATIVE_INFINITE {
        INFINITE
    } else {
        millis.abs()
    }))
}
fn is_infinite(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(infinite(raw(vm, args[0])))))
}
fn is_finite(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(!infinite(raw(vm, args[0])))))
}
fn hash(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = raw(vm, args[0]);
    Ok(JValue::Int((millis ^ (millis >> 32)) as i32))
}
fn equals_object(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = raw(vm, args[0]);
    let same = match args[1] {
        JValue::Obj(_) => {
            matches!(vm.payload_of(args[1]), Some(Native::Duration(other)) if other == millis)
        }
        _ => false,
    };
    Ok(JValue::Int(i32::from(same)))
}
/// `duration * double` and `duration / double`, rounded to whole milliseconds.
fn scaled(millis: i64, factor: f64) -> i64 {
    if infinite(millis) {
        return if factor < 0.0 {
            millis.saturating_neg()
        } else {
            millis
        };
    }
    let value = (millis as f64 * factor).round();
    if value.is_nan() {
        0
    } else if value >= i64::MAX as f64 {
        INFINITE
    } else if value <= i64::MIN as f64 {
        NEGATIVE_INFINITE
    } else {
        value as i64
    }
}
fn double(value: JValue) -> f64 {
    match value {
        JValue::Double(v) => v,
        JValue::Float(v) => f64::from(v),
        JValue::Long(v) => v as f64,
        JValue::Int(v) => f64::from(v),
        _ => 0.0,
    }
}
fn times_double(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = raw(vm, args[0]);
    Ok(JValue::Long(scaled(millis, double(args[1]))))
}
fn div_double(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = raw(vm, args[0]);
    let divisor = double(args[1]);
    Ok(JValue::Long(if divisor == 0.0 {
        match millis.signum() {
            0 => 0,
            1 => INFINITE,
            _ => NEGATIVE_INFINITE,
        }
    } else {
        scaled(millis, 1.0 / divisor)
    }))
}
/// `duration / duration`: how many of the second fit in the first.
fn div_duration(vm: &mut Vm, args: &[JValue]) -> R {
    let (a, b) = (raw(vm, args[0]), raw(vm, args[1]));
    Ok(JValue::Double(if b == 0 {
        if a == 0 {
            f64::NAN
        } else if a > 0 {
            f64::INFINITY
        } else {
            f64::NEG_INFINITY
        }
    } else {
        a as f64 / b as f64
    }))
}
/// ISO-8601, as `Duration.toIsoString()` writes it: `PT1H30M`, `-PT0.250S`, `PT0S`.
fn iso_string(millis: i64) -> String {
    if millis == INFINITE {
        return "PT9999999999999H".into();
    }
    if millis == NEGATIVE_INFINITE {
        return "-PT9999999999999H".into();
    }
    let negative = millis < 0;
    let total = millis.unsigned_abs();
    let (hours, minutes) = (total / 3_600_000, (total / 60_000) % 60);
    let (seconds, fraction) = ((total / 1_000) % 60, total % 1_000);
    let mut text = String::from(if negative { "-PT" } else { "PT" });
    if hours > 0 {
        text += &format!("{hours}H");
    }
    if minutes > 0 {
        text += &format!("{minutes}M");
    }
    if seconds > 0 || fraction > 0 || (hours == 0 && minutes == 0) {
        text += &seconds.to_string();
        if fraction > 0 {
            text += &format!(".{fraction:03}");
        }
        text.push('S');
    }
    text
}
fn to_iso_string(vm: &mut Vm, args: &[JValue]) -> R {
    let text = iso_string(raw(vm, args[0]));
    Ok(vm.alloc_string(&text))
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let entries: [(&'static str, &'static str, dexvm::vm::NativeFn); 19] = [
        ("getInWholeSeconds-impl", "(J)J", in_whole_seconds),
        ("getInWholeMinutes-impl", "(J)J", in_whole_minutes),
        ("getInWholeHours-impl", "(J)J", in_whole_hours),
        ("getInWholeDays-impl", "(J)J", in_whole_days),
        ("getInWholeMicroseconds-impl", "(J)J", in_whole_microseconds),
        ("toLong-impl", "(JLkotlin/time/DurationUnit;)J", to_long),
        ("toInt-impl", "(JLkotlin/time/DurationUnit;)I", to_int),
        ("toDouble-impl", "(JLkotlin/time/DurationUnit;)D", to_double),
        ("plus-LRDsOJo", "(JJ)J", plus),
        ("getAbsoluteValue-UwyO8pc", "(J)J", absolute),
        ("isInfinite-impl", "(J)Z", is_infinite),
        ("isFinite-impl", "(J)Z", is_finite),
        ("hashCode-impl", "(J)I", hash),
        ("equals-impl", "(JLjava/lang/Object;)Z", equals_object),
        ("times-UwyO8pc", "(JD)J", times_double),
        ("div-UwyO8pc", "(JD)J", div_double),
        ("div-LRDsOJo", "(JJ)D", div_duration),
        ("toIsoString-impl", "(J)Ljava/lang/String;", to_iso_string),
        // The boxed form: `(duration as Comparable<*>).hashCode()` and friends.
        ("hashCode", "()I", hash),
    ];
    for (name, sig, f) in entries {
        vm.register_native(NativeEntry {
            class: DURATION,
            name,
            sig,
            instance: name == "hashCode",
            f,
        })?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    fn unit_value(vm: &mut Vm, name: &str) -> JValue {
        vm.alloc_native(
            "Lkotlin/time/DurationUnit;",
            Native::Enum {
                name: name.into(),
                ordinal: 0,
            },
        )
        .unwrap()
    }
    fn call(vm: &mut Vm, name: &str, sig: &str, args: Vec<JValue>) -> JValue {
        vm.invoke_static(DURATION, name, sig, args).unwrap()
    }
    #[test]
    fn whole_units_truncate_toward_zero_and_keep_infinity() {
        let mut vm = vm();
        let sig = "(J)J";
        // 1 h 2 min 3.999 s
        let millis = 3_723_999;
        assert_eq!(
            call(
                &mut vm,
                "getInWholeSeconds-impl",
                sig,
                vec![JValue::Long(millis)]
            )
            .as_long(),
            3_723
        );
        assert_eq!(
            call(
                &mut vm,
                "getInWholeMinutes-impl",
                sig,
                vec![JValue::Long(millis)]
            )
            .as_long(),
            62
        );
        assert_eq!(
            call(
                &mut vm,
                "getInWholeHours-impl",
                sig,
                vec![JValue::Long(millis)]
            )
            .as_long(),
            1
        );
        assert_eq!(
            call(
                &mut vm,
                "getInWholeDays-impl",
                sig,
                vec![JValue::Long(millis)]
            )
            .as_long(),
            0
        );
        assert_eq!(
            call(
                &mut vm,
                "getInWholeMicroseconds-impl",
                sig,
                vec![JValue::Long(millis)]
            )
            .as_long(),
            3_723_999_000
        );
        assert_eq!(
            call(
                &mut vm,
                "getInWholeSeconds-impl",
                sig,
                vec![JValue::Long(-1_500)]
            )
            .as_long(),
            -1
        );
        assert_eq!(
            call(
                &mut vm,
                "getInWholeSeconds-impl",
                sig,
                vec![JValue::Long(INFINITE)]
            )
            .as_long(),
            i64::MAX
        );
        assert_eq!(
            call(
                &mut vm,
                "getInWholeDays-impl",
                sig,
                vec![JValue::Long(NEGATIVE_INFINITE)]
            )
            .as_long(),
            i64::MIN
        );
    }
    #[test]
    fn a_boxed_duration_reads_the_same() {
        let mut vm = vm();
        let boxed = vm.alloc_native(DURATION, Native::Duration(90_000)).unwrap();
        assert_eq!(
            call(&mut vm, "getInWholeSeconds-impl", "(J)J", vec![boxed]).as_long(),
            90
        );
        let same = vm.alloc_native(DURATION, Native::Duration(90_000)).unwrap();
        assert_eq!(
            call(
                &mut vm,
                "equals-impl",
                "(JLjava/lang/Object;)Z",
                vec![JValue::Long(90_000), same]
            )
            .as_int(),
            1
        );
        assert_eq!(
            call(
                &mut vm,
                "equals-impl",
                "(JLjava/lang/Object;)Z",
                vec![JValue::Long(1), same]
            )
            .as_int(),
            0
        );
    }
    #[test]
    fn conversions_to_a_unit() {
        let mut vm = vm();
        let seconds = unit_value(&mut vm, "SECONDS");
        let minutes = unit_value(&mut vm, "MINUTES");
        let nanos = unit_value(&mut vm, "NANOSECONDS");
        let long = "(JLkotlin/time/DurationUnit;)J";
        assert_eq!(
            call(
                &mut vm,
                "toLong-impl",
                long,
                vec![JValue::Long(150_500), seconds]
            )
            .as_long(),
            150
        );
        assert_eq!(
            call(
                &mut vm,
                "toLong-impl",
                long,
                vec![JValue::Long(150_500), minutes]
            )
            .as_long(),
            2
        );
        assert_eq!(
            call(&mut vm, "toLong-impl", long, vec![JValue::Long(2), nanos]).as_long(),
            2_000_000
        );
        assert_eq!(
            call(
                &mut vm,
                "toInt-impl",
                "(JLkotlin/time/DurationUnit;)I",
                vec![JValue::Long(INFINITE), seconds]
            )
            .as_int(),
            i32::MAX
        );
        match call(
            &mut vm,
            "toDouble-impl",
            "(JLkotlin/time/DurationUnit;)D",
            vec![JValue::Long(1_500), seconds],
        ) {
            JValue::Double(v) => assert!((v - 1.5).abs() < 1e-9),
            other => panic!("{other:?}"),
        }
        let bogus = vm
            .alloc_native(
                "Lkotlin/time/DurationUnit;",
                Native::Enum {
                    name: "FORTNIGHTS".into(),
                    ordinal: 9,
                },
            )
            .unwrap();
        assert!(vm
            .invoke_static(DURATION, "toLong-impl", long, vec![JValue::Long(1), bogus])
            .is_err());
    }
    #[test]
    fn arithmetic_and_checks() {
        let mut vm = vm();
        assert_eq!(
            call(
                &mut vm,
                "plus-LRDsOJo",
                "(JJ)J",
                vec![JValue::Long(1_000), JValue::Long(-250)]
            )
            .as_long(),
            750
        );
        assert_eq!(
            call(
                &mut vm,
                "plus-LRDsOJo",
                "(JJ)J",
                vec![JValue::Long(INFINITE), JValue::Long(-250)]
            )
            .as_long(),
            INFINITE
        );
        assert_eq!(
            call(
                &mut vm,
                "plus-LRDsOJo",
                "(JJ)J",
                vec![JValue::Long(i64::MAX - 1), JValue::Long(5)]
            )
            .as_long(),
            INFINITE
        );
        assert!(vm
            .invoke_static(
                DURATION,
                "plus-LRDsOJo",
                "(JJ)J",
                vec![JValue::Long(INFINITE), JValue::Long(NEGATIVE_INFINITE)]
            )
            .is_err());
        assert_eq!(
            call(
                &mut vm,
                "getAbsoluteValue-UwyO8pc",
                "(J)J",
                vec![JValue::Long(-42)]
            )
            .as_long(),
            42
        );
        assert_eq!(
            call(
                &mut vm,
                "getAbsoluteValue-UwyO8pc",
                "(J)J",
                vec![JValue::Long(NEGATIVE_INFINITE)]
            )
            .as_long(),
            INFINITE
        );
        assert_eq!(
            call(
                &mut vm,
                "isInfinite-impl",
                "(J)Z",
                vec![JValue::Long(INFINITE)]
            )
            .as_int(),
            1
        );
        assert_eq!(
            call(&mut vm, "isFinite-impl", "(J)Z", vec![JValue::Long(5)]).as_int(),
            1
        );
        assert_eq!(
            call(
                &mut vm,
                "times-UwyO8pc",
                "(JD)J",
                vec![JValue::Long(1_000), JValue::Double(1.5)]
            )
            .as_long(),
            1_500
        );
        assert_eq!(
            call(
                &mut vm,
                "div-UwyO8pc",
                "(JD)J",
                vec![JValue::Long(1_000), JValue::Double(4.0)]
            )
            .as_long(),
            250
        );
        assert_eq!(
            call(
                &mut vm,
                "div-UwyO8pc",
                "(JD)J",
                vec![JValue::Long(1_000), JValue::Double(0.0)]
            )
            .as_long(),
            INFINITE
        );
        match call(
            &mut vm,
            "div-LRDsOJo",
            "(JJ)D",
            vec![JValue::Long(3_000), JValue::Long(1_000)],
        ) {
            JValue::Double(v) => assert!((v - 3.0).abs() < 1e-9),
            other => panic!("{other:?}"),
        }
    }
    #[test]
    fn iso_strings() {
        assert_eq!(iso_string(5_400_000), "PT1H30M");
        assert_eq!(iso_string(-250), "-PT0.250S");
        assert_eq!(iso_string(0), "PT0S");
        assert_eq!(iso_string(61_005), "PT1M1.005S");
        assert_eq!(iso_string(INFINITE), "PT9999999999999H");
    }
}
