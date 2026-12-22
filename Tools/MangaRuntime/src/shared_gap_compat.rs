//! Plain Java, Kotlin, okio, OkHttp and Android calls the catalog check
//! for 0.62.69 found missing across several current packages. Each one is a library
//! function with a fixed meaning; nothing here knows about a source.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;
const LIMIT: usize = 100_000;
const BYTES: usize = 16_000_000;
const RANGES: &str = "Lkotlin/ranges/RangesKt;";
const INTRINSICS: &str = "Lkotlin/jvm/internal/Intrinsics;";
const COLLECTIONS: &str = "Lkotlin/collections/CollectionsKt;";
const ARRAYS: &str = "Lkotlin/collections/ArraysKt;";
const MAPS: &str = "Lkotlin/collections/MapsKt;";
const STRING: &str = "Ljava/lang/String;";
const BYTE_BUFFER: &str = "Ljava/nio/ByteBuffer;";
const BYTE_STRING: &str = "Lokio/ByteString;";
const RECT: &str = "Landroid/graphics/Rect;";
const ZIP_ERROR: &str = "Ljava/util/zip/ZipException;";
const DEFERRED: &str = "Lkotlinx/coroutines/CompletableDeferred;";

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}
fn thrown(vm: &mut Vm, class: &str, message: impl Into<String>) -> NatErr {
    let message: String = message.into();
    NatErr::Throw(vm.throwable_of(class, message))
}
fn charge(vm: &mut Vm, units: usize) -> Result<(), NatErr> {
    let cost = 1 + units as i64 / 8;
    if vm.budget < cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}
fn call(vm: &mut Vm, object: JValue, name: &str, sig: &str, args: Vec<JValue>) -> R {
    if object.is_null_ref() {
        return Err(npe(vm));
    }
    vm.invoke_virtual_args(object, name, sig, args)
        .map_err(rethrow)
}
fn call_static(vm: &mut Vm, class: &str, name: &str, sig: &str, args: Vec<JValue>) -> R {
    vm.invoke_static(class, name, sig, args).map_err(rethrow)
}
/// A guest exception stays one the guest can catch.
fn rethrow(error: JvmError) -> NatErr {
    match error {
        JvmError::Uncaught(object) => NatErr::Throw(object),
        other => NatErr::Fatal(other),
    }
}
fn bool(value: bool) -> R {
    Ok(JValue::Int(i32::from(value)))
}
/// The elements of any guest Iterable or Sequence, through its iterator.
fn elements(vm: &mut Vm, values: JValue) -> Result<Vec<JValue>, NatErr> {
    let iterator = call(vm, values, "iterator", "()Ljava/util/Iterator;", vec![])?;
    let mut out = vec![];
    while call(vm, iterator, "hasNext", "()Z", vec![])?.as_int() != 0 {
        if out.len() >= LIMIT {
            return Err(NatErr::Fatal(JvmError::BudgetExceeded));
        }
        out.push(call(vm, iterator, "next", "()Ljava/lang/Object;", vec![])?);
    }
    Ok(out)
}
fn list(vm: &mut Vm, values: Vec<JValue>) -> R {
    charge(vm, values.len())?;
    vm.alloc_native("Ljava/util/ArrayList;", Native::List(values))
        .map_err(NatErr::Fatal)
}
fn double_of(vm: &mut Vm, value: JValue) -> Result<f64, NatErr> {
    match value {
        JValue::Double(v) => Ok(v),
        JValue::Float(v) => Ok(f64::from(v)),
        _ => Err(npe(vm)),
    }
}
fn float_of(vm: &mut Vm, value: JValue) -> Result<f32, NatErr> {
    match value {
        JValue::Float(v) => Ok(v),
        _ => Err(npe(vm)),
    }
}

// MARK: Numbers

/// Rounds towards zero, keeping -0.0, NaN and infinities.
fn truncate(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Double(double_of(vm, args[0])?.trunc()))
}
fn empty_range(vm: &mut Vm, most: String, least: String) -> NatErr {
    thrown(
        vm,
        "Ljava/lang/IllegalArgumentException;",
        format!(
            "Cannot coerce value to an empty range: maximum {most} is less than minimum {least}."
        ),
    )
}
fn coerce_in_float(vm: &mut Vm, args: &[JValue]) -> R {
    let (value, least, most) = (
        float_of(vm, args[0])?,
        float_of(vm, args[1])?,
        float_of(vm, args[2])?,
    );
    if least > most {
        return Err(empty_range(vm, most.to_string(), least.to_string()));
    }
    // Written as Kotlin does, so NaN stays NaN.
    Ok(JValue::Float(if value < least {
        least
    } else if value > most {
        most
    } else {
        value
    }))
}
fn coerce_in_double(vm: &mut Vm, args: &[JValue]) -> R {
    let (value, least, most) = (
        double_of(vm, args[0])?,
        double_of(vm, args[1])?,
        double_of(vm, args[2])?,
    );
    if least > most {
        return Err(empty_range(vm, most.to_string(), least.to_string()));
    }
    Ok(JValue::Double(if value < least {
        least
    } else if value > most {
        most
    } else {
        value
    }))
}
fn at_least_float(vm: &mut Vm, args: &[JValue]) -> R {
    let (value, least) = (float_of(vm, args[0])?, float_of(vm, args[1])?);
    Ok(JValue::Float(if value < least { least } else { value }))
}
fn at_most_float(vm: &mut Vm, args: &[JValue]) -> R {
    let (value, most) = (float_of(vm, args[0])?, float_of(vm, args[1])?);
    Ok(JValue::Float(if value > most { most } else { value }))
}
/// Kotlin's `boxed == primitive`: false for null, else IEEE equality.
fn equal_numbers(vm: &mut Vm, args: &[JValue]) -> R {
    let mut values = [None; 2];
    for (value, arg) in values.iter_mut().zip(args) {
        *value = match arg {
            JValue::Double(v) => Some(*v),
            JValue::Float(v) => Some(f64::from(*v)),
            object => match vm.payload_of(*object) {
                Some(Native::DoubleBox(v)) => Some(v),
                Some(Native::FloatBox(v)) => Some(f64::from(v)),
                _ => None,
            },
        };
    }
    bool(matches!(values, [Some(a), Some(b)] if a == b))
}
fn remainder_unsigned(vm: &mut Vm, args: &[JValue]) -> R {
    let (value, divisor) = (args[0].as_long() as u64, args[1].as_long() as u64);
    match value.checked_rem(divisor) {
        Some(rest) => Ok(JValue::Long(rest as i64)),
        None => Err(thrown(vm, "Ljava/lang/ArithmeticException;", "/ by zero")),
    }
}
fn big_xor(vm: &mut Vm, args: &[JValue]) -> R {
    let (Some(Native::BigInt(a)), Some(Native::BigInt(b))) =
        (vm.payload_of(args[0]), vm.payload_of(args[1]))
    else {
        return Err(npe(vm));
    };
    vm.alloc_native("Ljava/math/BigInteger;", Native::BigInt(a ^ b))
        .map_err(NatErr::Fatal)
}

