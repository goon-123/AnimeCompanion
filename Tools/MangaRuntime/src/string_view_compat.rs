//! java.lang.String reads by position without converting the whole string.
//!
//! The interpreter keeps a String as UTF-8 and converted all of it to UTF-16
//! on every `charAt`, `length`, `substring` and `indexOf`. A source that walks
//! a page one character at a time so took quadratic time: Toon Hub reads its
//! 850 KB Next.js page that way and hit the 120-second step limit (0.62.39
//! catalog check). Large strings now keep a view: nothing for ASCII text,
//! whose bytes are its UTF-16 units, else the units themselves.
//!
//! A view is found through a token in a hidden field of the String object
//! (after its declared fields). A collection that frees the object replaces
//! the whole object, token included, and a reused slot starts with fresh
//! fields, so a view never outlives its string. The view also records the
//! text's address and length, in case a payload is ever replaced in place.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::Native;
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::cell::RefCell;
use std::rc::Rc;
use std::sync::atomic::{AtomicI64, Ordering};

type R = Result<JValue, NatErr>;
const STRING: &str = "Ljava/lang/String;";
/// Shorter strings are read directly: converting them costs about as much
/// as looking a view up.
const LARGE: usize = 2048;
const VIEWS: usize = 8;
/// UTF-16 units kept across views of non-ASCII text (16 MB); the newest
/// view stays whatever its size.
const UNIT_BUDGET: usize = 8 << 20;

/// The UTF-16 units of a String.
#[derive(Clone)]
pub(super) enum Seen {
    /// ASCII text: the string's own bytes are its units.
    Ascii {
        object: u32,
        len: usize,
    },
    Wide(Rc<[u16]>),
}

impl Seen {
    pub(super) fn len(&self) -> usize {
        match self {
            Seen::Ascii { len, .. } => *len,
            Seen::Wide(units) => units.len(),
        }
    }
}

struct View {
    object: u32,
    token: i64,
    address: usize,
    bytes: usize,
    seen: Seen,
}

thread_local! {
    static CACHE: RefCell<Vec<View>> = const { RefCell::new(Vec::new()) };
}
/// Tokens are unique across threads and VMs.
static NEXT_TOKEN: AtomicI64 = AtomicI64::new(0x5EED_0000_0000);

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}

fn out_of_range(vm: &mut Vm, message: String) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/lang/StringIndexOutOfBoundsException;", &message))
}

/// The string's bytes. Only for an object `seen` reported as ASCII.
pub(super) fn bytes(vm: &Vm, object: u32) -> &[u8] {
    match &vm.arena.objects[object as usize].native {
        Some(Native::Str(text)) => text.as_bytes(),
        _ => &[],
    }
}

fn token_slot(vm: &Vm, object: u32) -> usize {
    let class = vm.arena.objects[object as usize].class;
    vm.classes[class as usize].instance_fields.len()
}

fn cached(object: u32, token: i64, address: usize, bytes: usize) -> Option<Seen> {
    CACHE.with(|cache| {
        let mut cache = cache.borrow_mut();
        let index = cache.iter().position(|view| {
            view.object == object
                && view.token == token
                && view.address == address
                && view.bytes == bytes
        })?;
        if index != 0 {
            let view = cache.remove(index);
            cache.insert(0, view);
        }
        Some(cache[0].seen.clone())
    })
}

fn remember(view: View) {
    CACHE.with(|cache| {
        let mut cache = cache.borrow_mut();
        cache.insert(0, view);
        cache.truncate(VIEWS);
        let mut units = 0;
        let mut keep = cache.len();
        for (index, view) in cache.iter().enumerate() {
            if let Seen::Wide(wide) = &view.seen {
                units += wide.len();
                // The newest view always stays, however large.
                if units > UNIT_BUDGET && index > 0 {
                    keep = index;
                    break;
                }
            }
        }
        cache.truncate(keep);
    });
}

