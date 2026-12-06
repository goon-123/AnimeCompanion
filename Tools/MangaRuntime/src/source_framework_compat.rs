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

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for (class, name, sig, instance, f) in [
        (
            "Leu/kanade/tachiyomi/source/model/SManga;",
            "getUpdate_strategy",
            "()Leu/kanade/tachiyomi/source/model/UpdateStrategy;",
            true,
            manga_update_strategy as dexvm::vm::NativeFn,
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
