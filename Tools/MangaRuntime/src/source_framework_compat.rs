//! Shared framework types do not exempt sources from host limits.
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, Native},
    FieldRef, NatErr, NativeEntry, Vm,
};
use dexvm::JValue;

const UPDATE_STRATEGY: &str = "Leu/kanade/tachiyomi/source/model/UpdateStrategy;";
const STRATEGIES: [&str; 2] = ["ALWAYS_UPDATE", "ONLY_FETCH_ONCE"];

fn strategy(vm: &mut Vm, name: &str) -> Result<JValue, NatErr> {
    let field = FieldRef {
        class_desc: vm.intern(UPDATE_STRATEGY),
        name: vm.intern(name),
        ty: vm.intern(UPDATE_STRATEGY),
    };
    vm.static_field_get(field).map_err(NatErr::Fatal)
}

/// `UpdateStrategy.values()`: extensions rebuilt in December 2026 switch on
/// the strategy through a `WhenMappings` table sized from `values()`.
fn strategy_values(vm: &mut Vm, _args: &[JValue]) -> Result<JValue, NatErr> {
    let values = STRATEGIES
        .into_iter()
        .map(|name| strategy(vm, name))
        .collect::<Result<Vec<_>, _>>()?;
    vm.alloc_native(
        "[Leu/kanade/tachiyomi/source/model/UpdateStrategy;",
        Native::Array(ArrayData::Obj(values)),
    )
    .map_err(NatErr::Fatal)
}

fn strategy_value_of(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let name = vm
        .str_of_jvalue(args[0])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    if !STRATEGIES.contains(&name.as_str()) {
        let message = format!("No enum constant {UPDATE_STRATEGY}.{name}");
        return Err(NatErr::Throw(vm.err_iae(message)));
    }
    strategy(vm, &name)
}

/// `SManga.initialized`: Mihon sets it once details were fetched. The runtime
/// always hands sources a title to refresh, so it reads as false.
fn manga_initialized(_vm: &mut Vm, _args: &[JValue]) -> Result<JValue, NatErr> {
    Ok(JValue::Int(0))
}

