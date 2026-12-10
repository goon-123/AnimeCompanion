//! Standard-library helpers the English catalog check found missing: Kotlin
//! collection and range functions, `Long` bit operations, unsigned
//! formatting, JSON `doubleOrNull`, `IndexedValue` construction and
//! `GZIPOutputStream`. Each follows the Kotlin or Java contract, callbacks run
//! as guest code, and every loop is charged to the VM budget.
use super::kotlin_collection_compat::{charge, charge_bytes, equals, invoke, LIMIT};
use dexvm::vm::object::{ArrayData, JsonVal, Native};
use dexvm::vm::{error::JvmError, NatErr, NativeEntry, Vm};
use dexvm::JValue;
use std::io::Write as _;

type R = Result<JValue, NatErr>;
const GZIP: &str = "Ljava/util/zip/GZIPOutputStream;";

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}
fn empty(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/util/NoSuchElementException;", "Collection is empty."))
}
fn list(vm: &mut Vm, values: Vec<JValue>) -> R {
    vm.alloc_native("Ljava/util/ArrayList;", Native::List(values))
        .map_err(NatErr::Fatal)
}
/// The elements of any guest Iterable, through its own iterator.
fn elements(vm: &mut Vm, iterable: JValue) -> Result<Vec<JValue>, NatErr> {
    if iterable.is_null_ref() {
        return Err(npe(vm));
    }
    if let Some(Native::List(values)) = vm.arena.objects[iterable.as_obj() as usize].native.as_ref()
    {
        let count = values.len();
        charge(vm, count)?;
        let Some(Native::List(values)) = vm.payload_of(iterable) else {
            unreachable!()
        };
        return Ok(values);
    }
    let iterator = invoke(vm, iterable, "iterator", "()Ljava/util/Iterator;", vec![])?;
    let mut values = vec![];
    while invoke(vm, iterator, "hasNext", "()Z", vec![])?.as_int() != 0 {
        if values.len() >= LIMIT {
            return Err(NatErr::Fatal(JvmError::BudgetExceeded));
        }
        values.push(invoke(
            vm,
            iterator,
            "next",
            "()Ljava/lang/Object;",
            vec![],
        )?);
    }
    Ok(values)
}
fn object_array(vm: &mut Vm, value: JValue) -> Result<Vec<JValue>, NatErr> {
    if value.is_null_ref() {
        return Err(npe(vm));
    }
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Obj(values))) => {
            charge(vm, values.len())?;
            Ok(values)
        }
        _ => Err(NatErr::Throw(vm.err_iae("Expected a reference array"))),
    }
}
fn int_of(vm: &mut Vm, value: JValue) -> Result<i32, NatErr> {
    match vm.payload_of(value) {
        Some(Native::IntBox(value)) => Ok(value),
        Some(_) => Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/ClassCastException;",
            "Expected java.lang.Integer",
        ))),
        None => Err(npe(vm)),
    }
}
fn compare_with(vm: &mut Vm, comparator: JValue, a: JValue, b: JValue) -> Result<i32, NatErr> {
    Ok(invoke(
        vm,
        comparator,
        "compare",
        "(Ljava/lang/Object;Ljava/lang/Object;)I",
        vec![a, b],
    )?
    .as_int())
}
fn compare_natural(vm: &mut Vm, a: JValue, b: JValue) -> Result<i32, NatErr> {
    Ok(invoke(vm, a, "compareTo", "(Ljava/lang/Object;)I", vec![b])?.as_int())
}

// kotlin.collections.CollectionsKt

fn minus_element(vm: &mut Vm, args: &[JValue]) -> R {
    let mut values = elements(vm, args[0])?;
    for index in 0..values.len() {
        if equals(vm, values[index], args[1])? {
            values.remove(index);
            break;
        }
    }
    list(vm, values)
}
fn sum_of_int(vm: &mut Vm, args: &[JValue]) -> R {
    let mut sum = 0i32;
    for value in elements(vm, args[0])? {
        sum = sum.wrapping_add(int_of(vm, value)?);
    }
    Ok(JValue::Int(sum))
}
fn average_of_int(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    if values.is_empty() {
        return Ok(JValue::Double(f64::NAN));
    }
    let mut sum = 0f64;
    for value in &values {
        sum += f64::from(int_of(vm, *value)?);
    }
    Ok(JValue::Double(sum / values.len() as f64))
}
fn last(vm: &mut Vm, args: &[JValue]) -> R {
    match elements(vm, args[0])?.last() {
        Some(value) => Ok(*value),
        None => Err(empty(vm)),
    }
}
/// The extreme element by `compare(a, b)`; the first one wins ties, as in Kotlin.
fn extreme(
    vm: &mut Vm,
    values: Vec<JValue>,
    comparator: Option<JValue>,
    max: bool,
) -> Result<Option<JValue>, NatErr> {
    let mut best: Option<JValue> = None;
    for value in values {
        let Some(current) = best else {
            best = Some(value);
            continue;
        };
        let order = match comparator {
            Some(comparator) => compare_with(vm, comparator, current, value)?,
            None => compare_natural(vm, current, value)?,
        };
        if (max && order < 0) || (!max && order > 0) {
            best = Some(value);
        }
    }
    Ok(best)
}
fn max_or_throw(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    extreme(vm, values, None, true)?.ok_or_else(|| empty(vm))
}
fn min_or_throw(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    extreme(vm, values, None, false)?.ok_or_else(|| empty(vm))
}
fn max_with_or_throw(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    extreme(vm, values, Some(args[1]), true)?.ok_or_else(|| empty(vm))
}
fn min_with_or_throw(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    extreme(vm, values, Some(args[1]), false)?.ok_or_else(|| empty(vm))
}
fn max_with_or_null(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    Ok(extreme(vm, values, Some(args[1]), true)?.unwrap_or(JValue::Null))
}
fn min_with_or_null(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    Ok(extreme(vm, values, Some(args[1]), false)?.unwrap_or(JValue::Null))
}
fn add_all_array(vm: &mut Vm, args: &[JValue]) -> R {
    let mut changed = false;
    for value in object_array(vm, args[1])? {
        changed |= invoke(vm, args[0], "add", "(Ljava/lang/Object;)Z", vec![value])?.as_int() != 0;
    }
    Ok(JValue::Int(changed as i32))
}

// kotlin.collections.ArraysKt

