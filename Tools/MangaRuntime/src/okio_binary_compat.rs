//! Binary okio reads and writes (fixed-width integers, single bytes, counted
//! byte arrays, buffer-to-buffer moves) used by extensions that build or parse
//! protobuf and other binary request bodies themselves.
//!
//! An okio `Buffer` is a `BufferedSink` and a `BufferedSource`. Extension code
//! typed against those interfaces calls methods with interface return types
//! (`writeByte(I)Lokio/BufferedSink;`) that the VM looks up on `Buffer`, so
//! each write is registered under every return type it is called with.

use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;

const BUFFER: &str = "Lokio/Buffer;";
const SINK: &str = "Lokio/BufferedSink;";
const SOURCES: [&str; 3] = [BUFFER, "Lokio/BufferedSource;", "Lokio/RealBufferedSource;"];

fn eof(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/io/EOFException;", "Buffer is exhausted"))
}

fn closed(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/io/IOException;", "closed"))
}

/// Appends to a buffer or an open buffered sink; returns the receiver.
fn append(vm: &mut Vm, this: JValue, data: &[u8]) -> R {
    let JValue::Obj(id) = this else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    match &mut vm.arena.objects[id as usize].native {
        Some(Native::OkioBuf { bytes, .. }) => bytes.extend_from_slice(data),
        Some(Native::OkioSink {
            bytes,
            closed: false,
            ..
        }) => bytes.extend_from_slice(data),
        Some(Native::OkioSink { closed: true, .. }) => return Err(closed(vm)),
        _ => return Err(NatErr::Throw(vm.err_iae("Not an okio sink"))),
    }
    Ok(this)
}

fn write_byte(vm: &mut Vm, args: &[JValue]) -> R {
    append(vm, args[0], &[args[1].as_int() as u8])
}
fn write_short(vm: &mut Vm, args: &[JValue]) -> R {
    append(vm, args[0], &(args[1].as_int() as i16).to_be_bytes())
}
fn write_short_le(vm: &mut Vm, args: &[JValue]) -> R {
    append(vm, args[0], &(args[1].as_int() as i16).to_le_bytes())
}
fn write_int(vm: &mut Vm, args: &[JValue]) -> R {
    append(vm, args[0], &args[1].as_int().to_be_bytes())
}
fn write_int_le(vm: &mut Vm, args: &[JValue]) -> R {
    append(vm, args[0], &args[1].as_int().to_le_bytes())
}
fn write_long(vm: &mut Vm, args: &[JValue]) -> R {
    append(vm, args[0], &args[1].as_long().to_be_bytes())
}
fn write_long_le(vm: &mut Vm, args: &[JValue]) -> R {
    append(vm, args[0], &args[1].as_long().to_le_bytes())
}
fn write_utf8(vm: &mut Vm, args: &[JValue]) -> R {
    if args[1].is_null() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let text = vm.str_of_jvalue(args[1]).unwrap_or_default();
    append(vm, args[0], text.as_bytes())
}
fn byte_array_of(vm: &Vm, value: JValue) -> Option<Vec<u8>> {
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Byte(data))) => {
            Some(data.into_iter().map(|b| b as u8).collect())
        }
        _ => None,
    }
}
fn write_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(data) = byte_array_of(vm, args[1]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    append(vm, args[0], &data)
}

/// `write(source: Buffer, byteCount)`: moves bytes out of `source`.
fn write_from_buffer(vm: &mut Vm, args: &[JValue]) -> R {
    let count = args[2].as_long();
    let JValue::Obj(source) = args[1] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let data = match &mut vm.arena.objects[source as usize].native {
        Some(Native::OkioBuf { bytes, pos }) => {
            let available = bytes.len().saturating_sub(*pos);
            match usize::try_from(count) {
                Ok(count) if count <= available => {
                    let data = bytes[*pos..*pos + count].to_vec();
                    *pos += count;
                    data
                }
                _ => {
                    return Err(NatErr::Throw(
                        vm.err_iae(format!("byteCount {count} > size {available}")),
                    ));
                }
            }
        }
        _ => return Err(NatErr::Throw(vm.err_iae("Not an okio buffer"))),
    };
    append(vm, args[0], &data)?;
    Ok(JValue::Null)
}

