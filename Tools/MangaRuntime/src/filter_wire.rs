//! A source's own search filters over the wire, as Mihon's filter sheet
//! shows them: `getFilterList()` becomes plain JSON for the app, and the
//! reader's choices are applied to a fresh list before each search.
//!
//! Every call runs in a fresh VM, so the list is rebuilt each time. Choices
//! are matched by kind and name (position first, then the first unused
//! filter with the same kind and name); a filter that no longer lines up,
//! such as a genre list a source failed to load this time, keeps the
//! source's default instead of receiving a value meant for another filter.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use serde_json::{json, Value};
use std::sync::OnceLock;

const MODEL: &str = "Leu/kanade/tachiyomi/source/model/";
/// Filter subtypes the sheet can show, checked in this order.
const KINDS: [(&str, &str); 8] = [
    ("header", "Filter$Header;"),
    ("separator", "Filter$Separator;"),
    ("select", "Filter$Select;"),
    ("text", "Filter$Text;"),
    ("checkbox", "Filter$CheckBox;"),
    ("tristate", "Filter$TriState;"),
    ("group", "Filter$Group;"),
    ("sort", "Filter$Sort;"),
];
/// Bounds on what one list may describe, so a hostile source cannot make
/// the app build an unbounded sheet.
const MAX_FILTERS: usize = 3000;
const MAX_OPTIONS: usize = 1000;
const MAX_DEPTH: usize = 4;
const MAX_TEXT: usize = 500;

fn kind(vm: &mut Vm, value: JValue) -> Option<&'static str> {
    let JValue::Obj(id) = value else { return None };
    let class = vm.arena.objects.get(id as usize)?.class;
    for (name, suffix) in KINDS {
        let Ok(target) = vm.ensure_class_by_desc(&format!("{MODEL}{suffix}")) else {
            continue;
        };
        if vm.is_assignable(class, target).unwrap_or(false) {
            return Some(name);
        }
    }
    None
}

fn bounded(mut text: String, limit: usize) -> String {
    if let Some((cut, _)) = text.char_indices().nth(limit) {
        text.truncate(cut);
    }
    text
}

/// What Mihon shows for a select or sort option: the value's `toString()`.
fn label(vm: &mut Vm, value: JValue) -> String {
    if value.is_null() {
        return String::new();
    }
    let text = match vm.payload_of(value) {
        Some(Native::Str(text)) => text,
        _ => match vm.invoke_virtual(value, "toString", "()Ljava/lang/String;") {
            Ok(text) => match vm.payload_of(text) {
                Some(Native::Str(text)) => text,
                _ => String::new(),
            },
            Err(_) => String::new(),
        },
    };
    bounded(text, MAX_TEXT)
}

fn labels(vm: &mut Vm, options: &[JValue]) -> Vec<String> {
    options
        .iter()
        .take(MAX_OPTIONS)
        .map(|option| label(vm, *option))
        .collect()
}

fn items(vm: &Vm, list: JValue) -> Vec<JValue> {
    match vm.payload_of(list) {
        Some(Native::SFilterList(items)) | Some(Native::List(items)) => items,
        _ => Vec::new(),
    }
}

fn describe(vm: &mut Vm, value: JValue, depth: usize, budget: &mut usize) -> Option<Value> {
    if *budget == 0 {
        return None;
    }
    *budget -= 1;
    let Some(Native::SFilter {
        name,
        state,
        is_checked,
        children,
        options,
        text_value,
    }) = vm.payload_of(value)
    else {
        return Some(json!({"type":"unsupported","name":""}));
    };
    let name = bounded(name, MAX_TEXT);
    Some(match kind(vm, value) {
        Some("header") => json!({"type":"header","name":name}),
        Some("separator") => json!({"type":"separator","name":name}),
        Some("select") => {
            json!({"type":"select","name":name,"options":labels(vm,&options),"state":state})
        }
        Some("text") => json!({"type":"text","name":name,"state":bounded(text_value,MAX_TEXT)}),
        Some("checkbox") => json!({"type":"checkbox","name":name,"state":is_checked}),
        Some("tristate") => json!({"type":"tristate","name":name,"state":state}),
        Some("group") if depth < MAX_DEPTH => {
            let filters = children
                .iter()
                .filter_map(|child| describe(vm, *child, depth + 1, budget))
                .collect::<Vec<_>>();
            json!({"type":"group","name":name,"filters":filters})
        }
        Some("sort") => {
            let selection = children.first().copied().unwrap_or(JValue::Null);
            let state = match vm.payload_of(selection) {
                Some(Native::SortSelection { index, ascending }) => {
                    json!({"index":index,"ascending":ascending})
                }
                _ => Value::Null,
            };
            json!({"type":"sort","name":name,"options":labels(vm,&options),"state":state})
        }
        _ => json!({"type":"unsupported","name":name}),
    })
}