/// The UTF-16 units of `value` if it is a String; None for any other object.
pub(super) fn seen(vm: &mut Vm, value: JValue) -> Result<Option<Seen>, NatErr> {
    let JValue::Obj(object) = value else {
        return Err(npe(vm));
    };
    let (address, bytes) = match &vm.arena.objects[object as usize].native {
        Some(Native::Str(text)) if text.len() < LARGE => {
            return Ok(Some(if text.is_ascii() {
                Seen::Ascii {
                    object,
                    len: text.len(),
                }
            } else {
                Seen::Wide(text.encode_utf16().collect())
            }));
        }
        Some(Native::Str(text)) => (text.as_ptr() as usize, text.len()),
        _ => return Ok(None),
    };
    let slot = token_slot(vm, object);
    if let Some(JValue::Long(token)) = vm.arena.objects[object as usize].fields.get(slot) {
        if let Some(seen) = cached(object, *token, address, bytes) {
            return Ok(Some(seen));
        }
    }
    let seen = match &vm.arena.objects[object as usize].native {
        Some(Native::Str(text)) if text.is_ascii() => Seen::Ascii {
            object,
            len: text.len(),
        },
        Some(Native::Str(text)) => Seen::Wide(text.encode_utf16().collect()),
        _ => return Ok(None),
    };
    let token = NEXT_TOKEN.fetch_add(1, Ordering::Relaxed);
    let fields = &mut vm.arena.objects[object as usize].fields;
    if fields.len() <= slot {
        fields.resize(slot + 1, JValue::Null);
    }
    fields[slot] = JValue::Long(token);
    remember(View {
        object,
        token,
        address,
        bytes,
        seen: seen.clone(),
    });
    Ok(Some(seen))
}

fn string_seen(vm: &mut Vm, value: JValue) -> Result<Seen, NatErr> {
    match seen(vm, value)? {
        Some(seen) => Ok(seen),
        None => Err(npe(vm)),
    }
}

fn unit_at(vm: &Vm, seen: &Seen, index: usize) -> u16 {
    match seen {
        Seen::Ascii { object, .. } => u16::from(bytes(vm, *object)[index]),
        Seen::Wide(units) => units[index],
    }
}

fn length(vm: &mut Vm, args: &[JValue]) -> R {
    let seen = string_seen(vm, args[0])?;
    Ok(JValue::Int(seen.len() as i32))
}

fn char_at(vm: &mut Vm, args: &[JValue]) -> R {
    let seen = string_seen(vm, args[0])?;
    let index = args[1].as_int();
    if index < 0 || index as usize >= seen.len() {
        return Err(out_of_range(
            vm,
            format!("index {index}, length {}", seen.len()),
        ));
    }
    Ok(JValue::Int(i32::from(unit_at(vm, &seen, index as usize))))
}

fn code_point_at(vm: &mut Vm, args: &[JValue]) -> R {
    let seen = string_seen(vm, args[0])?;
    let index = args[1].as_int();
    if index < 0 || index as usize >= seen.len() {
        return Err(out_of_range(
            vm,
            format!("index {index}, length {}", seen.len()),
        ));
    }
    let index = index as usize;
    let high = unit_at(vm, &seen, index);
    if (0xD800..0xDC00).contains(&high) && index + 1 < seen.len() {
        let low = unit_at(vm, &seen, index + 1);
        if (0xDC00..0xE000).contains(&low) {
            let code = 0x10000 + ((u32::from(high) - 0xD800) << 10) + (u32::from(low) - 0xDC00);
            return Ok(JValue::Int(code as i32));
        }
    }
    Ok(JValue::Int(i32::from(high)))
}

fn substring_between(vm: &mut Vm, value: JValue, begin: i32, end: Option<i32>) -> R {
    let seen = string_seen(vm, value)?;
    let len = seen.len();
    let end = end.unwrap_or(len as i32);
    if begin < 0 || end < begin || end as usize > len {
        return Err(out_of_range(
            vm,
            format!("begin {begin}, end {end}, length {len}"),
        ));
    }
    if begin == 0 && end as usize == len {
        // Java returns the string itself.
        return Ok(value);
    }
    let (begin, end) = (begin as usize, end as usize);
    let text = match &seen {
        Seen::Ascii { object, .. } => {
            String::from_utf8_lossy(&bytes(vm, *object)[begin..end]).into_owned()
        }
        Seen::Wide(units) => String::from_utf16_lossy(&units[begin..end]),
    };
    Ok(vm.alloc_string(&text))
}

fn substring_from(vm: &mut Vm, args: &[JValue]) -> R {
    substring_between(vm, args[0], args[1].as_int(), None)
}

fn substring(vm: &mut Vm, args: &[JValue]) -> R {
    substring_between(vm, args[0], args[1].as_int(), Some(args[2].as_int()))
}