/// Takes exactly `count` unread bytes from a buffer or buffered source.
fn take(vm: &mut Vm, this: JValue, count: usize) -> Result<Vec<u8>, NatErr> {
    let JValue::Obj(id) = this else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    match &mut vm.arena.objects[id as usize].native {
        Some(Native::OkioBuf { bytes, pos }) => {
            if bytes.len().saturating_sub(*pos) < count {
                return Err(eof(vm));
            }
            let data = bytes[*pos..*pos + count].to_vec();
            *pos += count;
            Ok(data)
        }
        _ => Err(NatErr::Throw(vm.err_iae("Not an okio source"))),
    }
}

fn fixed<const N: usize>(vm: &mut Vm, this: JValue) -> Result<[u8; N], NatErr> {
    let data = take(vm, this, N)?;
    Ok(data.try_into().unwrap_or([0; N]))
}

fn read_short(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i16::from_be_bytes(fixed(vm, args[0])?).into()))
}
fn read_short_le(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i16::from_le_bytes(fixed(vm, args[0])?).into()))
}
fn read_int(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from_be_bytes(fixed(vm, args[0])?)))
}
fn read_int_le(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from_le_bytes(fixed(vm, args[0])?)))
}
fn read_long(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(i64::from_be_bytes(fixed(vm, args[0])?)))
}
fn read_long_le(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Long(i64::from_le_bytes(fixed(vm, args[0])?)))
}
fn counted(vm: &mut Vm, value: JValue) -> Result<usize, NatErr> {
    usize::try_from(value.as_long()).map_err(|_| NatErr::Throw(vm.err_iae("byteCount < 0")))
}
fn read_byte_array(vm: &mut Vm, args: &[JValue]) -> R {
    let count = counted(vm, args[1])?;
    let data = take(vm, args[0], count)?;
    vm.alloc_native(
        "[B",
        Native::Array(ArrayData::Byte(data.into_iter().map(|b| b as i8).collect())),
    )
    .map_err(NatErr::Fatal)
}
fn skip(vm: &mut Vm, args: &[JValue]) -> R {
    let count = counted(vm, args[1])?;
    take(vm, args[0], count)?;
    Ok(JValue::Null)
}

/// `okio.Utf8.size(string, beginIndex, endIndex)`: UTF-8 length of a UTF-16
/// range, counting a lone surrogate as the one-byte `?` okio writes for it.
fn utf8_size_of(units: &[u16]) -> i64 {
    let mut size = 0i64;
    let mut index = 0;
    while index < units.len() {
        let unit = units[index];
        let paired = (0xd800..0xdc00).contains(&unit)
            && units
                .get(index + 1)
                .is_some_and(|next| (0xdc00..0xe000).contains(next));
        size += match unit {
            _ if paired => 4,
            0..=0x7f => 1,
            0x80..=0x7ff => 2,
            0xd800..=0xdfff => 1,
            _ => 3,
        };
        index += if paired { 2 } else { 1 };
    }
    size
}
fn utf8_range(vm: &mut Vm, text: JValue, begin: Option<i32>, end: Option<i32>) -> R {
    if text.is_null() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let units: Vec<u16> = vm
        .str_of_jvalue(text)
        .unwrap_or_default()
        .encode_utf16()
        .collect();
    let begin = begin.unwrap_or(0);
    let end = end.unwrap_or(units.len() as i32);
    if begin < 0 || end < begin || end as usize > units.len() {
        let message = format!("beginIndex={begin}, endIndex={end}, length={}", units.len());
        return Err(NatErr::Throw(vm.err_iae(&message)));
    }
    Ok(JValue::Long(utf8_size_of(
        &units[begin as usize..end as usize],
    )))
}
fn utf8_size(vm: &mut Vm, args: &[JValue]) -> R {
    utf8_range(vm, args[0], Some(args[1].as_int()), Some(args[2].as_int()))
}
fn utf8_size_default(vm: &mut Vm, args: &[JValue]) -> R {
    let mask = args[3].as_int();
    let begin = (mask & 1 == 0).then(|| args[1].as_int());
    let end = (mask & 2 == 0).then(|| args[2].as_int());
    utf8_range(vm, args[0], begin, end)
}

