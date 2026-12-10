//! `android.util.LruCache` with entry counting (the default `sizeOf` of 1).
//! Entries are kept in access order, least recently used first; the first
//! slot of the payload holds the capacity under a key no guest can pass.
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, Vm};
use dexvm::JValue;
type R = Result<JValue, NatErr>;
const CLASS: &str = "Landroid/util/LruCache;";
const CAPACITY: JValue = JValue::Int(-1);
const LIMIT: usize = 10_000;

fn throw(vm: &mut Vm, class: &str, message: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of(class, message))
}
fn entries(vm: &mut Vm, cache: JValue) -> Result<(i32, Vec<(JValue, JValue)>), NatErr> {
    if cache.is_null_ref() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    match vm.arena.objects[cache.as_obj() as usize].native.as_ref() {
        Some(Native::Map(items)) if items.first().is_some_and(|(k, _)| *k == CAPACITY) => {
            Ok((items[0].1.as_int(), items[1..].to_vec()))
        }
        // A cache whose constructor never ran: Android would have thrown.
        _ => Err(throw(
            vm,
            "Ljava/lang/IllegalStateException;",
            "LruCache is not initialized",
        )),
    }
}
fn store(vm: &mut Vm, cache: JValue, capacity: i32, mut items: Vec<(JValue, JValue)>) {
    let excess = items.len().saturating_sub(capacity.max(0) as usize);
    items.drain(..excess);
    items.insert(0, (CAPACITY, JValue::Int(capacity)));
    vm.arena.objects[cache.as_obj() as usize].native = Some(Native::Map(items));
}
fn position(vm: &mut Vm, items: &[(JValue, JValue)], key: JValue) -> Result<Option<usize>, NatErr> {
    if key.is_null_ref() {
        return Err(throw(vm, "Ljava/lang/NullPointerException;", "key == null"));
    }
    for (index, (candidate, _)) in items.iter().enumerate() {
        if vm.budget <= 0 {
            return Err(NatErr::Fatal(JvmError::BudgetExceeded));
        }
        vm.budget -= 1;
        let same = *candidate == key
            || vm
                .invoke_virtual_args(key, "equals", "(Ljava/lang/Object;)Z", vec![*candidate])
                .map_err(|e| match e {
                    JvmError::Uncaught(id) => NatErr::Throw(id),
                    e => NatErr::Fatal(e),
                })?
                .as_int()
                != 0;
        if same {
            return Ok(Some(index));
        }
    }
    Ok(None)
}
fn init(vm: &mut Vm, args: &[JValue]) -> R {
    let capacity = args[1].as_int();
    if capacity <= 0 {
        return Err(throw(
            vm,
            "Ljava/lang/IllegalArgumentException;",
            "maxSize <= 0",
        ));
    }
    store(vm, args[0], capacity.min(LIMIT as i32), vec![]);
    Ok(JValue::Null)
}
fn get(vm: &mut Vm, args: &[JValue]) -> R {
    let (capacity, mut items) = entries(vm, args[0])?;
    let Some(index) = position(vm, &items, args[1])? else {
        return Ok(JValue::Null);
    };
    let entry = items.remove(index);
    items.push(entry);
    store(vm, args[0], capacity, items);
    Ok(entry.1)
}
fn put(vm: &mut Vm, args: &[JValue]) -> R {
    if args[2].is_null_ref() {
        return Err(throw(
            vm,
            "Ljava/lang/NullPointerException;",
            "key == null || value == null",
        ));
    }
    let (capacity, mut items) = entries(vm, args[0])?;
    let previous = match position(vm, &items, args[1])? {
        Some(index) => items.remove(index).1,
        None => JValue::Null,
    };
    items.push((args[1], args[2]));
    store(vm, args[0], capacity, items);
    Ok(previous)
}
fn remove(vm: &mut Vm, args: &[JValue]) -> R {
    let (capacity, mut items) = entries(vm, args[0])?;
    let previous = match position(vm, &items, args[1])? {
        Some(index) => items.remove(index).1,
        None => JValue::Null,
    };
    store(vm, args[0], capacity, items);
    Ok(previous)
}
fn evict_all(vm: &mut Vm, args: &[JValue]) -> R {
    let (capacity, _) = entries(vm, args[0])?;
    store(vm, args[0], capacity, vec![]);
    Ok(JValue::Null)
}
fn trim_to_size(vm: &mut Vm, args: &[JValue]) -> R {
    let (capacity, items) = entries(vm, args[0])?;
    let keep = args[1].as_int().max(0) as usize;
    let skip = items.len().saturating_sub(keep);
    store(vm, args[0], capacity, items[skip..].to_vec());
    Ok(JValue::Null)
}
fn size(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(entries(vm, args[0])?.1.len() as i32))
}
fn max_size(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(entries(vm, args[0])?.0))
}
fn snapshot(vm: &mut Vm, args: &[JValue]) -> R {
    let (_, items) = entries(vm, args[0])?;
    vm.alloc_native("Ljava/util/LinkedHashMap;", Native::Map(items))
        .map_err(NatErr::Fatal)
}
pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for (name, sig, f) in [
        ("<init>", "(I)V", init as dexvm::vm::NativeFn),
        ("get", "(Ljava/lang/Object;)Ljava/lang/Object;", get),
        (
            "put",
            "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
            put,
        ),
        ("remove", "(Ljava/lang/Object;)Ljava/lang/Object;", remove),
        ("evictAll", "()V", evict_all),
        ("trimToSize", "(I)V", trim_to_size),
        ("size", "()I", size),
        ("maxSize", "()I", max_size),
        ("snapshot", "()Ljava/util/Map;", snapshot),
    ] {
        vm.register_native(NativeEntry {
            class: CLASS,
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
    #[test]
    fn lru_cache_keeps_the_most_recently_used_entries() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let cache = vm.alloc_native(CLASS, Native::Opaque).unwrap();
        init(&mut vm, &[cache, JValue::Int(2)]).unwrap();
        let (a, b, c) = (
            vm.alloc_string("a"),
            vm.alloc_string("b"),
            vm.alloc_string("c"),
        );
        let one = vm.alloc_string("1");
        put(&mut vm, &[cache, a, one]).unwrap();
        put(&mut vm, &[cache, b, one]).unwrap();
        // Reading "a" makes "b" the eldest, so adding "c" evicts "b".
        let same_a = vm.alloc_string("a");
        assert_eq!(get(&mut vm, &[cache, same_a]).unwrap(), one);
        put(&mut vm, &[cache, c, one]).unwrap();
        assert!(get(&mut vm, &[cache, b]).unwrap().is_null_ref());
        assert_eq!(size(&mut vm, &[cache]).unwrap().as_int(), 2);
        assert_eq!(remove(&mut vm, &[cache, a]).unwrap(), one);
        assert_eq!(size(&mut vm, &[cache]).unwrap().as_int(), 1);
        assert!(put(&mut vm, &[cache, a, JValue::Null]).is_err());
    }
}