/// `{"filters":[...]}` for a `FilterList`.
pub(super) fn describe_list(vm: &mut Vm, list: JValue) -> Value {
    let mut budget = MAX_FILTERS;
    let filters = items(vm, list)
        .into_iter()
        .filter_map(|item| describe(vm, item, 0, &mut budget))
        .collect::<Vec<_>>();
    json!({ "filters": filters })
}

fn same(wanted: &Value, kind: &str, name: &str) -> bool {
    wanted["type"].as_str() == Some(kind) && wanted["name"].as_str() == Some(name)
}

/// The reader's choice for the filter at `index`: the one at the same
/// position when it matches, else the first unused one that does.
fn counterpart<'a>(
    wanted: &'a [Value],
    used: &mut [bool],
    index: usize,
    kind: &str,
    name: &str,
) -> Option<&'a Value> {
    let at = if wanted.get(index).is_some_and(|w| same(w, kind, name)) && !used[index] {
        Some(index)
    } else {
        (0..wanted.len()).find(|&i| !used[i] && same(&wanted[i], kind, name))
    }?;
    used[at] = true;
    wanted.get(at)
}

fn apply_children(vm: &mut Vm, children: &[JValue], wanted: &[Value], depth: usize) {
    let wanted = &wanted[..wanted.len().min(MAX_FILTERS)];
    let mut used = vec![false; wanted.len()];
    for (index, child) in children.iter().enumerate() {
        let Some(kind) = kind(vm, *child) else {
            continue;
        };
        let Some(Native::SFilter { name, .. }) = vm.payload_of(*child) else {
            continue;
        };
        if let Some(choice) = counterpart(wanted, &mut used, index, kind, &bounded(name, MAX_TEXT))
        {
            apply(vm, *child, kind, choice, depth);
        }
    }
}

fn select_index(options: &[String], choice: &Value) -> Option<i32> {
    let index = usize::try_from(choice["state"].as_i64()?).ok()?;
    match choice["value"].as_str() {
        // The option moved: follow its label, as long as it still exists.
        Some(label) if options.get(index).map(String::as_str) != Some(label) => {
            options.iter().position(|o| o == label)
        }
        _ => (index < options.len()).then_some(index),
    }
    .and_then(|i| i32::try_from(i).ok())
}

fn apply(vm: &mut Vm, value: JValue, kind: &str, choice: &Value, depth: usize) {
    let JValue::Obj(id) = value else { return };
    let Some(Native::SFilter {
        children, options, ..
    }) = vm.payload_of(value)
    else {
        return;
    };
    let mut selection = None;
    let mut new_index = None;
    match kind {
        "select" => {
            let options = labels(vm, &options);
            new_index = select_index(&options, choice);
        }
        "sort" => {
            let count = options.len().min(MAX_OPTIONS);
            selection = Some(match &choice["state"] {
                Value::Null => JValue::Null,
                state => {
                    let Some(index) = state["index"]
                        .as_i64()
                        .filter(|i| (0..count as i64).contains(i))
                    else {
                        return;
                    };
                    let ascending = state["ascending"].as_bool().unwrap_or(false);
                    match vm.alloc_native(
                        "Leu/kanade/tachiyomi/source/model/Filter$Sort$Selection;",
                        Native::SortSelection {
                            index: index as i32,
                            ascending,
                        },
                    ) {
                        Ok(selection) => selection,
                        Err(_) => return,
                    }
                }
            });
        }
        "group" if depth < MAX_DEPTH => {
            if let Some(wanted) = choice["filters"].as_array() {
                apply_children(vm, &children, wanted, depth + 1);
            }
            return;
        }
        _ => {}
    }
    let Some(Native::SFilter {
        state,
        is_checked,
        children,
        text_value,
        ..
    }) = vm.arena.objects[id as usize].native.as_mut()
    else {
        return;
    };
    match kind {
        "select" => {
            if let Some(index) = new_index {
                *state = index;
            }
        }
        "text" => {
            if let Some(text) = choice["state"].as_str() {
                *text_value = bounded(text.to_owned(), MAX_TEXT);
            }
        }
        "checkbox" => {
            if let Some(checked) = choice["state"].as_bool() {
                *is_checked = checked;
            }
        }
        "tristate" => {
            if let Some(value) = choice["state"].as_i64().filter(|v| (0..=2).contains(v)) {
                *state = value as i32;
            }
        }
        "sort" => {
            if let Some(selection) = selection {
                match children.first_mut() {
                    Some(slot) => *slot = selection,
                    None => children.push(selection),
                }
            }
        }
        _ => {}
    }
}

