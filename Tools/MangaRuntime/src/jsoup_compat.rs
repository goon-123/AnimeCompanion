//! Jsoup selectors and raw data contracts used by HTML source extensions.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{JsoupDocRef, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use dom_query::{NodeData, NodeId, NodeRef};
use fancy_regex::{Regex, RegexBuilder};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::OnceLock;

static ORIGINALS: OnceLock<[NativeFn; 8]> = OnceLock::new();
static NEXT_MARKER: AtomicU64 = AtomicU64::new(0);
/// Bytes of element text one text selector may read. A response is at most
/// 16 MB; whole-text tests read nested elements' text again.
const TEXT_LIMIT: usize = 32_000_000;

fn document_select(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select(vm, args, 0)
}
fn element_select(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select(vm, args, 1)
}
fn elements_select(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select(vm, args, 2)
}
fn element_first(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select(vm, args, 3)
}
fn elements_first(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select(vm, args, 4)
}
fn element_closest(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select(vm, args, 5)
}
fn elements_not(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select(vm, args, 6)
}
fn element_is(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    select(vm, args, 7)
}

static ENTRIES: &[NativeEntry] = &[
    NativeEntry {
        class: "Lorg/jsoup/nodes/Document;",
        name: "select",
        sig: "(Ljava/lang/String;)Lorg/jsoup/select/Elements;",
        instance: true,
        f: document_select,
    },
    NativeEntry {
        class: "Lorg/jsoup/nodes/Element;",
        name: "select",
        sig: "(Ljava/lang/String;)Lorg/jsoup/select/Elements;",
        instance: true,
        f: element_select,
    },
    NativeEntry {
        class: "Lorg/jsoup/select/Elements;",
        name: "select",
        sig: "(Ljava/lang/String;)Lorg/jsoup/select/Elements;",
        instance: true,
        f: elements_select,
    },
    NativeEntry {
        class: "Lorg/jsoup/nodes/Element;",
        name: "selectFirst",
        sig: "(Ljava/lang/String;)Lorg/jsoup/nodes/Element;",
        instance: true,
        f: element_first,
    },
    NativeEntry {
        class: "Lorg/jsoup/select/Elements;",
        name: "selectFirst",
        sig: "(Ljava/lang/String;)Lorg/jsoup/nodes/Element;",
        instance: true,
        f: elements_first,
    },
    NativeEntry {
        class: "Lorg/jsoup/nodes/Element;",
        name: "closest",
        sig: "(Ljava/lang/String;)Lorg/jsoup/nodes/Element;",
        instance: true,
        f: element_closest,
    },
    NativeEntry {
        class: "Lorg/jsoup/select/Elements;",
        name: "not",
        sig: "(Ljava/lang/String;)Lorg/jsoup/select/Elements;",
        instance: true,
        f: elements_not,
    },
    NativeEntry {
        class: "Lorg/jsoup/nodes/Element;",
        name: "is",
        sig: "(Ljava/lang/String;)Z",
        instance: true,
        f: element_is,
    },
];

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // In jsoup an Element (and so a Document) is a Node. Extensions pass
    // elements to helpers declared on Node, such as Keiyoushi's
    // MarkdownDescription, which check-cast them. Node's natives already
    // accept element payloads.
    let node = vm.ensure_class_by_desc("Lorg/jsoup/nodes/Node;")?;
    let element = vm.ensure_class_by_desc("Lorg/jsoup/nodes/Element;")?;
    vm.classes[element as usize].superclass = Some(node);
    for (class, name, sig, f) in [
        (
            "Lorg/jsoup/nodes/Element;",
            "childNodes",
            "()Ljava/util/List;",
            child_nodes as NativeFn,
        ),
        (
            "Lorg/jsoup/nodes/Element;",
            "childrenSize",
            "()I",
            children_size,
        ),
        (
            "Lorg/jsoup/nodes/Element;",
            "insertChildren",
            "(ILjava/util/Collection;)Lorg/jsoup/nodes/Element;",
            insert_children,
        ),
        (
            "Lorg/jsoup/nodes/Element;",
            "before",
            "(Lorg/jsoup/nodes/Node;)Lorg/jsoup/nodes/Element;",
            insert_sibling_before,
        ),
        (
            "Lorg/jsoup/nodes/Element;",
            "after",
            "(Lorg/jsoup/nodes/Node;)Lorg/jsoup/nodes/Element;",
            insert_sibling_after,
        ),
        (
            "Lorg/jsoup/nodes/Node;",
            "before",
            "(Lorg/jsoup/nodes/Node;)Lorg/jsoup/nodes/Node;",
            insert_sibling_before,
        ),
        (
            "Lorg/jsoup/nodes/Node;",
            "after",
            "(Lorg/jsoup/nodes/Node;)Lorg/jsoup/nodes/Node;",
            insert_sibling_after,
        ),
        (
            "Lorg/jsoup/nodes/Element;",
            "ownText",
            "()Ljava/lang/String;",
            element_own_text,
        ),
        (
            "Lorg/jsoup/nodes/TextNode;",
            "text",
            "()Ljava/lang/String;",
            text_node_value,
        ),
        (
            "Lorg/jsoup/nodes/TextNode;",
            "getWholeText",
            "()Ljava/lang/String;",
            text_node_value,
        ),
        (
            "Lorg/jsoup/nodes/Comment;",
            "getData",
            "()Ljava/lang/String;",
            comment_data,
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
    for class in ["Lorg/jsoup/nodes/TextNode;", "Lorg/jsoup/nodes/Comment;"] {
        let id = vm.ensure_class_by_desc(class)?;
        vm.classes[id as usize].superclass = Some(node);
    }
    vm.register_native(NativeEntry {
        class: "Lorg/jsoup/nodes/Element;",
        name: "textNodes",
        sig: "()Ljava/util/List;",
        instance: true,
        f: text_nodes,
    })?;
    for (name, f) in [
        ("nextElementSibling", node_next_element_sibling as NativeFn),
        ("previousElementSibling", node_previous_element_sibling),
    ] {
        vm.register_native(NativeEntry {
            class: "Lorg/jsoup/nodes/Node;",
            name,
            sig: "()Lorg/jsoup/nodes/Element;",
            instance: true,
            f,
        })?;
    }
    vm.register_native(NativeEntry {
        class: "Lorg/jsoup/nodes/Node;",
        name: "siblingIndex",
        sig: "()I",
        instance: true,
        f: sibling_index,
    })?;
    vm.register_native(NativeEntry {
        class: "Lorg/jsoup/nodes/Element;",
        name: "isBlock",
        sig: "()Z",
        instance: true,
        f: element_is_block,
    })?;
    for class in [
        "Lorg/jsoup/select/Evaluator$Class;",
        "Lorg/jsoup/select/Evaluator$Id;",
        "Lorg/jsoup/select/Evaluator$Tag;",
    ] {
        vm.register_native(NativeEntry {
            class,
            name: "<init>",
            sig: "(Ljava/lang/String;)V",
            instance: true,
            f: evaluator_init,
        })?;
    }
    vm.register_native(NativeEntry {
        class: "Lorg/jsoup/nodes/Element;",
        name: "toString",
        sig: "()Ljava/lang/String;",
        instance: true,
        f: outer_string,
    })?;
    if ORIGINALS.get().is_none() {
        let mut originals: Vec<NativeFn> = Vec::new();
        for entry in ENTRIES {
            let key = (
                vm.intern(entry.class),
                vm.intern(entry.name),
                vm.intern(entry.sig),
            );
            originals.push(
                *vm.natives
                    .get(&key)
                    .ok_or_else(|| JvmError::Resolution("Missing Jsoup host selector".into()))?,
            );
        }
        let _ = ORIGINALS.set(
            originals
                .try_into()
                .map_err(|_| JvmError::Resolution("Invalid Jsoup host table".into()))?,
        );
    }
    for entry in ENTRIES {
        vm.register_native(*entry)?;
    }
    vm.register_native(NativeEntry {
        class: "Lorg/jsoup/nodes/Element;",
        name: "data",
        sig: "()Ljava/lang/String;",
        instance: true,
        f: element_data,
    })?;
    Ok(())
}
fn css_identifier(text: &str) -> String {
    use std::fmt::Write;
    let mut escaped = String::new();
    for (index, c) in text.chars().enumerate() {
        if c == '\0' {
            escaped.push('\u{fffd}');
        } else if c.is_control()
            || (c.is_ascii_digit() && (index == 0 || (index == 1 && text.starts_with('-'))))
        {
            write!(escaped, "\\{:x} ", c as u32).unwrap();
        } else if c.is_ascii_alphanumeric()
            || c == '_'
            || (c == '-' && text != "-")
            || !c.is_ascii()
        {
            escaped.push(c);
        } else {
            escaped.push('\\');
            escaped.push(c);
        }
    }
    escaped
}
fn evaluator_init(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let text = vm
        .str_of_jvalue(args[1])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    if text.len() > 4096 || vm.budget <= text.len() as i64 {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= text.len() as i64;
    let class = vm.arena.objects[args[0].as_obj() as usize].class;
    let descriptor = vm.str_of(vm.classes[class as usize].descriptor);
    // The pinned evaluator consumer tests suffixes without the final ';',
    // treating raw class/ID values as tag selectors. Store literal canonical
    // selectors, shared by select, selectFirst and Collector.findFirst.
    let selector = match descriptor {
        "Lorg/jsoup/select/Evaluator$Class;" if text.is_empty() => ":not(*)".into(),
        "Lorg/jsoup/select/Evaluator$Id;" if text.is_empty() => ":not([id]),[id=\"\"]".into(),
        "Lorg/jsoup/select/Evaluator$Class;" => format!(".{}", css_identifier(&text)),
        "Lorg/jsoup/select/Evaluator$Id;" => format!("#{}", css_identifier(&text)),
        _ if text.is_empty() => ":not(*)".into(),
        _ => css_identifier(&text.to_ascii_lowercase()),
    };
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::Str(selector));
    Ok(JValue::Null)
}
fn outer_string(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    vm.invoke_virtual(args[0], "outerHtml", "()Ljava/lang/String;")
        .map_err(|e| match e {
            JvmError::Uncaught(o) => NatErr::Throw(o),
            other => NatErr::Fatal(other),
        })
}

enum Test {
    Attribute { attribute: String, pattern: Regex },
    Data(String),
    Text { scope: Scope, test: TextTest },
}
struct Predicate {
    test: Test,
    marker: String,
}

/// Which of an element's texts a jsoup text selector reads: `text()`,
/// `ownText()`, `wholeText()` or `wholeOwnText()`.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Scope {
    All,
    Own,
    Whole,
    WholeOwn,
}
enum TextTest {
    /// `:containsOwn`: lower-cased text holds the lower-cased, whitespace
    /// collapsed argument.
    Contains(String),
    /// `:containsWholeText`, `:containsWholeOwnText`: the text as written.
    ContainsExact(String),
    /// `:matches` and its own and whole forms: the pattern is found anywhere.
    Regex(Regex),
}