// MARK: Collections

fn sum_of_long(vm: &mut Vm, args: &[JValue]) -> R {
    let mut sum = 0_i64;
    for value in elements(vm, args[0])? {
        match vm.payload_of(value) {
            Some(Native::LongBox(v)) => sum = sum.wrapping_add(v),
            _ => return Err(npe(vm)),
        }
    }
    Ok(JValue::Long(sum))
}
/// `addAll(collection, sequence)`, through the collection's own `add`.
fn add_all_sequence(vm: &mut Vm, args: &[JValue]) -> R {
    let mut changed = false;
    for value in elements(vm, args[1])? {
        changed |= call(vm, args[0], "add", "(Ljava/lang/Object;)Z", vec![value])?.as_int() != 0;
    }
    bool(changed)
}
fn zip_with_next(vm: &mut Vm, args: &[JValue]) -> R {
    let values = elements(vm, args[0])?;
    let mut pairs = vec![];
    for pair in values.windows(2) {
        pairs.push(
            vm.alloc_native("Lkotlin/Pair;", Native::Pair(pair[0], pair[1]))
                .map_err(NatErr::Fatal)?,
        );
    }
    list(vm, pairs)
}
fn bytes_of(vm: &mut Vm, value: JValue) -> Result<Vec<i8>, NatErr> {
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Byte(bytes))) => {
            charge(vm, bytes.len())?;
            Ok(bytes)
        }
        _ => Err(npe(vm)),
    }
}
fn ints_of(vm: &mut Vm, value: JValue) -> Result<Vec<i32>, NatErr> {
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Int(values))) => {
            charge(vm, values.len())?;
            Ok(values)
        }
        _ => Err(npe(vm)),
    }
}
fn no_such_element(vm: &mut Vm) -> NatErr {
    thrown(vm, "Ljava/util/NoSuchElementException;", "Array is empty.")
}
fn first_byte(vm: &mut Vm, args: &[JValue]) -> R {
    match bytes_of(vm, args[0])?.first() {
        Some(byte) => Ok(JValue::Int(i32::from(*byte))),
        None => Err(no_such_element(vm)),
    }
}
fn last_int(vm: &mut Vm, args: &[JValue]) -> R {
    match ints_of(vm, args[0])?.last() {
        Some(value) => Ok(JValue::Int(*value)),
        None => Err(no_such_element(vm)),
    }
}
fn boxed_byte(vm: &mut Vm, byte: i8) -> R {
    vm.alloc_native("Ljava/lang/Byte;", Native::ByteBox(byte))
        .map_err(NatErr::Fatal)
}
fn byte_or_null(vm: &mut Vm, args: &[JValue]) -> R {
    let bytes = bytes_of(vm, args[0])?;
    match usize::try_from(args[1].as_int())
        .ok()
        .and_then(|index| bytes.get(index))
    {
        Some(byte) => boxed_byte(vm, *byte),
        None => Ok(JValue::Null),
    }
}
fn some_bytes(vm: &mut Vm, args: &[JValue], end: bool) -> R {
    let bytes = bytes_of(vm, args[0])?;
    let Ok(count) = usize::try_from(args[1].as_int()) else {
        let message = format!(
            "Requested element count {} is less than zero.",
            args[1].as_int()
        );
        return Err(thrown(vm, "Ljava/lang/IllegalArgumentException;", message));
    };
    let count = count.min(bytes.len());
    let range = if end {
        bytes.len() - count..bytes.len()
    } else {
        0..count
    };
    let mut values = vec![];
    for byte in &bytes[range] {
        values.push(boxed_byte(vm, *byte)?);
    }
    list(vm, values)
}
fn take_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    some_bytes(vm, args, false)
}
fn take_last_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    some_bytes(vm, args, true)
}
fn index_of_int(vm: &mut Vm, args: &[JValue]) -> R {
    let wanted = args[1].as_int();
    let values = ints_of(vm, args[0])?;
    let index = values.iter().position(|value| *value == wanted);
    Ok(JValue::Int(index.map_or(-1, |index| index as i32)))
}
fn int_array(vm: &mut Vm, values: Vec<i32>) -> R {
    vm.alloc_native("[I", Native::Array(ArrayData::Int(values)))
        .map_err(NatErr::Fatal)
}
fn plus_ints(vm: &mut Vm, args: &[JValue]) -> R {
    let mut values = ints_of(vm, args[0])?;
    values.extend(ints_of(vm, args[1])?);
    int_array(vm, values)
}
fn store_ints(vm: &mut Vm, target: JValue, values: Vec<i32>) {
    vm.arena.objects[target.as_obj() as usize].native = Some(Native::Array(ArrayData::Int(values)));
}
fn sort_ints(vm: &mut Vm, args: &[JValue]) -> R {
    let mut values = ints_of(vm, args[0])?;
    values.sort_unstable();
    store_ints(vm, args[0], values);
    Ok(JValue::Null)
}
/// `source.copyInto(destination, offset, start, end)`; both may be one array.
fn copy_ints_into(vm: &mut Vm, args: &[JValue]) -> R {
    let source = ints_of(vm, args[0])?;
    let mut target = ints_of(vm, args[1])?;
    let index = |at: usize| usize::try_from(args[at].as_int()).unwrap_or(usize::MAX);
    let (offset, start, end) = (index(2), index(3), index(4));
    let part = source.get(start..end);
    let room = part.and_then(|part| target.get_mut(offset..offset.checked_add(part.len())?));
    let (Some(part), Some(room)) = (part, room) else {
        return Err(thrown(
            vm,
            "Ljava/lang/ArrayIndexOutOfBoundsException;",
            format!("copyInto offset {offset}, range {start}..{end}"),
        ));
    };
    room.copy_from_slice(part);
    store_ints(vm, args[1], target);
    Ok(args[1])
}
/// `map - key`: a copy without the key.
fn map_minus(vm: &mut Vm, args: &[JValue]) -> R {
    let copy = call_static(
        vm,
        MAPS,
        "toMutableMap",
        "(Ljava/util/Map;)Ljava/util/Map;",
        vec![args[0]],
    )?;
    call(
        vm,
        copy,
        "remove",
        "(Ljava/lang/Object;)Ljava/lang/Object;",
        vec![args[1]],
    )?;
    Ok(copy)
}
fn put_all_pairs(vm: &mut Vm, args: &[JValue]) -> R {
    let object = "()Ljava/lang/Object;";
    for pair in elements(vm, args[1])? {
        let key = call(vm, pair, "getFirst", object, vec![])?;
        let value = call(vm, pair, "getSecond", object, vec![])?;
        call(
            vm,
            args[0],
            "put",
            "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
            vec![key, value],
        )?;
    }
    Ok(JValue::Null)
}

