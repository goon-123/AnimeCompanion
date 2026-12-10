//! Kotlin's `indexOf` and `lastIndexOf` on a CharSequence, counted in UTF-16
//! units as Java and Kotlin count them. The interpreter's versions returned
//! UTF-8 byte offsets and took the start index as one, so any text with a
//! non-ASCII character before the match gave indexes past the end (J-Novel:
//! "begin 37219, end 37221, length 37220"). Its `lastIndexOf$default` read the
//! mask from the wrong argument (a defaulted start searched nothing) and cut
//! the text at the start index, losing a match that runs past it.
use super::kotlin_collection_compat::{charge_bytes, invoke};
use super::string_view_compat::{self, Seen};
use dexvm::vm::{error::JvmError, NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;
const STRINGS: &str = "Lkotlin/text/StringsKt;";

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}

/// The UTF-16 units of any CharSequence.
fn units(vm: &mut Vm, value: JValue) -> Result<Vec<u16>, NatErr> {
    if value.is_null_ref() {
        return Err(npe(vm));
    }
    let text = match vm.str_of_jvalue(value) {
        Some(text) => text,
        None => {
            let text = invoke(vm, value, "toString", "()Ljava/lang/String;", vec![])?;
            vm.str_of_jvalue(text).ok_or_else(|| npe(vm))?
        }
    };
    Ok(text.encode_utf16().collect())
}

/// The needle: a Char argument is one unit, anything else a CharSequence.
fn needle(vm: &mut Vm, value: JValue) -> Result<Vec<u16>, NatErr> {
    match value {
        JValue::Int(unit) => Ok(vec![unit as u16]),
        other => units(vm, other),
    }
}

/// Kotlin's `Char.equals(other, ignoreCase = true)`.
fn same_unit(a: u16, b: u16, ignore_case: bool) -> bool {
    if a == b {
        return true;
    }
    if !ignore_case {
        return false;
    }
    let upper = |unit: u16| -> u32 {
        char::from_u32(u32::from(unit))
            .map(|c| {
                let mut upper = c.to_uppercase();
                match (upper.next(), upper.next()) {
                    (Some(single), None) => single,
                    _ => c,
                }
            })
            .map_or(u32::from(unit), u32::from)
    };
    let lower = |code: u32| -> u32 {
        char::from_u32(code)
            .map(|c| {
                let mut lower = c.to_lowercase();
                match (lower.next(), lower.next()) {
                    (Some(single), None) => single,
                    _ => c,
                }
            })
            .map_or(code, u32::from)
    };
    let (a, b) = (upper(a), upper(b));
    a == b || lower(a) == lower(b)
}

/// The text searched: a String's cached view (see string_view_compat), or
/// the units of any other CharSequence.
enum Hay {
    String(Seen),
    Other(Vec<u16>),
}

impl Hay {
    fn len(&self) -> usize {
        match self {
            Hay::String(seen) => seen.len(),
            Hay::Other(units) => units.len(),
        }
    }
}

/// Reads one unit of the text; ASCII Strings read their own bytes.
struct Units<'a> {
    wide: &'a [u16],
    ascii: &'a [u8],
}

impl Units<'_> {
    fn len(&self) -> usize {
        self.wide.len().max(self.ascii.len())
    }
    fn at(&self, index: usize) -> u16 {
        if self.wide.is_empty() {
            u16::from(self.ascii[index])
        } else {
            self.wide[index]
        }
    }
}

fn hay(vm: &mut Vm, value: JValue) -> Result<Hay, NatErr> {
    if value.is_null_ref() {
        return Err(npe(vm));
    }
    if let Some(seen) = string_view_compat::seen(vm, value)? {
        return Ok(Hay::String(seen));
    }
    units(vm, value).map(Hay::Other)
}

fn matches_at(hay: &Units, at: usize, needle: &[u16], ignore_case: bool) -> bool {
    hay.len() >= at + needle.len()
        && needle
            .iter()
            .enumerate()
            .all(|(offset, unit)| same_unit(hay.at(at + offset), *unit, ignore_case))
}

