//! Calendar fields and conversions catalog extensions read from date-times:
//! LocalDateTime/ZonedDateTime getters and toLocalDate, MonthDay, and
//! Instant arithmetic by ChronoUnit.
use chrono::{DateTime, Datelike, NaiveDate, NaiveDateTime, Timelike, Utc};
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, Vm};
use dexvm::JValue;
type R = Result<JValue, NatErr>;
const LOCAL: &str = "Ljava/time/LocalDateTime;";
const ZONED: &str = "Ljava/time/ZonedDateTime;";
const MONTH_DAY: &str = "Ljava/time/MonthDay;";
const INSTANT: &str = "Ljava/time/Instant;";
const DAY_MS: i64 = 86_400_000;

fn error(vm: &mut Vm, message: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/time/DateTimeException;", message))
}
fn class_of(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    let class = vm
        .object_class(value)
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    Ok(vm.str_of(vm.classes[class as usize].descriptor).to_owned())
}
/// Wall-clock millis: a LocalDateTime's own, a ZonedDateTime's in its zone.
fn wall(vm: &mut Vm, value: JValue) -> Result<i64, NatErr> {
    if value.is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let Some(Native::EpochMillis(millis)) = vm.payload_of(value) else {
        return Err(error(vm, "Expected a date-time"));
    };
    if class_of(vm, value)? == ZONED {
        let zone = super::date_zone_compat::object_zone(vm, value)?;
        return super::date_zone_compat::local_millis(vm, zone, millis);
    }
    Ok(millis)
}
fn civil(vm: &mut Vm, value: JValue) -> Result<NaiveDateTime, NatErr> {
    let wall = wall(vm, value)?;
    DateTime::<Utc>::from_timestamp_millis(wall)
        .map(|d| d.naive_utc())
        .ok_or_else(|| error(vm, "Date exceeds supported range"))
}
macro_rules! field {
    ($name:ident, $get:expr) => {
        fn $name(vm: &mut Vm, args: &[JValue]) -> R {
            let value = civil(vm, args[0])?;
            Ok(JValue::Int($get(&value) as i32))
        }
    };
}
field!(year, |d: &NaiveDateTime| d.year());
field!(month, |d: &NaiveDateTime| d.month());
field!(day_of_month, |d: &NaiveDateTime| d.day());
field!(day_of_year, |d: &NaiveDateTime| d.ordinal());
field!(hour, |d: &NaiveDateTime| d.hour());
field!(minute, |d: &NaiveDateTime| d.minute());
field!(second, |d: &NaiveDateTime| d.second());
fn to_local_date(vm: &mut Vm, args: &[JValue]) -> R {
    let day = wall(vm, args[0])?.div_euclid(DAY_MS);
    super::local_date_compat::from_day(vm, day)
}
fn chrono_to_instant(vm: &mut Vm, args: &[JValue]) -> R {
    super::java_compat::local_instant(vm, args)
}

/// month * 32 + day, so Feb 29 survives until a year is chosen.
fn month_day_of(vm: &mut Vm, args: &[JValue]) -> R {
    let (month, day) = (args[0].as_int(), args[1].as_int());
    let max = match month {
        2 => 29,
        4 | 6 | 9 | 11 => 30,
        1..=12 => 31,
        _ => return Err(error(vm, "Invalid month")),
    };
    if !(1..=max).contains(&day) {
        return Err(error(vm, "Invalid day of month"));
    }
    vm.alloc_native(MONTH_DAY, Native::IntBox(month * 32 + day))
        .map_err(NatErr::Fatal)
}
fn month_day(vm: &mut Vm, value: JValue) -> Result<(u32, u32), NatErr> {
    match vm.payload_of(value) {
        Some(Native::IntBox(packed)) if packed >= 32 => {
            Ok(((packed / 32) as u32, (packed % 32) as u32))
        }
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
fn month_day_at_year(vm: &mut Vm, args: &[JValue]) -> R {
    let (month, day) = month_day(vm, args[0])?;
    let year = args[1].as_int();
    let date = NaiveDate::from_ymd_opt(year, month, day)
        .or_else(|| NaiveDate::from_ymd_opt(year, month, day - 1))
        .ok_or_else(|| error(vm, "Invalid year"))?;
    let epoch = NaiveDate::from_ymd_opt(1970, 1, 1).unwrap();
    super::local_date_compat::from_day(vm, (date - epoch).num_days())
}
fn month_day_month(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(month_day(vm, args[0])?.0 as i32))
}
fn month_day_day(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(month_day(vm, args[0])?.1 as i32))
}
fn month_day_text(vm: &mut Vm, args: &[JValue]) -> R {
    let (month, day) = month_day(vm, args[0])?;
    Ok(vm.alloc_string(&format!("--{month:02}-{day:02}")))
}
fn month_day_equals(vm: &mut Vm, args: &[JValue]) -> R {
    let left = month_day(vm, args[0])?;
    let same = !args[1].is_null_ref()
        && class_of(vm, args[1])? == MONTH_DAY
        && month_day(vm, args[1])? == left;
    Ok(JValue::Int(i32::from(same)))
}
fn month_day_hash(vm: &mut Vm, args: &[JValue]) -> R {
    let (month, day) = month_day(vm, args[0])?;
    Ok(JValue::Int(((month << 6) + day) as i32))
}