/// A stable merge sort whose comparator is guest code that may throw.
/// Frees the garbage of finished comparator calls while a long sort runs:
/// boxed keys and temporary strings otherwise stay until the top-level call
/// ends (sorting Kemono's 100,000 creators held 1.4 GB). Opened after the
/// elements are read, so every element is older than the window and stays.
struct Young(dexvm::vm::YoungWindow);
impl Young {
    fn new(vm: &Vm) -> Self {
        Young(dexvm::vm::YoungWindow::new(vm))
    }
    fn tick(&mut self, vm: &mut Vm) {
        if self.0.due(vm) {
            self.0.collect(vm, &[]);
        }
    }
}
fn sort_with(
    vm: &mut Vm,
    values: Vec<JValue>,
    comparator: JValue,
    young: &mut Young,
) -> Result<Vec<JValue>, NatErr> {
    if values.len() <= 1 {
        return Ok(values);
    }
    let mut right = values;
    let left = right.drain(..right.len() / 2).collect::<Vec<_>>();
    let (left, right) = (
        sort_with(vm, left, comparator, young)?,
        sort_with(vm, right, comparator, young)?,
    );
    let mut merged = Vec::with_capacity(left.len() + right.len());
    let (mut i, mut j) = (0, 0);
    while i < left.len() && j < right.len() {
        let order = compare_with(vm, comparator, right[j], left[i])?;
        young.tick(vm);
        if order < 0 {
            merged.push(right[j]);
            j += 1;
        } else {
            merged.push(left[i]);
            i += 1;
        }
    }
    merged.extend_from_slice(&left[i..]);
    merged.extend_from_slice(&right[j..]);
    Ok(merged)
}
/// `sortedWith`: the pinned VM's insertion sort makes a 20,000-entry list
/// (Kemono's creators) run out of instructions.
fn sorted_with(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    let mut young = Young::new(vm);
    let sorted = sort_with(vm, values, args[1], &mut young)?;
    list(vm, sorted)
}
/// `list.sortWith(c)`, `Collections.sort(list, c)` and `ArrayList.sort(c)`:
/// sorts in place without the VM's insertion sort or `sort_by`, which may
/// panic when a guest comparator is inconsistent.
fn sort_list_with(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    let mut young = Young::new(vm);
    let sorted = sort_with(vm, values, args[1], &mut young)?;
    if let Some(Native::List(items)) = vm.arena.objects[args[0].as_obj() as usize].native.as_mut() {
        if items.len() == sorted.len() {
            *items = sorted;
            return Ok(JValue::Null);
        }
    }
    for (index, value) in sorted.into_iter().enumerate() {
        invoke(
            vm,
            args[0],
            "set",
            "(ILjava/lang/Object;)Ljava/lang/Object;",
            vec![JValue::Int(index as i32), value],
        )?;
    }
    Ok(JValue::Null)
}
fn array_sorted_with(vm: &mut Vm, args: &[JValue]) -> R {
    let values = object_array(vm, args[0])?;
    let mut young = Young::new(vm);
    let sorted = sort_with(vm, values, args[1], &mut young)?;
    list(vm, sorted)
}
fn array_to_hash_set(vm: &mut Vm, args: &[JValue]) -> R {
    let values = object_array(vm, args[0])?;
    let items = list(vm, values)?;
    vm.invoke_static(
        "Lkotlin/collections/CollectionsKt;",
        "toHashSet",
        "(Ljava/lang/Iterable;)Ljava/util/HashSet;",
        vec![items],
    )
    .map_err(|e| match e {
        JvmError::Uncaught(id) => NatErr::Throw(id),
        e => NatErr::Fatal(e),
    })
}
fn reversed_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    let Some(Native::Array(ArrayData::Byte(mut bytes))) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_iae("Expected a byte array")));
    };
    charge_bytes(vm, bytes.len())?;
    bytes.reverse();
    vm.alloc_native("[B", Native::Array(ArrayData::Byte(bytes)))
        .map_err(NatErr::Fatal)
}

// kotlin.collections.IndexedValue

fn indexed_value_init(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    vm.arena.objects[args[0].as_obj() as usize].native =
        Some(Native::Pair(JValue::Int(args[1].as_int()), args[2]));
    Ok(JValue::Null)
}

// kotlin.ranges.RangesKt and kotlin.text.StringsKt

fn coerce_at_most_long(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(args[0].as_long().min(args[1].as_long())))
}
fn coerce_in_long(vm: &mut Vm, args: &[JValue]) -> R {
    let (value, min, max) = (args[0].as_long(), args[1].as_long(), args[2].as_long());
    if min > max {
        return Err(NatErr::Throw(vm.err_iae(format!(
            "Cannot coerce value to an empty range: maximum {max} is less than minimum {min}."
        ))));
    }
    Ok(JValue::Long(value.clamp(min, max)))
}
fn char_sequence(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    if let Some(text) = vm.str_of_jvalue(value) {
        return Ok(text);
    }
    if value.is_null_ref() {
        return Err(npe(vm));
    }
    let text = invoke(vm, value, "toString", "()Ljava/lang/String;", vec![])?;
    vm.str_of_jvalue(text).ok_or_else(|| npe(vm))
}
fn remove_surrounding(vm: &mut Vm, args: &[JValue]) -> R {
    let text = vm.str_of_jvalue(args[0]).ok_or_else(|| npe(vm))?;
    let prefix = char_sequence(vm, args[1])?;
    let suffix = char_sequence(vm, args[2])?;
    charge_bytes(vm, text.len())?;
    let units = text.encode_utf16().count();
    if units >= prefix.encode_utf16().count() + suffix.encode_utf16().count()
        && text.starts_with(&prefix)
        && text.ends_with(&suffix)
    {
        let inner = &text[prefix.len()..text.len() - suffix.len()];
        return Ok(vm.alloc_string(inner));
    }
    Ok(args[0])
}

/// Kotlin's `replaceAfter`, `replaceAfterLast`, `replaceBefore` and
/// `replaceBeforeLast` with a String or Char delimiter. The arguments are
/// (receiver, delimiter, replacement, missingDelimiterValue = receiver); the
/// interpreter read the last two the other way round, so a defaulted
/// missing value crashed (Cyanide & Happiness).
fn replace_part(vm: &mut Vm, args: &[JValue], before: bool, last: bool, defaulted: bool) -> R {
    let text = vm.str_of_jvalue(args[0]).ok_or_else(|| npe(vm))?;
    let delimiter = match args[1] {
        JValue::Int(unit) => String::from_utf16_lossy(&[unit as u16]),
        other => vm.str_of_jvalue(other).ok_or_else(|| npe(vm))?,
    };
    let replacement = vm.str_of_jvalue(args[2]).ok_or_else(|| npe(vm))?;
    charge_bytes(vm, text.len())?;
    let found = if last {
        text.rfind(&delimiter)
    } else {
        text.find(&delimiter)
    };
    let Some(index) = found else {
        // Bit 2 of the mask is missingDelimiterValue: the receiver.
        if defaulted && args[4].as_int() & 4 != 0 {
            return Ok(args[0]);
        }
        let missing = args[3];
        if missing.is_null_ref() {
            return Err(npe(vm));
        }
        return Ok(missing);
    };
    let out = if before {
        format!("{replacement}{}", &text[index..])
    } else {
        format!("{}{replacement}", &text[..index + delimiter.len()])
    };
    Ok(vm.alloc_string(&out))
}
fn replace_after(vm: &mut Vm, args: &[JValue]) -> R {
    replace_part(vm, args, false, false, false)
}
fn replace_after_default(vm: &mut Vm, args: &[JValue]) -> R {
    replace_part(vm, args, false, false, true)
}
fn replace_after_last(vm: &mut Vm, args: &[JValue]) -> R {
    replace_part(vm, args, false, true, false)
}
fn replace_after_last_default(vm: &mut Vm, args: &[JValue]) -> R {
    replace_part(vm, args, false, true, true)
}
fn replace_before(vm: &mut Vm, args: &[JValue]) -> R {
    replace_part(vm, args, true, false, false)
}
fn replace_before_default(vm: &mut Vm, args: &[JValue]) -> R {
    replace_part(vm, args, true, false, true)
}
fn replace_before_last(vm: &mut Vm, args: &[JValue]) -> R {
    replace_part(vm, args, true, true, false)
}
fn replace_before_last_default(vm: &mut Vm, args: &[JValue]) -> R {
    replace_part(vm, args, true, true, true)
}

// java.lang.Long / Integer bit operations