// MARK: Text

fn units(vm: &mut Vm, value: JValue) -> Result<Vec<u16>, NatErr> {
    let text = vm.str_of_jvalue(value).ok_or_else(|| npe(vm))?;
    charge(vm, text.len())?;
    Ok(text.encode_utf16().collect())
}
fn pair_at(units: &[u16], index: usize) -> bool {
    matches!(units.get(index), Some(0xd800..=0xdbff))
        && matches!(units.get(index + 1), Some(0xdc00..=0xdfff))
}
fn out_of_bounds(vm: &mut Vm) -> NatErr {
    thrown(vm, "Ljava/lang/IndexOutOfBoundsException;", "index")
}
/// The UTF-16 index `count` code points after (or before) `index`.
fn offset_by_code_points(vm: &mut Vm, args: &[JValue]) -> R {
    let units = units(vm, args[0])?;
    let count = args[2].as_int();
    let mut index = match usize::try_from(args[1].as_int()) {
        Ok(index) if index <= units.len() => index,
        _ => return Err(out_of_bounds(vm)),
    };
    for _ in 0..count.unsigned_abs() {
        if count > 0 {
            if index >= units.len() {
                return Err(out_of_bounds(vm));
            }
            index += 1 + usize::from(pair_at(&units, index));
        } else {
            if index == 0 {
                return Err(out_of_bounds(vm));
            }
            index -= 1 + usize::from(index >= 2 && pair_at(&units, index - 2));
        }
    }
    Ok(JValue::Int(index as i32))
}
fn code_point_count(vm: &mut Vm, args: &[JValue]) -> R {
    let units = units(vm, args[0])?;
    let bounds = usize::try_from(args[1].as_int())
        .ok()
        .zip(usize::try_from(args[2].as_int()).ok());
    let Some(part) = bounds.and_then(|(start, end)| units.get(start..end)) else {
        return Err(out_of_bounds(vm));
    };
    Ok(JValue::Int(
        char::decode_utf16(part.iter().copied()).count() as i32,
    ))
}
fn is_iso_control(_: &mut Vm, args: &[JValue]) -> R {
    bool(matches!(args[0].as_int(), 0..=0x1f | 0x7f..=0x9f))
}
/// Title case differs from upper case only for a few digraphs.
fn to_title_case(_: &mut Vm, args: &[JValue]) -> R {
    let code = args[0].as_int();
    let title = match code {
        0x1c4..=0x1c6 => 0x1c5,
        0x1c7..=0x1c9 => 0x1c8,
        0x1ca..=0x1cc => 0x1cb,
        0x1f1..=0x1f3 => 0x1f2,
        _ => char::from_u32(code as u32).map_or(code, |ch| {
            let mut upper = ch.to_uppercase();
            match (upper.next(), upper.next()) {
                // A char stays one char: "ß" has no single upper-case form.
                (Some(one), None) => one as i32,
                _ => code,
            }
        }),
    };
    Ok(JValue::Int(title))
}
/// `regex.matchAt(text, index)`: the match that starts exactly there.
fn match_at(vm: &mut Vm, args: &[JValue]) -> R {
    let found = call(
        vm,
        args[0],
        "find",
        "(Ljava/lang/CharSequence;I)Lkotlin/text/MatchResult;",
        vec![args[1], args[2]],
    )?;
    if found.is_null_ref() {
        return Ok(found);
    }
    let range = call(vm, found, "getRange", "()Lkotlin/ranges/IntRange;", vec![])?;
    match vm.payload_of(range) {
        Some(Native::IntRange(first, _)) if first == args[2].as_int() => Ok(found),
        _ => Ok(JValue::Null),
    }
}

// MARK: Bytes