fn unit_nanos(vm: &mut Vm, unit: JValue) -> Result<i128, NatErr> {
    let name = match vm.payload_of(unit) {
        Some(Native::Str(name) | Native::Enum { name, .. }) => name,
        _ => vm.str_of_jvalue(unit).unwrap_or_default(),
    };
    Ok(match name.as_str() {
        "NANOS" => 1,
        "MICROS" => 1_000,
        "MILLIS" => 1_000_000,
        "SECONDS" => 1_000_000_000,
        "MINUTES" => 60_000_000_000,
        "HOURS" => 3_600_000_000_000,
        "HALF_DAYS" => 43_200_000_000_000,
        "DAYS" => 86_400_000_000_000,
        _ => {
            return Err(NatErr::Throw(vm.throwable_of(
                "Ljava/time/temporal/UnsupportedTemporalTypeException;",
                format!("Unsupported unit: {name}"),
            )))
        }
    })
}
fn instant_by_unit(vm: &mut Vm, args: &[JValue], sign: i128) -> R {
    let base = super::date_amount_compat::instant_nanos(vm, args[0])?;
    let step = unit_nanos(vm, args[2])?;
    let nanos = i128::from(args[1].as_long())
        .checked_mul(step)
        .and_then(|delta| base.checked_add(delta * sign))
        .ok_or_else(|| error(vm, "Instant exceeds supported range"))?;
    super::date_amount_compat::new_instant(vm, nanos)
}
fn instant_plus(vm: &mut Vm, args: &[JValue]) -> R {
    instant_by_unit(vm, args, 1)
}
fn instant_minus(vm: &mut Vm, args: &[JValue]) -> R {
    instant_by_unit(vm, args, -1)
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let getters: [(&str, dexvm::vm::NativeFn); 7] = [
        ("getYear", year),
        ("getMonthValue", month),
        ("getDayOfMonth", day_of_month),
        ("getDayOfYear", day_of_year),
        ("getHour", hour),
        ("getMinute", minute),
        ("getSecond", second),
    ];
    for class in [LOCAL, ZONED] {
        for (name, f) in getters {
            vm.register_native(NativeEntry {
                class,
                name,
                sig: "()I",
                instance: true,
                f,
            })?;
        }
        vm.register_native(NativeEntry {
            class,
            name: "toLocalDate",
            sig: "()Ljava/time/LocalDate;",
            instance: true,
            f: to_local_date,
        })?;
    }
    for (class, name, sig, instance, f) in [
        (
            "Ljava/time/chrono/ChronoLocalDateTime;",
            "toInstant",
            "(Ljava/time/ZoneOffset;)Ljava/time/Instant;",
            true,
            chrono_to_instant as dexvm::vm::NativeFn,
        ),
        (
            MONTH_DAY,
            "of",
            "(II)Ljava/time/MonthDay;",
            false,
            month_day_of,
        ),
        (
            MONTH_DAY,
            "atYear",
            "(I)Ljava/time/LocalDate;",
            true,
            month_day_at_year,
        ),
        (MONTH_DAY, "getMonthValue", "()I", true, month_day_month),
        (MONTH_DAY, "getDayOfMonth", "()I", true, month_day_day),
        (
            MONTH_DAY,
            "toString",
            "()Ljava/lang/String;",
            true,
            month_day_text,
        ),
        (
            MONTH_DAY,
            "equals",
            "(Ljava/lang/Object;)Z",
            true,
            month_day_equals,
        ),
        (MONTH_DAY, "hashCode", "()I", true, month_day_hash),
        (
            INSTANT,
            "plus",
            "(JLjava/time/temporal/TemporalUnit;)Ljava/time/Instant;",
            true,
            instant_plus,
        ),
        (
            INSTANT,
            "minus",
            "(JLjava/time/temporal/TemporalUnit;)Ljava/time/Instant;",
            true,
            instant_minus,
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
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        super::super::date_amount_compat::install(&mut vm).unwrap();
        super::super::date_zone_compat::install(&mut vm, "UTC").unwrap();
        super::super::local_date_compat::install(&mut vm).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    fn millis(text: &str) -> i64 {
        DateTime::parse_from_rfc3339(text)
            .unwrap()
            .timestamp_millis()
    }
    #[test]
    fn date_times_read_fields_on_their_own_wall_clock() {
        let mut vm = vm();
        let local = vm
            .alloc_native(LOCAL, Native::EpochMillis(millis("2024-02-29T23:30:15Z")))
            .unwrap();
        assert_eq!(year(&mut vm, &[local]).unwrap(), JValue::Int(2024));
        assert_eq!(day_of_year(&mut vm, &[local]).unwrap(), JValue::Int(60));
        assert_eq!(second(&mut vm, &[local]).unwrap(), JValue::Int(15));
        let zone = super::super::date_zone_compat::of_id(&mut vm, "Asia/Tokyo").unwrap();
        let zoned =
            super::super::date_zone_compat::zoned(&mut vm, millis("2024-02-29T23:30:00Z"), zone)
                .unwrap();
        assert_eq!(month(&mut vm, &[zoned]).unwrap(), JValue::Int(3));
        assert_eq!(day_of_month(&mut vm, &[zoned]).unwrap(), JValue::Int(1));
        assert_eq!(hour(&mut vm, &[zoned]).unwrap(), JValue::Int(8));
        let date = to_local_date(&mut vm, &[zoned]).unwrap();
        let day = super::super::local_date_compat::day(&mut vm, date).unwrap();
        assert_eq!(day, millis("2024-03-01T00:00:00Z") / DAY_MS);
        let before_epoch = vm.alloc_native(LOCAL, Native::EpochMillis(-1)).unwrap();
        let date = to_local_date(&mut vm, &[before_epoch]).unwrap();
        assert_eq!(
            super::super::local_date_compat::day(&mut vm, date).unwrap(),
            -1
        );
    }
    #[test]
    fn month_days_keep_leap_days_until_a_year_is_chosen() {
        let mut vm = vm();
        let leap = month_day_of(&mut vm, &[JValue::Int(2), JValue::Int(29)]).unwrap();
        let text = month_day_text(&mut vm, &[leap]).unwrap();
        assert_eq!(vm.str_of_jvalue(text).unwrap(), "--02-29");
        let plain = month_day_at_year(&mut vm, &[leap, JValue::Int(2023)]).unwrap();
        let day = super::super::local_date_compat::day(&mut vm, plain).unwrap();
        assert_eq!(day, millis("2023-02-28T00:00:00Z") / DAY_MS);
        let leap_year = month_day_at_year(&mut vm, &[leap, JValue::Int(2024)]).unwrap();
        let day = super::super::local_date_compat::day(&mut vm, leap_year).unwrap();
        assert_eq!(day, millis("2024-02-29T00:00:00Z") / DAY_MS);
        assert!(month_day_of(&mut vm, &[JValue::Int(4), JValue::Int(31)]).is_err());
        assert!(month_day_of(&mut vm, &[JValue::Int(13), JValue::Int(1)]).is_err());
    }
    #[test]
    fn instants_move_by_fixed_units_and_refuse_calendar_units() {
        let mut vm = vm();
        let start = super::super::date_amount_compat::new_instant(&mut vm, 0).unwrap();
        let days = vm
            .alloc_native(
                "Ljava/time/temporal/ChronoUnit;",
                Native::Str("DAYS".into()),
            )
            .unwrap();
        let back = instant_minus(&mut vm, &[start, JValue::Long(2), days]).unwrap();
        assert_eq!(
            super::super::date_amount_compat::instant_nanos(&mut vm, back).unwrap(),
            -2 * 86_400_000_000_000
        );
        let months = vm
            .alloc_native(
                "Ljava/time/temporal/ChronoUnit;",
                Native::Str("MONTHS".into()),
            )
            .unwrap();
        assert!(instant_plus(&mut vm, &[start, JValue::Long(1), months]).is_err());
        assert!(instant_plus(&mut vm, &[start, JValue::Long(i64::MAX), days]).is_err());
    }
}
