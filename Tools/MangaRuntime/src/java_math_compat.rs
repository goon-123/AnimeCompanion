//! java.math.RoundingMode and the BigDecimal operations that take it.
//!
//! The pinned VM has BigDecimal but no RoundingMode class, so any
//! `setScale(2, RoundingMode.HALF_UP)` stopped at the static field read.
//! Keiyoushi's shared Markdown description builder rounds ratings that way,
//! which broke series details for every source that shows a rating. The VM's
//! own setScale and divide also ignored the mode; these follow Java exactly.
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, Native},
    FieldRef, NatErr, NativeEntry, Vm,
};
use dexvm::JValue;
use num_bigint::{BigInt, Sign};
use std::cmp::Ordering;

type R = Result<JValue, NatErr>;
const MODE: &str = "Ljava/math/RoundingMode;";
const DECIMAL: &str = "Ljava/math/BigDecimal;";
const BIG_INTEGER: &str = "Ljava/math/BigInteger;";
/// Java's order, which is also the legacy BigDecimal.ROUND_* int value.
const MODES: [&str; 8] = [
    "UP",
    "DOWN",
    "CEILING",
    "FLOOR",
    "HALF_UP",
    "HALF_DOWN",
    "HALF_EVEN",
    "UNNECESSARY",
];
const UNNECESSARY: usize = 7;

#[derive(Clone, Debug, PartialEq)]
struct Dec {
    unscaled: BigInt,
    scale: i32,
}