fn long_reverse(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(args[0].as_long().reverse_bits()))
}
fn long_reverse_bytes(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(args[0].as_long().swap_bytes()))
}
fn long_leading_zeros(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(args[0].as_long().leading_zeros() as i32))
}
fn long_trailing_zeros(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(args[0].as_long().trailing_zeros() as i32))
}
fn long_bit_count(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(args[0].as_long().count_ones() as i32))
}
fn long_rotate_left(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(
        args[0].as_long().rotate_left(args[1].as_int() as u32 & 63),
    ))
}
fn long_rotate_right(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(
        args[0].as_long().rotate_right(args[1].as_int() as u32 & 63),
    ))
}
fn long_highest_one_bit(_vm: &mut Vm, args: &[JValue]) -> R {
    let value = args[0].as_long() as u64;
    Ok(JValue::Long(if value == 0 {
        0
    } else {
        (1u64 << (63 - value.leading_zeros())) as i64
    }))
}
fn long_lowest_one_bit(_vm: &mut Vm, args: &[JValue]) -> R {
    let value = args[0].as_long();
    Ok(JValue::Long(value & value.wrapping_neg()))
}
fn int_reverse(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(args[0].as_int().reverse_bits()))
}
fn int_leading_zeros(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(args[0].as_int().leading_zeros() as i32))
}
fn int_trailing_zeros(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(args[0].as_int().trailing_zeros() as i32))
}

// kotlin.text.UStringsKt

fn radix_string(mut value: u64, radix: i32) -> Option<String> {
    if !(2..=36).contains(&radix) {
        return None;
    }
    let radix = radix as u64;
    let mut digits = vec![];
    loop {
        digits.push(std::char::from_digit((value % radix) as u32, radix as u32)?);
        value /= radix;
        if value == 0 {
            break;
        }
    }
    Some(digits.into_iter().rev().collect())
}
fn ulong_to_string_radix(vm: &mut Vm, args: &[JValue]) -> R {
    let radix = args[1].as_int();
    match radix_string(args[0].as_long() as u64, radix) {
        Some(text) => Ok(vm.alloc_string(&text)),
        None => Err(NatErr::Throw(
            vm.err_iae(format!("radix {radix} was not in valid range 2..36")),
        )),
    }
}
fn uint_to_string_radix(vm: &mut Vm, args: &[JValue]) -> R {
    let radix = args[1].as_int();
    match radix_string(u64::from(args[0].as_int() as u32), radix) {
        Some(text) => Ok(vm.alloc_string(&text)),
        None => Err(NatErr::Throw(
            vm.err_iae(format!("radix {radix} was not in valid range 2..36")),
        )),
    }
}

// kotlinx.serialization.json.JsonElementKt

/// `JsonPrimitive.doubleOrNull` is `content.toDoubleOrNull()`.
fn json_double_or_null(vm: &mut Vm, args: &[JValue]) -> R {
    let value = match vm.payload_of(args[0]) {
        Some(Native::Json(value)) => value,
        _ => return Err(npe(vm)),
    };
    let number = match value {
        JsonVal::Double(value) => Some(value),
        JsonVal::Int(value) => Some(value as f64),
        JsonVal::Str(text) => {
            let text = text.trim();
            // Kotlin accepts Java's floating literal syntax, not "inf"/"nan".
            let numeric = !text.is_empty()
                && text
                    .bytes()
                    .all(|c| c.is_ascii_digit() || b"+-.eE".contains(&c));
            if numeric || matches!(text, "NaN" | "Infinity" | "-Infinity" | "+Infinity") {
                text.replace("Infinity", "inf").parse::<f64>().ok()
            } else {
                None
            }
        }
        _ => None,
    };
    match number {
        Some(number) => vm
            .alloc_native("Ljava/lang/Double;", Native::DoubleBox(number))
            .map_err(NatErr::Fatal),
        None => Ok(JValue::Null),
    }
}

// java.util.zip.GZIPOutputStream: buffered in memory, compressed on finish.

fn gzip_state(vm: &mut Vm, this: JValue) -> Result<(JValue, Vec<i8>, bool), NatErr> {
    if this.is_null_ref() {
        return Err(npe(vm));
    }
    let object = &vm.arena.objects[this.as_obj() as usize];
    let out = object.fields.first().copied().unwrap_or(JValue::Null);
    let finished = object.fields.get(1).is_some_and(|v| v.as_int() != 0);
    let Some(Native::Array(ArrayData::Byte(bytes))) = object.native.clone() else {
        return Err(NatErr::Throw(
            vm.err_iae("GZIPOutputStream is not initialized"),
        ));
    };
    Ok((out, bytes, finished))
}
fn gzip_init(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() || args[1].is_null_ref() {
        return Err(npe(vm));
    }
    let object = &mut vm.arena.objects[args[0].as_obj() as usize];
    object.native = Some(Native::Array(ArrayData::Byte(vec![])));
    object.fields = vec![args[1], JValue::Int(0)];
    Ok(JValue::Null)
}
fn gzip_append(vm: &mut Vm, this: JValue, data: &[i8]) -> R {
    let (_, mut bytes, finished) = gzip_state(vm, this)?;
    if finished {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/io/IOException;",
            "write beyond end of stream",
        )));
    }
    if bytes.len() + data.len() > 16 * 1024 * 1024 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    charge(vm, data.len() / 64)?;
    bytes.extend_from_slice(data);
    vm.arena.objects[this.as_obj() as usize].native = Some(Native::Array(ArrayData::Byte(bytes)));
    Ok(JValue::Null)
}
fn byte_array(vm: &mut Vm, value: JValue) -> Result<Vec<i8>, NatErr> {
    if value.is_null_ref() {
        return Err(npe(vm));
    }
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Byte(bytes))) => Ok(bytes),
        _ => Err(NatErr::Throw(vm.err_iae("Expected a byte array"))),
    }
}
fn gzip_write_all(vm: &mut Vm, args: &[JValue]) -> R {
    let data = byte_array(vm, args[1])?;
    gzip_append(vm, args[0], &data)
}
fn gzip_write_range(vm: &mut Vm, args: &[JValue]) -> R {
    let data = byte_array(vm, args[1])?;
    let (offset, length) = (args[2].as_int(), args[3].as_int());
    if offset < 0 || length < 0 || offset as usize + length as usize > data.len() {
        return Err(NatErr::Throw(vm.err_ioobe(offset)));
    }
    gzip_append(
        vm,
        args[0],
        &data[offset as usize..offset as usize + length as usize],
    )
}
fn gzip_write_byte(vm: &mut Vm, args: &[JValue]) -> R {
    gzip_append(vm, args[0], &[args[1].as_int() as i8])
}
fn gzip_finish(vm: &mut Vm, args: &[JValue]) -> R {
    let (out, bytes, finished) = gzip_state(vm, args[0])?;
    if finished {
        return Ok(JValue::Null);
    }
    let raw: Vec<u8> = bytes.iter().map(|b| *b as u8).collect();
    let mut encoder = flate2::write::GzEncoder::new(Vec::new(), flate2::Compression::default());
    encoder
        .write_all(&raw)
        .map_err(|_| NatErr::Throw(vm.throwable_of("Ljava/io/IOException;", "gzip failed")))?;
    let compressed = encoder
        .finish()
        .map_err(|_| NatErr::Throw(vm.throwable_of("Ljava/io/IOException;", "gzip failed")))?;
    let array = vm
        .alloc_native(
            "[B",
            Native::Array(ArrayData::Byte(
                compressed.iter().map(|b| *b as i8).collect(),
            )),
        )
        .map_err(NatErr::Fatal)?;
    let object = &mut vm.arena.objects[args[0].as_obj() as usize];
    object.native = Some(Native::Array(ArrayData::Byte(vec![])));
    object.fields = vec![out, JValue::Int(1)];
    let length = compressed.len() as i32;
    invoke(
        vm,
        out,
        "write",
        "([BII)V",
        vec![array, JValue::Int(0), JValue::Int(length)],
    )?;
    Ok(JValue::Null)
}
fn gzip_flush(vm: &mut Vm, args: &[JValue]) -> R {
    let (out, _, _) = gzip_state(vm, args[0])?;
    invoke(vm, out, "flush", "()V", vec![])
}
fn gzip_close(vm: &mut Vm, args: &[JValue]) -> R {
    let (out, _, finished) = gzip_state(vm, args[0])?;
    if !finished {
        gzip_finish(vm, args)?;
    }
    invoke(vm, out, "close", "()V", vec![])
}