/// Applies the reader's choices (the `filters` array the app sends back)
/// to a freshly built `FilterList`.
pub(super) fn apply_list(vm: &mut Vm, list: JValue, wanted: &[Value]) {
    let children = items(vm, list);
    apply_children(vm, &children, wanted, 0);
}

/// Mihon's `TriState.isExcluded()` is `state == STATE_EXCLUDE` (2).
fn tristate_is_excluded(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    match vm.payload_of(args[0]) {
        Some(Native::SFilter { state, .. }) => Ok(JValue::Int(i32::from(state == 2))),
        _ => Ok(JValue::Int(0)),
    }
}

/// `Filter.Text.state = value`, which the base table lacks.
fn text_set_state(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let text = match vm.payload_of(args[1]) {
        Some(Native::Str(text)) => text,
        _ => String::new(),
    };
    if let JValue::Obj(id) = args[0] {
        if let Some(Native::SFilter { text_value, .. }) =
            vm.arena.objects[id as usize].native.as_mut()
        {
            *text_value = text;
        }
    }
    Ok(JValue::Null)
}

const SELECT: &str = "Leu/kanade/tachiyomi/source/model/Filter$Select;";
const SELECT_INITS: [&str; 3] = [
    "(Ljava/lang/String;[Ljava/lang/String;)V",
    "(Ljava/lang/String;[Ljava/lang/Object;I)V",
    "(Ljava/lang/String;[Ljava/lang/Object;IILkotlin/jvm/internal/DefaultConstructorMarker;)V",
];
const SELECT_VALUES: &str = "()[Ljava/lang/Object;";
/// The base table's own natives, which these wrap.
static BASE_INITS: [OnceLock<NativeFn>; 3] = [OnceLock::new(), OnceLock::new(), OnceLock::new()];
static BASE_VALUES: OnceLock<NativeFn> = OnceLock::new();

/// Where a select keeps the array it was built from: the slot after the
/// fields its class declares, which no dex code reads or writes. Keeping
/// it in a field also keeps the array, and so every option, alive across
/// collections.
fn values_slot(vm: &Vm, object: u32) -> usize {
    let class = vm.arena.objects[object as usize].class;
    vm.classes[class as usize].instance_fields.len()
}

/// `Filter.Select(name, values, state)` keeps `values` itself, so
/// `values` reads back with the type the source gave it. Kotlin sources
/// build it with `toTypedArray()` (an `Array<SortOption>`, say) and cast it
/// back on search, which fails on a plain `Object[]` copy.
fn select_init(vm: &mut Vm, args: &[JValue], index: usize) -> Result<JValue, NatErr> {
    let Some(base) = BASE_INITS[index].get().copied() else {
        return Err(NatErr::Fatal(JvmError::Resolution(
            "Filter.Select has no constructor".into(),
        )));
    };
    let result = base(vm, args)?;
    if let (JValue::Obj(this), Some(&JValue::Obj(values))) = (args[0], args.get(2)) {
        let is_array = matches!(
            vm.arena.objects.get(values as usize).map(|o| &o.native),
            Some(Some(Native::Array(ArrayData::Obj(_))))
        );
        if is_array {
            let slot = values_slot(vm, this);
            let fields = &mut vm.arena.objects[this as usize].fields;
            fields.resize(fields.len().max(slot + 1), JValue::Null);
            fields[slot] = JValue::Obj(values);
        }
    }
    Ok(result)
}
fn select_init_strings(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select_init(vm, args, 0)
}
fn select_init_values(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select_init(vm, args, 1)
}
fn select_init_default(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select_init(vm, args, 2)
}

/// `Filter.Select.values`: the array the source passed in, as Mihon does.
fn select_values(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    if let JValue::Obj(this) = args[0] {
        let slot = values_slot(vm, this);
        if let Some(&JValue::Obj(values)) = vm.arena.objects[this as usize].fields.get(slot) {
            if matches!(
                vm.arena.objects.get(values as usize).map(|o| &o.native),
                Some(Some(Native::Array(ArrayData::Obj(_))))
            ) {
                return Ok(JValue::Obj(values));
            }
        }
    }
    match BASE_VALUES.get().copied() {
        Some(base) => base(vm, args),
        None => Err(NatErr::Throw(vm.err_npe())),
    }
}