fn arithmetic(vm: &mut Vm, message: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/lang/ArithmeticException;", message))
}
fn dec(vm: &mut Vm, value: JValue) -> Result<Dec, NatErr> {
    match vm.payload_of(value) {
        Some(Native::BigDecimal { unscaled, scale }) => Ok(Dec { unscaled, scale }),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}
fn alloc(vm: &mut Vm, value: Dec) -> R {
    vm.alloc_native(
        DECIMAL,
        Native::BigDecimal {
            unscaled: value.unscaled,
            scale: value.scale,
        },
    )
    .map_err(NatErr::Fatal)
}
fn init(vm: &mut Vm, this: JValue, value: Dec) -> R {
    if this.is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.arena.objects[this.as_obj() as usize].native = Some(Native::BigDecimal {
        unscaled: value.unscaled,
        scale: value.scale,
    });
    Ok(JValue::Null)
}
fn mode(vm: &mut Vm, value: JValue) -> Result<usize, NatErr> {
    match vm.payload_of(value) {
        Some(Native::Enum { ordinal, .. }) if (0..8).contains(&ordinal) => Ok(ordinal as usize),
        Some(_) => Err(NatErr::Throw(vm.err_iae("Expected RoundingMode"))),
        None => Err(NatErr::Throw(vm.err_npe())),
    }
}
fn legacy_mode(vm: &mut Vm, value: JValue) -> Result<usize, NatErr> {
    let value = value.as_int();
    if (0..8).contains(&value) {
        Ok(value as usize)
    } else {
        Err(NatErr::Throw(vm.err_iae("Invalid rounding mode")))
    }
}
fn double(value: JValue) -> f64 {
    match value {
        JValue::Double(value) => value,
        JValue::Float(value) => f64::from(value),
        _ => f64::NAN,
    }
}
fn ten_pow(exponent: u32) -> BigInt {
    BigInt::from(10u32).pow(exponent)
}

/// `numerator / divisor` rounded by `mode`; None when the mode is
/// UNNECESSARY and the division is inexact.
fn round_div(numerator: &BigInt, divisor: &BigInt, mode: usize) -> Option<BigInt> {
    let quotient = numerator / divisor;
    let remainder = numerator % divisor;
    if remainder.sign() == Sign::NoSign {
        return Some(quotient);
    }
    let negative = (numerator.sign() == Sign::Minus) != (divisor.sign() == Sign::Minus);
    let half = (remainder.magnitude() * 2u32).cmp(divisor.magnitude());
    let odd = quotient.magnitude() % 2u32 == 1u32.into();
    let away = match mode {
        0 => true,
        1 => false,
        2 => !negative,
        3 => negative,
        4 => half != Ordering::Less,
        5 => half == Ordering::Greater,
        6 => half == Ordering::Greater || (half == Ordering::Equal && odd),
        _ => return None,
    };
    Some(if away {
        quotient + if negative { -1 } else { 1 }
    } else {
        quotient
    })
}
fn rescale(value: &Dec, scale: i32, mode: usize) -> Option<Dec> {
    let unscaled = match scale.cmp(&value.scale) {
        Ordering::Equal => value.unscaled.clone(),
        Ordering::Greater => &value.unscaled * ten_pow((scale - value.scale) as u32),
        Ordering::Less => round_div(
            &value.unscaled,
            &ten_pow((value.scale - scale) as u32),
            mode,
        )?,
    };
    Some(Dec { unscaled, scale })
}
/// `a / b` at `scale`, rounded by `mode`.
fn divide_at(a: &Dec, b: &Dec, scale: i32, mode: usize) -> Option<Dec> {
    // a/b = (ua/ub) * 10^(sb - sa); scaled by 10^scale.
    let shift = scale - a.scale + b.scale;
    let (numerator, divisor) = if shift >= 0 {
        (&a.unscaled * ten_pow(shift as u32), b.unscaled.clone())
    } else {
        (a.unscaled.clone(), &b.unscaled * ten_pow((-shift) as u32))
    };
    Some(Dec {
        unscaled: round_div(&numerator, &divisor, mode)?,
        scale,
    })
}
fn gcd(mut a: BigInt, mut b: BigInt) -> BigInt {
    while b.sign() != Sign::NoSign {
        let r = &a % &b;
        a = b;
        b = r;
    }
    if a.sign() == Sign::Minus {
        -a
    } else {
        a
    }
}
/// Java's exact `divide(BigDecimal)`: the quotient at the smallest scale
/// from the preferred `a.scale - b.scale` up that holds it exactly, or None
/// for a non-terminating decimal expansion.
fn divide_exact(a: &Dec, b: &Dec) -> Option<Dec> {
    let preferred = a.scale - b.scale;
    if a.unscaled.sign() == Sign::NoSign {
        return Some(Dec {
            unscaled: BigInt::from(0),
            scale: preferred.max(0),
        });
    }
    let common = gcd(a.unscaled.clone(), b.unscaled.clone());
    let mut denominator = (&b.unscaled / &common).magnitude().clone();
    let (mut twos, mut fives) = (0u32, 0u32);
    while &denominator % 2u32 == 0u32.into() {
        denominator /= 2u32;
        twos += 1;
    }
    while &denominator % 5u32 == 0u32.into() {
        denominator /= 5u32;
        fives += 1;
    }
    if denominator != 1u32.into() {
        return None;
    }
    let digits = twos.max(fives) as i32;
    divide_at(a, b, preferred + digits, UNNECESSARY)
}

fn rounding_constant(vm: &mut Vm, name: &str) -> R {
    let field = FieldRef {
        class_desc: vm.intern(MODE),
        name: vm.intern(name),
        ty: vm.intern(MODE),
    };
    vm.static_field_get(field).map_err(NatErr::Fatal)
}
fn mode_values(vm: &mut Vm, _: &[JValue]) -> R {
    let values = MODES
        .into_iter()
        .map(|name| rounding_constant(vm, name))
        .collect::<Result<Vec<_>, _>>()?;
    vm.alloc_native(
        "[Ljava/math/RoundingMode;",
        Native::Array(ArrayData::Obj(values)),
    )
    .map_err(NatErr::Fatal)
}
fn mode_value_of_name(vm: &mut Vm, args: &[JValue]) -> R {
    let name = vm
        .str_of_jvalue(args[0])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    if !MODES.contains(&name.as_str()) {
        return Err(NatErr::Throw(vm.err_iae(format!(
            "No enum constant java.math.RoundingMode.{name}"
        ))));
    }
    rounding_constant(vm, &name)
}
fn mode_value_of_int(vm: &mut Vm, args: &[JValue]) -> R {
    let index = legacy_mode(vm, args[0])?;
    rounding_constant(vm, MODES[index])
}
fn mode_name(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Enum { name, .. }) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    Ok(vm.alloc_string(&name))
}

