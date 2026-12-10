//! Signed Gregorian dates. Keep existing positive LocalDay payloads compatible;
//! negative epoch days use a traced, class-qualified LongBox rather than u32 wrap.
use chrono::{Datelike, Days, Months, NaiveDate};
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, Vm};
use dexvm::JValue;
type R = Result<JValue, NatErr>;
const DATE: &str = "Ljava/time/LocalDate;";
fn error(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.throwable_of(
        "Ljava/time/DateTimeException;",
        "Date outside supported calendar range",
    ))
}
fn epoch() -> NaiveDate {
    NaiveDate::from_ymd_opt(1970, 1, 1).unwrap()
}
pub(super) fn day(vm: &mut Vm, value: JValue) -> Result<i64, NatErr> {
    match vm.payload_of(value) {
        Some(Native::LocalDay(d)) => Ok(i64::from(d)),
        Some(Native::LongBox(d)) => Ok(d),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
pub(super) fn from_day(vm: &mut Vm, day: i64) -> R {
    if epoch()
        .checked_add_signed(chrono::Duration::try_days(day).ok_or_else(|| error(vm))?)
        .is_none()
    {
        return Err(error(vm));
    }
    let payload = match u32::try_from(day) {
        Ok(d) => Native::LocalDay(d),
        Err(_) => Native::LongBox(day),
    };
    vm.alloc_native(DATE, payload).map_err(NatErr::Fatal)
}
fn calendar(vm: &mut Vm, value: JValue) -> Result<NaiveDate, NatErr> {
    let day = day(vm, value)?;
    epoch()
        .checked_add_signed(chrono::Duration::try_days(day).ok_or_else(|| error(vm))?)
        .ok_or_else(|| error(vm))
}
fn of(vm: &mut Vm, args: &[JValue]) -> R {
    let date = NaiveDate::from_ymd_opt(
        args[0].as_int(),
        args[1].as_int() as u32,
        args[2].as_int() as u32,
    )
    .ok_or_else(|| error(vm))?;
    from_day(vm, (date - epoch()).num_days())
}
fn parse_iso(vm: &mut Vm, args: &[JValue]) -> R {
    let text = vm
        .str_of_jvalue(args[0])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    if text.len() > 32 {
        return Err(error(vm));
    }
    let date = NaiveDate::parse_from_str(&text, "%Y-%m-%d").map_err(|_| {
        NatErr::Throw(vm.throwable_of(
            "Ljava/time/format/DateTimeParseException;",
            "Invalid ISO date",
        ))
    })?;
    // Java rejects lenient widths and whitespace.
    if date.to_string() != text {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/time/format/DateTimeParseException;",
            "Invalid ISO date",
        )));
    }
    from_day(vm, (date - epoch()).num_days())
}
fn of_epoch(vm: &mut Vm, args: &[JValue]) -> R {
    from_day(vm, args[0].as_long())
}
fn epoch_day(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(day(vm, args[0])?))
}
fn text(vm: &mut Vm, args: &[JValue]) -> R {
    let date = calendar(vm, args[0])?;
    Ok(vm.alloc_string(&date.to_string()))
}
fn plus_days(vm: &mut Vm, args: &[JValue]) -> R {
    let d = calendar(vm, args[0])?.checked_add_days(Days::new(args[1].as_long().unsigned_abs()));
    let date = if args[1].as_long() < 0 {
        calendar(vm, args[0])?.checked_sub_days(Days::new(args[1].as_long().unsigned_abs()))
    } else {
        d
    }
    .ok_or_else(|| error(vm))?;
    from_day(vm, (date - epoch()).num_days())
}
fn minus_days(vm: &mut Vm, args: &[JValue]) -> R {
    let amount = args[1].as_long().checked_neg().ok_or_else(|| error(vm))?;
    plus_days(vm, &[args[0], JValue::Long(amount)])
}
fn months(vm: &mut Vm, args: &[JValue], years: bool) -> R {
    let amount = args[1]
        .as_long()
        .checked_mul(if years { 12 } else { 1 })
        .ok_or_else(|| error(vm))?;
    let count = u32::try_from(amount.unsigned_abs()).map_err(|_| error(vm))?;
    let date = calendar(vm, args[0])?;
    let date = if amount < 0 {
        date.checked_sub_months(Months::new(count))
    } else {
        date.checked_add_months(Months::new(count))
    }
    .ok_or_else(|| error(vm))?;
    from_day(vm, (date - epoch()).num_days())
}
fn plus_months(vm: &mut Vm, args: &[JValue]) -> R {
    months(vm, args, false)
}
fn plus_years(vm: &mut Vm, args: &[JValue]) -> R {
    months(vm, args, true)
}
fn negated(vm: &mut Vm, args: &[JValue], scale: i64) -> Result<[JValue; 2], NatErr> {
    let amount = args[1]
        .as_long()
        .checked_mul(scale)
        .and_then(i64::checked_neg)
        .ok_or_else(|| error(vm))?;
    Ok([args[0], JValue::Long(amount)])
}
fn minus_months(vm: &mut Vm, args: &[JValue]) -> R {
    let args = negated(vm, args, 1)?;
    months(vm, &args, false)
}
fn minus_years(vm: &mut Vm, args: &[JValue]) -> R {
    let args = negated(vm, args, 1)?;
    months(vm, &args, true)
}
fn plus_weeks(vm: &mut Vm, args: &[JValue]) -> R {
    let amount = args[1].as_long().checked_mul(7).ok_or_else(|| error(vm))?;
    plus_days(vm, &[args[0], JValue::Long(amount)])
}
fn minus_weeks(vm: &mut Vm, args: &[JValue]) -> R {
    let args = negated(vm, args, 7)?;
    plus_days(vm, &args)
}
fn year(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(calendar(vm, args[0])?.year()))
}
fn month(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(calendar(vm, args[0])?.month() as i32))
}
fn day_month(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(calendar(vm, args[0])?.day() as i32))
}
fn start(vm: &mut Vm, args: &[JValue]) -> R {
    let millis = day(vm, args[0])?
        .checked_mul(86_400_000)
        .ok_or_else(|| error(vm))?;
    vm.alloc_native("Ljava/time/LocalDateTime;", Native::EpochMillis(millis))
        .map_err(NatErr::Fatal)
}
fn class_of(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    let class = vm
        .object_class(value)
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    Ok(vm.str_of(vm.classes[class as usize].descriptor).to_owned())
}
fn unobtainable(vm: &mut Vm, target: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of(
        "Ljava/time/DateTimeException;",
        format!("Unable to obtain {target} from TemporalAccessor"),
    ))
}
/// The date of a LocalDate or LocalDateTime accessor.
fn accessor_day(vm: &mut Vm, value: JValue, target: &str) -> Result<i64, NatErr> {
    match (class_of(vm, value)?.as_str(), vm.payload_of(value)) {
        (DATE, _) => day(vm, value),
        ("Ljava/time/LocalDateTime;", Some(Native::EpochMillis(wall))) => {
            Ok(wall.div_euclid(86_400_000))
        }
        _ => Err(unobtainable(vm, target)),
    }
}
fn from_accessor(vm: &mut Vm, args: &[JValue]) -> R {
    if class_of(vm, args[0])? == DATE {
        return Ok(args[0]);
    }
    let day = accessor_day(vm, args[0], "LocalDate")?;
    from_day(vm, day)
}
fn compare_dates(vm: &mut Vm, args: &[JValue]) -> R {
    if class_of(vm, args[1])? != DATE {
        return Err(NatErr::Throw(
            vm.throwable_of("Ljava/lang/ClassCastException;", "Not a LocalDate"),
        ));
    }
    let (left, right) = (day(vm, args[0])?, day(vm, args[1])?);
    Ok(JValue::Int(left.cmp(&right) as i32))
}
fn dates_equal(vm: &mut Vm, args: &[JValue]) -> R {
    if args[1].is_null_ref() || class_of(vm, args[1])? != DATE {
        return Ok(JValue::Int(0));
    }
    Ok(JValue::Int(i32::from(
        day(vm, args[0])? == day(vm, args[1])?,
    )))
}
fn date_hash(vm: &mut Vm, args: &[JValue]) -> R {
    let date = calendar(vm, args[0])?;
    // Java's LocalDate.hashCode.
    let (year, month, day) = (date.year(), date.month() as i32, date.day() as i32);
    Ok(JValue::Int(
        (year & !0x7FF)
            ^ (year
                .wrapping_shl(11)
                .wrapping_add(month << 6)
                .wrapping_add(day)),
    ))
}
fn before(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(
        compare_dates(vm, args)?.as_int() < 0,
    )))
}
fn after(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(
        compare_dates(vm, args)?.as_int() > 0,
    )))
}