fn register(
    vm: &mut Vm,
    class: &'static str,
    name: &'static str,
    sig: &'static str,
    f: NativeFn,
) -> Result<(), JvmError> {
    let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
    if vm.natives.contains_key(&key) {
        return Ok(());
    }
    vm.register_native(NativeEntry {
        class,
        name,
        sig,
        instance: true,
        f,
    })
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // Ranged `write([BII)` already exists for both receivers.
    let writes: [(&'static str, &'static str, NativeFn); 9] = [
        ("writeByte", "(I)", write_byte),
        ("writeShort", "(I)", write_short),
        ("writeShortLe", "(I)", write_short_le),
        ("writeInt", "(I)", write_int),
        ("writeIntLe", "(I)", write_int_le),
        ("writeLong", "(J)", write_long),
        ("writeLongLe", "(J)", write_long_le),
        ("writeUtf8", "(Ljava/lang/String;)", write_utf8),
        ("write", "([B)", write_bytes),
    ];
    for (name, params, f) in writes {
        for (class, ret) in [(BUFFER, BUFFER), (BUFFER, SINK), (SINK, SINK)] {
            let sig: &'static str = Box::leak(format!("{params}{ret}").into_boxed_str());
            register(vm, class, name, sig, f)?;
        }
    }
    for class in [BUFFER, SINK] {
        register(vm, class, "write", "(Lokio/Buffer;J)V", write_from_buffer)?;
    }
    for class in SOURCES {
        for (name, sig, f) in [
            ("readShort", "()S", read_short as NativeFn),
            ("readShortLe", "()S", read_short_le),
            ("readInt", "()I", read_int),
            ("readIntLe", "()I", read_int_le),
            ("readLong", "()J", read_long),
            ("readLongLe", "()J", read_long_le),
            ("readByteArray", "(J)[B", read_byte_array),
            ("skip", "(J)V", skip),
        ] {
            register(vm, class, name, sig, f)?;
        }
    }
    for (name, sig, f) in [
        ("size", "(Ljava/lang/String;II)J", utf8_size as NativeFn),
        (
            "size$default",
            "(Ljava/lang/String;IIILjava/lang/Object;)J",
            utf8_size_default,
        ),
    ] {
        let key = (vm.intern("Lokio/Utf8;"), vm.intern(name), vm.intern(sig));
        if !vm.natives.contains_key(&key) {
            vm.register_native(NativeEntry {
                class: "Lokio/Utf8;",
                name,
                sig,
                instance: false,
                f,
            })?;
        }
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
    fn bytes(vm: &Vm, value: JValue) -> Vec<u8> {
        match &vm.arena.objects[value.as_obj() as usize].native {
            Some(Native::OkioBuf { bytes, pos }) => bytes[*pos..].to_vec(),
            Some(Native::OkioSink { bytes, .. }) => bytes.clone(),
            _ => panic!("not okio"),
        }
    }

    #[test]
    fn buffers_write_through_sink_typed_calls_and_read_back_fixed_widths() {
        let mut vm = vm();
        let buffer = vm
            .alloc_native(
                BUFFER,
                Native::OkioBuf {
                    bytes: vec![],
                    pos: 0,
                },
            )
            .unwrap();
        let calls: [(&str, &str, JValue); 5] = [
            ("writeByte", "(I)Lokio/BufferedSink;", JValue::Int(0x1ff)),
            (
                "writeIntLe",
                "(I)Lokio/BufferedSink;",
                JValue::Int(0x01020304),
            ),
            ("writeLongLe", "(J)Lokio/BufferedSink;", JValue::Long(-2)),
            ("writeShort", "(I)Lokio/Buffer;", JValue::Int(0x0a0b)),
            (
                "writeLong",
                "(J)Lokio/BufferedSink;",
                JValue::Long(0x0102030405060708),
            ),
        ];
        for (name, sig, value) in calls {
            let back = vm
                .invoke_virtual_args(buffer, name, sig, vec![value])
                .unwrap();
            assert_eq!(back, buffer, "{name} returns its receiver");
        }
        let text = vm.alloc_string("hé");
        vm.invoke_virtual_args(
            buffer,
            "writeUtf8",
            "(Ljava/lang/String;)Lokio/BufferedSink;",
            vec![text],
        )
        .unwrap();
        let mut expected = vec![0xff, 4, 3, 2, 1];
        expected.extend((-2i64).to_le_bytes());
        expected.extend([0x0a, 0x0b, 1, 2, 3, 4, 5, 6, 7, 8]);
        expected.extend("hé".as_bytes());
        assert_eq!(bytes(&vm, buffer), expected);

        assert_eq!(
            vm.invoke_virtual_args(buffer, "skip", "(J)V", vec![JValue::Long(1)])
                .unwrap(),
            JValue::Null
        );
        assert_eq!(
            vm.invoke_virtual(buffer, "readIntLe", "()I").unwrap(),
            JValue::Int(0x01020304)
        );
        assert_eq!(
            vm.invoke_virtual(buffer, "readLongLe", "()J").unwrap(),
            JValue::Long(-2)
        );
        assert_eq!(
            vm.invoke_virtual(buffer, "readShort", "()S").unwrap(),
            JValue::Int(0x0a0b)
        );
        assert_eq!(
            vm.invoke_virtual(buffer, "readLong", "()J").unwrap(),
            JValue::Long(0x0102030405060708)
        );
        let rest = vm
            .invoke_virtual_args(buffer, "readByteArray", "(J)[B", vec![JValue::Long(3)])
            .unwrap();
        assert_eq!(byte_array_of(&vm, rest).unwrap(), "hé".as_bytes());
        assert!(matches!(
            vm.invoke_virtual(buffer, "readIntLe", "()I"),
            Err(JvmError::Uncaught(_))
        ));
    }

    #[test]
    fn buffered_sinks_take_buffers_and_refuse_writes_once_closed() {
        let mut vm = vm();
        let sink = vm
            .alloc_native(
                SINK,
                Native::OkioSink {
                    path: String::new(),
                    bytes: vec![],
                    flushed: 0,
                    closed: false,
                },
            )
            .unwrap();
        let source = vm
            .alloc_native(
                BUFFER,
                Native::OkioBuf {
                    bytes: vec![1, 2, 3, 4],
                    pos: 1,
                },
            )
            .unwrap();
        vm.invoke_virtual_args(
            sink,
            "write",
            "(Lokio/Buffer;J)V",
            vec![source, JValue::Long(2)],
        )
        .unwrap();
        vm.invoke_virtual_args(
            sink,
            "writeByte",
            "(I)Lokio/BufferedSink;",
            vec![JValue::Int(9)],
        )
        .unwrap();
        assert_eq!(bytes(&vm, sink), [2, 3, 9]);
        assert_eq!(bytes(&vm, source), [4]);
        assert!(vm
            .invoke_virtual_args(
                sink,
                "write",
                "(Lokio/Buffer;J)V",
                vec![source, JValue::Long(2)]
            )
            .is_err());
        if let Some(Native::OkioSink { closed, .. }) =
            &mut vm.arena.objects[sink.as_obj() as usize].native
        {
            *closed = true;
        }
        assert!(matches!(
            vm.invoke_virtual_args(
                sink,
                "writeIntLe",
                "(I)Lokio/BufferedSink;",
                vec![JValue::Int(1)]
            ),
            Err(JvmError::Uncaught(_))
        ));
    }

    #[test]
    fn utf8_size_counts_bytes_like_okio_including_defaults_and_bounds() {
        let mut vm = vm();
        let text = vm.alloc_string("aé€😀");
        let size = |vm: &mut Vm, args: Vec<JValue>| {
            vm.invoke_static(
                "Lokio/Utf8;",
                "size$default",
                "(Ljava/lang/String;IIILjava/lang/Object;)J",
                args,
            )
        };
        assert_eq!(
            size(
                &mut vm,
                vec![
                    text,
                    JValue::Int(0),
                    JValue::Int(0),
                    JValue::Int(3),
                    JValue::Null
                ]
            )
            .unwrap(),
            JValue::Long(10)
        );
        assert_eq!(
            size(
                &mut vm,
                vec![
                    text,
                    JValue::Int(1),
                    JValue::Int(0),
                    JValue::Int(2),
                    JValue::Null
                ]
            )
            .unwrap(),
            JValue::Long(9)
        );
        let ranged = vm
            .invoke_static(
                "Lokio/Utf8;",
                "size",
                "(Ljava/lang/String;II)J",
                vec![text, JValue::Int(1), JValue::Int(3)],
            )
            .unwrap();
        assert_eq!(ranged, JValue::Long(5));
        assert!(size(
            &mut vm,
            vec![
                text,
                JValue::Int(0),
                JValue::Int(9),
                JValue::Int(0),
                JValue::Null
            ]
        )
        .is_err());
        assert_eq!(utf8_size_of(&[0xd800, 0x41]), 2);
    }
}