/// The units of a needle: a code point (a surrogate pair above U+FFFF).
fn code_point_units(code: i32) -> Vec<u16> {
    match char::from_u32(code as u32) {
        Some(c) => {
            let mut units = [0u16; 2];
            c.encode_utf16(&mut units).to_vec()
        }
        None => vec![code as u16],
    }
}

/// Java's `String.indexOf`: a negative start is 0; an empty needle is found
/// at the start, at most the length.
fn find(vm: &Vm, hay: &Seen, needle: &[u16], start: i32) -> i32 {
    let start = start.max(0) as usize;
    let len = hay.len();
    if needle.is_empty() {
        return start.min(len) as i32;
    }
    if start >= len || needle.len() > len - start {
        return -1;
    }
    match hay {
        Seen::Ascii { object, .. } => {
            if needle.iter().any(|&unit| unit > 0x7F) {
                return -1;
            }
            let needle: Vec<u8> = needle.iter().map(|&unit| unit as u8).collect();
            let hay = &bytes(vm, *object)[start..];
            if needle.len() == 1 {
                return hay
                    .iter()
                    .position(|&b| b == needle[0])
                    .map_or(-1, |at| (start + at) as i32);
            }
            hay.windows(needle.len())
                .position(|window| window == needle.as_slice())
                .map_or(-1, |at| (start + at) as i32)
        }
        Seen::Wide(units) => units[start..]
            .windows(needle.len())
            .position(|window| window == needle)
            .map_or(-1, |at| (start + at) as i32),
    }
}

fn index_of_char(vm: &mut Vm, args: &[JValue]) -> R {
    let hay = string_seen(vm, args[0])?;
    let needle = code_point_units(args[1].as_int());
    let start = args.get(2).map_or(0, |start| start.as_int());
    Ok(JValue::Int(find(vm, &hay, &needle, start)))
}