fn set_scale_with(vm: &mut Vm, args: &[JValue], mode: usize) -> R {
    let value = dec(vm, args[0])?;
    match rescale(&value, args[1].as_int(), mode) {
        Some(value) => alloc(vm, value),
        None => Err(arithmetic(vm, "Rounding necessary")),
    }
}
fn set_scale_mode(vm: &mut Vm, args: &[JValue]) -> R {
    let mode = mode(vm, args[2])?;
    set_scale_with(vm, args, mode)
}
fn set_scale_legacy(vm: &mut Vm, args: &[JValue]) -> R {
    let mode = legacy_mode(vm, args[2])?;
    set_scale_with(vm, args, mode)
}
fn set_scale_exact(vm: &mut Vm, args: &[JValue]) -> R {
    set_scale_with(vm, args, UNNECESSARY)
}
fn divisor(vm: &mut Vm, value: JValue) -> Result<Dec, NatErr> {
    let value = dec(vm, value)?;
    if value.unscaled.sign() == Sign::NoSign {
        return Err(arithmetic(vm, "Division by zero"));
    }
    Ok(value)
}
fn divide_rounded(vm: &mut Vm, a: JValue, b: JValue, scale: Option<i32>, mode: usize) -> R {
    let a = dec(vm, a)?;
    let b = divisor(vm, b)?;
    match divide_at(&a, &b, scale.unwrap_or(a.scale), mode) {
        Some(value) => alloc(vm, value),
        None => Err(arithmetic(vm, "Rounding necessary")),
    }
}
fn divide_mode(vm: &mut Vm, args: &[JValue]) -> R {
    let mode = mode(vm, args[2])?;
    divide_rounded(vm, args[0], args[1], None, mode)
}
fn divide_legacy(vm: &mut Vm, args: &[JValue]) -> R {
    let mode = legacy_mode(vm, args[2])?;
    divide_rounded(vm, args[0], args[1], None, mode)
}
fn divide_scale_mode(vm: &mut Vm, args: &[JValue]) -> R {
    let mode = mode(vm, args[3])?;
    divide_rounded(vm, args[0], args[1], Some(args[2].as_int()), mode)
}
fn divide_scale_legacy(vm: &mut Vm, args: &[JValue]) -> R {
    let mode = legacy_mode(vm, args[3])?;
    divide_rounded(vm, args[0], args[1], Some(args[2].as_int()), mode)
}
fn divide(vm: &mut Vm, args: &[JValue]) -> R {
    let a = dec(vm, args[0])?;
    let b = divisor(vm, args[1])?;
    match divide_exact(&a, &b) {
        Some(value) => alloc(vm, value),
        None => Err(arithmetic(
            vm,
            "Non-terminating decimal expansion; no exact representable decimal result.",
        )),
    }
}