const YEAR_MONTH: &str = "Ljava/time/YearMonth;";
/// A YearMonth is its count of months since year 0: year * 12 + month - 1.
fn year_month(vm: &mut Vm, months: i64) -> R {
    if !(-262_143 * 12..262_144 * 12).contains(&months) {
        return Err(error(vm));
    }
    vm.alloc_native(YEAR_MONTH, Native::LongBox(months))
        .map_err(NatErr::Fatal)
}
fn months_of(vm: &mut Vm, value: JValue) -> Result<i64, NatErr> {
    match vm.payload_of(value) {
        Some(Native::LongBox(months)) if class_of(vm, value)? == YEAR_MONTH => Ok(months),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
fn year_month_of(vm: &mut Vm, args: &[JValue]) -> R {
    let (year, month) = (i64::from(args[0].as_int()), args[1].as_int());
    if !(1..=12).contains(&month) {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/time/DateTimeException;",
            format!("Invalid value for MonthOfYear: {month}"),
        )));
    }
    year_month(vm, year * 12 + i64::from(month) - 1)
}
fn year_month_from(vm: &mut Vm, args: &[JValue]) -> R {
    if class_of(vm, args[0])? == YEAR_MONTH {
        return Ok(args[0]);
    }
    let day = accessor_day(vm, args[0], "YearMonth")?;
    let date = epoch()
        .checked_add_signed(chrono::Duration::try_days(day).ok_or_else(|| error(vm))?)
        .ok_or_else(|| error(vm))?;
    year_month(vm, i64::from(date.year()) * 12 + i64::from(date.month0()))
}
fn year_month_now(vm: &mut Vm, args: &[JValue]) -> R {
    let (sig, values) = if args.is_empty() {
        ("()Ljava/time/LocalDate;", vec![])
    } else {
        ("(Ljava/time/ZoneId;)Ljava/time/LocalDate;", vec![args[0]])
    };
    let today = vm
        .invoke_static(DATE, "now", sig, values)
        .map_err(|e| match e {
            JvmError::Uncaught(id) => NatErr::Throw(id),
            e => NatErr::Fatal(e),
        })?;
    year_month_from(vm, &[today])
}
fn year_month_year(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(months_of(vm, args[0])?.div_euclid(12) as i32))
}
fn year_month_month(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(
        months_of(vm, args[0])?.rem_euclid(12) as i32 + 1,
    ))
}
fn year_month_compare(vm: &mut Vm, args: &[JValue]) -> R {
    if class_of(vm, args[1])? != YEAR_MONTH {
        return Err(NatErr::Throw(
            vm.throwable_of("Ljava/lang/ClassCastException;", "Not a YearMonth"),
        ));
    }
    let (left, right) = (months_of(vm, args[0])?, months_of(vm, args[1])?);
    Ok(JValue::Int(left.cmp(&right) as i32))
}
fn year_month_equal(vm: &mut Vm, args: &[JValue]) -> R {
    if args[1].is_null_ref() || class_of(vm, args[1])? != YEAR_MONTH {
        return Ok(JValue::Int(0));
    }
    Ok(JValue::Int(i32::from(
        months_of(vm, args[0])? == months_of(vm, args[1])?,
    )))
}
fn year_month_hash(vm: &mut Vm, args: &[JValue]) -> R {
    let months = months_of(vm, args[0])?;
    // Java's YearMonth.hashCode: year ^ (month << 27).
    let (year, month) = (
        months.div_euclid(12) as i32,
        months.rem_euclid(12) as i32 + 1,
    );
    Ok(JValue::Int(year ^ (month << 27)))
}
fn year_month_text(vm: &mut Vm, args: &[JValue]) -> R {
    let months = months_of(vm, args[0])?;
    let (year, month) = (months.div_euclid(12), months.rem_euclid(12) + 1);
    let year = if year.abs() < 1000 {
        format!("{}{:04}", if year < 0 { "-" } else { "" }, year.abs())
    } else if year > 9999 {
        format!("+{year}")
    } else {
        year.to_string()
    };
    Ok(vm.alloc_string(&format!("{year}-{month:02}")))
}
fn year_month_plus(vm: &mut Vm, args: &[JValue]) -> R {
    let months = months_of(vm, args[0])?;
    let next = months
        .checked_add(args[1].as_long())
        .ok_or_else(|| error(vm))?;
    year_month(vm, next)
}
fn year_month_minus(vm: &mut Vm, args: &[JValue]) -> R {
    let delta = args[1].as_long().checked_neg().ok_or_else(|| error(vm))?;
    year_month_plus(vm, &[args[0], JValue::Long(delta)])
}
fn year_month_plus_years(vm: &mut Vm, args: &[JValue]) -> R {
    let delta = args[1].as_long().checked_mul(12).ok_or_else(|| error(vm))?;
    year_month_plus(vm, &[args[0], JValue::Long(delta)])
}
fn year_month_day(vm: &mut Vm, args: &[JValue]) -> R {
    let months = months_of(vm, args[0])?;
    let date = NaiveDate::from_ymd_opt(
        months.div_euclid(12) as i32,
        months.rem_euclid(12) as u32 + 1,
        args[1].as_int() as u32,
    )
    .ok_or_else(|| error(vm))?;
    from_day(vm, (date - epoch()).num_days())
}
fn year_month_length(vm: &mut Vm, args: &[JValue]) -> R {
    let months = months_of(vm, args[0])?;
    let first = NaiveDate::from_ymd_opt(
        months.div_euclid(12) as i32,
        months.rem_euclid(12) as u32 + 1,
        1,
    )
    .ok_or_else(|| error(vm))?;
    let next = first
        .checked_add_months(Months::new(1))
        .ok_or_else(|| error(vm))?;
    Ok(JValue::Int((next - first).num_days() as i32))
}
fn year_month_end(vm: &mut Vm, args: &[JValue]) -> R {
    let length = year_month_length(vm, args)?;
    year_month_day(vm, &[args[0], length])
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for (class, name, sig, instance, f) in [
        (
            DATE,
            "from",
            "(Ljava/time/temporal/TemporalAccessor;)Ljava/time/LocalDate;",
            false,
            from_accessor as dexvm::vm::NativeFn,
        ),
        (
            DATE,
            "compareTo",
            "(Ljava/lang/Object;)I",
            true,
            compare_dates,
        ),
        (
            DATE,
            "compareTo",
            "(Ljava/time/chrono/ChronoLocalDate;)I",
            true,
            compare_dates,
        ),
        (
            DATE,
            "isBefore",
            "(Ljava/time/chrono/ChronoLocalDate;)Z",
            true,
            before,
        ),
        (
            DATE,
            "isAfter",
            "(Ljava/time/chrono/ChronoLocalDate;)Z",
            true,
            after,
        ),
        (DATE, "equals", "(Ljava/lang/Object;)Z", true, dates_equal),
        (DATE, "hashCode", "()I", true, date_hash),
        (
            YEAR_MONTH,
            "of",
            "(II)Ljava/time/YearMonth;",
            false,
            year_month_of,
        ),
        (
            YEAR_MONTH,
            "from",
            "(Ljava/time/temporal/TemporalAccessor;)Ljava/time/YearMonth;",
            false,
            year_month_from,
        ),
        (
            YEAR_MONTH,
            "now",
            "()Ljava/time/YearMonth;",
            false,
            year_month_now,
        ),
        (
            YEAR_MONTH,
            "now",
            "(Ljava/time/ZoneId;)Ljava/time/YearMonth;",
            false,
            year_month_now,
        ),
        (YEAR_MONTH, "getYear", "()I", true, year_month_year),
        (YEAR_MONTH, "getMonthValue", "()I", true, year_month_month),
        (
            YEAR_MONTH,
            "compareTo",
            "(Ljava/time/YearMonth;)I",
            true,
            year_month_compare,
        ),
        (
            YEAR_MONTH,
            "compareTo",
            "(Ljava/lang/Object;)I",
            true,
            year_month_compare,
        ),
        (
            YEAR_MONTH,
            "isBefore",
            "(Ljava/time/YearMonth;)Z",
            true,
            |vm, args| {
                Ok(JValue::Int(i32::from(
                    year_month_compare(vm, args)?.as_int() < 0,
                )))
            },
        ),
        (
            YEAR_MONTH,
            "isAfter",
            "(Ljava/time/YearMonth;)Z",
            true,
            |vm, args| {
                Ok(JValue::Int(i32::from(
                    year_month_compare(vm, args)?.as_int() > 0,
                )))
            },
        ),
        (
            YEAR_MONTH,
            "equals",
            "(Ljava/lang/Object;)Z",
            true,
            year_month_equal,
        ),
        (YEAR_MONTH, "hashCode", "()I", true, year_month_hash),
        (
            YEAR_MONTH,
            "toString",
            "()Ljava/lang/String;",
            true,
            year_month_text,
        ),
        (
            YEAR_MONTH,
            "plusMonths",
            "(J)Ljava/time/YearMonth;",
            true,
            year_month_plus,
        ),
        (
            YEAR_MONTH,
            "minusMonths",
            "(J)Ljava/time/YearMonth;",
            true,
            year_month_minus,
        ),
        (
            YEAR_MONTH,
            "plusYears",
            "(J)Ljava/time/YearMonth;",
            true,
            year_month_plus_years,
        ),
        (
            YEAR_MONTH,
            "atDay",
            "(I)Ljava/time/LocalDate;",
            true,
            year_month_day,
        ),
        (
            YEAR_MONTH,
            "atEndOfMonth",
            "()Ljava/time/LocalDate;",
            true,
            year_month_end,
        ),
        (YEAR_MONTH, "lengthOfMonth", "()I", true, year_month_length),
    ] {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })?;
    }
    for (name, sig, instance, f) in [
        (
            "of",
            "(III)Ljava/time/LocalDate;",
            false,
            of as dexvm::vm::NativeFn,
        ),
        (
            "parse",
            "(Ljava/lang/CharSequence;)Ljava/time/LocalDate;",
            false,
            parse_iso,
        ),
        ("ofEpochDay", "(J)Ljava/time/LocalDate;", false, of_epoch),
        ("toEpochDay", "()J", true, epoch_day),
        ("toString", "()Ljava/lang/String;", true, text),
        ("plusDays", "(J)Ljava/time/LocalDate;", true, plus_days),
        ("minusDays", "(J)Ljava/time/LocalDate;", true, minus_days),
        ("plusMonths", "(J)Ljava/time/LocalDate;", true, plus_months),
        ("plusYears", "(J)Ljava/time/LocalDate;", true, plus_years),
        (
            "minusMonths",
            "(J)Ljava/time/LocalDate;",
            true,
            minus_months,
        ),
        ("minusYears", "(J)Ljava/time/LocalDate;", true, minus_years),
        ("plusWeeks", "(J)Ljava/time/LocalDate;", true, plus_weeks),
        ("minusWeeks", "(J)Ljava/time/LocalDate;", true, minus_weeks),
        ("getYear", "()I", true, year),
        ("getMonthValue", "()I", true, month),
        ("getDayOfMonth", "()I", true, day_month),
        ("atStartOfDay", "()Ljava/time/LocalDateTime;", true, start),
    ] {
        vm.register_native(NativeEntry {
            class: DATE,
            name,
            sig,
            instance,
            f,
        })?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn subtracting_months_years_and_weeks_mirrors_adding() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let shown = |vm: &mut Vm, value: JValue| {
            let rendered = text(vm, &[value]).unwrap();
            vm.str_of_jvalue(rendered).unwrap()
        };
        let date = of(
            &mut vm,
            &[JValue::Int(2024), JValue::Int(3), JValue::Int(31)],
        )
        .unwrap();
        let february = minus_months(&mut vm, &[date, JValue::Long(1)]).unwrap();
        assert_eq!(shown(&mut vm, february), "2024-02-29");
        let earlier = minus_years(&mut vm, &[february, JValue::Long(1)]).unwrap();
        assert_eq!(shown(&mut vm, earlier), "2023-02-28");
        let week = minus_weeks(&mut vm, &[date, JValue::Long(2)]).unwrap();
        assert_eq!(shown(&mut vm, week), "2024-03-17");
        let back = plus_weeks(&mut vm, &[week, JValue::Long(2)]).unwrap();
        assert_eq!(day(&mut vm, back).unwrap(), day(&mut vm, date).unwrap());
        assert!(minus_years(&mut vm, &[date, JValue::Long(i64::MIN)]).is_err());
    }
    #[test]
    fn signed_dates_cross_epoch_and_month_year_math_clamps_leap_days() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let date = of(
            &mut vm,
            &[JValue::Int(1969), JValue::Int(12), JValue::Int(31)],
        )
        .unwrap();
        assert_eq!(epoch_day(&mut vm, &[date]).unwrap(), JValue::Long(-1));
        let rendered = text(&mut vm, &[date]).unwrap();
        assert_eq!(vm.str_of_jvalue(rendered).unwrap(), "1969-12-31");
        let next = plus_days(&mut vm, &[date, JValue::Long(1)]).unwrap();
        assert_eq!(day(&mut vm, next).unwrap(), 0);
        let leap = of(
            &mut vm,
            &[JValue::Int(2024), JValue::Int(2), JValue::Int(29)],
        )
        .unwrap();
        let next = plus_years(&mut vm, &[leap, JValue::Long(1)]).unwrap();
        let rendered = text(&mut vm, &[next]).unwrap();
        assert_eq!(vm.str_of_jvalue(rendered).unwrap(), "2025-02-28");
        let jan = of(
            &mut vm,
            &[JValue::Int(2024), JValue::Int(1), JValue::Int(31)],
        )
        .unwrap();
        let feb = plus_months(&mut vm, &[jan, JValue::Long(1)]).unwrap();
        assert_eq!(day(&mut vm, feb).unwrap(), day(&mut vm, leap).unwrap());
        assert!(of(
            &mut vm,
            &[JValue::Int(2023), JValue::Int(2), JValue::Int(29)]
        )
        .is_err());
        assert!(plus_days(&mut vm, &[date, JValue::Long(i64::MAX)]).is_err());
        assert!(minus_days(&mut vm, &[date, JValue::Long(i64::MIN)]).is_err());
        for invalid in ["2024-02-30", "2024-2-9", "2024-02-29 "] {
            let value = vm.alloc_string(invalid);
            assert!(parse_iso(&mut vm, &[value]).is_err());
        }
    }
    #[test]
    fn pre_epoch_dates_keep_formatter_zone_and_day_of_week_semantics() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        super::super::locale_compat::install(&mut vm).unwrap();
        super::super::date_compat::install(&mut vm).unwrap();
        super::super::date_zone_compat::install(&mut vm, "America/Los_Angeles").unwrap();
        install(&mut vm).unwrap();
        let pattern = vm.alloc_string("yyyy-MM-dd");
        let fmt = vm
            .invoke_static(
                "Ljava/time/format/DateTimeFormatter;",
                "ofPattern",
                "(Ljava/lang/String;)Ljava/time/format/DateTimeFormatter;",
                vec![pattern],
            )
            .unwrap();
        let text = vm.alloc_string("1969-12-31");
        let date=vm.invoke_static(DATE,"parse","(Ljava/lang/CharSequence;Ljava/time/format/DateTimeFormatter;)Ljava/time/LocalDate;",vec![text,fmt]).unwrap();
        let rendered = vm
            .invoke_virtual_args(
                date,
                "format",
                "(Ljava/time/format/DateTimeFormatter;)Ljava/lang/String;",
                vec![fmt],
            )
            .unwrap();
        assert_eq!(vm.str_of_jvalue(rendered).unwrap(), "1969-12-31");
        let zone = super::super::date_zone_compat::of_id(&mut vm, "America/Los_Angeles").unwrap();
        let zoned = vm
            .invoke_virtual_args(
                date,
                "atStartOfDay",
                "(Ljava/time/ZoneId;)Ljava/time/ZonedDateTime;",
                vec![zone],
            )
            .unwrap();
        assert!(matches!(vm.payload_of(zoned),Some(Native::EpochMillis(m)) if m == -57_600_000));
        let weekday = vm
            .invoke_virtual(date, "getDayOfWeek", "()Ljava/time/DayOfWeek;")
            .unwrap();
        assert_eq!(
            vm.invoke_virtual(weekday, "getValue", "()I").unwrap(),
            JValue::Int(3)
        );
    }
}