fn index_of_string(vm: &mut Vm, args: &[JValue]) -> R {
    let hay = string_seen(vm, args[0])?;
    if args[1].is_null_ref() {
        return Err(npe(vm));
    }
    let needle = match string_seen(vm, args[1])? {
        Seen::Ascii { object, .. } => bytes(vm, object).iter().map(|&b| u16::from(b)).collect(),
        Seen::Wide(units) => units.to_vec(),
    };
    let start = args.get(2).map_or(0, |start| start.as_int());
    Ok(JValue::Int(find(vm, &hay, &needle, start)))
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for (name, sig, f) in [
        ("length", "()I", length as NativeFn),
        ("charAt", "(I)C", char_at),
        ("codePointAt", "(I)I", code_point_at),
        ("substring", "(I)Ljava/lang/String;", substring_from),
        ("substring", "(II)Ljava/lang/String;", substring),
        ("subSequence", "(II)Ljava/lang/CharSequence;", substring),
        ("indexOf", "(I)I", index_of_char),
        ("indexOf", "(II)I", index_of_char),
        ("indexOf", "(Ljava/lang/String;)I", index_of_string),
        ("indexOf", "(Ljava/lang/String;I)I", index_of_string),
    ] {
        vm.register_native(NativeEntry {
            class: STRING,
            name,
            sig,
            instance: true,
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

    fn int(vm: &mut Vm, f: NativeFn, args: &[JValue]) -> i32 {
        f(vm, args).unwrap().as_int()
    }

    fn text(vm: &mut Vm, value: JValue) -> String {
        vm.str_of_jvalue(value).unwrap()
    }

    #[test]
    fn a_character_walk_over_a_large_page_is_linear() {
        // Toon Hub walks its 850 KB page with length() and charAt(i): each
        // call converted the whole page, about 10^12 steps in all.
        let mut vm = vm();
        let mut page = "<div class=\"grid\">é😀".repeat(50_000);
        page.push(':');
        let value = vm.alloc_string(&page);
        let started = std::time::Instant::now();
        let len = int(&mut vm, length, &[value]);
        assert_eq!(len as usize, page.encode_utf16().count());
        let mut colons = 0;
        let mut index = 0;
        while index < int(&mut vm, length, &[value]) {
            if int(&mut vm, char_at, &[value, JValue::Int(index)]) == ':' as i32 {
                colons += 1;
            }
            index += 1;
        }
        assert_eq!(colons, 1);
        assert!(started.elapsed().as_secs() < 20, "{:?}", started.elapsed());
    }

    #[test]
    fn positions_count_utf16_units() {
        let mut vm = vm();
        for repeat in [1, 400] {
            // "é" is one unit, "😀" two; 400 repeats make a large string.
            let source = "é😀a:b,cA:".repeat(repeat);
            let value = vm.alloc_string(&source);
            let units: Vec<u16> = source.encode_utf16().collect();
            assert_eq!(int(&mut vm, length, &[value]) as usize, units.len());
            for (index, unit) in units.iter().enumerate().take(30) {
                assert_eq!(
                    int(&mut vm, char_at, &[value, JValue::Int(index as i32)]),
                    i32::from(*unit)
                );
            }
            assert_eq!(
                int(&mut vm, code_point_at, &[value, JValue::Int(1)]),
                0x1F600
            );
            assert_eq!(
                int(&mut vm, code_point_at, &[value, JValue::Int(2)]),
                0xDE00
            );
            let colon = JValue::Int(':' as i32);
            assert_eq!(int(&mut vm, index_of_char, &[value, colon]), 4);
            assert_eq!(
                int(&mut vm, index_of_char, &[value, colon, JValue::Int(5)]),
                9
            );
            let smile = JValue::Int(0x1F600);
            assert_eq!(
                int(&mut vm, index_of_char, &[value, smile, JValue::Int(2)]),
                if repeat == 1 { -1 } else { 11 }
            );
            let needle = vm.alloc_string("cA:");
            assert_eq!(int(&mut vm, index_of_string, &[value, needle]), 7);
            let empty = vm.alloc_string("");
            assert_eq!(
                int(
                    &mut vm,
                    index_of_string,
                    &[value, empty, JValue::Int(99_999)]
                ),
                units.len() as i32
            );
            let part = substring(&mut vm, &[value, JValue::Int(1), JValue::Int(5)]).unwrap();
            assert_eq!(text(&mut vm, part), "😀a:");
            let tail = substring_from(&mut vm, &[value, JValue::Int(4)]).unwrap();
            assert_eq!(text(&mut vm, tail), String::from_utf16_lossy(&units[4..]));
            let whole = substring(
                &mut vm,
                &[value, JValue::Int(0), JValue::Int(units.len() as i32)],
            )
            .unwrap();
            assert_eq!(whole, value);
            assert!(char_at(&mut vm, &[value, JValue::Int(units.len() as i32)]).is_err());
            assert!(substring(&mut vm, &[value, JValue::Int(3), JValue::Int(2)]).is_err());
        }
    }

    #[test]
    fn ascii_pages_read_from_their_bytes() {
        let mut vm = vm();
        let page = format!("{}needle", "x".repeat(10_000));
        let value = vm.alloc_string(&page);
        let needle = vm.alloc_string("needle");
        assert_eq!(int(&mut vm, index_of_string, &[value, needle]), 10_000);
        let wide = vm.alloc_string("é");
        assert_eq!(int(&mut vm, index_of_string, &[value, wide]), -1);
        assert_eq!(
            int(&mut vm, char_at, &[value, JValue::Int(10_002)]),
            'e' as i32
        );
        assert!(matches!(
            seen(&mut vm, value).unwrap(),
            Some(Seen::Ascii { .. })
        ));
    }

    #[test]
    fn a_reused_slot_never_reads_the_old_view() {
        let mut vm = vm();
        let first = "a".repeat(5_000);
        let value = vm.alloc_string(&first);
        assert_eq!(int(&mut vm, char_at, &[value, JValue::Int(0)]), 'a' as i32);
        // What a collection does to a freed slot that is used again: the
        // whole object is replaced, here by text at the same length.
        let object = value.as_obj() as usize;
        let class = vm.arena.objects[object].class;
        vm.arena.objects[object] = dexvm::vm::object::JObject {
            class,
            fields: Vec::new(),
            native: Some(Native::Str("b".repeat(5_000))),
        };
        assert_eq!(int(&mut vm, char_at, &[value, JValue::Int(0)]), 'b' as i32);
        // A payload replaced in place, at the same length, is caught by its
        // address.
        if let Some(Native::Str(text)) = vm.arena.objects[object].native.as_mut() {
            *text = "c".repeat(5_000);
        }
        assert_eq!(int(&mut vm, char_at, &[value, JValue::Int(0)]), 'c' as i32);
    }
}