/// `SManga.update_strategy` is never null in Mihon: it defaults to
/// `ALWAYS_UPDATE`. Rebuilt extensions copy it with `ordinal()`.
fn manga_update_strategy(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    match vm.payload_of(args[0]) {
        Some(Native::SManga {
            update_strategy, ..
        }) if !update_strategy.is_null_ref() => Ok(update_strategy),
        Some(Native::SManga { .. }) => strategy(vm, "ALWAYS_UPDATE"),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}

const FILTER_LIST: &str = "Leu/kanade/tachiyomi/source/model/FilterList;";
static FILTER_LIST_INIT: std::sync::OnceLock<dexvm::vm::NativeFn> = std::sync::OnceLock::new();
static FILTER_LIST_GET: std::sync::OnceLock<dexvm::vm::NativeFn> = std::sync::OnceLock::new();

/// `FilterList(list)` keeps the list it was given, as Kotlin's
/// `FilterList(val list)` does. Pixiv passes its own `List` class (a Kotlin
/// `List by delegate` with a field per filter) and casts `filters.list`
/// back to it; the filters themselves are read through its List methods.
fn filter_list_init(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let JValue::Obj(this) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let own_list = !args[1].is_null_ref()
        && !matches!(
            vm.payload_of(args[1]),
            Some(Native::List(_)) | Some(Native::SFilterList(_))
        );
    if own_list {
        let items = list_items(vm, args[1])?;
        vm.arena.objects[this as usize].native = Some(Native::SFilterList(items));
    } else {
        let Some(init) = FILTER_LIST_INIT.get().copied() else {
            return Err(NatErr::Fatal(JvmError::Resolution(format!(
                "no method <init> (Ljava/util/List;)V in {FILTER_LIST}"
            ))));
        };
        init(vm, args)?;
    }
    vm.arena.objects[this as usize].fields = vec![args[1]];
    Ok(JValue::Null)
}

/// The elements of an extension's own `java.util.List`, by `size()` and
/// `get(i)`.
fn list_items(vm: &mut Vm, list: JValue) -> Result<Vec<JValue>, NatErr> {
    const LIMIT: i32 = 10_000;
    let size = super::continuation_compat::invoke(vm, list, "size", "()I", vec![])?;
    let size = match size {
        JValue::Int(size) if (0..=LIMIT).contains(&size) => size,
        _ => return Err(NatErr::Throw(vm.err_iae("Filter list is too long"))),
    };
    (0..size)
        .map(|index| {
            super::continuation_compat::invoke(
                vm,
                list,
                "get",
                "(I)Ljava/lang/Object;",
                vec![JValue::Int(index)],
            )
        })
        .collect()
}

/// `filters.list`: the list it was built from. A list of the runtime's own
/// is given back while it still holds the same filters; otherwise a copy.
fn filter_list_get(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    if let JValue::Obj(this) = args[0] {
        let original = vm.arena.objects[this as usize].fields.first().copied();
        if let Some(original @ JValue::Obj(_)) = original {
            let same = match (vm.payload_of(args[0]), vm.payload_of(original)) {
                (Some(Native::SFilterList(kept)), Some(Native::List(given))) => kept == given,
                (_, Some(Native::SFilterList(_))) => false,
                (_, Some(Native::List(_))) => false,
                _ => true,
            };
            if same {
                return Ok(original);
            }
        }
    }
    match FILTER_LIST_GET.get().copied() {
        Some(get) => get(vm, args),
        None => Err(NatErr::Fatal(JvmError::Resolution(format!(
            "no method getList ()Ljava/util/List; in {FILTER_LIST}"
        )))),
    }
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for (name, sig, slot) in [
        ("<init>", "(Ljava/util/List;)V", &FILTER_LIST_INIT),
        ("getList", "()Ljava/util/List;", &FILTER_LIST_GET),
    ] {
        let key = (vm.intern(FILTER_LIST), vm.intern(name), vm.intern(sig));
        if let Some(f) = vm.natives.get(&key).copied() {
            let _ = slot.set(f);
        }
    }
    for (class, name, sig, instance, f) in [
        (
            FILTER_LIST,
            "<init>",
            "(Ljava/util/List;)V",
            true,
            filter_list_init as dexvm::vm::NativeFn,
        ),
        (
            FILTER_LIST,
            "getList",
            "()Ljava/util/List;",
            true,
            filter_list_get,
        ),
        (
            "Leu/kanade/tachiyomi/source/model/SManga;",
            "getUpdate_strategy",
            "()Leu/kanade/tachiyomi/source/model/UpdateStrategy;",
            true,
            manga_update_strategy,
        ),
        (
            UPDATE_STRATEGY,
            "values",
            "()[Leu/kanade/tachiyomi/source/model/UpdateStrategy;",
            false,
            strategy_values,
        ),
        (
            UPDATE_STRATEGY,
            "valueOf",
            "(Ljava/lang/String;)Leu/kanade/tachiyomi/source/model/UpdateStrategy;",
            false,
            strategy_value_of,
        ),
        (
            "Leu/kanade/tachiyomi/source/model/SManga;",
            "getInitialized",
            "()Z",
            true,
            manga_initialized,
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
    let marker =
        super::kotlin_type_compat::marker(vm, "Leu/kanade/tachiyomi/source/UnmeteredSource;");
    let source = vm.ensure_class_by_desc("Leu/kanade/tachiyomi/source/Source;")?;
    vm.classes[marker as usize].interfaces = vec![source];
    let class = UPDATE_STRATEGY;
    for (ordinal, name) in STRATEGIES.into_iter().enumerate() {
        let value = vm.alloc_native(
            class,
            Native::Enum {
                name: name.into(),
                ordinal: ordinal as i32,
            },
        )?;
        super::multipart_compat::static_value(vm, class, name, class, value)?;
    }
    Ok(())
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_filter_list_gives_back_the_list_it_was_built_from() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let filter = vm.alloc_string("stands in for a filter");
        // An extension's own ArrayList subclass holds its filters the same way.
        let own = vm
            .alloc_native("Ljava/util/ArrayList;", Native::List(vec![filter]))
            .unwrap();
        let list = vm
            .alloc_native(FILTER_LIST, Native::SFilterList(vec![]))
            .unwrap();
        filter_list_init(&mut vm, &[list, own]).unwrap();
        assert_eq!(filter_list_get(&mut vm, &[list]).unwrap(), own);
        // Changed afterwards: a copy of what the filter list holds.
        vm.arena.objects[own.as_obj() as usize].native = Some(Native::List(vec![]));
        let copy = filter_list_get(&mut vm, &[list]).unwrap();
        assert_ne!(copy, own);
        assert!(matches!(vm.payload_of(copy), Some(Native::List(items)) if items == vec![filter]));
    }
    #[test]
    fn source_marker_and_update_constants_preserve_inheritance_identity_and_order() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let marker = vm
            .ensure_class_by_desc("Leu/kanade/tachiyomi/source/UnmeteredSource;")
            .unwrap();
        let source = vm
            .ensure_class_by_desc("Leu/kanade/tachiyomi/source/Source;")
            .unwrap();
        assert!(vm.classes[marker as usize].is_interface);
        assert!(vm.is_assignable(marker, source).unwrap());
        for (ordinal, name) in ["ALWAYS_UPDATE", "ONLY_FETCH_ONCE"].into_iter().enumerate() {
            let class = "Leu/kanade/tachiyomi/source/model/UpdateStrategy;";
            let field = dexvm::vm::FieldRef {
                class_desc: vm.intern(class),
                name: vm.intern(name),
                ty: vm.intern(class),
            };
            let value = vm.static_field_get(field).unwrap();
            vm.gc(&[]);
            assert_eq!(vm.static_field_get(field).unwrap(), value);
            assert!(
                matches!(vm.payload_of(value),Some(Native::Enum{ordinal:value,..}) if value==ordinal as i32)
            );
        }
    }
}