/// `Grouping.eachCount()`: counts of each key, in first-seen order, with the
/// grouping's own `sourceIterator` and `keyOf` (from `groupingBy { }`).
fn each_count(vm: &mut Vm, args: &[JValue]) -> R {
    let grouping = args[0];
    if grouping.is_null_ref() {
        return Err(npe(vm));
    }
    let iterator = invoke(
        vm,
        grouping,
        "sourceIterator",
        "()Ljava/util/Iterator;",
        vec![],
    )?;
    let mut counts: Vec<(JValue, i32)> = vec![];
    let mut seen = 0;
    while invoke(vm, iterator, "hasNext", "()Z", vec![])?.as_int() != 0 {
        seen += 1;
        if seen > LIMIT {
            return Err(NatErr::Fatal(JvmError::BudgetExceeded));
        }
        let element = invoke(vm, iterator, "next", "()Ljava/lang/Object;", vec![])?;
        let key = invoke(
            vm,
            grouping,
            "keyOf",
            "(Ljava/lang/Object;)Ljava/lang/Object;",
            vec![element],
        )?;
        charge(vm, counts.len())?;
        let mut found = None;
        for (index, (existing, _)) in counts.iter().enumerate() {
            if equals(vm, *existing, key)? {
                found = Some(index);
                break;
            }
        }
        match found {
            Some(index) => counts[index].1 += 1,
            None => counts.push((key, 1)),
        }
    }
    let mut entries = Vec::with_capacity(counts.len());
    for (key, count) in counts {
        let boxed = vm
            .alloc_native("Ljava/lang/Integer;", Native::IntBox(count))
            .map_err(NatErr::Fatal)?;
        entries.push((key, boxed));
    }
    vm.alloc_native("Ljava/util/LinkedHashMap;", Native::Map(entries))
        .map_err(NatErr::Fatal)
}

const JOIN_TO_STRING_DEFAULT: &str = "(Ljava/lang/Iterable;Ljava/lang/CharSequence;Ljava/lang/CharSequence;Ljava/lang/CharSequence;ILjava/lang/CharSequence;Lkotlin/jvm/functions/Function1;ILjava/lang/Object;)Ljava/lang/String;";

/// `iterable.joinTo(appendable, ...)`: joinToString's text appended to the
/// buffer, which is returned. The interpreter mapped joinTo$default to
/// joinToString$default, whose parameters start one place earlier, so the
/// buffer was read as the separator (Assorted, Lua, Omega, Schale Scans).
fn join_to_with_mask(vm: &mut Vm, args: &[JValue], mask: JValue, marker: JValue) -> R {
    let buffer = args[1];
    if buffer.is_null_ref() {
        return Err(npe(vm));
    }
    let mut shifted = vec![args[0]];
    shifted.extend_from_slice(&args[2..8]);
    shifted.extend([mask, marker]);
    let text = vm
        .invoke_static(
            "Lkotlin/collections/CollectionsKt;",
            "joinToString$default",
            JOIN_TO_STRING_DEFAULT,
            shifted,
        )
        .map_err(|e| match e {
            JvmError::Uncaught(id) => NatErr::Throw(id),
            e => NatErr::Fatal(e),
        })?;
    let builder = matches!(
        vm.arena.objects[buffer.as_obj() as usize].native,
        Some(Native::StringBuilder(_))
    );
    if builder {
        let Some(Native::Str(joined)) = vm.payload_of(text) else {
            return Err(npe(vm));
        };
        if let Some(Native::StringBuilder(content)) =
            vm.arena.objects[buffer.as_obj() as usize].native.as_mut()
        {
            content.push_str(&joined);
        }
        return Ok(buffer);
    }
    invoke(
        vm,
        buffer,
        "append",
        "(Ljava/lang/CharSequence;)Ljava/lang/Appendable;",
        vec![text],
    )?;
    Ok(buffer)
}
/// The mask's bit 0 is the buffer, which has no default; joinToString's
/// bits start at the separator.
fn join_to_default(vm: &mut Vm, args: &[JValue]) -> R {
    let mask = JValue::Int(args[8].as_int() >> 1);
    join_to_with_mask(vm, args, mask, args[9])
}
fn join_to(vm: &mut Vm, args: &[JValue]) -> R {
    join_to_with_mask(vm, args, JValue::Int(0), JValue::Null)
}

const THREAD_DEFAULT: &str = "(ZZLjava/lang/ClassLoader;Ljava/lang/String;ILkotlin/jvm/functions/Function0;ILjava/lang/Object;)Ljava/lang/Thread;";
static THREAD: std::sync::OnceLock<dexvm::vm::NativeFn> = std::sync::OnceLock::new();

/// `thread { }`: `start` defaults to true (mask bit 0); the interpreter read
/// the 0 passed in its place, so the block never ran.
fn thread_default(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(original) = THREAD.get() else {
        return Err(npe(vm));
    };
    let mut args = args.to_vec();
    if args[6].as_int() & 1 != 0 {
        args[0] = JValue::Int(1);
    }
    original(vm, &args)
}

fn nothing(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Null)
}

/// Kotlin's `Char.digitToIntOrNull(radix)`: ASCII and full-width digits and
/// Latin letters, as `Character.digit` reads them (Mangago's page key).
fn digit_value(unit: i32, radix: i32) -> Option<i32> {
    let unit = u32::try_from(unit).ok()?;
    let ascii = match unit {
        0xFF10..=0xFF19 => unit - 0xFF10 + u32::from(b'0'),
        0xFF21..=0xFF3A => unit - 0xFF21 + u32::from(b'A'),
        0xFF41..=0xFF5A => unit - 0xFF41 + u32::from(b'a'),
        other => other,
    };
    char::from_u32(ascii)?
        .to_digit(u32::try_from(radix).ok().filter(|r| (2..=36).contains(r))?)
        .map(|d| d as i32)
}
fn check_radix(vm: &mut Vm, radix: i32) -> Result<(), NatErr> {
    if (2..=36).contains(&radix) {
        Ok(())
    } else {
        Err(NatErr::Throw(vm.err_iae(format!(
            "radix {radix} was not in valid range 2..36"
        ))))
    }
}
fn digit_or_null(vm: &mut Vm, unit: i32, radix: i32) -> R {
    check_radix(vm, radix)?;
    match digit_value(unit, radix) {
        Some(d) => vm
            .alloc_native("Ljava/lang/Integer;", Native::IntBox(d))
            .map_err(NatErr::Fatal),
        None => Ok(JValue::Null),
    }
}
fn digit_to_int_or_null(vm: &mut Vm, args: &[JValue]) -> R {
    digit_or_null(vm, args[0].as_int(), 10)
}
fn digit_to_int_or_null_radix(vm: &mut Vm, args: &[JValue]) -> R {
    digit_or_null(vm, args[0].as_int(), args[1].as_int())
}
fn digit_to_int_radix(vm: &mut Vm, args: &[JValue]) -> R {
    let (unit, radix) = (args[0].as_int(), args[1].as_int());
    check_radix(vm, radix)?;
    match digit_value(unit, radix) {
        Some(d) => Ok(JValue::Int(d)),
        None => {
            let shown = char::from_u32(unit as u32).unwrap_or('\u{fffd}');
            Err(NatErr::Throw(vm.err_iae(format!(
                "Char {shown} is not a digit in the given radix={radix}"
            ))))
        }
    }
}