/// `indexOf(needle, startIndex, ignoreCase)`: Java's String.indexOf, so a
/// negative start is 0 and an empty needle is found at the start (at most
/// the length).
fn index_of(hay: &Units, needle: &[u16], start: i32, ignore_case: bool) -> i32 {
    let start = start.max(0) as usize;
    if needle.is_empty() {
        return start.min(hay.len()) as i32;
    }
    if start >= hay.len() || needle.len() > hay.len() {
        return -1;
    }
    if !ignore_case && hay.wide.is_empty() {
        // ASCII String: only an ASCII needle can match, byte for byte.
        if needle.iter().any(|&unit| unit > 0x7F) {
            return -1;
        }
        let first = needle[0] as u8;
        return (start..=hay.len() - needle.len())
            .filter(|&at| hay.ascii[at] == first)
            .find(|&at| matches_at(hay, at, needle, false))
            .map_or(-1, |at| at as i32);
    }
    (start..=hay.len() - needle.len())
        .find(|&at| matches_at(hay, at, needle, ignore_case))
        .map_or(-1, |at| at as i32)
}

/// `lastIndexOf(needle, startIndex, ignoreCase)`: the last match that begins
/// at or before the start, which it may run past (Java's lastIndexOf).
fn last_index_of(hay: &Units, needle: &[u16], start: i32, ignore_case: bool) -> i32 {
    let Some(right) = hay.len().checked_sub(needle.len()) else {
        return -1;
    };
    if start < 0 {
        return -1;
    }
    let from = (start as usize).min(right);
    if needle.is_empty() {
        return from as i32;
    }
    (0..=from)
        .rev()
        .find(|&at| matches_at(hay, at, needle, ignore_case))
        .map_or(-1, |at| at as i32)
}

