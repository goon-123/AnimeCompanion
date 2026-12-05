//! The pinned interpreter's `filled-new-array` copies registers as they are,
//! so a null element of `listOf(null, "http", "https")` lands in the Object[]
//! as the integer 0 (Dalvik's null constant). Collections then call
//! `equals` on it and the VM stops. These wrappers rewrite such elements as
//! null before the original collection builders run; an Object[] never holds
//! a primitive, so nothing else changes.
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, Native},
    NatErr, NativeEntry, NativeFn, Vm,
};
use dexvm::JValue;
use std::sync::OnceLock;
type R = Result<JValue, NatErr>;

const TARGETS: [(&str, &str, &str); 14] = [
    (
        "Lkotlin/collections/CollectionsKt;",
        "listOf",
        "([Ljava/lang/Object;)Ljava/util/List;",
    ),
    (
        "Lkotlin/collections/CollectionsKt;",
        "mutableListOf",
        "([Ljava/lang/Object;)Ljava/util/List;",
    ),
    (
        "Lkotlin/collections/CollectionsKt;",
        "arrayListOf",
        "([Ljava/lang/Object;)Ljava/util/ArrayList;",
    ),
    (
        "Lkotlin/collections/CollectionsKt;",
        "listOfNotNull",
        "([Ljava/lang/Object;)Ljava/util/List;",
    ),
    (
        "Lkotlin/collections/SetsKt;",
        "setOf",
        "([Ljava/lang/Object;)Ljava/util/Set;",
    ),
    (
        "Lkotlin/collections/SetsKt;",
        "mutableSetOf",
        "([Ljava/lang/Object;)Ljava/util/Set;",
    ),
    (
        "Lkotlin/collections/SetsKt;",
        "hashSetOf",
        "([Ljava/lang/Object;)Ljava/util/HashSet;",
    ),
    (
        "Lkotlin/collections/SetsKt;",
        "linkedSetOf",
        "([Ljava/lang/Object;)Ljava/util/LinkedHashSet;",
    ),
    (
        "Lkotlin/collections/SetsKt;",
        "setOfNotNull",
        "([Ljava/lang/Object;)Ljava/util/Set;",
    ),
    (
        "Lkotlin/collections/ArraysKt;",
        "asList",
        "([Ljava/lang/Object;)Ljava/util/List;",
    ),
    (
        "Lkotlin/collections/ArraysKt;",
        "toList",
        "([Ljava/lang/Object;)Ljava/util/List;",
    ),
    (
        "Lkotlin/collections/ArraysKt;",
        "filterNotNull",
        "([Ljava/lang/Object;)Ljava/util/List;",
    ),
    (
        "Lkotlin/collections/ArraysKt;",
        "contains",
        "([Ljava/lang/Object;Ljava/lang/Object;)Z",
    ),
    (
        "Ljava/util/Arrays;",
        "asList",
        "([Ljava/lang/Object;)Ljava/util/List;",
    ),
];
static ORIGINALS: [OnceLock<NativeFn>; 14] = [const { OnceLock::new() }; 14];

fn normalize(vm: &mut Vm, array: JValue) {
    let JValue::Obj(id) = array else {
        return;
    };
    if let Some(Native::Array(ArrayData::Obj(values))) = vm
        .arena
        .objects
        .get_mut(id as usize)
        .and_then(|o| o.native.as_mut())
    {
        for value in values.iter_mut() {
            if *value == JValue::Int(0) {
                *value = JValue::Null;
            }
        }
    }
}
fn delegate<const I: usize>(vm: &mut Vm, args: &[JValue]) -> R {
    if let Some(array) = args.first() {
        normalize(vm, *array);
    }
    let original = ORIGINALS[I]
        .get()
        .ok_or_else(|| NatErr::Fatal(JvmError::Resolution("Missing collection builder".into())))?;
    original(vm, args)
}
const WRAPPERS: [NativeFn; 14] = [
    delegate::<0>,
    delegate::<1>,
    delegate::<2>,
    delegate::<3>,
    delegate::<4>,
    delegate::<5>,
    delegate::<6>,
    delegate::<7>,
    delegate::<8>,
    delegate::<9>,
    delegate::<10>,
    delegate::<11>,
    delegate::<12>,
    delegate::<13>,
];

/// Install after every module that registers these builders, so the
/// wrappers delegate to the final implementation.
pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for (index, (class, name, sig)) in TARGETS.into_iter().enumerate() {
        let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
        let Some(original) = vm.natives.get(&key).copied() else {
            continue;
        };
        if original as usize == WRAPPERS[index] as usize {
            continue;
        }
        let _ = ORIGINALS[index].set(original);
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance: false,
            f: WRAPPERS[index],
        })?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_zero_register_in_a_filled_object_array_reads_as_null() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let http = vm.alloc_string("http");
        let array = vm
            .alloc_native(
                "[Ljava/lang/Object;",
                Native::Array(ArrayData::Obj(vec![JValue::Int(0), http])),
            )
            .unwrap();
        let list = vm
            .invoke_static(
                "Lkotlin/collections/CollectionsKt;",
                "listOf",
                "([Ljava/lang/Object;)Ljava/util/List;",
                vec![array],
            )
            .unwrap();
        let scheme = vm.alloc_string("https");
        let found = vm
            .invoke_virtual_args(list, "contains", "(Ljava/lang/Object;)Z", vec![scheme])
            .unwrap();
        assert_eq!(found.as_int(), 0);
        let Some(Native::List(items)) = vm.payload_of(list) else {
            panic!("Expected a list");
        };
        assert_eq!(items[0], JValue::Null);
    }
}