/// Puts `f` in place of an existing native, keeping the old one in `slot`.
fn wrap(
    vm: &mut Vm,
    (name, sig): (&'static str, &'static str),
    slot: &OnceLock<NativeFn>,
    f: NativeFn,
) -> Result<(), JvmError> {
    let key = (vm.intern(SELECT), vm.intern(name), vm.intern(sig));
    let Some(current) = vm.natives.get(&key).copied() else {
        return Ok(());
    };
    if current as usize != f as usize {
        let _ = slot.set(current);
    }
    if slot.get().is_none() {
        return Ok(());
    }
    vm.register_native(NativeEntry {
        class: SELECT,
        name,
        sig,
        instance: true,
        f,
    })
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let inits: [NativeFn; 3] = [select_init_strings, select_init_values, select_init_default];
    for (index, (sig, f)) in SELECT_INITS.into_iter().zip(inits).enumerate() {
        wrap(vm, ("<init>", sig), &BASE_INITS[index], f)?;
    }
    wrap(
        vm,
        ("getValues", SELECT_VALUES),
        &BASE_VALUES,
        select_values,
    )?;
    for (class, name, sig, f) in [
        (
            "Leu/kanade/tachiyomi/source/model/Filter$TriState;",
            "isExcluded",
            "()Z",
            tristate_is_excluded as dexvm::vm::NativeFn,
        ),
        (
            "Leu/kanade/tachiyomi/source/model/Filter$Text;",
            "setState",
            "(Ljava/lang/Object;)V",
            text_set_state,
        ),
    ] {
        vm.register_native(NativeEntry {
            class,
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

    fn native(vm: &mut Vm, name: &str, sig: &str) -> NativeFn {
        let key = (vm.intern(SELECT), vm.intern(name), vm.intern(sig));
        vm.natives[&key]
    }

    #[test]
    fn select_values_keep_the_array_type_the_source_gave() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        install(&mut vm).unwrap();
        let class = vm.ensure_class_by_desc(SELECT).unwrap();
        let first = vm.alloc_string("Popularity");
        let second = vm.alloc_string("Trending");
        let values = vm
            .alloc_native(
                "[Ljava/lang/CharSequence;",
                Native::Array(ArrayData::Obj(vec![first, second])),
            )
            .unwrap();
        let this = JValue::Obj(vm.alloc_instance(class).unwrap());
        let name = vm.alloc_string("Sort By");
        let init = native(&mut vm, "<init>", SELECT_INITS[1]);
        init(&mut vm, &[this, name, values, JValue::Int(1)]).unwrap();
        vm.gc(&[this.as_obj()]);
        let get = native(&mut vm, "getValues", SELECT_VALUES);
        assert_eq!(get(&mut vm, &[this]).unwrap(), values);
        let array_class = vm.arena.objects[values.as_obj() as usize].class;
        assert_eq!(
            vm.str_of(vm.classes[array_class as usize].descriptor),
            "[Ljava/lang/CharSequence;"
        );
        assert!(matches!(
            vm.payload_of(values),
            Some(Native::Array(ArrayData::Obj(items))) if items == [first, second]
        ));
        assert!(matches!(
            vm.payload_of(this),
            Some(Native::SFilter { options, state: 1, .. }) if options == [first, second]
        ));
        // A select built without an array still reads back as Object[].
        let empty = JValue::Obj(vm.alloc_instance(class).unwrap());
        init(&mut vm, &[empty, name, JValue::Null, JValue::Int(0)]).unwrap();
        let fallback = get(&mut vm, &[empty]).unwrap();
        let fallback_class = vm.arena.objects[fallback.as_obj() as usize].class;
        assert_eq!(
            vm.str_of(vm.classes[fallback_class as usize].descriptor),
            "[Ljava/lang/Object;"
        );
    }

    #[test]
    fn choices_follow_kind_and_name_not_just_position() {
        let wanted = vec![
            json!({"type":"select","name":"Sort","state":2}),
            json!({"type":"checkbox","name":"Completed","state":true}),
        ];
        let mut used = vec![false; 2];
        // A header the source added in front shifts every position by one.
        assert!(counterpart(&wanted, &mut used, 0, "header", "Note").is_none());
        let choice = counterpart(&wanted, &mut used, 1, "select", "Sort").unwrap();
        assert_eq!(choice["state"], 2);
        let choice = counterpart(&wanted, &mut used, 2, "checkbox", "Completed").unwrap();
        assert_eq!(choice["state"], true);
        // Each choice applies once.
        assert!(counterpart(&wanted, &mut used, 3, "select", "Sort").is_none());
    }

    #[test]
    fn select_choices_follow_their_label_when_options_move() {
        let options = ["All", "Ongoing", "Completed"].map(String::from);
        assert_eq!(
            select_index(&options, &json!({"state":1,"value":"Ongoing"})),
            Some(1)
        );
        assert_eq!(
            select_index(&options, &json!({"state":1,"value":"Completed"})),
            Some(2)
        );
        assert_eq!(
            select_index(&options, &json!({"state":1,"value":"Hiatus"})),
            None
        );
        assert_eq!(select_index(&options, &json!({"state":7})), None);
        assert_eq!(select_index(&options, &json!({"state":2})), Some(2));
    }
}
