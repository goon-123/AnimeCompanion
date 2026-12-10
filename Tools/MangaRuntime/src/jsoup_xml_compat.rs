//! Jsoup's XML parser (`Parser.xmlParser()`): markup is kept as written, with
//! no html/head/body around it, and `<tag/>` closes itself. The interpreter
//! parsed XML as HTML, so `Document.children()` was just `<html>` and a
//! self-closing `<rect/>` swallowed everything after it. MangaMachina reads
//! each page's SVG overlay this way.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{JsoupDocRef, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use dom_query::{Document, NodeId};
use std::sync::OnceLock;

type R = Result<JValue, NatErr>;
const PARSER: &str = "Lorg/jsoup/parser/Parser;";
const JSOUP: &str = "Lorg/jsoup/Jsoup;";
const PARSE: &str =
    "(Ljava/lang/String;Ljava/lang/String;Lorg/jsoup/parser/Parser;)Lorg/jsoup/nodes/Document;";
/// The marker an XML parser object carries in its fields.
const XML: JValue = JValue::Int(0x0058_4d4c);
static HTML_PARSE: OnceLock<NativeFn> = OnceLock::new();

fn xml_parser(vm: &mut Vm, _args: &[JValue]) -> R {
    let parser = vm
        .alloc_native(PARSER, Native::Opaque)
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[parser.as_obj() as usize].fields = vec![XML];
    Ok(parser)
}
fn is_xml(vm: &Vm, parser: JValue) -> bool {
    let JValue::Obj(id) = parser else {
        return false;
    };
    vm.arena
        .objects
        .get(id as usize)
        .is_some_and(|o| o.fields.first() == Some(&XML))
}

fn decode_entities(text: &str) -> String {
    if !text.contains('&') {
        return text.to_string();
    }
    let mut out = String::with_capacity(text.len());
    let mut rest = text;
    while let Some(at) = rest.find('&') {
        out.push_str(&rest[..at]);
        rest = &rest[at..];
        let end = rest[1..].find(';').map(|i| i + 1).filter(|&i| i <= 12);
        let decoded = end.and_then(|end| {
            let name = &rest[1..end];
            let c = match name {
                "lt" => Some('<'),
                "gt" => Some('>'),
                "amp" => Some('&'),
                "quot" => Some('"'),
                "apos" => Some('\''),
                "nbsp" => Some('\u{a0}'),
                _ => {
                    let number = if let Some(hex) =
                        name.strip_prefix("#x").or_else(|| name.strip_prefix("#X"))
                    {
                        u32::from_str_radix(hex, 16).ok()
                    } else {
                        name.strip_prefix('#').and_then(|d| d.parse().ok())
                    };
                    number.and_then(char::from_u32)
                }
            };
            c.map(|c| (c, end))
        });
        match decoded {
            Some((c, end)) => {
                out.push(c);
                rest = &rest[end + 1..];
            }
            None => {
                out.push('&');
                rest = &rest[1..];
            }
        }
    }
    out.push_str(rest);
    out
}

