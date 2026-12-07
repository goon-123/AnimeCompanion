//! `sun.misc.Unsafe` for extensions that bundle kotlinx.coroutines (VIZ):
//! R8 compiles their atomic field updaters to `Unsafe` calls on offsets from
//! `objectFieldOffset(Class.getDeclaredField(name))`. Here an offset is the
//! field's slot in the object (inherited slots keep their numbers), and the
//! one interpreted thread makes every operation atomic. The instance is the
//! static `theUnsafe` field the extension reads through reflection.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::Native;
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
type R = Result<JValue, NatErr>;

const UNSAFE: &str = "Lsun/misc/Unsafe;";

fn offset_of_field(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Field { class, name }) = vm.payload_of(args[1]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let owner = &vm.classes[class as usize];
    let slot = owner
        .instance_fields
        .iter()
        .find(|(field, _, _)| *field == name)
        .and_then(|(field, ty, _)| owner.field_offsets.get(&(*field, *ty)).copied());
    match slot {
        Some(slot) => Ok(JValue::Long(i64::from(slot))),
        None => Err(NatErr::Throw(
            vm.err_iae("Unsafe offsets exist only for instance fields"),
        )),
    }
}
/// The slot `args[2]` names in object `args[1]`.
fn slot(vm: &mut Vm, args: &[JValue]) -> Result<(u32, usize), NatErr> {
    if args[1].is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let id = args[1].as_obj();
    let index = match args[2] {
        JValue::Long(offset) => usize::try_from(offset).ok(),
        JValue::Int(offset) => usize::try_from(offset).ok(),
        _ => None,
    };
    match index {
        Some(index) if index < vm.arena.objects[id as usize].fields.len() => Ok((id, index)),
        _ => Err(NatErr::Throw(vm.err_iae("Invalid Unsafe field offset"))),
    }
}
fn read(vm: &mut Vm, args: &[JValue]) -> R {
    let (id, index) = slot(vm, args)?;
    Ok(vm.arena.objects[id as usize].fields[index])
}
fn write(vm: &mut Vm, args: &[JValue]) -> R {
    let (id, index) = slot(vm, args)?;
    vm.arena.objects[id as usize].fields[index] = args[3];
    Ok(JValue::Null)
}
fn swap(vm: &mut Vm, args: &[JValue]) -> R {
    let (id, index) = slot(vm, args)?;
    let previous = vm.arena.objects[id as usize].fields[index];
    vm.arena.objects[id as usize].fields[index] = args[3];
    Ok(previous)
}
/// Fields start as `Null` before a constructor stores a number; a number
/// field compares like its zero then.
fn same(current: JValue, expected: JValue) -> bool {
    match (current, expected) {
        (JValue::Null, JValue::Int(0) | JValue::Long(0)) => true,
        (a, b) => a == b,
    }
}
fn compare_and_swap(vm: &mut Vm, args: &[JValue]) -> R {
    let (id, index) = slot(vm, args)?;
    let field = &mut vm.arena.objects[id as usize].fields[index];
    let swapped = same(*field, args[3]);
    if swapped {
        *field = args[4];
    }
    Ok(JValue::Int(i32::from(swapped)))
}
fn read_int(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(match read(vm, args)? {
        JValue::Null => JValue::Int(0),
        value => value,
    })
}
fn read_long(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(match read(vm, args)? {
        JValue::Null => JValue::Long(0),
        value => value,
    })
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let entries: [(&'static str, &'static str, NativeFn); 14] = [
        (
            "objectFieldOffset",
            "(Ljava/lang/reflect/Field;)J",
            offset_of_field,
        ),
        (
            "compareAndSwapObject",
            "(Ljava/lang/Object;JLjava/lang/Object;Ljava/lang/Object;)Z",
            compare_and_swap,
        ),
        (
            "compareAndSwapInt",
            "(Ljava/lang/Object;JII)Z",
            compare_and_swap,
        ),
        (
            "compareAndSwapLong",
            "(Ljava/lang/Object;JJJ)Z",
            compare_and_swap,
        ),
        (
            "getAndSetObject",
            "(Ljava/lang/Object;JLjava/lang/Object;)Ljava/lang/Object;",
            swap,
        ),
        (
            "getObjectVolatile",
            "(Ljava/lang/Object;J)Ljava/lang/Object;",
            read,
        ),
        ("getObject", "(Ljava/lang/Object;J)Ljava/lang/Object;", read),
        ("getIntVolatile", "(Ljava/lang/Object;J)I", read_int),
        ("getLongVolatile", "(Ljava/lang/Object;J)J", read_long),
        (
            "putObjectVolatile",
            "(Ljava/lang/Object;JLjava/lang/Object;)V",
            write,
        ),
        (
            "putObject",
            "(Ljava/lang/Object;JLjava/lang/Object;)V",
            write,
        ),
        (
            "putOrderedObject",
            "(Ljava/lang/Object;JLjava/lang/Object;)V",
            write,
        ),
        ("putIntVolatile", "(Ljava/lang/Object;JI)V", write),
        ("putLongVolatile", "(Ljava/lang/Object;JJ)V", write),
    ];
    for (name, sig, f) in entries {
        vm.register_native(NativeEntry {
            class: UNSAFE,
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    let instance = vm.alloc_native(UNSAFE, Native::Opaque)?;
    super::multipart_compat::static_value(vm, UNSAFE, "theUnsafe", UNSAFE, instance)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unsafe_reads_and_swaps_the_field_its_offset_names() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let class = vm
            .ensure_class_by_desc("Lkotlin/jvm/internal/Ref$ObjectRef;")
            .unwrap();
        let name = vm.intern("element");
        let field = vm
            .alloc_native("Ljava/lang/reflect/Field;", Native::Field { class, name })
            .unwrap();
        let unsafe_ = JValue::Null;
        let offset = offset_of_field(&mut vm, &[unsafe_, field]).unwrap();
        let object = JValue::Obj(vm.alloc_instance(class).unwrap());
        let first = vm.alloc_string("first");
        let second = vm.alloc_string("second");

        // A fresh field holds null, so swapping from null succeeds once.
        let swapped =
            compare_and_swap(&mut vm, &[unsafe_, object, offset, JValue::Null, first]).unwrap();
        assert_eq!(swapped, JValue::Int(1));
        let again =
            compare_and_swap(&mut vm, &[unsafe_, object, offset, JValue::Null, second]).unwrap();
        assert_eq!(again, JValue::Int(0));
        assert_eq!(read(&mut vm, &[unsafe_, object, offset]).unwrap(), first);
        assert_eq!(
            swap(&mut vm, &[unsafe_, object, offset, second]).unwrap(),
            first
        );
        assert_eq!(read(&mut vm, &[unsafe_, object, offset]).unwrap(), second);
        // An offset past the object's fields is refused, not read.
        assert!(read(&mut vm, &[unsafe_, object, JValue::Long(99)]).is_err());
    }
}