fn output_size(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.payload_of(args[0]) {
        Some(Native::ByteArrayOutputStream(bytes)) => Ok(JValue::Int(bytes.len() as i32)),
        _ => Err(npe(vm)),
    }
}
/// Writes or reads at an absolute index, leaving the position alone.
fn buffer_slot(vm: &mut Vm, args: &[JValue], bytes: &mut [u8], write: bool) -> Result<(), NatErr> {
    let index = usize::try_from(args[1].as_int()).unwrap_or(usize::MAX);
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    if let Some(Native::ByteBuffer {
        data,
        limit,
        big_endian,
        ..
    }) = vm.arena.objects[args[0].as_obj() as usize].native.as_mut()
    {
        let end = index.checked_add(bytes.len()).filter(|end| end <= limit);
        if let Some(slot) = end.and_then(|end| data.get_mut(index..end)) {
            if write {
                if !*big_endian {
                    bytes.reverse();
                }
                slot.copy_from_slice(bytes);
            } else {
                bytes.copy_from_slice(slot);
            }
            return Ok(());
        }
    }
    Err(out_of_bounds(vm))
}
fn put_int_at(vm: &mut Vm, args: &[JValue]) -> R {
    buffer_slot(vm, args, &mut args[2].as_int().to_be_bytes(), true)?;
    Ok(args[0])
}
fn put_long_at(vm: &mut Vm, args: &[JValue]) -> R {
    buffer_slot(vm, args, &mut args[2].as_long().to_be_bytes(), true)?;
    Ok(args[0])
}
fn get_byte_at(vm: &mut Vm, args: &[JValue]) -> R {
    let mut byte = [0];
    buffer_slot(vm, args, &mut byte, false)?;
    Ok(JValue::Int(i32::from(byte[0] as i8)))
}
/// Compares whole arrays, whatever the first difference is; null never equals
/// an array.
fn digests_equal(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() || args[1].is_null_ref() {
        return bool(args[0].is_null_ref() && args[1].is_null_ref());
    }
    let (left, right) = (bytes_of(vm, args[0])?, bytes_of(vm, args[1])?);
    bool(left == right)
}
fn byte_string(vm: &mut Vm, bytes: Vec<i8>) -> R {
    vm.alloc_native(BYTE_STRING, Native::Array(ArrayData::Byte(bytes)))
        .map_err(NatErr::Fatal)
}
fn decode_hex(vm: &mut Vm, args: &[JValue]) -> R {
    // The runtime registers companion calls with and without the companion.
    let value = *args.last().expect("one argument");
    let text = vm.str_of_jvalue(value).ok_or_else(|| npe(vm))?;
    charge(vm, text.len())?;
    let digits: Option<Vec<u8>> = text
        .chars()
        .map(|ch| ch.to_digit(16).map(|digit| digit as u8))
        .collect();
    match digits {
        Some(digits) if digits.len() % 2 == 0 => {
            let bytes = digits.chunks(2).map(|two| (two[0] << 4 | two[1]) as i8);
            byte_string(vm, bytes.collect())
        }
        Some(_) => Err(thrown(
            vm,
            "Ljava/lang/IllegalArgumentException;",
            format!("Unexpected hex string: {text}"),
        )),
        None => Err(thrown(
            vm,
            "Ljava/lang/IllegalArgumentException;",
            "Unexpected hex digit",
        )),
    }
}
fn write_byte_string(vm: &mut Vm, args: &[JValue]) -> R {
    let bytes = bytes_of(vm, args[1])?;
    let array = vm
        .alloc_native("[B", Native::Array(ArrayData::Byte(bytes)))
        .map_err(NatErr::Fatal)?;
    call(vm, args[0], "write", "([B)Lokio/Buffer;", vec![array])
}
/// What is left to read of an in-memory source.
fn unread(vm: &mut Vm, source: JValue) -> Result<Option<Vec<u8>>, NatErr> {
    match vm.payload_of(source) {
        Some(Native::OkioBuf { bytes, pos }) => {
            let rest = bytes.get(pos..).unwrap_or_default().to_vec();
            charge(vm, rest.len())?;
            Ok(Some(rest))
        }
        _ => Ok(None),
    }
}
/// `rangeEquals(offset, bytes)`: looks ahead without reading.
fn range_equals(vm: &mut Vm, args: &[JValue]) -> R {
    let wanted: Vec<u8> = bytes_of(vm, args[2])?.iter().map(|b| *b as u8).collect();
    let Ok(offset) = usize::try_from(args[1].as_long()) else {
        return bool(false);
    };
    let Some(end) = offset.checked_add(wanted.len()).filter(|n| *n <= BYTES) else {
        return bool(false);
    };
    let mut source = args[0];
    if unread(vm, source)?.is_none() {
        // A streaming source buffers what was asked for.
        let need = JValue::Long(end as i64);
        if call(vm, source, "request", "(J)Z", vec![need])?.as_int() == 0 {
            return bool(false);
        }
        source = call(vm, source, "getBuffer", "()Lokio/Buffer;", vec![])?;
    }
    let bytes = unread(vm, source)?.unwrap_or_default();
    bool(bytes.get(offset..end) == Some(&wanted[..]))
}
fn read_byte_string(vm: &mut Vm, args: &[JValue]) -> R {
    let array = match args.get(1) {
        Some(count) => call(vm, args[0], "readByteArray", "(J)[B", vec![*count])?,
        None => call(vm, args[0], "readByteArray", "()[B", vec![])?,
    };
    let bytes = bytes_of(vm, array)?;
    byte_string(vm, bytes)
}

// MARK: OkHttp

/// `Response.Builder.addHeader` keeps earlier values of the same name.
fn add_response_header(vm: &mut Vm, args: &[JValue]) -> R {
    let name = vm.str_of_jvalue(args[1]).ok_or_else(|| npe(vm))?;
    let value = vm.str_of_jvalue(args[2]).ok_or_else(|| npe(vm))?;
    match vm.arena.objects[args[0].as_obj() as usize].native.as_mut() {
        Some(Native::ResponseBuilder { headers, .. }) => headers.push((name, value)),
        _ => return Err(npe(vm)),
    }
    Ok(args[0])
}
/// `mediaType.charset(default)`: the type's `charset`, or the default when it
/// has none or names one that doesn't exist.
fn media_charset(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Str(media)) = vm.payload_of(args[0]) else {
        return Err(npe(vm));
    };
    let name = media.split(';').skip(1).find_map(|part| {
        let (key, value) = part.split_once('=')?;
        let value = value.trim().trim_matches(['"', '\'']);
        key.trim()
            .eq_ignore_ascii_case("charset")
            .then(|| value.to_owned())
    });
    let Some(name) = name else {
        return Ok(args[1]);
    };
    let name = vm.alloc_string(&name);
    let sig = "(Ljava/lang/String;)Ljava/nio/charset/Charset;";
    match call_static(vm, "Ljava/nio/charset/Charset;", "forName", sig, vec![name]) {
        Err(NatErr::Throw(_)) => Ok(args[1]),
        result => result,
    }
}
fn media_charset_default(vm: &mut Vm, args: &[JValue]) -> R {
    let fallback = if args[2].as_int() & 1 != 0 {
        JValue::Null
    } else {
        args[1]
    };
    media_charset(vm, &[args[0], fallback])
}
fn create_body(vm: &mut Vm, args: &[JValue], sig: &str) -> R {
    let media = if args[3].as_int() & 1 != 0 {
        JValue::Null
    } else {
        args[2]
    };
    call(vm, args[0], "create", sig, vec![args[1], media])
}
fn create_string_body(vm: &mut Vm, args: &[JValue]) -> R {
    create_body(
        vm,
        args,
        "(Ljava/lang/String;Lokhttp3/MediaType;)Lokhttp3/ResponseBody;",
    )
}
fn create_bytes_body(vm: &mut Vm, args: &[JValue]) -> R {
    create_body(vm, args, "([BLokhttp3/MediaType;)Lokhttp3/ResponseBody;")
}
/// A host-only cookie differs from a domain cookie only in which subdomains
/// receive it, which the app's cookie store decides from the domain it is given.
fn host_only_domain(vm: &mut Vm, args: &[JValue]) -> R {
    let sig = "(Ljava/lang/String;)Lokhttp3/Cookie$Builder;";
    call(vm, args[0], "domain", sig, vec![args[1]])
}
fn same(_: &mut Vm, args: &[JValue]) -> R {
    Ok(args[0])
}