/// Arguments: (receiver, needle, startIndex, ignoreCase[, mask, marker]).
/// The mask's bit 1 is the start and bit 2 ignoreCase.
fn search(vm: &mut Vm, args: &[JValue], last: bool, defaulted: bool) -> R {
    let hay = hay(vm, args[0])?;
    let needle = needle(vm, args[1])?;
    let mask = if defaulted { args[4].as_int() } else { 0 };
    let start = if mask & 2 != 0 {
        if last {
            hay.len() as i32 - 1
        } else {
            0
        }
    } else {
        args[2].as_int()
    };
    let ignore_case = mask & 4 == 0 && args[3].as_int() != 0;
    let found = {
        let units = match &hay {
            Hay::String(Seen::Ascii { object, .. }) => Units {
                wide: &[],
                ascii: string_view_compat::bytes(vm, *object),
            },
            Hay::String(Seen::Wide(wide)) => Units { wide, ascii: &[] },
            Hay::Other(wide) => Units { wide, ascii: &[] },
        };
        if last {
            last_index_of(&units, &needle, start, ignore_case)
        } else {
            index_of(&units, &needle, start, ignore_case)
        }
    };
    // Charge for the stretch searched, not the whole text: a parser that
    // looks for the next ':' from each record on would pay for the page
    // once per record.
    let len = hay.len();
    let begin = start.clamp(0, len as i32) as usize;
    let scanned = match (last, found) {
        (false, -1) => len - begin,
        (false, at) => at as usize - begin.min(at as usize),
        (true, -1) => begin,
        (true, at) => begin - begin.min(at as usize),
    };
    charge_bytes(vm, scanned)?;
    Ok(JValue::Int(found))
}
fn index_of_plain(vm: &mut Vm, args: &[JValue]) -> R {
    search(vm, args, false, false)
}
fn index_of_default(vm: &mut Vm, args: &[JValue]) -> R {
    search(vm, args, false, true)
}
fn last_index_of_plain(vm: &mut Vm, args: &[JValue]) -> R {
    search(vm, args, true, false)
}
fn last_index_of_default(vm: &mut Vm, args: &[JValue]) -> R {
    search(vm, args, true, true)
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    const BY_CHAR: &str = "(Ljava/lang/CharSequence;CIZ)I";
    const BY_STRING: &str = "(Ljava/lang/CharSequence;Ljava/lang/String;IZ)I";
    const BY_CHAR_DEFAULT: &str = "(Ljava/lang/CharSequence;CIZILjava/lang/Object;)I";
    const BY_STRING_DEFAULT: &str =
        "(Ljava/lang/CharSequence;Ljava/lang/String;IZILjava/lang/Object;)I";
    for (name, sig, f) in [
        ("indexOf", BY_CHAR, index_of_plain as NativeFn),
        ("indexOf", BY_STRING, index_of_plain),
        ("indexOf$default", BY_CHAR_DEFAULT, index_of_default),
        ("indexOf$default", BY_STRING_DEFAULT, index_of_default),
        ("lastIndexOf", BY_CHAR, last_index_of_plain),
        ("lastIndexOf", BY_STRING, last_index_of_plain),
        (
            "lastIndexOf$default",
            BY_CHAR_DEFAULT,
            last_index_of_default,
        ),
        (
            "lastIndexOf$default",
            BY_STRING_DEFAULT,
            last_index_of_default,
        ),
    ] {
        vm.register_native(NativeEntry {
            class: STRINGS,
            name,
            sig,
            instance: false,
            f,
        })?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(vm: &mut Vm, f: NativeFn, args: &[JValue]) -> i32 {
        f(vm, args).unwrap().as_int()
    }

    #[test]
    fn large_pages_search_within_the_budget() {
        // 0.62.27 charged a unit per byte and refused anything over 100 KB,
        // so every search of a big page was an execution limit.
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm.budget = 30_000_000;
        let mut page = "<div>".repeat(100_000);
        page.push_str("<script>chapters");
        let text = vm.alloc_string(&page);
        let needle = vm.alloc_string("chapters");
        let (zero, null) = (JValue::Int(0), JValue::Null);
        for _ in 0..200 {
            assert_eq!(
                run(
                    &mut vm,
                    index_of_default,
                    &[text, needle, zero, zero, JValue::Int(6), null]
                ),
                500_008
            );
        }
        assert!(vm.budget > 29_000_000);
    }

    #[test]
    fn indexes_count_utf16_units_and_defaults_follow_the_mask() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        // "é" is two UTF-8 bytes and one UTF-16 unit; "😀" four and two.
        let text = vm.alloc_string("é😀a:b,cA:");
        let colon = JValue::Int(':' as i32);
        let null = JValue::Null;
        let zero = JValue::Int(0);
        // indexOf(':') with start and ignoreCase defaulted (bits 1 and 2).
        assert_eq!(
            run(
                &mut vm,
                index_of_default,
                &[text, colon, zero, zero, JValue::Int(6), null]
            ),
            4
        );
        // From index 5 on.
        assert_eq!(
            run(
                &mut vm,
                index_of_default,
                &[text, colon, JValue::Int(5), zero, JValue::Int(4), null]
            ),
            9
        );
        let comma = vm.alloc_string(",");
        assert_eq!(
            run(
                &mut vm,
                index_of_default,
                &[text, comma, zero, zero, JValue::Int(6), null]
            ),
            6
        );
        // lastIndexOf(':') with the start defaulted searches the whole text.
        assert_eq!(
            run(
                &mut vm,
                last_index_of_default,
                &[text, colon, zero, zero, JValue::Int(6), null]
            ),
            9
        );
        assert_eq!(
            run(
                &mut vm,
                last_index_of_plain,
                &[text, colon, JValue::Int(8), zero]
            ),
            4
        );
        // A match that begins at the start index and runs past it.
        let pair = vm.alloc_string("a:");
        assert_eq!(
            run(
                &mut vm,
                last_index_of_plain,
                &[text, pair, JValue::Int(3), zero]
            ),
            3
        );
        // ignoreCase.
        let upper = vm.alloc_string("A:");
        assert_eq!(
            run(
                &mut vm,
                index_of_plain,
                &[text, upper, zero, JValue::Int(1)]
            ),
            3
        );
        assert_eq!(run(&mut vm, index_of_plain, &[text, upper, zero, zero]), 8);
        let empty = vm.alloc_string("");
        assert_eq!(
            run(
                &mut vm,
                index_of_plain,
                &[text, empty, JValue::Int(99), zero]
            ),
            10
        );
        assert_eq!(
            run(
                &mut vm,
                last_index_of_plain,
                &[text, colon, JValue::Int(-1), zero]
            ),
            -1
        );
    }
}