/// Builds the element tree of an XML document leniently, as Jsoup does:
/// unmatched end tags are ignored and open elements close at the end.
fn build(text: &str) -> Document {
    let doc = Document::default();
    let tree = &doc.tree;
    let mut stack: Vec<(NodeId, String)> = vec![(doc.root().id, String::new())];
    let append = |stack: &Vec<(NodeId, String)>, child: NodeId| {
        let parent = stack.last().expect("the document stays on the stack").0;
        dom_query::NodeRef::new(parent, tree).append_child(&child);
    };
    let mut rest = text;
    while !rest.is_empty() {
        if let Some(body) = rest.strip_prefix("<!--") {
            let end = body.find("-->").map_or(body.len(), |i| i + 3);
            rest = &body[end..];
        } else if let Some(body) = rest.strip_prefix("<![CDATA[") {
            let end = body.find("]]>").unwrap_or(body.len());
            append(&stack, tree.new_text(&body[..end]).id);
            rest = &body[(end + 3).min(body.len())..];
        } else if rest.starts_with("<?") || rest.starts_with("<!") {
            let end = rest.find('>').map_or(rest.len(), |i| i + 1);
            rest = &rest[end..];
        } else if let Some(body) = rest.strip_prefix("</") {
            let end = body.find('>').unwrap_or(body.len());
            let name = body[..end].trim();
            if let Some(depth) = stack.iter().rposition(|(_, open)| open == name) {
                if depth > 0 {
                    stack.truncate(depth);
                }
            }
            rest = &body[(end + 1).min(body.len())..];
        } else if rest.starts_with('<')
            && rest[1..]
                .chars()
                .next()
                .is_some_and(|c| c.is_alphabetic() || c == '_' || c == ':')
        {
            rest = &rest[1..];
            let name_end = rest
                .find(|c: char| c.is_whitespace() || c == '/' || c == '>')
                .unwrap_or(rest.len());
            let name = rest[..name_end].to_string();
            rest = &rest[name_end..];
            let element = tree.new_element(&name);
            let mut closed = false;
            loop {
                rest = rest.trim_start();
                if let Some(after) = rest.strip_prefix("/>") {
                    closed = true;
                    rest = after;
                    break;
                }
                if let Some(after) = rest.strip_prefix('>') {
                    rest = after;
                    break;
                }
                if rest.is_empty() {
                    break;
                }
                if let Some(after) = rest.strip_prefix('/') {
                    rest = after;
                    continue;
                }
                let key_end = rest
                    .find(|c: char| c.is_whitespace() || c == '=' || c == '/' || c == '>')
                    .unwrap_or(rest.len())
                    .max(1);
                let key = rest[..key_end].to_string();
                rest = rest[key_end..].trim_start();
                let mut value = String::new();
                if let Some(after) = rest.strip_prefix('=') {
                    rest = after.trim_start();
                    if let Some(quote) = rest.chars().next().filter(|c| *c == '"' || *c == '\'') {
                        let body = &rest[1..];
                        let end = body.find(quote).unwrap_or(body.len());
                        value = decode_entities(&body[..end]);
                        rest = &body[(end + 1).min(body.len())..];
                    } else {
                        let end = rest
                            .find(|c: char| c.is_whitespace() || c == '>')
                            .unwrap_or(rest.len());
                        value = decode_entities(&rest[..end]);
                        rest = &rest[end..];
                    }
                }
                element.set_attr(&key, &value);
            }
            append(&stack, element.id);
            if !closed {
                stack.push((element.id, name));
            }
        } else {
            // The run starts with a whole character that may take several
            // bytes (text such as "’s" right after a tag).
            let first = rest.chars().next().map_or(1, char::len_utf8);
            let end = rest[first..].find('<').map_or(rest.len(), |i| i + first);
            append(&stack, tree.new_text(decode_entities(&rest[..end])).id);
            rest = &rest[end..];
        }
    }
    doc
}