// MARK: Coroutines

/// `CompletableDeferred(value)`: one that already has its value.
fn completed_deferred(vm: &mut Vm, args: &[JValue]) -> R {
    let deferred = call_static(
        vm,
        "Lkotlinx/coroutines/CompletableDeferredKt;",
        "CompletableDeferred$default",
        "(Lkotlinx/coroutines/Job;ILjava/lang/Object;)Lkotlinx/coroutines/CompletableDeferred;",
        vec![JValue::Null, JValue::Int(1), JValue::Null],
    )?;
    call(
        vm,
        deferred,
        "complete",
        "(Ljava/lang/Object;)Z",
        vec![args[0]],
    )?;
    Ok(deferred)
}
/// Completed with a `CancellationException`, as `Job.isCancelled` reads it;
/// any other failure counts too.
fn deferred_cancelled(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.payload_of(args[0]) {
        Some(Native::Deferred { error, .. }) => bool(!error.is_null()),
        _ => Err(npe(vm)),
    }
}

/// Android answers null when the device has no Android System WebView, and iOS
/// has none. Callers then keep the user agent they already have.
fn no_webview_package(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Null)
}

// MARK: Graphics

fn edges(vm: &mut Vm, value: JValue) -> Result<[i32; 4], NatErr> {
    match vm.payload_of(value) {
        Some(Native::Rect {
            left,
            top,
            right,
            bottom,
        }) => Ok([left, top, right, bottom]),
        _ => Err(npe(vm)),
    }
}
fn exact_center_x(vm: &mut Vm, args: &[JValue]) -> R {
    let [left, _, right, _] = edges(vm, args[0])?;
    Ok(JValue::Float(left.wrapping_add(right) as f32 * 0.5))
}
fn exact_center_y(vm: &mut Vm, args: &[JValue]) -> R {
    let [_, top, _, bottom] = edges(vm, args[0])?;
    Ok(JValue::Float(top.wrapping_add(bottom) as f32 * 0.5))
}
fn rect_is_empty(vm: &mut Vm, args: &[JValue]) -> R {
    let [left, top, right, bottom] = edges(vm, args[0])?;
    bool(left >= right || top >= bottom)
}
fn rect_inset(vm: &mut Vm, args: &[JValue]) -> R {
    let [left, top, right, bottom] = edges(vm, args[0])?;
    let (dx, dy) = (args[1].as_int(), args[2].as_int());
    let edges = [
        left.wrapping_add(dx),
        top.wrapping_add(dy),
        right.wrapping_sub(dx),
        bottom.wrapping_sub(dy),
    ];
    let edges = edges.map(JValue::Int).to_vec();
    call(vm, args[0], "set", "(IIII)V", edges)
}

/// `drawBitmap(bitmap, source, RectF, paint)`: the runtime copies whole
/// pixels, so the target's edges go to the nearest one.
fn draw_to_rectf(vm: &mut Vm, args: &[JValue]) -> R {
    if args[3].is_null_ref() {
        return Err(npe(vm));
    }
    let mut edges = [0; 4];
    for (edge, name) in edges.iter_mut().zip(["left", "top", "right", "bottom"]) {
        if let Some(JValue::Float(value)) = vm.instance_field(args[3].as_obj(), name) {
            *edge = value.round() as i32;
        }
    }
    let [left, top, right, bottom] = edges;
    let target = vm
        .alloc_native(
            RECT,
            Native::Rect {
                left,
                top,
                right,
                bottom,
            },
        )
        .map_err(NatErr::Fatal)?;
    let sig = "(Landroid/graphics/Bitmap;Landroid/graphics/Rect;Landroid/graphics/Rect;Landroid/graphics/Paint;)V";
    let rest = vec![args[1], args[2], target, args[4]];
    call(vm, args[0], "drawBitmap", sig, rest)
}

fn zip_exception_init(vm: &mut Vm, args: &[JValue]) -> R {
    let message = args.get(1).and_then(|text| vm.str_of_jvalue(*text));
    let made = vm.throwable_of(ZIP_ERROR, message.unwrap_or_default());
    let native = vm.arena.objects[made as usize].native.clone();
    vm.arena.objects[args[0].as_obj() as usize].native = native;
    Ok(JValue::Null)
}