/// jsoup selectors that test text, which dom_query lacks. `:contains` itself
/// is left to dom_query. A selector that dom_query cannot parse selects
/// nothing, so before these were added `div:matchesOwn(^\d+ pages$)` found no
/// element at all.
const TEXT_PSEUDOS: &[(&str, Scope, bool)] = &[
    (":containsWholeOwnText(", Scope::WholeOwn, false),
    (":containsWholeText(", Scope::Whole, false),
    (":containsOwn(", Scope::Own, false),
    (":matchesWholeOwnText(", Scope::WholeOwn, true),
    (":matchesWholeText(", Scope::Whole, true),
    (":matchesOwn(", Scope::Own, true),
    (":matches(", Scope::All, true),
];
/// jsoup's sibling index tests, written as the CSS `:nth-child` they mean.
const INDEX_PSEUDOS: &[&str] = &[":eq(", ":lt(", ":gt("];

fn needs_rewrite(selector: &str) -> bool {
    selector.contains("~=")
        || selector.contains(":containsData(")
        || TEXT_PSEUDOS
            .iter()
            .any(|(name, ..)| selector.contains(name))
        || INDEX_PSEUDOS.iter().any(|name| selector.contains(name))
}

fn starts_at(chars: &[char], i: usize, name: &str) -> bool {
    (i..)
        .zip(name.chars())
        .all(|(j, c)| chars.get(j) == Some(&c))
}

/// jsoup's `chompBalanced`: the argument up to the matching `)`, with quotes
/// and backslash escapes kept as written, and the index after the `)`.
fn balanced_argument(chars: &[char], mut i: usize) -> Option<(String, usize)> {
    let mut depth = 1;
    let mut quote = None;
    let mut argument = String::new();
    while i < chars.len() {
        let c = chars[i];
        i += 1;
        if c == '\\' && i < chars.len() {
            argument.push(c);
            argument.push(chars[i]);
            i += 1;
            continue;
        }
        if let Some(q) = quote {
            if c == q {
                quote = None;
            }
        } else if c == '\'' || c == '"' {
            quote = Some(c);
        } else if c == '(' {
            depth += 1;
        } else if c == ')' {
            depth -= 1;
            if depth == 0 {
                return Some((argument, i));
            }
        }
        argument.push(c);
    }
    None
}

/// jsoup's `TokenQueue.unescape`, then one pair of surrounding quotes off,
/// as the interpreter already does for `:contains`.
fn text_argument(argument: &str) -> String {
    let mut text = String::new();
    let mut chars = argument.chars();
    while let Some(c) = chars.next() {
        if c == '\\' {
            if let Some(next) = chars.next() {
                text.push(next);
            }
        } else {
            text.push(c);
        }
    }
    let trimmed = text.trim();
    for q in ['"', '\''] {
        if trimmed.len() >= 2 && trimmed.starts_with(q) && trimmed.ends_with(q) {
            return trimmed[1..trimmed.len() - 1].to_string();
        }
    }
    text
}

fn is_tag(node: &NodeRef, tag: &str) -> bool {
    node.node_name()
        .is_some_and(|name| name.eq_ignore_ascii_case(tag))
}
fn is_block(node: &NodeRef) -> bool {
    node.node_name()
        .is_some_and(|name| BLOCK_TAGS.contains(&name.to_lowercase().as_str()))
}
/// jsoup keeps whitespace as written inside these, up to five levels down.
fn preserves_whitespace(node: NodeRef) -> bool {
    let mut current = Some(node);
    for _ in 0..6 {
        let Some(element) = current else {
            return false;
        };
        if ["pre", "textarea", "plaintext", "title"]
            .iter()
            .any(|tag| is_tag(&element, tag))
        {
            return true;
        }
        current = element.parent();
    }
    false
}
/// jsoup's `appendNormalisedWhitespace`: runs of whitespace (no-break space
/// included) become one space, none after a space already written, and
/// zero-width spaces and soft hyphens are dropped.
fn push_normalised(out: &mut String, text: &str) {
    let mut last_white = out.ends_with(' ');
    for c in text.chars() {
        if matches!(c, ' ' | '\t' | '\n' | '\u{c}' | '\r' | '\u{a0}') {
            if !last_white {
                out.push(' ');
                last_white = true;
            }
        } else if !matches!(c, '\u{200b}' | '\u{ad}') {
            out.push(c);
            last_white = false;
        }
    }
}
/// Java's `String.trim`: everything up to and including U+0020.
fn java_trim(text: &str) -> &str {
    text.trim_matches(|c: char| c <= ' ')
}
fn is_raw_text(node: &NodeRef) -> bool {
    node.parent()
        .is_some_and(|parent| is_tag(&parent, "script") || is_tag(&parent, "style"))
}

/// jsoup's `Element.ownText()`: the element's own text nodes with
/// whitespace collapsed, a space for each `<br>`, trimmed.
fn own_text(node: NodeRef) -> String {
    let preserve = preserves_whitespace(node);
    let mut out = String::new();
    for child in node.children() {
        if child.is_text() {
            if is_raw_text(&child) {
                continue;
            }
            if preserve {
                out.push_str(&child.text());
            } else {
                push_normalised(&mut out, &child.text());
            }
        } else if is_tag(&child, "br") && !out.ends_with(' ') {
            out.push(' ');
        }
    }
    java_trim(&out).to_string()
}