/// Kotlin's `String.toLongOrNull(radix)`: an optional sign, then digits of
/// the radix (as `digitToIntOrNull` reads them), with overflow giving null.
fn parse_long(text: &str, radix: i32) -> Option<i64> {
    let units: Vec<u16> = text.encode_utf16().collect();
    let (negative, start) = match units.first()? {
        0x2D => (true, 1),
        0x2B => (false, 1),
        _ => (false, 0),
    };
    if start == units.len() {
        return None;
    }
    let mut value: i128 = 0;
    for &unit in &units[start..] {
        value = value * i128::from(radix) + i128::from(digit_value(i32::from(unit), radix)?);
        if value > i128::from(i64::MAX) + 1 {
            return None;
        }
    }
    i64::try_from(if negative { -value } else { value }).ok()
}
fn long_text(vm: &mut Vm, args: &[JValue]) -> Result<(String, i32), NatErr> {
    let Some(text) = vm.str_of_jvalue(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let radix = args[1].as_int();
    check_radix(vm, radix)?;
    Ok((text, radix))
}
fn to_long_or_null_radix(vm: &mut Vm, args: &[JValue]) -> R {
    let (text, radix) = long_text(vm, args)?;
    match parse_long(&text, radix) {
        Some(value) => vm
            .alloc_native("Ljava/lang/Long;", Native::LongBox(value))
            .map_err(NatErr::Fatal),
        None => Ok(JValue::Null),
    }
}
fn to_long_radix(vm: &mut Vm, args: &[JValue]) -> R {
    let (text, radix) = long_text(vm, args)?;
    match parse_long(&text, radix) {
        Some(value) => Ok(JValue::Long(value)),
        None => Err(NatErr::Throw(
            vm.err_nfe(format!("For input string: \"{text}\"")),
        )),
    }
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // Comix's site key holder reads base-36 numbers.
    for (name, sig, f) in [
        (
            "toLongOrNull",
            "(Ljava/lang/String;I)Ljava/lang/Long;",
            to_long_or_null_radix as dexvm::vm::NativeFn,
        ),
        ("toLong", "(Ljava/lang/String;I)J", to_long_radix),
    ] {
        vm.register_native(NativeEntry {
            class: "Lkotlin/text/StringsKt;",
            name,
            sig,
            instance: false,
            f,
        })?;
    }
    for (name, sig, f) in [
        (
            "digitToIntOrNull",
            "(C)Ljava/lang/Integer;",
            digit_to_int_or_null as dexvm::vm::NativeFn,
        ),
        (
            "digitToIntOrNull",
            "(CI)Ljava/lang/Integer;",
            digit_to_int_or_null_radix,
        ),
        ("digitToInt", "(CI)I", digit_to_int_radix),
    ] {
        vm.register_native(NativeEntry {
            class: "Lkotlin/text/CharsKt;",
            name,
            sig,
            instance: false,
            f,
        })?;
    }
    let thread = (
        vm.intern("Lkotlin/concurrent/ThreadsKt;"),
        vm.intern("thread$default"),
        vm.intern(THREAD_DEFAULT),
    );
    if let Some(previous) = vm.natives.get(&thread).copied() {
        // A later VM in this process finds the slot already filled.
        let _ = THREAD.set(previous);
        vm.register_native(NativeEntry {
            class: "Lkotlin/concurrent/ThreadsKt;",
            name: "thread$default",
            sig: THREAD_DEFAULT,
            instance: false,
            f: thread_default,
        })?;
    }
    const STRINGS: &str = "Lkotlin/text/StringsKt;";
    const BY_STRING: &str = "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;";
    const BY_CHAR: &str =
        "(Ljava/lang/String;CLjava/lang/String;Ljava/lang/String;)Ljava/lang/String;";
    const BY_STRING_DEFAULT: &str = "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;ILjava/lang/Object;)Ljava/lang/String;";
    const BY_CHAR_DEFAULT: &str = "(Ljava/lang/String;CLjava/lang/String;Ljava/lang/String;ILjava/lang/Object;)Ljava/lang/String;";
    for (name, default_name, plain, defaulted) in [
        (
            "replaceAfter",
            "replaceAfter$default",
            replace_after as dexvm::vm::NativeFn,
            replace_after_default as dexvm::vm::NativeFn,
        ),
        (
            "replaceAfterLast",
            "replaceAfterLast$default",
            replace_after_last,
            replace_after_last_default,
        ),
        (
            "replaceBefore",
            "replaceBefore$default",
            replace_before,
            replace_before_default,
        ),
        (
            "replaceBeforeLast",
            "replaceBeforeLast$default",
            replace_before_last,
            replace_before_last_default,
        ),
    ] {
        for (sig, default_sig) in [(BY_STRING, BY_STRING_DEFAULT), (BY_CHAR, BY_CHAR_DEFAULT)] {
            vm.register_native(NativeEntry {
                class: STRINGS,
                name,
                sig,
                instance: false,
                f: plain,
            })?;
            vm.register_native(NativeEntry {
                class: STRINGS,
                name: default_name,
                sig: default_sig,
                instance: false,
                f: defaulted,
            })?;
        }
    }
    const COLLECTIONS: &str = "Lkotlin/collections/CollectionsKt;";
    const ARRAYS: &str = "Lkotlin/collections/ArraysKt;";
    for (class, name, sig, instance, f) in [
        (COLLECTIONS, "minus", "(Ljava/lang/Iterable;Ljava/lang/Object;)Ljava/util/List;", false, minus_element as dexvm::vm::NativeFn),
        (COLLECTIONS, "sumOfInt", "(Ljava/lang/Iterable;)I", false, sum_of_int),
        (COLLECTIONS, "averageOfInt", "(Ljava/lang/Iterable;)D", false, average_of_int),
        (COLLECTIONS, "last", "(Ljava/lang/Iterable;)Ljava/lang/Object;", false, last),
        (COLLECTIONS, "maxOrThrow", "(Ljava/lang/Iterable;)Ljava/lang/Comparable;", false, max_or_throw),
        (COLLECTIONS, "minOrThrow", "(Ljava/lang/Iterable;)Ljava/lang/Comparable;", false, min_or_throw),
        (COLLECTIONS, "maxWithOrThrow", "(Ljava/lang/Iterable;Ljava/util/Comparator;)Ljava/lang/Object;", false, max_with_or_throw),
        (COLLECTIONS, "minWithOrThrow", "(Ljava/lang/Iterable;Ljava/util/Comparator;)Ljava/lang/Object;", false, min_with_or_throw),
        (COLLECTIONS, "maxWithOrNull", "(Ljava/lang/Iterable;Ljava/util/Comparator;)Ljava/lang/Object;", false, max_with_or_null),
        (COLLECTIONS, "minWithOrNull", "(Ljava/lang/Iterable;Ljava/util/Comparator;)Ljava/lang/Object;", false, min_with_or_null),
        (COLLECTIONS, "addAll", "(Ljava/util/Collection;[Ljava/lang/Object;)Z", false, add_all_array),
        (COLLECTIONS, "sortedWith", "(Ljava/lang/Iterable;Ljava/util/Comparator;)Ljava/util/List;", false, sorted_with),
        (COLLECTIONS, "joinTo$default", "(Ljava/lang/Iterable;Ljava/lang/Appendable;Ljava/lang/CharSequence;Ljava/lang/CharSequence;Ljava/lang/CharSequence;ILjava/lang/CharSequence;Lkotlin/jvm/functions/Function1;ILjava/lang/Object;)Ljava/lang/Appendable;", false, join_to_default),
        (COLLECTIONS, "joinTo", "(Ljava/lang/Iterable;Ljava/lang/Appendable;Ljava/lang/CharSequence;Ljava/lang/CharSequence;Ljava/lang/CharSequence;ILjava/lang/CharSequence;Lkotlin/jvm/functions/Function1;)Ljava/lang/Appendable;", false, join_to),
        (COLLECTIONS, "sortWith", "(Ljava/util/List;Ljava/util/Comparator;)V", false, sort_list_with),
        ("Ljava/util/Collections;", "sort", "(Ljava/util/List;Ljava/util/Comparator;)V", false, sort_list_with),
        ("Ljava/util/ArrayList;", "sort", "(Ljava/util/Comparator;)V", true, sort_list_with),
        (ARRAYS, "sortedWith", "([Ljava/lang/Object;Ljava/util/Comparator;)Ljava/util/List;", false, array_sorted_with),
        (ARRAYS, "toHashSet", "([Ljava/lang/Object;)Ljava/util/HashSet;", false, array_to_hash_set),
        (ARRAYS, "reversedArray", "([B)[B", false, reversed_bytes),
        ("Lkotlin/collections/IndexedValue;", "<init>", "(ILjava/lang/Object;)V", true, indexed_value_init),
        ("Lkotlin/ranges/RangesKt;", "coerceAtMost", "(JJ)J", false, coerce_at_most_long),
        ("Lkotlin/ranges/RangesKt;", "coerceIn", "(JJJ)J", false, coerce_in_long),
        ("Lkotlin/text/StringsKt;", "removeSurrounding", "(Ljava/lang/String;Ljava/lang/CharSequence;Ljava/lang/CharSequence;)Ljava/lang/String;", false, remove_surrounding),
        ("Ljava/lang/Long;", "reverse", "(J)J", false, long_reverse),
        ("Ljava/lang/Long;", "reverseBytes", "(J)J", false, long_reverse_bytes),
        ("Ljava/lang/Long;", "numberOfLeadingZeros", "(J)I", false, long_leading_zeros),
        ("Ljava/lang/Long;", "numberOfTrailingZeros", "(J)I", false, long_trailing_zeros),
        ("Ljava/lang/Long;", "bitCount", "(J)I", false, long_bit_count),
        ("Ljava/lang/Long;", "rotateLeft", "(JI)J", false, long_rotate_left),
        ("Ljava/lang/Long;", "rotateRight", "(JI)J", false, long_rotate_right),
        ("Ljava/lang/Long;", "highestOneBit", "(J)J", false, long_highest_one_bit),
        ("Ljava/lang/Long;", "lowestOneBit", "(J)J", false, long_lowest_one_bit),
        ("Ljava/lang/Integer;", "reverse", "(I)I", false, int_reverse),
        ("Ljava/lang/Integer;", "numberOfLeadingZeros", "(I)I", false, int_leading_zeros),
        ("Ljava/lang/Integer;", "numberOfTrailingZeros", "(I)I", false, int_trailing_zeros),
        ("Lkotlin/text/UStringsKt;", "toString-JSWoG40", "(JI)Ljava/lang/String;", false, ulong_to_string_radix),
        ("Lkotlin/text/UStringsKt;", "toString-V7xB4Y4", "(II)Ljava/lang/String;", false, uint_to_string_radix),
        ("Lkotlinx/serialization/json/JsonElementKt;", "getDoubleOrNull", "(Lkotlinx/serialization/json/JsonPrimitive;)Ljava/lang/Double;", false, json_double_or_null),
        (GZIP, "<init>", "(Ljava/io/OutputStream;)V", true, gzip_init),
        (GZIP, "write", "([B)V", true, gzip_write_all),
        (GZIP, "write", "([BII)V", true, gzip_write_range),
        (GZIP, "write", "(I)V", true, gzip_write_byte),
        (GZIP, "finish", "()V", true, gzip_finish),
        (GZIP, "flush", "()V", true, gzip_flush),
        (GZIP, "close", "()V", true, gzip_close),
        // Java's ByteArrayOutputStream.close and flush do nothing; streams
        // that wrap one (GZIPOutputStream.use { }) close it.
        ("Lkotlin/collections/GroupingKt;", "eachCount", "(Lkotlin/collections/Grouping;)Ljava/util/Map;", false, each_count),
        ("Lkotlin/collections/GroupingKt__GroupingJVMKt;", "eachCount", "(Lkotlin/collections/Grouping;)Ljava/util/Map;", false, each_count),
        // Guest `groupingBy { }` objects implement this interface.
        ("Lkotlin/collections/Grouping;", "sourceIterator", "()Ljava/util/Iterator;", true, super::abstract_function),
        ("Lkotlin/collections/Grouping;", "keyOf", "(Ljava/lang/Object;)Ljava/lang/Object;", true, super::abstract_function),
        ("Ljava/io/ByteArrayOutputStream;", "close", "()V", true, nothing),
        ("Ljava/io/ByteArrayOutputStream;", "flush", "()V", true, nothing),
    ] {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })?;
    }
    let gzip = vm.ensure_class_by_desc(GZIP)?;
    if let Ok(output) = vm.ensure_class_by_desc("Ljava/io/OutputStream;") {
        vm.classes[gzip as usize].superclass = Some(output);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    #[test]
    fn long_parsing_with_a_radix_matches_kotlin() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let class = "Lkotlin/text/StringsKt;";
        let mut parse = |text: &str, radix: i32| {
            let text = vm.alloc_string(text);
            let value = vm
                .invoke_static(
                    class,
                    "toLongOrNull",
                    "(Ljava/lang/String;I)Ljava/lang/Long;",
                    vec![text, JValue::Int(radix)],
                )
                .unwrap();
            match vm.payload_of(value) {
                Some(Native::LongBox(v)) => Some(v),
                _ => None,
            }
        };
        assert_eq!(parse("zz", 36), Some(1295));
        assert_eq!(parse("-ZZ", 36), Some(-1295));
        assert_eq!(parse("+7fffffffffffffff", 16), Some(i64::MAX));
        assert_eq!(parse("-8000000000000000", 16), Some(i64::MIN));
        assert_eq!(parse("8000000000000000", 16), None);
        assert_eq!(parse("", 36), None);
        assert_eq!(parse("-", 36), None);
        assert_eq!(parse("1g", 16), None);
        let text = vm.alloc_string("10");
        let value = vm
            .invoke_static(
                class,
                "toLong",
                "(Ljava/lang/String;I)J",
                vec![text, JValue::Int(2)],
            )
            .unwrap();
        assert_eq!(value, JValue::Long(2));
        let text = vm.alloc_string("x");
        assert!(vm
            .invoke_static(
                class,
                "toLong",
                "(Ljava/lang/String;I)J",
                vec![text, JValue::Int(10)]
            )
            .is_err());
    }
    use super::*;

    #[test]
    fn digits_read_like_kotlin_with_a_radix() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let boxed = |vm: &mut Vm, v: JValue| match vm.payload_of(v) {
            Some(Native::IntBox(n)) => Some(n),
            _ => None,
        };
        let seven = digit_to_int_or_null(&mut vm, &[JValue::Int('7' as i32)]).unwrap();
        assert_eq!(boxed(&mut vm, seven), Some(7));
        let wide = digit_to_int_or_null(&mut vm, &[JValue::Int(0xFF13)]).unwrap();
        assert_eq!(boxed(&mut vm, wide), Some(3));
        assert!(digit_to_int_or_null(&mut vm, &[JValue::Int('x' as i32)])
            .unwrap()
            .is_null_ref());
        let hex = [JValue::Int('F' as i32), JValue::Int(16)];
        let f = digit_to_int_or_null_radix(&mut vm, &hex).unwrap();
        assert_eq!(boxed(&mut vm, f), Some(15));
        assert_eq!(digit_to_int_radix(&mut vm, &hex).unwrap(), JValue::Int(15));
        assert!(digit_to_int_radix(&mut vm, &[JValue::Int('g' as i32), JValue::Int(16)]).is_err());
        assert!(
            digit_to_int_or_null_radix(&mut vm, &[JValue::Int('1' as i32), JValue::Int(40)])
                .is_err()
        );
    }

    #[test]
    fn thread_with_a_defaulted_start_runs_its_block() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let key = (
            vm.intern("Lkotlin/concurrent/ThreadsKt;"),
            vm.intern("thread$default"),
            vm.intern(THREAD_DEFAULT),
        );
        assert!(vm.natives.contains_key(&key));
        // start=false given explicitly stays false: no block is needed.
        let given = [
            JValue::Int(0),
            JValue::Int(0),
            JValue::Null,
            JValue::Null,
            JValue::Int(-1),
            JValue::Null,
            JValue::Int(0b11110),
            JValue::Null,
        ];
        assert!(thread_default(&mut vm, &given).is_ok());
    }

    #[test]
    fn replace_after_and_before_follow_kotlins_argument_order() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let text = vm.alloc_string("a/b/c");
        let slash = vm.alloc_string("/");
        let new = vm.alloc_string("X");
        let none = vm.alloc_string("?");
        let mut run = |f: dexvm::vm::NativeFn, delimiter: JValue, missing: JValue, mask: i32| {
            let out = f(
                &mut vm,
                &[
                    text,
                    delimiter,
                    new,
                    missing,
                    JValue::Int(mask),
                    JValue::Null,
                ],
            )
            .unwrap();
            vm.str_of_jvalue(out).unwrap()
        };
        // Cyanide & Happiness: missingDelimiterValue defaulted (bit 2).
        assert_eq!(
            run(replace_after_last_default, slash, JValue::Null, 4),
            "a/b/X"
        );
        assert_eq!(run(replace_after_default, slash, JValue::Null, 4), "a/X");
        assert_eq!(
            run(
                replace_before_default,
                JValue::Int('/' as i32),
                JValue::Null,
                4
            ),
            "X/b/c"
        );
        assert_eq!(
            run(replace_before_last_default, slash, JValue::Null, 4),
            "X/c"
        );
        let dash = JValue::Int('-' as i32);
        assert_eq!(
            run(replace_after_last_default, dash, JValue::Null, 4),
            "a/b/c"
        );
        assert_eq!(run(replace_after_last, dash, none, 0), "?");
    }

    #[test]
    fn join_to_appends_to_the_buffer_with_the_mask_shifted() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let a = vm.alloc_string("a");
        let b = vm.alloc_string("b");
        let items = list(&mut vm, vec![a, b]).unwrap();
        let buffer = vm
            .alloc_native(
                "Ljava/lang/StringBuilder;",
                Native::StringBuilder("x:".into()),
            )
            .unwrap();
        let separator = vm.alloc_string("-");
        // Lua Scans' call: a separator, everything else defaulted.
        let args = [
            items,
            buffer,
            separator,
            JValue::Null,
            JValue::Null,
            JValue::Int(0),
            JValue::Null,
            JValue::Null,
            JValue::Int(0b111100 | 0b1000000),
            JValue::Null,
        ];
        assert_eq!(join_to_default(&mut vm, &args).unwrap(), buffer);
        assert!(matches!(
            vm.payload_of(buffer),
            Some(Native::StringBuilder(text)) if text == "x:a-b"
        ));
        // Every default: ", ".
        let mut defaults = args;
        defaults[8] = JValue::Int(0b1111110);
        join_to_default(&mut vm, &defaults).unwrap();
        assert!(matches!(
            vm.payload_of(buffer),
            Some(Native::StringBuilder(text)) if text == "x:a-ba, b"
        ));
    }

    #[test]
    fn unsigned_radix_and_bit_operations_match_kotlin_and_java() {
        assert_eq!(
            radix_string(u64::MAX, 16).as_deref(),
            Some("ffffffffffffffff")
        );
        assert_eq!(radix_string(255, 2).as_deref(), Some("11111111"));
        assert_eq!(radix_string(0, 36).as_deref(), Some("0"));
        assert_eq!(radix_string(35, 36).as_deref(), Some("z"));
        assert!(radix_string(1, 37).is_none());
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        assert_eq!(
            long_reverse(&mut vm, &[JValue::Long(1)]).unwrap(),
            JValue::Long(i64::MIN)
        );
        assert_eq!(
            long_leading_zeros(&mut vm, &[JValue::Long(1)]).unwrap(),
            JValue::Int(63)
        );
        assert_eq!(
            long_leading_zeros(&mut vm, &[JValue::Long(0)]).unwrap(),
            JValue::Int(64)
        );
        assert_eq!(
            long_highest_one_bit(&mut vm, &[JValue::Long(-1)]).unwrap(),
            JValue::Long(i64::MIN)
        );
        assert_eq!(
            long_lowest_one_bit(&mut vm, &[JValue::Long(12)]).unwrap(),
            JValue::Long(4)
        );
        assert_eq!(
            coerce_in_long(
                &mut vm,
                &[JValue::Long(9), JValue::Long(1), JValue::Long(5)]
            )
            .unwrap(),
            JValue::Long(5)
        );
        assert!(coerce_in_long(
            &mut vm,
            &[JValue::Long(9), JValue::Long(5), JValue::Long(1)]
        )
        .is_err());
    }

    #[test]
    fn gzip_output_stream_writes_a_standard_gzip_member_on_close() {
        use std::io::Read as _;
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let out = vm
            .alloc_native(
                "Ljava/io/ByteArrayOutputStream;",
                Native::ByteArrayOutputStream(vec![]),
            )
            .unwrap();
        let gzip = vm
            .alloc_native(GZIP, Native::Array(ArrayData::Byte(vec![])))
            .unwrap();
        gzip_init(&mut vm, &[gzip, out]).unwrap();
        let data = b"{\"owned\":true}".map(|b| b as i8).to_vec();
        let array = vm
            .alloc_native("[B", Native::Array(ArrayData::Byte(data)))
            .unwrap();
        gzip_write_all(&mut vm, &[gzip, array]).unwrap();
        gzip_write_byte(&mut vm, &[gzip, JValue::Int(b'!' as i32)]).unwrap();
        gzip_close(&mut vm, &[gzip]).unwrap();
        let Some(Native::ByteArrayOutputStream(bytes)) = vm.payload_of(out) else {
            panic!("Missing output")
        };
        assert_eq!(&bytes[..2], &[0x1f, 0x8b]);
        let mut text = String::new();
        flate2::read::GzDecoder::new(&bytes[..])
            .read_to_string(&mut text)
            .unwrap();
        assert_eq!(text, "{\"owned\":true}!");
        assert!(
            gzip_write_byte(&mut vm, &[gzip, JValue::Int(1)]).is_err(),
            "closed streams refuse writes"
        );
    }

    #[test]
    fn strings_and_json_numbers_follow_kotlin() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        let text = vm.alloc_string("[owned]");
        let (open, close) = (vm.alloc_string("["), vm.alloc_string("]"));
        let inner = remove_surrounding(&mut vm, &[text, open, close]).unwrap();
        assert_eq!(vm.str_of_jvalue(inner).as_deref(), Some("owned"));
        let short = vm.alloc_string("[");
        assert_eq!(
            remove_surrounding(&mut vm, &[short, open, close]).unwrap(),
            short
        );
        for (json, expected) in [
            (JsonVal::Str("8.5".into()), Some(8.5)),
            (JsonVal::Int(3), Some(3.0)),
            (JsonVal::Str("owned".into()), None),
            (JsonVal::Bool(true), None),
            (JsonVal::Null, None),
        ] {
            let primitive = vm
                .alloc_native(
                    "Lkotlinx/serialization/json/JsonPrimitive;",
                    Native::Json(json),
                )
                .unwrap();
            let value = json_double_or_null(&mut vm, &[primitive]).unwrap();
            match expected {
                Some(number) => {
                    assert!(
                        matches!(vm.payload_of(value), Some(Native::DoubleBox(n)) if n == number)
                    )
                }
                None => assert_eq!(value, JValue::Null),
            }
        }
    }

    /// A collection reclaims every slot it cannot reach, free ones included.
    /// Two in a row (a kept source collects before reuse and again before
    /// its call) listed a slot twice, and two live objects later shared it:
    /// SubManhwa's list became an `Element` ("Element.add"), Comix's text a
    /// `JsonPrimitive` ("JsonPrimitive.length"), until a retry started over.
    #[test]
    fn collections_in_a_row_never_give_one_slot_to_two_objects() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        let boxed = |vm: &mut Vm, n: i32| {
            vm.alloc_native("Ljava/lang/Integer;", Native::IntBox(n))
                .unwrap()
                .as_obj()
        };
        for n in 0..4 {
            boxed(&mut vm, n);
        }
        let from = vm.arena.objects.len() as u32;
        boxed(&mut vm, 4);
        assert_eq!(vm.gc_young(from, &[]), 1);
        assert_eq!(vm.gc(&[]), 4);
        assert_eq!(vm.gc(&[]), 0, "slots already free are not freed again");
        let mut ids = std::collections::HashSet::new();
        for n in 0..10 {
            let id = boxed(&mut vm, n);
            assert!(ids.insert(id), "slot {id} given to two objects");
        }
        assert_eq!(vm.arena.live_count(), vm.arena.objects.len());
    }

    #[test]
    fn young_collection_keeps_what_older_objects_statics_and_roots_reach() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        let boxed = |vm: &mut Vm, n: i32| {
            vm.alloc_native("Ljava/lang/Integer;", Native::IntBox(n))
                .unwrap()
        };
        let holder = list(&mut vm, vec![]).unwrap();
        let from = vm.arena.objects.len() as u32;
        let lost = boxed(&mut vm, 1);
        let held = boxed(&mut vm, 2);
        let inner = boxed(&mut vm, 3);
        let rooted = list(&mut vm, vec![inner]).unwrap();
        if let Some(Native::List(items)) =
            vm.arena.objects[holder.as_obj() as usize].native.as_mut()
        {
            items.push(held);
        }
        let live = vm.arena.live_count();
        assert_eq!(vm.gc_young(from, &[rooted.as_obj()]), 1);
        assert_eq!(vm.arena.live_count(), live - 1);
        for kept in [held, inner, rooted] {
            assert!(vm.arena.objects[kept.as_obj() as usize].native.is_some());
        }
        assert!(vm.arena.objects[lost.as_obj() as usize].native.is_none());
        assert!(matches!(vm.payload_of(held), Some(Native::IntBox(2))));
        // The slot is reused, and nothing older than the window is a candidate.
        let reused = boxed(&mut vm, 4);
        assert_eq!(reused, lost);
        assert_eq!(vm.gc_young(vm.arena.objects.len() as u32, &[]), 0);
    }

    /// A comparator that boxes both keys, as `compareBy { it.count }` does.
    fn boxing_compare(vm: &mut Vm, args: &[JValue]) -> R {
        let key = |vm: &mut Vm, v: JValue| match vm.payload_of(v) {
            Some(Native::IntBox(n)) => n,
            _ => 0,
        };
        let (a, b) = (key(vm, args[1]), key(vm, args[2]));
        for value in [a, b] {
            vm.alloc_native("Ljava/lang/Integer;", Native::IntBox(value))
                .map_err(NatErr::Fatal)?;
        }
        Ok(JValue::Int(a.cmp(&b) as i32))
    }

    #[test]
    fn sorting_reclaims_what_the_comparator_leaves_behind() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let class = "Lanime/test/BoxingComparator;";
        vm.register_native(NativeEntry {
            class,
            name: "compare",
            sig: "(Ljava/lang/Object;Ljava/lang/Object;)I",
            instance: true,
            f: boxing_compare,
        })
        .unwrap();
        let comparator = vm.alloc_native(class, Native::IntBox(0)).unwrap();
        let count = 30_000;
        let values: Vec<JValue> = (0..count)
            .map(|i| {
                vm.alloc_native("Ljava/lang/Integer;", Native::IntBox((i * 7919) % count))
                    .unwrap()
            })
            .collect();
        let items = list(&mut vm, values).unwrap();
        let before = vm.arena.live_count();
        vm.budget = i64::MAX / 2;
        let sorted = sorted_with(&mut vm, &[items, comparator]).unwrap();
        let Some(Native::List(sorted)) = vm.payload_of(sorted) else {
            panic!("sortedWith returns a list")
        };
        let keys: Vec<i32> = sorted
            .iter()
            .map(|v| match vm.payload_of(*v) {
                Some(Native::IntBox(n)) => n,
                _ => -1,
            })
            .collect();
        assert_eq!(keys, (0..count).collect::<Vec<_>>());
        // About 800,000 boxes were made; at most one collection step stays.
        let left = vm.arena.live_count() - before;
        assert!(left <= (1 << 18) + 16, "{left} objects left after the sort");
    }

    #[test]
    fn collections_of_a_creator_list_size_are_charged_not_refused() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.budget = 10_000_000;
        assert!(charge(&mut vm, 160_000).is_ok());
        assert_eq!(vm.budget, 10_000_000 - 160_001);
        assert!(matches!(
            charge(&mut vm, LIMIT + 1),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
    }
}