// MARK: Registration

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let statics: &[(&'static str, &'static str, &'static str, NativeFn)] = &[
        ("Landroid/webkit/WebView;", "getCurrentWebViewPackage", "()Landroid/content/pm/PackageInfo;", no_webview_package),
        ("Lkotlin/math/MathKt;", "truncate", "(D)D", truncate),
        (RANGES, "coerceIn", "(FFF)F", coerce_in_float),
        (RANGES, "coerceIn", "(DDD)D", coerce_in_double),
        (RANGES, "coerceAtLeast", "(FF)F", at_least_float),
        (RANGES, "coerceAtMost", "(FF)F", at_most_float),
        (INTRINSICS, "areEqual", "(Ljava/lang/Double;D)Z", equal_numbers),
        (INTRINSICS, "areEqual", "(DLjava/lang/Double;)Z", equal_numbers),
        (INTRINSICS, "areEqual", "(Ljava/lang/Float;F)Z", equal_numbers),
        (INTRINSICS, "areEqual", "(FLjava/lang/Float;)Z", equal_numbers),
        ("Ljava/lang/Long;", "remainderUnsigned", "(JJ)J", remainder_unsigned),
        ("Ljava/lang/Character;", "isISOControl", "(C)Z", is_iso_control),
        ("Ljava/lang/Character;", "toTitleCase", "(C)C", to_title_case),
        ("Ljava/security/MessageDigest;", "isEqual", "([B[B)Z", digests_equal),
        (COLLECTIONS, "sumOfLong", "(Ljava/lang/Iterable;)J", sum_of_long),
        (COLLECTIONS, "addAll", "(Ljava/util/Collection;Lkotlin/sequences/Sequence;)Z", add_all_sequence),
        (COLLECTIONS, "zipWithNext", "(Ljava/lang/Iterable;)Ljava/util/List;", zip_with_next),
        (ARRAYS, "first", "([B)B", first_byte),
        (ARRAYS, "getOrNull", "([BI)Ljava/lang/Byte;", byte_or_null),
        (ARRAYS, "take", "([BI)Ljava/util/List;", take_bytes),
        (ARRAYS, "takeLast", "([BI)Ljava/util/List;", take_last_bytes),
        (ARRAYS, "last", "([I)I", last_int),
        (ARRAYS, "indexOf", "([II)I", index_of_int),
        (ARRAYS, "plus", "([I[I)[I", plus_ints),
        (ARRAYS, "sort", "([I)V", sort_ints),
        (ARRAYS, "copyInto", "([I[IIII)[I", copy_ints_into),
        (MAPS, "minus", "(Ljava/util/Map;Ljava/lang/Object;)Ljava/util/Map;", map_minus),
        (MAPS, "putAll", "(Ljava/util/Map;Ljava/lang/Iterable;)V", put_all_pairs),
        ("Lokhttp3/MediaType;", "charset$default", "(Lokhttp3/MediaType;Ljava/nio/charset/Charset;ILjava/lang/Object;)Ljava/nio/charset/Charset;", media_charset_default),
        ("Lokhttp3/ResponseBody$Companion;", "create$default", "(Lokhttp3/ResponseBody$Companion;Ljava/lang/String;Lokhttp3/MediaType;ILjava/lang/Object;)Lokhttp3/ResponseBody;", create_string_body),
        ("Lokhttp3/ResponseBody$Companion;", "create$default", "(Lokhttp3/ResponseBody$Companion;[BLokhttp3/MediaType;ILjava/lang/Object;)Lokhttp3/ResponseBody;", create_bytes_body),
        ("Lkotlinx/coroutines/CompletableDeferredKt;", "CompletableDeferred", "(Ljava/lang/Object;)Lkotlinx/coroutines/CompletableDeferred;", completed_deferred),
    ];
    let methods: &[(&'static str, &'static str, &'static str, NativeFn)] = &[
        ("Ljava/math/BigInteger;", "xor", "(Ljava/math/BigInteger;)Ljava/math/BigInteger;", big_xor),
        (STRING, "offsetByCodePoints", "(II)I", offset_by_code_points),
        (STRING, "codePointCount", "(II)I", code_point_count),
        ("Lkotlin/text/Regex;", "matchAt", "(Ljava/lang/CharSequence;I)Lkotlin/text/MatchResult;", match_at),
        ("Ljava/io/ByteArrayOutputStream;", "size", "()I", output_size),
        (BYTE_BUFFER, "putInt", "(II)Ljava/nio/ByteBuffer;", put_int_at),
        (BYTE_BUFFER, "putLong", "(IJ)Ljava/nio/ByteBuffer;", put_long_at),
        (BYTE_BUFFER, "get", "(I)B", get_byte_at),
        ("Lokio/ByteString$Companion;", "decodeHex", "(Ljava/lang/String;)Lokio/ByteString;", decode_hex),
        ("Lokio/Buffer;", "write", "(Lokio/ByteString;)Lokio/Buffer;", write_byte_string),
        ("Lokio/Buffer;", "rangeEquals", "(JLokio/ByteString;)Z", range_equals),
        ("Lokio/BufferedSource;", "rangeEquals", "(JLokio/ByteString;)Z", range_equals),
        ("Lokio/Buffer;", "readByteString", "()Lokio/ByteString;", read_byte_string),
        ("Lokio/Buffer;", "readByteString", "(J)Lokio/ByteString;", read_byte_string),
        ("Lokio/BufferedSource;", "readByteString", "()Lokio/ByteString;", read_byte_string),
        ("Lokio/BufferedSource;", "readByteString", "(J)Lokio/ByteString;", read_byte_string),
        ("Lokhttp3/Response$Builder;", "addHeader", "(Ljava/lang/String;Ljava/lang/String;)Lokhttp3/Response$Builder;", add_response_header),
        ("Lokhttp3/MediaType;", "charset", "(Ljava/nio/charset/Charset;)Ljava/nio/charset/Charset;", media_charset),
        ("Lokhttp3/Cookie$Builder;", "hostOnlyDomain", "(Ljava/lang/String;)Lokhttp3/Cookie$Builder;", host_only_domain),
        ("Lokhttp3/Cookie$Builder;", "secure", "()Lokhttp3/Cookie$Builder;", same),
        ("Lokhttp3/Cookie$Builder;", "httpOnly", "()Lokhttp3/Cookie$Builder;", same),
        (DEFERRED, "isCancelled", "()Z", deferred_cancelled),
        (RECT, "exactCenterX", "()F", exact_center_x),
        (RECT, "exactCenterY", "()F", exact_center_y),
        (RECT, "isEmpty", "()Z", rect_is_empty),
        (RECT, "inset", "(II)V", rect_inset),
        ("Landroid/graphics/Canvas;", "drawBitmap", "(Landroid/graphics/Bitmap;Landroid/graphics/Rect;Landroid/graphics/RectF;Landroid/graphics/Paint;)V", draw_to_rectf),
        (ZIP_ERROR, "<init>", "()V", zip_exception_init),
        (ZIP_ERROR, "<init>", "(Ljava/lang/String;)V", zip_exception_init),
    ];
    for (table, instance) in [(statics, false), (methods, true)] {
        for (class, name, sig, f) in table {
            vm.register_native(NativeEntry {
                class,
                name,
                sig,
                instance,
                f: *f,
            })?;
        }
    }
    // Code that reads archives itself throws and catches this IOException.
    let zip = vm.ensure_class_by_desc(ZIP_ERROR)?;
    let parent = vm.ensure_class_by_desc("Ljava/io/IOException;")?;
    vm.classes[zip as usize].superclass = Some(parent);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        crate::charset_compat::install(&mut vm).unwrap();
        crate::regex_compat::install(&mut vm).unwrap();
        crate::okio_compat::install(&mut vm).unwrap();
        crate::okio_binary_compat::install(&mut vm).unwrap();
        crate::graphics_compat::install(&mut vm).unwrap();
        crate::sequence_compat::install(&mut vm).unwrap();
        crate::browser_compat::install(&mut vm).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    fn native(vm: &mut Vm, class: &str, value: Native) -> JValue {
        vm.alloc_native(class, value).unwrap()
    }
    fn bytes(vm: &mut Vm, class: &str, values: &[u8]) -> JValue {
        let values = values.iter().map(|b| *b as i8).collect();
        native(vm, class, Native::Array(ArrayData::Byte(values)))
    }
    fn value<T>(result: Result<T, NatErr>) -> T {
        match result {
            Ok(value) => value,
            Err(NatErr::Throw(_)) => panic!("threw"),
            Err(NatErr::Fatal(error)) => panic!("{error}"),
        }
    }
    fn throws(result: R) -> bool {
        matches!(result, Err(NatErr::Throw(_)))
    }

    #[test]
    fn numbers_truncate_clamp_and_compare() {
        let mut vm = vm();
        for (from, to) in [(2.9, 2.0), (-2.9, -2.0), (f64::INFINITY, f64::INFINITY)] {
            let sig = "(D)D";
            let got = vm.invoke_static(
                "Lkotlin/math/MathKt;",
                "truncate",
                sig,
                vec![JValue::Double(from)],
            );
            assert_eq!(got.unwrap(), JValue::Double(to));
        }
        let float = JValue::Float;
        assert_eq!(
            value(coerce_in_float(&mut vm, &[float(5.), float(0.), float(1.)])),
            float(1.)
        );
        assert_eq!(
            value(coerce_in_float(
                &mut vm,
                &[float(-5.), float(0.), float(1.)]
            )),
            float(0.)
        );
        assert!(throws(coerce_in_float(
            &mut vm,
            &[float(5.), float(1.), float(0.)]
        )));
        let boxed = native(&mut vm, "Ljava/lang/Double;", Native::DoubleBox(1.5));
        for (left, right, same) in [
            (boxed, JValue::Double(1.5), 1),
            (JValue::Double(2.5), boxed, 0),
            (JValue::Null, JValue::Double(0.0), 0),
        ] {
            assert_eq!(
                value(equal_numbers(&mut vm, &[left, right])),
                JValue::Int(same)
            );
        }
        let rest = remainder_unsigned(&mut vm, &[JValue::Long(-1), JValue::Long(10)]);
        assert_eq!(value(rest), JValue::Long(5));
        assert!(throws(remainder_unsigned(
            &mut vm,
            &[JValue::Long(1), JValue::Long(0)]
        )));
    }

    #[test]
    fn code_points_count_surrogate_pairs_once() {
        let mut vm = vm();
        let text = vm.alloc_string("a😀b");
        let int = JValue::Int;
        for (from, count, to) in [(0, 2, 3), (3, -1, 1), (4, -3, 0), (4, 0, 4), (2, 1, 3)] {
            let got = value(offset_by_code_points(
                &mut vm,
                &[text, int(from), int(count)],
            ));
            assert_eq!(got, int(to), "{from} {count}");
        }
        assert!(throws(offset_by_code_points(
            &mut vm,
            &[text, int(0), int(4)]
        )));
        assert!(throws(offset_by_code_points(
            &mut vm,
            &[text, int(0), int(-1)]
        )));
        assert_eq!(
            value(code_point_count(&mut vm, &[text, int(0), int(4)])),
            int(3)
        );
        assert_eq!(
            value(code_point_count(&mut vm, &[text, int(0), int(2)])),
            int(2)
        );
        assert!(throws(code_point_count(&mut vm, &[text, int(3), int(1)])));
    }

    #[test]
    fn collections_add_sequences_and_arrays_copy_in_place() {
        let mut vm = vm();
        let one = native(&mut vm, "Ljava/lang/Long;", Native::LongBox(1));
        let two = native(&mut vm, "Ljava/lang/Long;", Native::LongBox(2));
        let source = value(list(&mut vm, vec![one, two]));
        assert_eq!(value(sum_of_long(&mut vm, &[source])), JValue::Long(3));
        let sig = "(Ljava/lang/Iterable;)Lkotlin/sequences/Sequence;";
        let sequence = vm
            .invoke_static(COLLECTIONS, "asSequence", sig, vec![source])
            .unwrap();
        let target = value(list(&mut vm, vec![]));
        assert_eq!(
            value(add_all_sequence(&mut vm, &[target, sequence])),
            JValue::Int(1)
        );
        assert!(matches!(vm.payload_of(target), Some(Native::List(v)) if v.len() == 2));
        let pairs = value(zip_with_next(&mut vm, &[source]));
        assert!(matches!(vm.payload_of(pairs), Some(Native::List(v)) if v.len() == 1));

        let array = value(int_array(&mut vm, vec![3, 1, 2, 9]));
        value(sort_ints(&mut vm, &[array]));
        // Overlapping, as Kotlin allows.
        let int = JValue::Int;
        value(copy_ints_into(
            &mut vm,
            &[array, array, int(1), int(0), int(3)],
        ));
        assert_eq!(value(ints_of(&mut vm, array)), [1, 1, 2, 3]);
        assert!(throws(copy_ints_into(
            &mut vm,
            &[array, array, int(2), int(0), int(3)]
        )));
        let data = bytes(&mut vm, "[B", &[1, 2, 255]);
        let last = value(take_last_bytes(&mut vm, &[data, int(1)]));
        let Some(Native::List(last)) = vm.payload_of(last) else {
            panic!()
        };
        assert!(matches!(vm.payload_of(last[0]), Some(Native::ByteBox(-1))));
        assert!(value(byte_or_null(&mut vm, &[data, int(3)])).is_null_ref());
    }

    #[test]
    fn match_at_needs_the_match_to_start_there() {
        let mut vm = vm();
        let class = vm.ensure_class_by_desc("Lkotlin/text/Regex;").unwrap();
        let regex = JValue::Obj(vm.alloc_instance(class).unwrap());
        let (pattern, text) = (vm.alloc_string("[0-9]+"), vm.alloc_string("ab12"));
        let init = MethodCall {
            class: "Lkotlin/text/Regex;",
            sig: "(Ljava/lang/String;)V",
        };
        init.run(&mut vm, vec![regex, pattern]);
        assert!(value(match_at(&mut vm, &[regex, text, JValue::Int(0)])).is_null_ref());
        assert!(!value(match_at(&mut vm, &[regex, text, JValue::Int(2)])).is_null_ref());
    }
    struct MethodCall {
        class: &'static str,
        sig: &'static str,
    }
    impl MethodCall {
        fn run(&self, vm: &mut Vm, args: Vec<JValue>) {
            let key = (
                vm.intern(self.class),
                vm.intern("<init>"),
                vm.intern(self.sig),
            );
            let f = *vm.natives.get(&key).unwrap();
            value(f(vm, &args));
        }
    }

    #[test]
    fn okio_reads_hex_and_looks_ahead_without_reading() {
        let mut vm = vm();
        let hex = vm.alloc_string("504B0304");
        let magic = value(decode_hex(&mut vm, &[hex]));
        assert_eq!(value(bytes_of(&mut vm, magic)), [0x50, 0x4b, 3, 4]);
        for bad in ["123", "zz"] {
            let bad = vm.alloc_string(bad);
            assert!(throws(decode_hex(&mut vm, &[bad])));
        }
        let buffer = native(
            &mut vm,
            "Lokio/Buffer;",
            Native::OkioBuf {
                bytes: vec![],
                pos: 0,
            },
        );
        value(write_byte_string(&mut vm, &[buffer, magic]));
        for (offset, same) in [(0, 1), (1, 0), (-1, 0)] {
            let got = value(range_equals(
                &mut vm,
                &[buffer, JValue::Long(offset), magic],
            ));
            assert_eq!(got, JValue::Int(same));
        }
        let read = value(read_byte_string(&mut vm, &[buffer, JValue::Long(2)]));
        assert_eq!(value(bytes_of(&mut vm, read)), [0x50, 0x4b]);
        // Offsets count from what is still unread.
        let got = value(range_equals(&mut vm, &[buffer, JValue::Long(0), magic]));
        assert_eq!(got, JValue::Int(0));
    }

    #[test]
    fn byte_buffers_write_at_an_index_in_their_own_order() {
        let mut vm = vm();
        for (big_endian, expected) in [(true, [0, 1, 2, 3, 4, 0]), (false, [0, 4, 3, 2, 1, 0])] {
            let buffer = native(
                &mut vm,
                BYTE_BUFFER,
                Native::ByteBuffer {
                    data: vec![0; 6],
                    pos: 0,
                    limit: 6,
                    big_endian,
                },
            );
            let int = JValue::Int;
            value(put_int_at(&mut vm, &[buffer, int(1), int(0x0102_0304)]));
            assert!(throws(put_int_at(&mut vm, &[buffer, int(3), int(1)])));
            assert!(throws(put_int_at(&mut vm, &[buffer, int(-1), int(1)])));
            assert_eq!(
                value(get_byte_at(&mut vm, &[buffer, int(1)])),
                int(expected[1])
            );
            let Some(Native::ByteBuffer { data, pos, .. }) = vm.payload_of(buffer) else {
                panic!()
            };
            assert_eq!(
                data.iter().map(|b| i32::from(*b)).collect::<Vec<_>>(),
                expected
            );
            assert_eq!(pos, 0);
        }
    }

    #[test]
    fn responses_keep_repeated_headers_and_media_types_name_their_charset() {
        let mut vm = vm();
        let builder = native(
            &mut vm,
            "Lokhttp3/Response$Builder;",
            Native::ResponseBuilder {
                code: 200,
                message: String::new(),
                headers: vec![],
                body: None,
                request: None,
                prior: None,
            },
        );
        let name = vm.alloc_string("Set-Cookie");
        for cookie in ["a=1", "b=2"] {
            let cookie = vm.alloc_string(cookie);
            value(add_response_header(&mut vm, &[builder, name, cookie]));
        }
        assert!(matches!(vm.payload_of(builder),
            Some(Native::ResponseBuilder { headers, .. }) if headers.len() == 2));
        for (media, known) in [
            ("text/html; charset=\"utf-8\"", true),
            ("text/html", false),
            ("text/html; charset=nope", false),
        ] {
            let media = native(&mut vm, "Lokhttp3/MediaType;", Native::Str(media.into()));
            let args = [media, JValue::Null, JValue::Int(1), JValue::Null];
            let charset = value(media_charset_default(&mut vm, &args));
            assert_eq!(!charset.is_null_ref(), known);
        }
    }

    #[test]
    fn a_deferred_made_with_a_value_is_complete() {
        let mut vm = vm();
        let text = vm.alloc_string("ready");
        let deferred = value(completed_deferred(&mut vm, &[text]));
        let done = call(&mut vm, deferred, "isCompleted", "()Z", vec![]);
        assert_eq!(value(done), JValue::Int(1));
        assert_eq!(
            value(deferred_cancelled(&mut vm, &[deferred])),
            JValue::Int(0)
        );
    }

    #[test]
    fn rectangles_measure_and_shrink() {
        let mut vm = vm();
        let rect = native(
            &mut vm,
            RECT,
            Native::Rect {
                left: 0,
                top: 2,
                right: 5,
                bottom: 4,
            },
        );
        assert_eq!(value(exact_center_x(&mut vm, &[rect])), JValue::Float(2.5));
        assert_eq!(value(exact_center_y(&mut vm, &[rect])), JValue::Float(3.0));
        assert_eq!(value(rect_is_empty(&mut vm, &[rect])), JValue::Int(0));
        value(rect_inset(&mut vm, &[rect, JValue::Int(1), JValue::Int(1)]));
        assert_eq!(value(edges(&mut vm, rect)), [1, 3, 4, 3]);
        assert_eq!(value(rect_is_empty(&mut vm, &[rect])), JValue::Int(1));
    }
}