/// The text a jsoup text selector reads, and the nodes visited for it.
/// `None` when it would pass `cap` bytes.
fn scoped_text(node: NodeRef, scope: Scope, cap: usize) -> Option<(String, usize)> {
    match scope {
        Scope::Own => Some((own_text(node), node.children().len() + 1)),
        Scope::WholeOwn => {
            let mut out = String::new();
            let children = node.children();
            for child in &children {
                if child.is_text() {
                    if !is_raw_text(child) {
                        out.push_str(&child.text());
                    }
                } else if is_tag(child, "br") {
                    out.push('\n');
                }
            }
            Some((out, children.len() + 1))
        }
        Scope::All | Scope::Whole => {
            let whole = scope == Scope::Whole;
            let mut out = String::new();
            let mut visited = 0usize;
            let mut stack = vec![(node, false)];
            while let Some((current, leaving)) = stack.pop() {
                visited += 1;
                if leaving {
                    // jsoup's TextAccumulator.tail: a block followed by text.
                    if is_block(&current)
                        && current.next_sibling().is_some_and(|next| next.is_text())
                        && !out.ends_with(' ')
                    {
                        out.push(' ');
                    }
                    continue;
                }
                if current.is_text() {
                    if is_raw_text(&current) {
                        continue;
                    }
                    let preserve = current.parent().is_some_and(preserves_whitespace);
                    if whole || preserve {
                        out.push_str(&current.text());
                    } else {
                        push_normalised(&mut out, &current.text());
                    }
                    if out.len() > cap {
                        return None;
                    }
                    continue;
                }
                if !current.is_element() {
                    continue;
                }
                if whole {
                    if is_tag(&current, "br") {
                        out.push('\n');
                    }
                } else {
                    if !out.is_empty()
                        && (is_block(&current) || is_tag(&current, "br"))
                        && !out.ends_with(' ')
                    {
                        out.push(' ');
                    }
                    stack.push((current, true));
                }
                for child in current.children().into_iter().rev() {
                    stack.push((child, false));
                }
            }
            if whole {
                Some((out, visited))
            } else {
                Some((java_trim(&out).to_string(), visited))
            }
        }
    }
}

fn element_own_text(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let (doc, id) = node_handle(vm, args[0])?;
    let text = own_text(NodeRef::new(id, &doc.doc.tree));
    Ok(vm.alloc_string(&text))
}

// dom_query represents script/style data as text nodes. Ordinary visible text
// must not participate in Jsoup data(), while comments do. Keep traversal
// iterative and charge both visited nodes and copied bytes against VM limits.
fn raw_data(vm: &mut Vm, node: NodeRef, inspected: &mut usize) -> Result<String, NatErr> {
    let mut result = String::new();
    for child in std::iter::once(node).chain(node.descendants_it()) {
        consume_budget(vm, 1)?;
        let raw_text = child
            .parent()
            .and_then(|parent| parent.node_name())
            .is_some_and(|name| {
                name.eq_ignore_ascii_case("script") || name.eq_ignore_ascii_case("style")
            });
        let data = child
            .query(|item| match &item.data {
                NodeData::Comment { contents } => Some(contents.to_string()),
                NodeData::Text { contents } if raw_text => Some(contents.to_string()),
                _ => None,
            })
            .flatten();
        if let Some(data) = data {
            *inspected += data.len();
            // A response is at most 16 MB; one inline script (a site's whole
            // gallery state) may be most of it. Copying is charged per 8 bytes.
            if *inspected > 16_000_000 {
                return Err(invalid(vm, "Jsoup data exceeds text limit"));
            }
            consume_budget(vm, data.len() / 8 + 1)?;
            result.push_str(&data);
        }
    }
    Ok(result)
}
fn node_handle(vm: &mut Vm, receiver: JValue) -> Result<(JsoupDocRef, NodeId), NatErr> {
    match vm.payload_of(receiver) {
        Some(Native::JsoupDoc(doc)) => {
            let id = doc.doc.root().id;
            Ok((doc, id))
        }
        Some(Native::JsoupElement { doc, id }) => Ok((doc, id)),
        _ => Err(invalid(vm, "Invalid Jsoup node receiver")),
    }
}

fn children_size(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let (doc, id) = node_handle(vm, args[0])?;
    let mut count = 0;
    for child in NodeRef::new(id, &doc.doc.tree).children_it(false) {
        consume_budget(vm, 1)?;
        count += i32::from(child.is_element());
    }
    Ok(JValue::Int(count))
}

// Keep a reference to the original DOM node for every child. A string copy
// of a text node cannot be detached and moved by insertChildren.
fn child_nodes(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let (doc, id) = node_handle(vm, args[0])?;
    let mut children = Vec::new();
    for child in NodeRef::new(id, &doc.doc.tree).children_it(false) {
        consume_budget(vm, 1)?;
        let class = if child.is_element() {
            "Lorg/jsoup/nodes/Element;"
        } else if child.is_text() {
            "Lorg/jsoup/nodes/TextNode;"
        } else if child.is_comment() {
            "Lorg/jsoup/nodes/Comment;"
        } else {
            "Lorg/jsoup/nodes/Node;"
        };
        children.push(
            vm.alloc_native(
                class,
                Native::JsoupElement {
                    doc: doc.clone(),
                    id: child.id,
                },
            )
            .map_err(NatErr::Fatal)?,
        );
    }
    vm.alloc_native("Ljava/util/ArrayList;", Native::List(children))
        .map_err(NatErr::Fatal)
}

fn comment_data(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let Some(Native::JsoupElement { doc, id }) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let text = NodeRef::new(id, &doc.doc.tree)
        .query(|node| match &node.data {
            NodeData::Comment { contents } => Some(contents.to_string()),
            _ => None,
        })
        .flatten()
        .ok_or_else(|| invalid(vm, "Invalid Jsoup comment"))?;
    Ok(vm.alloc_string(&text))
}