fn document(vm: &mut Vm, text: JValue, base: JValue) -> R {
    let Some(text) = vm.str_of_jvalue(text) else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let base = vm.str_of_jvalue(base).unwrap_or_default();
    let mut doc = JsoupDocRef::new(build(&text));
    doc.base = Some(base);
    vm.alloc_native("Lorg/jsoup/nodes/Document;", Native::JsoupDoc(doc))
        .map_err(NatErr::Fatal)
}
/// `Jsoup.parse(html, baseUri, parser)`.
fn parse(vm: &mut Vm, args: &[JValue]) -> R {
    if is_xml(vm, args[2]) {
        return document(vm, args[0], args[1]);
    }
    match HTML_PARSE.get() {
        Some(html) => html(vm, args),
        None => Err(NatErr::Fatal(JvmError::Resolution(
            "no method parse found (on Lorg/jsoup/Jsoup;)".into(),
        ))),
    }
}
/// `parser.parseInput(html, baseUri)`.
fn parse_input(vm: &mut Vm, args: &[JValue]) -> R {
    parse(vm, &[args[1], args[2], args[0]])
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    let key = (vm.intern(JSOUP), vm.intern("parse"), vm.intern(PARSE));
    if let Some(html) = vm.natives.get(&key).copied() {
        let _ = HTML_PARSE.set(html);
    }
    for (class, name, sig, instance, f) in [
        (
            PARSER,
            "xmlParser",
            "()Lorg/jsoup/parser/Parser;",
            false,
            xml_parser as NativeFn,
        ),
        (
            PARSER,
            "parseInput",
            "(Ljava/lang/String;Ljava/lang/String;)Lorg/jsoup/nodes/Document;",
            true,
            parse_input,
        ),
        (JSOUP, "parse", PARSE, false, parse),
    ] {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn xml_keeps_its_own_root_elements_and_self_closing_tags() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        let parser = vm
            .invoke_static(PARSER, "xmlParser", "()Lorg/jsoup/parser/Parser;", vec![])
            .unwrap();
        let svg = vm.alloc_string(
            "<rect x=\"10\" rx='5' fill=\"#ff0000\"/><g style=\"font-size: 20px\"><text x=\"1\" textLength=\"120\">A &amp; B&#33;</text></g><!-- c -->",
        );
        let base = vm.alloc_string("");
        let doc = vm
            .invoke_static(JSOUP, "parse", PARSE, vec![svg, base, parser])
            .unwrap();
        let children = vm
            .invoke_virtual(doc, "children", "()Lorg/jsoup/select/Elements;")
            .unwrap();
        let size = vm.invoke_virtual(children, "size", "()I").unwrap();
        assert_eq!(size, JValue::Int(2));
        let text = |vm: &mut Vm, value: JValue| vm.str_of_jvalue(value).unwrap();
        let first = vm
            .invoke_virtual_args(
                children,
                "get",
                "(I)Ljava/lang/Object;",
                vec![JValue::Int(0)],
            )
            .unwrap();
        let name = vm
            .invoke_virtual(first, "tagName", "()Ljava/lang/String;")
            .unwrap();
        assert_eq!(text(&mut vm, name), "rect");
        let rx = vm.alloc_string("rx");
        let value = vm
            .invoke_virtual_args(
                first,
                "attr",
                "(Ljava/lang/String;)Ljava/lang/String;",
                vec![rx],
            )
            .unwrap();
        assert_eq!(text(&mut vm, value), "5");
        let selector = vm.alloc_string("text");
        let texts = vm
            .invoke_virtual_args(
                doc,
                "select",
                "(Ljava/lang/String;)Lorg/jsoup/select/Elements;",
                vec![selector],
            )
            .unwrap();
        let label = vm
            .invoke_virtual_args(texts, "get", "(I)Ljava/lang/Object;", vec![JValue::Int(0)])
            .unwrap();
        let content = vm
            .invoke_virtual(label, "text", "()Ljava/lang/String;")
            .unwrap();
        assert_eq!(text(&mut vm, content), "A & B!");
        let length = vm.alloc_string("textLength");
        let value = vm
            .invoke_virtual_args(
                label,
                "attr",
                "(Ljava/lang/String;)Ljava/lang/String;",
                vec![length],
            )
            .unwrap();
        assert_eq!(text(&mut vm, value), "120");
        // An HTML parser still parses HTML.
        let html_parser = vm
            .invoke_static(PARSER, "htmlParser", "()Lorg/jsoup/parser/Parser;", vec![])
            .unwrap();
        assert!(!is_xml(&vm, html_parser));
    }

    /// Hentai1.io's search feed can answer with the site's HTML home page;
    /// the XML parser reads whatever it is given, as Jsoup does.
    #[test]
    fn html_with_text_in_any_language_parses_as_xml() {
        let page = "<!DOCTYPE html><html lang=\"en\"><head><meta charset=utf-8><title>Hentai1 – Read</title>\
            <script>if (a < b && c > d) { x = '</div>'; }</script></head><body><p>’s <b>é</b>漫画 &hellip; &#8217; < 3\
            <img src=x alt=\"Ä\"><br><a href='/?s=Stop'>日本語</a>🙂<p>end";
        let doc = build(page);
        let root = doc.root();
        assert!(root.text().contains("漫画"));
        assert!(root.text().contains("日本語"));
        for (at, _) in page.char_indices() {
            build(&page[at..]);
            build(&page[..at]);
        }
    }
}
