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
use dexvm::vm::object::Native;
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;
use serde_json::{json, Value};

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

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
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