/// `BigDecimal.valueOf(double)` goes through `Double.toString`: plain digits
/// with at least one decimal between 10^-3 and 10^7, otherwise "d.dddE±n".
fn from_double_string(value: f64) -> Option<Dec> {
    if !value.is_finite() {
        return None;
    }
    if value == 0.0 {
        return Some(Dec {
            unscaled: BigInt::from(0),
            scale: 1,
        });
    }
    let scientific = format!("{:e}", value.abs());
    let (mantissa, exponent) = scientific.split_once('e')?;
    let exponent: i32 = exponent.parse().ok()?;
    let (whole, fraction) = mantissa.split_once('.').unwrap_or((mantissa, ""));
    let digits = format!("{whole}{fraction}");
    let mut unscaled = BigInt::parse_bytes(digits.as_bytes(), 10)?;
    // The number is digits * 10^(exponent - fraction.len()).
    let mut scale = fraction.len() as i32 - exponent;
    let magnitude = value.abs();
    let java_fraction_digits = if (1e-3..1e7).contains(&magnitude) {
        scale.max(1)
    } else {
        // "d.dddE±n": at least one mantissa decimal.
        (fraction.len() as i32).max(1) - exponent
    };
    if java_fraction_digits > scale {
        unscaled *= ten_pow((java_fraction_digits - scale) as u32);
        scale = java_fraction_digits;
    }
    if value < 0.0 {
        unscaled = -unscaled;
    }
    Some(Dec { unscaled, scale })
}
/// `new BigDecimal(double)`: the double's exact binary value.
fn from_double_exact(value: f64) -> Option<Dec> {
    if !value.is_finite() {
        return None;
    }
    let bits = value.to_bits();
    let negative = bits >> 63 == 1;
    let exponent = ((bits >> 52) & 0x7ff) as i32;
    let fraction = bits & ((1u64 << 52) - 1);
    let (mantissa, power) = if exponent == 0 {
        (fraction, -1074)
    } else {
        (fraction | (1u64 << 52), exponent - 1075)
    };
    if mantissa == 0 {
        return Some(Dec {
            unscaled: BigInt::from(0),
            scale: 0,
        });
    }
    let mut unscaled = BigInt::from(mantissa);
    let scale = if power >= 0 {
        unscaled <<= power as usize;
        0
    } else {
        // m / 2^k = m * 5^k / 10^k
        unscaled *= BigInt::from(5u32).pow((-power) as u32);
        -power
    };
    let mut value = Dec { unscaled, scale };
    while value.scale > 0 && (&value.unscaled % 10u32).sign() == Sign::NoSign {
        value.unscaled /= 10u32;
        value.scale -= 1;
    }
    if negative {
        value.unscaled = -value.unscaled;
    }
    Some(value)
}
fn value_of_double(vm: &mut Vm, args: &[JValue]) -> R {
    match from_double_string(double(args[0])) {
        Some(value) => alloc(vm, value),
        None => Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/NumberFormatException;",
            "Infinite or NaN",
        ))),
    }
}
fn init_double(vm: &mut Vm, args: &[JValue]) -> R {
    match from_double_exact(double(args[1])) {
        Some(value) => init(vm, args[0], value),
        None => Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/NumberFormatException;",
            "Infinite or NaN",
        ))),
    }
}
fn value_of_long(vm: &mut Vm, args: &[JValue]) -> R {
    alloc(
        vm,
        Dec {
            unscaled: BigInt::from(args[0].as_long()),
            scale: 0,
        },
    )
}
fn value_of_long_scale(vm: &mut Vm, args: &[JValue]) -> R {
    alloc(
        vm,
        Dec {
            unscaled: BigInt::from(args[0].as_long()),
            scale: args[1].as_int(),
        },
    )
}
fn init_long(vm: &mut Vm, args: &[JValue]) -> R {
    let value = Dec {
        unscaled: BigInt::from(args[1].as_long()),
        scale: 0,
    };
    init(vm, args[0], value)
}
fn init_big_integer(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::BigInt(unscaled)) = vm.payload_of(args[1]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    init(vm, args[0], Dec { unscaled, scale: 0 })
}
fn negate(vm: &mut Vm, args: &[JValue]) -> R {
    let mut value = dec(vm, args[0])?;
    value.unscaled = -value.unscaled;
    alloc(vm, value)
}
fn abs(vm: &mut Vm, args: &[JValue]) -> R {
    let mut value = dec(vm, args[0])?;
    if value.unscaled.sign() == Sign::Minus {
        value.unscaled = -value.unscaled;
    }
    alloc(vm, value)
}
fn compare(a: &Dec, b: &Dec) -> Ordering {
    let scale = a.scale.max(b.scale);
    let a = rescale(a, scale, UNNECESSARY).expect("raising a scale is exact");
    let b = rescale(b, scale, UNNECESSARY).expect("raising a scale is exact");
    a.unscaled.cmp(&b.unscaled)
}
fn max(vm: &mut Vm, args: &[JValue]) -> R {
    let (a, b) = (dec(vm, args[0])?, dec(vm, args[1])?);
    Ok(if compare(&a, &b) == Ordering::Less {
        args[1]
    } else {
        args[0]
    })
}
fn min(vm: &mut Vm, args: &[JValue]) -> R {
    let (a, b) = (dec(vm, args[0])?, dec(vm, args[1])?);
    Ok(if compare(&a, &b) == Ordering::Greater {
        args[1]
    } else {
        args[0]
    })
}
/// Java's `equals` compares value and scale: 2.0 is not 2.00.
fn equals(vm: &mut Vm, args: &[JValue]) -> R {
    let a = dec(vm, args[0])?;
    let same = matches!(vm.payload_of(args[1]), Some(Native::BigDecimal { unscaled, scale }) if unscaled == a.unscaled && scale == a.scale);
    Ok(JValue::Int(same as i32))
}
fn hash_code(vm: &mut Vm, args: &[JValue]) -> R {
    let value = dec(vm, args[0])?;
    let (_, digits) = value.unscaled.to_u32_digits();
    let mut hash = 0i32;
    for digit in digits.iter().rev() {
        hash = hash.wrapping_mul(31).wrapping_add(*digit as i32);
    }
    if value.unscaled.sign() == Sign::Minus {
        hash = hash.wrapping_neg();
    }
    Ok(JValue::Int(hash.wrapping_mul(31).wrapping_add(value.scale)))
}
fn truncated(value: &Dec) -> BigInt {
    rescale(value, 0, 1)
        .map(|value| value.unscaled)
        .unwrap_or_default()
}
fn long_value(vm: &mut Vm, args: &[JValue]) -> R {
    let value = dec(vm, args[0])?;
    let whole = truncated(&value);
    // Java keeps the low 64 bits, like a narrowing conversion.
    let (sign, digits) = whole.to_u64_digits();
    let low = digits.first().copied().unwrap_or(0) as i64;
    Ok(JValue::Long(if sign == Sign::Minus {
        low.wrapping_neg()
    } else {
        low
    }))
}
fn float_value(vm: &mut Vm, args: &[JValue]) -> R {
    let value = dec(vm, args[0])?;
    let text = format!("{}e{}", value.unscaled, -value.scale);
    Ok(JValue::Float(text.parse::<f32>().unwrap_or(0.0)))
}
fn to_big_integer(vm: &mut Vm, args: &[JValue]) -> R {
    let value = dec(vm, args[0])?;
    vm.alloc_native(BIG_INTEGER, Native::BigInt(truncated(&value)))
        .map_err(NatErr::Fatal)
}
fn unscaled_value(vm: &mut Vm, args: &[JValue]) -> R {
    let value = dec(vm, args[0])?;
    vm.alloc_native(BIG_INTEGER, Native::BigInt(value.unscaled))
        .map_err(NatErr::Fatal)
}
fn precision(vm: &mut Vm, args: &[JValue]) -> R {
    let value = dec(vm, args[0])?;
    let digits = value.unscaled.magnitude().to_string().len();
    Ok(JValue::Int(digits as i32))
}
fn move_point(vm: &mut Vm, args: &[JValue], left: bool) -> R {
    let mut value = dec(vm, args[0])?;
    let places = args[1].as_int();
    value.scale = if left {
        value.scale.saturating_add(places)
    } else {
        value.scale.saturating_sub(places)
    };
    if value.scale < 0 {
        value = rescale(&value, 0, UNNECESSARY).expect("raising a scale is exact");
    }
    alloc(vm, value)
}
fn move_left(vm: &mut Vm, args: &[JValue]) -> R {
    move_point(vm, args, true)
}
fn move_right(vm: &mut Vm, args: &[JValue]) -> R {
    move_point(vm, args, false)
}
fn remainder(vm: &mut Vm, args: &[JValue]) -> R {
    let a = dec(vm, args[0])?;
    let b = divisor(vm, args[1])?;
    let scale = a.scale.max(b.scale);
    let (ua, ub) = (
        rescale(&a, scale, UNNECESSARY).expect("raising a scale is exact"),
        rescale(&b, scale, UNNECESSARY).expect("raising a scale is exact"),
    );
    alloc(
        vm,
        Dec {
            unscaled: ua.unscaled % ub.unscaled,
            scale,
        },
    )
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // Registering a native first makes these host classes resolvable.
    for (class, name, sig, instance, f) in [
        (
            MODE,
            "values",
            "()[Ljava/math/RoundingMode;",
            false,
            mode_values as dexvm::vm::NativeFn,
        ),
        (
            MODE,
            "valueOf",
            "(Ljava/lang/String;)Ljava/math/RoundingMode;",
            false,
            mode_value_of_name,
        ),
        (
            MODE,
            "valueOf",
            "(I)Ljava/math/RoundingMode;",
            false,
            mode_value_of_int,
        ),
        (MODE, "name", "()Ljava/lang/String;", true, mode_name),
        (MODE, "toString", "()Ljava/lang/String;", true, mode_name),
        (
            DECIMAL,
            "setScale",
            "(ILjava/math/RoundingMode;)Ljava/math/BigDecimal;",
            true,
            set_scale_mode,
        ),
        (
            DECIMAL,
            "setScale",
            "(II)Ljava/math/BigDecimal;",
            true,
            set_scale_legacy,
        ),
        (
            DECIMAL,
            "setScale",
            "(I)Ljava/math/BigDecimal;",
            true,
            set_scale_exact,
        ),
        (
            DECIMAL,
            "divide",
            "(Ljava/math/BigDecimal;)Ljava/math/BigDecimal;",
            true,
            divide,
        ),
        (
            DECIMAL,
            "divide",
            "(Ljava/math/BigDecimal;Ljava/math/RoundingMode;)Ljava/math/BigDecimal;",
            true,
            divide_mode,
        ),
        (
            DECIMAL,
            "divide",
            "(Ljava/math/BigDecimal;I)Ljava/math/BigDecimal;",
            true,
            divide_legacy,
        ),
        (
            DECIMAL,
            "divide",
            "(Ljava/math/BigDecimal;ILjava/math/RoundingMode;)Ljava/math/BigDecimal;",
            true,
            divide_scale_mode,
        ),
        (
            DECIMAL,
            "divide",
            "(Ljava/math/BigDecimal;II)Ljava/math/BigDecimal;",
            true,
            divide_scale_legacy,
        ),
        (
            DECIMAL,
            "remainder",
            "(Ljava/math/BigDecimal;)Ljava/math/BigDecimal;",
            true,
            remainder,
        ),
        (
            DECIMAL,
            "valueOf",
            "(D)Ljava/math/BigDecimal;",
            false,
            value_of_double,
        ),
        (
            DECIMAL,
            "valueOf",
            "(J)Ljava/math/BigDecimal;",
            false,
            value_of_long,
        ),
        (
            DECIMAL,
            "valueOf",
            "(JI)Ljava/math/BigDecimal;",
            false,
            value_of_long_scale,
        ),
        (DECIMAL, "<init>", "(D)V", true, init_double),
        (DECIMAL, "<init>", "(J)V", true, init_long),
        (
            DECIMAL,
            "<init>",
            "(Ljava/math/BigInteger;)V",
            true,
            init_big_integer,
        ),
        (DECIMAL, "negate", "()Ljava/math/BigDecimal;", true, negate),
        (DECIMAL, "abs", "()Ljava/math/BigDecimal;", true, abs),
        (
            DECIMAL,
            "max",
            "(Ljava/math/BigDecimal;)Ljava/math/BigDecimal;",
            true,
            max,
        ),
        (
            DECIMAL,
            "min",
            "(Ljava/math/BigDecimal;)Ljava/math/BigDecimal;",
            true,
            min,
        ),
        (DECIMAL, "equals", "(Ljava/lang/Object;)Z", true, equals),
        (DECIMAL, "hashCode", "()I", true, hash_code),
        (DECIMAL, "longValue", "()J", true, long_value),
        (DECIMAL, "floatValue", "()F", true, float_value),
        (
            DECIMAL,
            "toBigInteger",
            "()Ljava/math/BigInteger;",
            true,
            to_big_integer,
        ),
        (
            DECIMAL,
            "unscaledValue",
            "()Ljava/math/BigInteger;",
            true,
            unscaled_value,
        ),
        (DECIMAL, "precision", "()I", true, precision),
        (
            DECIMAL,
            "movePointLeft",
            "(I)Ljava/math/BigDecimal;",
            true,
            move_left,
        ),
        (
            DECIMAL,
            "movePointRight",
            "(I)Ljava/math/BigDecimal;",
            true,
            move_right,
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
    let owner = vm.ensure_class_by_desc(MODE)?;
    vm.classes[owner as usize].superclass = Some(vm.ensure_class_by_desc("Ljava/lang/Enum;")?);
    for (ordinal, name) in MODES.iter().enumerate() {
        let value = vm.alloc_native(
            MODE,
            Native::Enum {
                name: (*name).into(),
                ordinal: ordinal as i32,
            },
        )?;
        super::multipart_compat::static_value(vm, MODE, name, MODE, value)?;
    }
    for (name, value, scale) in [("ZERO", 0, 0), ("ONE", 1, 0), ("TEN", 10, 0)] {
        let value = vm.alloc_native(
            DECIMAL,
            Native::BigDecimal {
                unscaled: BigInt::from(value),
                scale,
            },
        )?;
        super::multipart_compat::static_value(vm, DECIMAL, name, DECIMAL, value)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn d(text: &str) -> Dec {
        let (whole, fraction) = text.split_once('.').unwrap_or((text, ""));
        Dec {
            unscaled: BigInt::parse_bytes(format!("{whole}{fraction}").as_bytes(), 10).unwrap(),
            scale: fraction.len() as i32,
        }
    }

    #[test]
    fn set_scale_follows_each_rounding_mode() {
        // Java's RoundingMode table for 5.5, 2.5, 1.6, 1.1, 1.0, -1.0, -1.1, -1.6, -2.5, -5.5.
        let inputs = [
            "5.5", "2.5", "1.6", "1.1", "1.0", "-1.0", "-1.1", "-1.6", "-2.5", "-5.5",
        ];
        let expected: [[&str; 10]; 7] = [
            ["6", "3", "2", "2", "1", "-1", "-2", "-2", "-3", "-6"],
            ["5", "2", "1", "1", "1", "-1", "-1", "-1", "-2", "-5"],
            ["6", "3", "2", "2", "1", "-1", "-1", "-1", "-2", "-5"],
            ["5", "2", "1", "1", "1", "-1", "-2", "-2", "-3", "-6"],
            ["6", "3", "2", "1", "1", "-1", "-1", "-2", "-3", "-6"],
            ["5", "2", "2", "1", "1", "-1", "-1", "-2", "-2", "-5"],
            ["6", "2", "2", "1", "1", "-1", "-1", "-2", "-2", "-6"],
        ];
        for (mode, row) in expected.iter().enumerate() {
            for (input, want) in inputs.iter().zip(row) {
                let got = rescale(&d(input), 0, mode).unwrap();
                assert_eq!(got.unscaled.to_string(), *want, "{} {input}", MODES[mode]);
            }
        }
        assert!(rescale(&d("1.1"), 0, UNNECESSARY).is_none());
        assert_eq!(rescale(&d("1.0"), 0, UNNECESSARY), Some(d("1")));
        assert_eq!(rescale(&d("8.456"), 2, 4), Some(d("8.46")));
    }

    #[test]
    fn exact_division_uses_the_smallest_terminating_scale() {
        assert_eq!(divide_exact(&d("10"), &d("4")), Some(d("2.5")));
        assert_eq!(divide_exact(&d("1.00"), &d("8")), Some(d("0.125")));
        assert_eq!(divide_exact(&d("6"), &d("2")), Some(d("3")));
        assert_eq!(divide_exact(&d("6.0"), &d("2")), Some(d("3.0")));
        assert!(divide_exact(&d("1"), &d("3")).is_none());
        assert_eq!(divide_at(&d("1"), &d("3"), 4, 4), Some(d("0.3333")));
        assert_eq!(divide_at(&d("2"), &d("3"), 2, 1), Some(d("0.66")));
        assert_eq!(divide_at(&d("-2"), &d("3"), 2, 3), Some(d("-0.67")));
    }

    #[test]
    fn doubles_convert_like_java() {
        let plain = |value: f64| {
            let value = from_double_string(value).unwrap();
            (value.unscaled.to_string(), value.scale)
        };
        assert_eq!(plain(8.5), ("85".into(), 1));
        assert_eq!(plain(1.0), ("10".into(), 1));
        assert_eq!(plain(0.1), ("1".into(), 1));
        assert_eq!(plain(-2.25), ("-225".into(), 2));
        assert_eq!(plain(1.0e7), ("10".into(), -6));
        assert_eq!(plain(1.5e-4), ("15".into(), 5));
        let exact = from_double_exact(0.1).unwrap();
        assert_eq!(exact.scale, 55);
        assert!(exact
            .unscaled
            .to_string()
            .starts_with("1000000000000000055511151231257827"));
        assert_eq!(from_double_exact(2.0), Some(d("2")));
        assert_eq!(from_double_exact(0.5), Some(d("0.5")));
    }
}