fn text_node_value(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let text = match vm.payload_of(args[0]) {
        Some(Native::JsoupElement { doc, id }) => {
            NodeRef::new(id, &doc.doc.tree).text().to_string()
        }
        Some(Native::Str(text)) => text,
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    Ok(vm.alloc_string(&text))
}

fn insert_children(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use std::collections::HashSet;
    let (doc, id) = node_handle(vm, args[0])?;
    let items = match vm.payload_of(args[2]) {
        Some(Native::List(items) | Native::Set(items)) => items,
        _ => return Err(invalid(vm, "Unsupported Jsoup node collection")),
    };
    let parent = NodeRef::new(id, &doc.doc.tree);
    let mut existing = Vec::new();
    for child in parent.children_it(false) {
        consume_budget(vm, 1)?;
        existing.push(child.id);
    }
    let mut index = i64::from(args[1].as_int());
    if index < 0 {
        index += existing.len() as i64 + 1;
    }
    if !(0..=existing.len() as i64).contains(&index) {
        return Err(invalid(vm, "Child insertion index out of bounds"));
    }
    let mut ancestors = HashSet::from([id]);
    for ancestor in parent.ancestors_it(None) {
        consume_budget(vm, 1)?;
        ancestors.insert(ancestor.id);
    }
    let mut ordered = Vec::new();
    let mut moving = HashSet::new();
    for item in items {
        consume_budget(vm, 1)?;
        let child = match vm.payload_of(item) {
            Some(Native::JsoupElement { doc: owner, id })
                if std::rc::Rc::ptr_eq(&doc.doc, &owner.doc) =>
            {
                id
            }
            _ => {
                return Err(NatErr::Fatal(JvmError::Resolution(
                    "unsupported Jsoup insertion from another document".into(),
                )))
            }
        };
        if ancestors.contains(&child) || !moving.insert(child) {
            return Err(invalid(vm, "Invalid child insertion"));
        }
        ordered.push(child);
    }
    let anchor = existing[index as usize..]
        .iter()
        .find(|id| !moving.contains(*id))
        .map(|id| NodeRef::new(*id, &doc.doc.tree));
    for child in ordered {
        if let Some(anchor) = anchor {
            anchor.insert_before(&child);
        } else {
            parent.append_child(&child);
        }
    }
    Ok(args[0])
}

/// `node.before(other)` / `node.after(other)`: moves `other` (a node of the
/// same document, often one of a child list being unwrapped) next to `node`.
fn insert_sibling(vm: &mut Vm, args: &[JValue], after: bool) -> Result<JValue, NatErr> {
    let (doc, id) = node_handle(vm, args[0])?;
    let child = match vm.payload_of(args[1]) {
        Some(Native::JsoupElement { doc: owner, id })
            if std::rc::Rc::ptr_eq(&doc.doc, &owner.doc) =>
        {
            id
        }
        Some(Native::JsoupElement { .. } | Native::JsoupDoc(_)) => {
            return Err(NatErr::Fatal(JvmError::Resolution(
                "unsupported Jsoup insertion from another document".into(),
            )))
        }
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    let node = NodeRef::new(id, &doc.doc.tree);
    if node.parent().is_none() {
        return Err(invalid(vm, "Object must not be null"));
    }
    if child == id {
        return Ok(args[0]);
    }
    for ancestor in node.ancestors_it(None) {
        consume_budget(vm, 1)?;
        if ancestor.id == child {
            return Err(invalid(vm, "Invalid sibling insertion"));
        }
    }
    if after {
        node.insert_after(&child);
    } else {
        node.insert_before(&child);
    }
    Ok(args[0])
}
fn insert_sibling_before(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    insert_sibling(vm, args, false)
}
fn insert_sibling_after(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    insert_sibling(vm, args, true)
}

/// `Element.textNodes()` as handles on the document's own text nodes, like
/// `childNodes()`, so a text node can find the elements beside it.
fn text_nodes(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let (doc, id) = node_handle(vm, args[0])?;
    let mut texts = Vec::new();
    for child in NodeRef::new(id, &doc.doc.tree).children_it(false) {
        consume_budget(vm, 1)?;
        if child.is_text() {
            let id = child.id;
            let doc = doc.clone();
            texts.push(
                vm.alloc_native(
                    "Lorg/jsoup/nodes/TextNode;",
                    Native::JsoupElement { doc, id },
                )
                .map_err(NatErr::Fatal)?,
            );
        }
    }
    vm.alloc_native("Ljava/util/ArrayList;", Native::List(texts))
        .map_err(NatErr::Fatal)
}

/// jsoup 1.19+ `Node.nextElementSibling`/`previousElementSibling`: the
/// nearest element beside any node, text nodes included (Manga Drama).
fn element_beside(vm: &mut Vm, receiver: JValue, forward: bool) -> Result<JValue, NatErr> {
    let (doc, id) = node_handle(vm, receiver)?;
    let mut node = NodeRef::new(id, &doc.doc.tree);
    loop {
        consume_budget(vm, 1)?;
        let Some(next) = (if forward {
            node.next_sibling()
        } else {
            node.prev_sibling()
        }) else {
            return Ok(JValue::Null);
        };
        if next.is_element() {
            let id = next.id;
            return vm
                .alloc_native(
                    "Lorg/jsoup/nodes/Element;",
                    Native::JsoupElement { doc, id },
                )
                .map_err(NatErr::Fatal);
        }
        node = next;
    }
}
fn node_next_element_sibling(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    element_beside(vm, args[0], true)
}
fn node_previous_element_sibling(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    element_beside(vm, args[0], false)
}

fn sibling_index(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let (doc, id) = node_handle(vm, args[0])?;
    let mut node = NodeRef::new(id, &doc.doc.tree);
    let mut index = 0;
    while let Some(previous) = node.prev_sibling() {
        consume_budget(vm, 1)?;
        index += 1;
        node = previous;
    }
    Ok(JValue::Int(index))
}

fn element_data(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let (doc, id) = node_handle(vm, args[0])?;
    let data = raw_data(vm, NodeRef::new(id, &doc.doc.tree), &mut 0)?;
    Ok(vm.alloc_string(&data))
}

/// jsoup's block-level tags (`Tag.blockTags`); other and unknown tags are inline.
const BLOCK_TAGS: &[&str] = &[
    "html",
    "head",
    "body",
    "frameset",
    "script",
    "noscript",
    "style",
    "meta",
    "link",
    "title",
    "frame",
    "noframes",
    "section",
    "nav",
    "aside",
    "hgroup",
    "header",
    "footer",
    "p",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "ul",
    "ol",
    "pre",
    "div",
    "blockquote",
    "hr",
    "address",
    "figure",
    "figcaption",
    "form",
    "fieldset",
    "ins",
    "del",
    "dl",
    "dt",
    "dd",
    "li",
    "table",
    "caption",
    "thead",
    "tfoot",
    "tbody",
    "colgroup",
    "col",
    "tr",
    "th",
    "td",
    "video",
    "audio",
    "canvas",
    "details",
    "menu",
    "plaintext",
    "template",
    "article",
    "main",
    "svg",
    "math",
    "center",
    "dir",
    "applet",
    "marquee",
    "listing",
];

fn element_is_block(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let block = match vm.payload_of(args[0]) {
        Some(Native::JsoupDoc(_)) => true,
        Some(Native::JsoupElement { doc, id }) => {
            let name = NodeRef::new(id, &doc.doc.tree)
                .node_name()
                .unwrap_or_default()
                .to_lowercase();
            BLOCK_TAGS.contains(&name.as_str())
        }
        _ => return Err(invalid(vm, "Invalid Jsoup element receiver")),
    };
    Ok(JValue::Int(i32::from(block)))
}

fn invalid(vm: &mut Vm, reason: &str) -> NatErr {
    NatErr::Throw(vm.throwable_of("Ljava/lang/IllegalArgumentException;", reason))
}

fn consume_budget(vm: &mut Vm, amount: usize) -> Result<(), NatErr> {
    vm.budget -= amount as i64;
    if vm.budget < 0 {
        Err(NatErr::Fatal(JvmError::BudgetExceeded))
    } else {
        Ok(())
    }
}

// Only trusted native selector code runs while the markers exist. Drop removes
// them even on an error/panic, before the original DOM/element IDs reach DEX.
struct Markers {
    doc: JsoupDocRef,
    changed: Vec<(NodeId, String)>,
}
impl Drop for Markers {
    fn drop(&mut self) {
        for (id, name) in &self.changed {
            NodeRef::new(*id, &self.doc.doc.tree).remove_attr(name);
        }
    }
}

/// `element.select("> span")`: a leading combinator starts at the element
/// itself, which the pinned selector engine doesn't know and answers with
/// nothing. The receiver is marked while the rest of the selector runs.
fn select_from(
    vm: &mut Vm,
    args: &[JValue],
    entry: usize,
    selector: &str,
) -> Option<Result<JValue, NatErr>> {
    let marker = format!(
        "data-animecompanion-root-{}",
        NEXT_MARKER.fetch_add(1, Ordering::Relaxed)
    );
    let anchored = anchor_leading_combinators(selector, &marker)?;
    let (doc, roots) = match vm.payload_of(args[0])? {
        Native::JsoupElement { doc, id } => (doc, vec![id]),
        Native::JsoupElements { doc, ids } => (doc, ids),
        _ => return None,
    };
    let mut markers = Markers {
        doc,
        changed: Vec::new(),
    };
    for id in roots {
        NodeRef::new(id, &markers.doc.doc.tree).set_attr(&marker, "");
        markers.changed.push((id, marker.clone()));
    }
    let anchored = vm.alloc_string(&anchored);
    let result = select(vm, &[args[0], anchored], entry);
    drop(markers);
    Some(result)
}
/// Puts `[marker]` before every top-level group that starts with a
/// combinator; none when no group does.
fn anchor_leading_combinators(selector: &str, marker: &str) -> Option<String> {
    let mut anchored = String::with_capacity(selector.len() + marker.len() + 4);
    let (mut depth, mut quote, mut start, mut found) = (0i32, None, true, false);
    let mut characters = selector.chars();
    while let Some(c) = characters.next() {
        if start && !c.is_whitespace() {
            start = false;
            if matches!(c, '>' | '+' | '~') {
                anchored.push_str(&format!("[{marker}] "));
                found = true;
            }
        }
        anchored.push(c);
        match (c, quote) {
            ('\\', _) => anchored.extend(characters.next()),
            (_, Some(open)) => {
                if c == open {
                    quote = None;
                }
            }
            ('"' | '\'', None) => quote = Some(c),
            ('(' | '[', None) => depth += 1,
            (')' | ']', None) => depth -= 1,
            (',', None) if depth == 0 => start = true,
            _ => {}
        }
    }
    found.then_some(anchored)
}
fn select(vm: &mut Vm, args: &[JValue], entry: usize) -> Result<JValue, NatErr> {
    let original = ORIGINALS.get().ok_or_else(|| {
        NatErr::Fatal(JvmError::Resolution(
            "Missing Jsoup compatibility table".into(),
        ))
    })?[entry];
    let selector = vm
        .str_of_jvalue(args[1])
        .ok_or_else(|| invalid(vm, "Invalid Jsoup selector"))?;
    if (1..=4).contains(&entry) {
        if let Some(result) = select_from(vm, args, entry, &selector) {
            return result;
        }
    }
    if !needs_rewrite(&selector) {
        return original(vm, args);
    }
    if selector.len() > 16_384 {
        return Err(invalid(vm, "Jsoup selector exceeds size limit"));
    }
    let (rewritten, predicates) = rewrite(&selector).map_err(|e| invalid(vm, &e))?;
    if predicates.is_empty() {
        if rewritten == selector {
            return original(vm, args);
        }
        let rewritten = vm.alloc_string(&rewritten);
        return original(vm, &[args[0], rewritten]);
    }
    let doc = match vm.payload_of(args[0]) {
        Some(Native::JsoupDoc(doc))
        | Some(Native::JsoupElement { doc, .. })
        | Some(Native::JsoupElements { doc, .. }) => doc,
        _ => return Err(invalid(vm, "Invalid Jsoup selector receiver")),
    };
    let mut markers = Markers {
        doc,
        changed: Vec::new(),
    };
    let elements = markers.doc.doc.select("*");
    if elements.length() > 50_000 {
        return Err(invalid(vm, "Jsoup regex selection exceeds node limit"));
    }
    let mut inspected = 0usize;
    let mut text_inspected = 0usize;
    for predicate in &predicates {
        for node in elements.nodes() {
            consume_budget(vm, 1)?;
            if node.has_attr(&predicate.marker) {
                return Err(invalid(vm, "Jsoup selector marker collision"));
            }
            let matched = match &predicate.test {
                Test::Attribute { attribute, pattern } => {
                    let Some(value) = node.attr(attribute) else {
                        continue;
                    };
                    inspected += value.len();
                    if inspected > 2_000_000 {
                        return Err(invalid(vm, "Jsoup selection exceeds text limit"));
                    }
                    consume_budget(vm, value.len())?;
                    pattern.is_match(value.as_ref()).map_err(|_| {
                        invalid(vm, "Jsoup attribute regex exceeded its execution limit")
                    })?
                }
                Test::Data(needle) => raw_data(vm, *node, &mut inspected)?
                    .to_lowercase()
                    .contains(needle),
                Test::Text { scope, test } => {
                    // Own text adds up to the page's text once; an element's
                    // whole text repeats its children's, so it is capped.
                    let cap = TEXT_LIMIT.saturating_sub(text_inspected);
                    let Some((text, visited)) = scoped_text(*node, *scope, cap) else {
                        return Err(invalid(vm, "Jsoup text selection exceeds text limit"));
                    };
                    text_inspected += text.len();
                    if text_inspected > TEXT_LIMIT {
                        return Err(invalid(vm, "Jsoup text selection exceeds text limit"));
                    }
                    consume_budget(vm, visited + text.len() / 8)?;
                    match test {
                        TextTest::Contains(needle) => text.to_lowercase().contains(needle.as_str()),
                        TextTest::ContainsExact(needle) => text.contains(needle.as_str()),
                        TextTest::Regex(pattern) => pattern.is_match(&text).map_err(|_| {
                            invalid(vm, "Jsoup text regex exceeded its execution limit")
                        })?,
                    }
                }
            };
            if matched {
                if markers.changed.len() >= 50_000 {
                    return Err(invalid(vm, "Jsoup regex selection exceeds match limit"));
                }
                node.set_attr(&predicate.marker, "");
                markers.changed.push((node.id, predicate.marker.clone()));
            }
        }
    }
    let rewritten = vm.alloc_string(&rewritten);
    let result = original(vm, &[args[0], rewritten]);
    drop(markers);
    result
}

/// Keep the original selector's combinators, lists, :has/:not and root scope.
/// Replace non-CSS data/regex tests with temporary per-predicate markers.
fn rewrite(selector: &str) -> Result<(String, Vec<Predicate>), String> {
    let chars: Vec<char> = selector.chars().collect();
    let mut out = String::new();
    let mut predicates = Vec::new();
    let mut i = 0;
    let mut quote = None;
    let nonce = NEXT_MARKER.fetch_add(1, Ordering::Relaxed);
    while i < chars.len() {
        let c = chars[i];
        if c == '\\' && i + 1 < chars.len() {
            out.extend([c, chars[i + 1]]);
            i += 2;
            continue;
        }
        if let Some(q) = quote {
            out.push(c);
            if c == q {
                quote = None;
            }
            i += 1;
            continue;
        }
        if c == '\'' || c == '"' {
            quote = Some(c);
            out.push(c);
            i += 1;
            continue;
        }
        if chars[i..].starts_with(&":containsData(".chars().collect::<Vec<_>>()) {
            i += 14;
            let mut depth = 1;
            let mut quoted = None;
            let mut needle = String::new();
            while i < chars.len() {
                let ch = chars[i];
                i += 1;
                if ch == '\\' && i < chars.len() {
                    needle.push(chars[i]);
                    i += 1;
                    continue;
                }
                if let Some(q) = quoted {
                    if ch == q {
                        quoted = None;
                    }
                } else if ch == '\'' || ch == '"' {
                    quoted = Some(ch);
                } else if ch == '(' {
                    depth += 1;
                } else if ch == ')' {
                    depth -= 1;
                    if depth == 0 {
                        break;
                    }
                }
                needle.push(ch);
            }
            if depth != 0 || needle.is_empty() || predicates.len() >= 32 {
                return Err("Invalid Jsoup containsData selector".into());
            }
            let marker = format!("data-animecompanion-regex-{nonce}-{}", predicates.len());
            out.push_str(&format!("[{marker}]"));
            predicates.push(Predicate {
                test: Test::Data(needle.to_lowercase()),
                marker,
            });
            continue;
        }
        if let Some(&(name, scope, regex)) = TEXT_PSEUDOS
            .iter()
            .find(|(name, ..)| starts_at(&chars, i, name))
        {
            let (argument, next) = balanced_argument(&chars, i + name.chars().count())
                .ok_or("Unclosed Jsoup text selector")?;
            i = next;
            if argument.len() > 4096 || predicates.len() >= 32 {
                return Err("Jsoup text selector exceeds limits".into());
            }
            let test = if regex {
                if argument.is_empty() {
                    return Err("Jsoup regex selector must not be empty".into());
                }
                TextTest::Regex(
                    RegexBuilder::new(&argument)
                        .backtrack_limit(10_000)
                        .build()
                        .map_err(|_| "Invalid Jsoup text regex")?,
                )
            } else {
                let text = text_argument(&argument);
                if text.is_empty() {
                    return Err("Jsoup text selector must not be empty".into());
                }
                if scope == Scope::Own {
                    let mut needle = String::new();
                    push_normalised(&mut needle, &text);
                    TextTest::Contains(needle.to_lowercase())
                } else {
                    TextTest::ContainsExact(text)
                }
            };
            let marker = format!("data-animecompanion-regex-{nonce}-{}", predicates.len());
            out.push_str(&format!("[{marker}]"));
            predicates.push(Predicate {
                test: Test::Text { scope, test },
                marker,
            });
            continue;
        }
        if let Some(name) = INDEX_PSEUDOS.iter().find(|name| starts_at(&chars, i, name)) {
            let (argument, next) =
                balanced_argument(&chars, i + name.len()).ok_or("Unclosed Jsoup index selector")?;
            i = next;
            let index: u32 = argument
                .trim()
                .parse()
                .ok()
                .filter(|index| *index <= 1_000_000)
                .ok_or("Jsoup index selector must be a number")?;
            // jsoup counts element siblings from 0; :nth-child counts from 1.
            out.push_str(&match *name {
                ":eq(" => format!(":nth-child({})", index + 1),
                ":lt(" if index == 0 => ":not(*)".into(),
                ":lt(" => format!(":nth-child(-n+{index})"),
                _ => format!(":nth-child(n+{})", index + 2),
            });
            continue;
        }
        if c != '[' {
            out.push(c);
            i += 1;
            continue;
        }
        let start = i;
        i += 1;
        let mut depth = 1;
        let mut inner_quote = None;
        while i < chars.len() {
            let c = chars[i];
            if c == '\\' && i + 1 < chars.len() {
                i += 2;
                continue;
            }
            if let Some(q) = inner_quote {
                if c == q {
                    inner_quote = None;
                }
            } else if c == '\'' || c == '"' {
                inner_quote = Some(c);
            } else if c == '[' {
                depth += 1;
            } else if c == ']' {
                depth -= 1;
                if depth == 0 {
                    break;
                }
            }
            i += 1;
        }
        if depth != 0 {
            return Err("Unclosed Jsoup attribute selector".into());
        }
        let fragment: String = chars[start + 1..i].iter().collect();
        i += 1;
        let mut q = None;
        let mut op = None;
        let bytes = fragment.as_bytes();
        let mut j = 0;
        while j + 1 < bytes.len() {
            if bytes[j] == b'\\' {
                j += 2;
                continue;
            }
            if let Some(current) = q {
                if bytes[j] == current {
                    q = None;
                }
            } else if matches!(bytes[j], b'\'' | b'"') {
                q = Some(bytes[j]);
            } else if bytes[j] == b'~' && bytes[j + 1] == b'=' {
                op = Some(j);
                break;
            }
            j += 1;
        }
        let Some(op) = op else {
            out.extend(chars[start..i].iter());
            continue;
        };
        let attribute = fragment[..op].trim().to_ascii_lowercase();
        let mut pattern = fragment[op + 2..].trim();
        if pattern.len() >= 2
            && ((pattern.starts_with('"') && pattern.ends_with('"'))
                || (pattern.starts_with('\'') && pattern.ends_with('\'')))
        {
            pattern = &pattern[1..pattern.len() - 1];
        }
        if attribute.is_empty()
            || attribute.len() > 256
            || pattern.len() > 4096
            || predicates.len() >= 32
        {
            return Err("Jsoup regex selector exceeds limits".into());
        }
        let pattern = RegexBuilder::new(pattern)
            .backtrack_limit(10_000)
            .build()
            .map_err(|_| "Invalid Jsoup attribute regex")?;
        let marker = format!("data-animecompanion-regex-{nonce}-{}", predicates.len());
        out.push_str(&format!("[{marker}]"));
        predicates.push(Predicate {
            test: Test::Attribute { attribute, pattern },
            marker,
        });
    }
    Ok((out, predicates))
}

#[cfg(test)]
mod tests {
    use super::*;
    use dom_query::Document;

    const HTML: &str = r#"<html><body>
<section id="first" x-data="{ scroll: true }"><img id="one" src="/one.webp" data-code="AA12"><img id="two" src="/two.png" data-code="BB34"><span><img id="nested" src="/nested.webp"></span></section>
<section id="other" x-data="{ menu: true }"><img id="ad" src="/ad.png"></section>
<section id="second" x-data="scrollImages()"><img id="three" src="/three.webp" data-title="海岸线"></section>
<p id="literal" title="literal~=text">[fake~=value]</p></body></html>"#;

    fn fixture() -> (Vm, JValue, JsoupDocRef) {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let doc = JsoupDocRef::new(Document::from(HTML));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc.clone()))
            .unwrap();
        (vm, root, doc)
    }
    fn query(vm: &mut Vm, receiver: JValue, selector: &str, first: bool) -> JValue {
        let selector = vm.alloc_string(selector);
        vm.invoke_virtual_args(
            receiver,
            if first { "selectFirst" } else { "select" },
            if first {
                "(Ljava/lang/String;)Lorg/jsoup/nodes/Element;"
            } else {
                "(Ljava/lang/String;)Lorg/jsoup/select/Elements;"
            },
            vec![selector],
        )
        .unwrap()
    }
    fn ids(vm: &Vm, value: JValue) -> Vec<String> {
        let (doc, ids) = match vm.payload_of(value).unwrap() {
            Native::JsoupElements { doc, ids } => (doc, ids),
            Native::JsoupElement { doc, id } => (doc, vec![id]),
            _ => panic!("Not a Jsoup selection"),
        };
        ids.iter()
            .map(|id| {
                NodeRef::new(*id, &doc.doc.tree)
                    .attr("id")
                    .unwrap()
                    .to_string()
            })
            .collect()
    }

    fn query_in(html: &str, selector: &str) -> Vec<String> {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let doc = JsoupDocRef::new(Document::from(html));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
            .unwrap();
        let result = query(&mut vm, root, selector, false);
        let found = ids(&vm, result);
        assert!(
            !vm.payload_of(root).is_some_and(|p| match p {
                Native::JsoupDoc(doc) => doc.doc.html().contains("data-animecompanion"),
                _ => false,
            }),
            "markers left behind"
        );
        found
    }

    /// Temple Scan reads a search result's parts by their place in it.
    #[test]
    fn a_leading_combinator_starts_at_the_element() {
        let html = r#"<div id="list"><a id="row" href="/one"><img id="cover"><span id="info"><span id="name">One</span><span id="tags"><span id="status">Ongoing</span><span id="type">Manhwa</span></span></span></a></div>"#;
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let doc = JsoupDocRef::new(Document::from(html));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
            .unwrap();
        let mut from = |start: &str, selector: &str, first: bool| {
            let start = query(&mut vm, root, start, true);
            let found = query(&mut vm, start, selector, first);
            if vm.payload_of(found).is_none() {
                return vec![];
            }
            ids(&vm, found)
        };
        assert_eq!(from("#row", "> span", true), ["info"]);
        assert_eq!(from("#row", "> span:last-child", true), ["info"]);
        assert_eq!(from("#info", "> span", true), ["name"]);
        assert_eq!(
            from("#info", "> span:last-child > span", false),
            ["status", "type"]
        );
        assert_eq!(from("#list", "> a > span > span", false), ["name", "tags"]);
        assert_eq!(from("#row", "> img, > span", false), ["cover", "info"]);
        // Inside the element only, as in jsoup.
        assert!(from("#name", "+ span", false).is_empty());
        assert!(from("#row", "> #name", false).is_empty());
        assert!(from("#row", "a:has(> img), > b", false) == ["row"]);
        let page = vm.payload_of(root);
        assert!(
            matches!(page, Some(Native::JsoupDoc(doc)) if !doc.doc.html().contains("animecompanion"))
        );
    }

    #[test]
    fn jsoup_text_selectors_match_own_whole_and_regex_text() {
        let html = r#"<html><body><div id="info">
<h1 id="title">Some  Gallery</h1>
<div id="pages">
   24 pages
</div>
<div id="one">1 page</div>
<div id="tags">Tags: <a id="tag" href="/t/x">Pages</a></div>
<p id="split">Status<br>Ongoing</p>
<dl><dt id="status">Status</dt><dd id="value">Completed</dd>
<dt id="type"> Type </dt><dd id="kind">Manhwa</dd></dl>
<ul><li id="l0">a</li><li id="l1">b</li><li id="l2">c</li><li id="l3">d</li></ul>
<span id="novel">NOVEL</span><span id="nbsp">Artist(s)&nbsp;:</span>
<script id="js">var pages = "99 pages";</script>
</div>
<div id="chapters"><a id="c1" href="/c/1"><div class="text-sm"><span>Chapter 1</span></div></a>
<div id="c2"><div class="text-sm"><span>Upcoming</span></div></div>
<a id="c3" href="/c/3"><div class="text-sm"><span>Chapter 3</span></div></a></div>
</body></html>"#;
        // Hentai.name and NHentai.website read the page count this way.
        assert_eq!(
            query_in(html, r"#info > div:matchesOwn(^\d+ pages?$)"),
            ["pages", "one"]
        );
        assert_eq!(
            query_in(html, r"#info > div:matchesOwn(^\d+ pages$)"),
            ["pages"]
        );
        // Own text leaves out the children's text; text() includes it.
        assert_eq!(query_in(html, "div:containsOwn(pages)"), ["pages"]);
        assert_eq!(query_in(html, "#info > div:matches(Tags: Pages)"), ["tags"]);
        assert!(query_in(html, "#info > div:matchesOwn(Tags: Pages)").is_empty());
        // containsOwn ignores case and collapses whitespace, both sides.
        assert_eq!(query_in(html, "h1:containsOwn(SOME GALLERY)"), ["title"]);
        assert_eq!(query_in(html, "dt:containsOwn(Status) + dd"), ["value"]);
        assert_eq!(
            query_in(html, "dl:has(> dt:containsOwn(type)) dd:last-child"),
            ["kind"]
        );
        assert_eq!(query_in(html, "dt:matchesOwn(^Type$)"), ["type"]);
        assert_eq!(query_in(html, r"span:matchesOwn((?i)^novel$)"), ["novel"]);
        assert_eq!(query_in(html, r"span:matchesOwn(Artist\(s\) :)"), ["nbsp"]);
        assert_eq!(query_in(html, r#"span:containsOwn("artist(s)")"#), ["nbsp"]);
        // A <br> is a space in own text and a line break in whole text.
        assert_eq!(query_in(html, "p:matchesOwn(^Status Ongoing$)"), ["split"]);
        assert_eq!(
            query_in(html, "p:matchesWholeOwnText(^Status\\nOngoing$)"),
            ["split"]
        );
        assert_eq!(
            query_in(html, "p:containsWholeText(Status\nOngoing)"),
            ["split"]
        );
        // Whole text keeps case and spacing as written.
        assert_eq!(
            query_in(html, "h1:containsWholeOwnText(Some  Gallery)"),
            ["title"]
        );
        assert!(query_in(html, "h1:containsWholeOwnText(some gallery)").is_empty());
        // Script contents are data, not text.
        assert!(query_in(html, "script:matchesOwn(pages)").is_empty());
        assert!(query_in(html, "#info > *:matches(99 pages)").is_empty());
        // Kewn Scans, Eris Scans and Writer Scans list chapters this way.
        assert_eq!(
            query_in(
                html,
                "#chapters > :is(a, div):not(:has(.text-sm span:matches(Upcoming)))"
            ),
            ["c1", "c3"]
        );
        // closest, is and Elements.not read the same selectors.
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let doc = JsoupDocRef::new(Document::from(html));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
            .unwrap();
        let tag = query(&mut vm, root, "#tag", true);
        let selector = vm.alloc_string("div:matches(^Tags:)");
        let closest = vm
            .invoke_virtual_args(
                tag,
                "closest",
                "(Ljava/lang/String;)Lorg/jsoup/nodes/Element;",
                vec![selector],
            )
            .unwrap();
        assert_eq!(ids(&vm, closest), ["tags"]);
        let selector = vm.alloc_string("a:containsOwn(pages)");
        let is = vm
            .invoke_virtual_args(tag, "is", "(Ljava/lang/String;)Z", vec![selector])
            .unwrap();
        assert_eq!(is, JValue::Int(1));
        let divs = query(&mut vm, root, "#info > div", false);
        let selector = vm.alloc_string(r":matchesOwn(^\d+ pages?$)");
        let rest = vm
            .invoke_virtual_args(
                divs,
                "not",
                "(Ljava/lang/String;)Lorg/jsoup/select/Elements;",
                vec![selector],
            )
            .unwrap();
        assert_eq!(ids(&vm, rest), ["tags"]);
        // jsoup's sibling indexes count from 0.
        assert_eq!(query_in(html, "li:eq(1)"), ["l1"]);
        assert_eq!(query_in(html, "li:lt(2)"), ["l0", "l1"]);
        assert_eq!(query_in(html, "li:gt(1)"), ["l2", "l3"]);
        assert!(query_in(html, "li:lt(0)").is_empty());
        // Selector text inside quotes or attribute values is not rewritten.
        assert!(query_in(html, r#"a[title=":containsOwn(x)"]"#).is_empty());
        for bad in [
            "div:matchesOwn()",
            "div:containsOwn()",
            "div:matchesOwn((unclosed)",
            "li:eq(x)",
            "div:matches([)",
        ] {
            let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
            install(&mut vm).unwrap();
            let doc = JsoupDocRef::new(Document::from(html));
            let root = vm
                .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
                .unwrap();
            let selector = vm.alloc_string(bad);
            assert!(
                vm.invoke_virtual_args(
                    root,
                    "select",
                    "(Ljava/lang/String;)Lorg/jsoup/select/Elements;",
                    vec![selector],
                )
                .is_err(),
                "{bad} should be rejected"
            );
        }
    }

    #[test]
    fn own_text_collapses_whitespace_like_jsoup() {
        let html = "<html><body><div id=\"pages\">\n   24\u{a0} pages\n</div>\
<p id=\"br\">Status<br>Ongoing <b>bold</b> end</p><pre id=\"pre\">  keep\n  this </pre></body></html>";
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let doc = JsoupDocRef::new(Document::from(html));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
            .unwrap();
        for (selector, expected) in [
            ("#pages", "24 pages"),
            ("#br", "Status Ongoing end"),
            ("#pre", "keep\n  this"),
        ] {
            let element = query(&mut vm, root, selector, true);
            let text = vm
                .invoke_virtual(element, "ownText", "()Ljava/lang/String;")
                .unwrap();
            assert_eq!(vm.str_of_jvalue(text).unwrap(), expected, "{selector}");
        }
    }

    #[test]
    fn children_size_counts_only_direct_elements() {
        let (mut vm, _, _) = fixture();
        let doc = JsoupDocRef::new(Document::from(
            "<div>text<!-- ignored --><span><b>nested</b></span><i></i></div>",
        ));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
            .unwrap();
        for (selector, count) in [("div", 2), ("span", 1), ("i", 0)] {
            let element = query(&mut vm, root, selector, true);
            assert_eq!(
                vm.invoke_virtual(element, "childrenSize", "()I")
                    .unwrap()
                    .as_int(),
                count
            );
        }
    }

    #[test]
    fn text_nodes_find_the_elements_beside_them() {
        let (mut vm, _, _) = fixture();
        let doc = JsoupDocRef::new(Document::from(
            "<div>Author: <a id='a'>X</a> tail <!--c--><i id='i'></i></div>",
        ));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
            .unwrap();
        let div = query(&mut vm, root, "div", true);
        let texts = vm
            .invoke_virtual(div, "textNodes", "()Ljava/util/List;")
            .unwrap();
        let Some(Native::List(texts)) = vm.payload_of(texts) else {
            panic!("Expected text nodes");
        };
        let sig = "()Lorg/jsoup/nodes/Element;";
        let next = vm
            .invoke_virtual(texts[0], "nextElementSibling", sig)
            .unwrap();
        assert_eq!(ids(&vm, next), ["a"]);
        let after_comment = vm
            .invoke_virtual(texts[1], "nextElementSibling", sig)
            .unwrap();
        assert_eq!(ids(&vm, after_comment), ["i"]);
        let before = vm
            .invoke_virtual(texts[1], "previousElementSibling", sig)
            .unwrap();
        assert_eq!(ids(&vm, before), ["a"]);
        let none = vm
            .invoke_virtual(texts[0], "previousElementSibling", sig)
            .unwrap();
        assert!(none.is_null_ref());
    }

    #[test]
    fn sibling_index_counts_text_and_comments_as_well_as_elements() {
        let (mut vm, _, _) = fixture();
        let doc = JsoupDocRef::new(Document::from(
            "<main><b id='first'></b> text <!--owned--><i id='last'></i></main>",
        ));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
            .unwrap();
        for (selector, expected) in [("#first", 0), ("#last", 3)] {
            let node = query(&mut vm, root, selector, true);
            assert_eq!(
                vm.invoke_virtual(node, "siblingIndex", "()I")
                    .unwrap()
                    .as_int(),
                expected
            );
        }
    }

    #[test]
    fn streamed_children_move_in_order_and_keep_their_original_node_handles() {
        let (mut vm, _, _) = fixture();
        let doc = JsoupDocRef::new(Document::from(
            "<main><b></b><i></i></main><aside>text<!--owned--><p id='card'></p></aside>",
        ));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
            .unwrap();
        let source = query(&mut vm, root, "aside", true);
        let parent = query(&mut vm, root, "main", true);
        let children = vm
            .invoke_virtual(source, "childNodes", "()Ljava/util/List;")
            .unwrap();
        let Some(Native::List(nodes)) = vm.payload_of(children) else {
            panic!("Expected child nodes");
        };
        let sig = "(ILjava/util/Collection;)Lorg/jsoup/nodes/Element;";
        vm.invoke_virtual_args(
            parent,
            "insertChildren",
            sig,
            vec![JValue::Int(1), children],
        )
        .unwrap();
        for (i, node) in nodes.iter().enumerate() {
            assert_eq!(
                vm.invoke_virtual(*node, "siblingIndex", "()I")
                    .unwrap()
                    .as_int(),
                i as i32 + 1
            );
        }
        let html = vm
            .invoke_virtual(parent, "html", "()Ljava/lang/String;")
            .unwrap();
        assert_eq!(
            vm.str_of_jvalue(html).unwrap(),
            r#"<b></b>text<!--owned--><p id="card"></p><i></i>"#
        );
        let html = vm
            .invoke_virtual(source, "html", "()Ljava/lang/String;")
            .unwrap();
        assert_eq!(vm.str_of_jvalue(html).unwrap(), "");
    }

    #[test]
    fn evaluator_classes_ids_and_tags_keep_literal_names_and_receiver_scope() {
        let (mut vm, _, _) = fixture();
        let document=JsoupDocRef::new(Document::from("<section id='scope'><p id='owned:1' class='title.with.dot'>Owned</p><p id='other' class='title'>Other</p></section><p id='outside' class='title.with.dot'>Outside</p>"));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(document))
            .unwrap();
        let scope = query(&mut vm, root, "#scope", true);
        for (kind, name, expected) in [
            ("Class", "title.with.dot", vec!["owned:1"]),
            ("Id", "owned:1", vec!["owned:1"]),
            ("Tag", "P", vec!["owned:1", "other"]),
        ] {
            let evaluator = vm
                .alloc_native(
                    &format!("Lorg/jsoup/select/Evaluator${kind};"),
                    Native::Opaque,
                )
                .unwrap();
            let value = vm.alloc_string(name);
            evaluator_init(&mut vm, &[evaluator, value]).unwrap();
            let result = vm
                .invoke_virtual_args(
                    scope,
                    "select",
                    "(Lorg/jsoup/select/Evaluator;)Lorg/jsoup/select/Elements;",
                    vec![evaluator],
                )
                .unwrap();
            assert_eq!(ids(&vm, result), expected);
            let result = vm
                .invoke_virtual_args(
                    scope,
                    "selectFirst",
                    "(Lorg/jsoup/select/Evaluator;)Lorg/jsoup/nodes/Element;",
                    vec![evaluator],
                )
                .unwrap();
            assert_eq!(ids(&vm, result), [expected[0]]);
        }
        let evaluator = vm
            .alloc_native("Lorg/jsoup/select/Evaluator$Class;", Native::Opaque)
            .unwrap();
        let value = vm.alloc_string("title");
        vm.budget = 0;
        assert!(matches!(
            evaluator_init(&mut vm, &[evaluator, value]),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
    }

    #[test]
    fn regex_matches_substrings_without_changing_the_dom_or_child_order() {
        let (mut vm, root, doc) = fixture();
        let before = doc.doc.html();
        let result = query(&mut vm, root, "section[x-data~=scroll] > img", false);
        assert_eq!(ids(&vm, result), ["one", "two", "three"]);
        assert_eq!(doc.doc.html(), before);
        let result = query(&mut vm, root, "section[x-data~=^missing$] > img", false);
        assert!(ids(&vm, result).is_empty());
    }

    #[test]
    fn element_elements_and_select_first_keep_their_receiver_scope() {
        let (mut vm, root, doc) = fixture();
        let first_id = doc.doc.select("#first").nodes()[0].id;
        let first = vm
            .alloc_native(
                "Lorg/jsoup/nodes/Element;",
                Native::JsoupElement {
                    doc: doc.clone(),
                    id: first_id,
                },
            )
            .unwrap();
        let result = query(&mut vm, first, "section[x-data~=scroll] > img", false);
        assert_eq!(ids(&vm, result), ["one", "two"]);
        let second_id = doc.doc.select("#second").nodes()[0].id;
        let roots = vm
            .alloc_native(
                "Lorg/jsoup/select/Elements;",
                Native::JsoupElements {
                    doc,
                    ids: vec![second_id, first_id],
                },
            )
            .unwrap();
        let result = query(&mut vm, roots, "section[x-data~=scroll] > img", false);
        assert_eq!(ids(&vm, result), ["three", "one", "two"]);
        let result = query(&mut vm, root, "section[x-data~=scroll] > img", true);
        assert_eq!(ids(&vm, result), ["one"]);
        let result = query(&mut vm, roots, "section[x-data~=scroll] > img", true);
        assert_eq!(ids(&vm, result), ["three"]);
    }

    #[test]
    fn regex_groups_character_classes_negation_and_has_are_not_css_word_tests() {
        let (mut vm, root, _) = fixture();
        for (selector, expected) in [
            (
                r"section[x-data~=scroll]:not([id~=second]) > img[src~=(?i)\.(png|webp)$]",
                vec!["one", "two"],
            ),
            (r"img[data-code~=[A-Z]{2}\d+]", vec!["one", "two"]),
            (
                r"section:has(> img[src~=(?i)\.PNG$])",
                vec!["first", "other"],
            ),
            (r"img[data-title~=海岸]", vec!["three"]),
        ] {
            let result = query(&mut vm, root, selector, false);
            assert_eq!(ids(&vm, result), expected, "{selector}");
        }
    }

    #[test]
    fn quoted_literal_operators_are_not_rewritten_as_attributes() {
        let (mut vm, root, doc) = fixture();
        let before = doc.doc.html();
        let literal = r#"p:contains("[fake~=value]")"#;
        let (rewritten, predicates) = rewrite(literal).unwrap();
        assert_eq!(rewritten, literal);
        assert!(predicates.is_empty());
        let result = query(&mut vm, root, r#"p[title="literal~=text"]"#, false);
        assert_eq!(ids(&vm, result), ["literal"]);
        let (_, predicates) = rewrite(r#"p[title="literal~=text"]"#).unwrap();
        assert!(predicates.is_empty());
        assert_eq!(doc.doc.html(), before);
    }

    #[test]
    fn invalid_patterns_and_budget_exhaustion_fail_without_leaking_markers() {
        let (mut vm, root, doc) = fixture();
        let before = doc.doc.html();
        let selector = vm.alloc_string("section[x-data~=(] > img");
        assert!(select(&mut vm, &[root, selector], 0).is_err());
        let selector = vm.alloc_string("section[x-data~=scroll] > img");
        vm.budget = 30;
        assert!(matches!(
            select(&mut vm, &[root, selector], 0),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
        assert_eq!(doc.doc.html(), before);
        assert!(rewrite("img[src~=[a-z]").is_err());
        assert!(rewrite(&format!("img[src~={}]", "a".repeat(4097))).is_err());
    }
    #[test]
    fn data_selectors_find_raw_scripts_styles_and_comments_without_visible_text() {
        let (mut vm, _, _) = fixture();
        let doc = JsoupDocRef::new(Document::from(
            r#"<html><body><section id="data"><script id="reader">initReader("owned", 0);
  keepWhitespace();</script><style id="style">.owned { color: red; }</style><!--Owned comment--><p>Visible words</p></section><section id="plain"><p>initReader("visible")</p></section></body></html>"#,
        ));
        let root = vm
            .alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc.clone()))
            .unwrap();
        let before = doc.doc.html();
        for (selector, expected) in [
            ("script:containsData(INITreader)", vec!["reader"]),
            ("section:has(script:containsData(initReader))", vec!["data"]),
            (
                "section:containsData(Owned comment):not(#plain)",
                vec!["data"],
            ),
            ("section:containsData(Visible words)", vec![]),
            ("style:containsData(color: red)", vec!["style"]),
            (
                r#"script:containsData(initReader\("owned", 0\))"#,
                vec!["reader"],
            ),
        ] {
            let selected = query(&mut vm, root, selector, false);
            assert_eq!(ids(&vm, selected), expected, "{selector}");
        }
        let script = query(&mut vm, root, "script:containsData(initReader)", true);
        let data = vm
            .invoke_virtual(script, "data", "()Ljava/lang/String;")
            .unwrap();
        assert_eq!(
            vm.str_of_jvalue(data).unwrap(),
            "initReader(\"owned\", 0);\n  keepWhitespace();"
        );
        let section = query(&mut vm, root, "#data", true);
        let data = vm
            .invoke_virtual(section, "data", "()Ljava/lang/String;")
            .unwrap();
        let data = vm.str_of_jvalue(data).unwrap();
        assert!(data.contains("Owned comment"));
        assert!(data.contains(".owned { color: red; }"));
        assert!(!data.contains("Visible words"));
        let selected = query(&mut vm, section, "script:containsData(initReader)", false);
        assert_eq!(ids(&vm, selected), ["reader"]);
        assert_eq!(doc.doc.html(), before);
    }

    #[test]
    fn data_selectors_reject_malformed_queries_and_leave_no_markers_on_budget_failure() {
        let (mut vm, root, doc) = fixture();
        assert!(rewrite("script:containsData(").is_err());
        assert!(rewrite("script:containsData()").is_err());
        let literal = r#"p[title=":containsData(owned)"]"#;
        let (rewritten, predicates) = rewrite(literal).unwrap();
        assert_eq!(rewritten, literal);
        assert!(predicates.is_empty());
        let before = doc.doc.html();
        let selector = vm.alloc_string("section:containsData(owned)");
        vm.budget = 20;
        assert!(matches!(
            select(&mut vm, &[root, selector], 0),
            Err(NatErr::Fatal(JvmError::BudgetExceeded))
        ));
        assert_eq!(doc.doc.html(), before);
    }
}
