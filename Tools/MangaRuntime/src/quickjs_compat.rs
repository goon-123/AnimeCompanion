//! app.cash.quickjs results as the real library hands them to Java: strings,
//! boxed `Boolean`/`Integer`/`Double`, arrays as `Object[]` (element by
//! element), `null` for `undefined`, `null` and other objects. A script that
//! throws raises `QuickJsException` with the JavaScript error, instead of an
//! empty result. Each evaluation stops after a fixed time, so a looping script
//! cannot hold the reader.
//!
//! `compile` returns bytes that carry the script itself, as QuickJS bytecode
//! does, so any engine can `execute` them: Mangago compiles once with an
//! engine it then closes, and runs the bytes on a new engine for each chapter.
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, Native, QuickJsHost},
    NatErr, NativeEntry, Vm,
};
use dexvm::JValue;
use rquickjs::{Ctx, Value};
use std::rc::Rc;
use std::time::{Duration, Instant};

type R = Result<JValue, NatErr>;

const QUICKJS: &str = "Lapp/cash/quickjs/QuickJs;";
const EXCEPTION: &str = "Lapp/cash/quickjs/QuickJsException;";
const TIME_LIMIT: Duration = Duration::from_secs(20);
const MAX_DEPTH: usize = 32;
const MAX_ELEMENTS: usize = 100_000;
/// Marks bytes from `compile`; the script's UTF-8 text follows.
const COMPILED: &[u8] = b"AniNext QuickJS script\0";

/// A JavaScript value copied out of the engine before VM objects are made.
enum Js {
    Null,
    Bool(bool),
    Int(i32),
    Double(f64),
    Str(String),
    Array(Vec<Js>),
}

fn copy(value: &Value, depth: usize, budget: &mut usize) -> Js {
    if let Some(b) = value.as_bool() {
        return Js::Bool(b);
    }
    if let Some(n) = value.as_int() {
        return Js::Int(n);
    }
    if let Some(n) = value.as_float() {
        return Js::Double(n);
    }
    if let Some(s) = value.as_string() {
        return s.to_string().map_or(Js::Null, Js::Str);
    }
    match value.as_array() {
        Some(array) if depth < MAX_DEPTH => {
            let mut items = Vec::with_capacity(array.len().min(1024));
            for index in 0..array.len() {
                if *budget == 0 {
                    break;
                }
                *budget -= 1;
                let item = array.get::<Value>(index).ok();
                items.push(item.map_or(Js::Null, |item| copy(&item, depth + 1, budget)));
            }
            Js::Array(items)
        }
        _ => Js::Null,
    }
}

fn to_java(vm: &mut Vm, value: Js) -> R {
    let (class, native) = match value {
        Js::Null => return Ok(JValue::Null),
        Js::Str(s) => return Ok(vm.alloc_string(&s)),
        Js::Bool(b) => ("Ljava/lang/Boolean;", Native::BoolBox(b)),
        Js::Int(n) => ("Ljava/lang/Integer;", Native::IntBox(n)),
        Js::Double(n) => ("Ljava/lang/Double;", Native::DoubleBox(n)),
        Js::Array(items) => {
            let mut elements = Vec::with_capacity(items.len());
            for item in items {
                elements.push(to_java(vm, item)?);
            }
            (
                "[Ljava/lang/Object;",
                Native::Array(ArrayData::Obj(elements)),
            )
        }
    };
    vm.alloc_native(class, native).map_err(NatErr::Fatal)
}

fn thrown(ctx: &Ctx) -> String {
    let caught = ctx.catch();
    if let Some(exception) = caught.as_exception() {
        let name = exception
            .get::<_, String>("name")
            .unwrap_or_else(|_| "Error".into());
        return match exception.message() {
            Some(message) => format!("{name}: {message}"),
            None => name,
        };
    }
    match caught.as_string().and_then(|s| s.to_string().ok()) {
        Some(text) => text,
        None => format!("JavaScript threw a {}", caught.type_name()),
    }
}

fn host(vm: &mut Vm, receiver: JValue) -> Result<Rc<QuickJsHost>, NatErr> {
    match vm.payload_of(receiver) {
        Some(Native::QuickJs(host)) => Ok(host),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}

fn run(vm: &mut Vm, host: &QuickJsHost, source: String) -> R {
    let deadline = Instant::now() + TIME_LIMIT;
    host.rt
        .set_interrupt_handler(Some(Box::new(move || Instant::now() > deadline)));
    let result = host.ctx.with(|ctx| match ctx.eval::<Value, _>(source) {
        Ok(value) => Ok(copy(&value, 0, &mut MAX_ELEMENTS.clone())),
        Err(_) if Instant::now() > deadline => Err(format!(
            "Script ran longer than {} seconds",
            TIME_LIMIT.as_secs()
        )),
        Err(_) => Err(thrown(&ctx)),
    });
    host.rt.set_interrupt_handler(None);
    match result {
        Ok(value) => to_java(vm, value),
        Err(message) => Err(NatErr::Throw(vm.throwable_of(EXCEPTION, message))),
    }
}

fn evaluate(vm: &mut Vm, args: &[JValue]) -> R {
    let source = vm
        .str_of_jvalue(args[1])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    let host = host(vm, args[0])?;
    run(vm, &host, source)
}

fn compile(vm: &mut Vm, args: &[JValue]) -> R {
    let source = vm
        .str_of_jvalue(args[1])
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))?;
    host(vm, args[0])?;
    // A syntax error surfaces at `execute`, as a QuickJsException there.
    let bytes = COMPILED
        .iter()
        .chain(source.as_bytes())
        .map(|&b| b as i8)
        .collect();
    vm.alloc_native("[B", Native::Array(ArrayData::Byte(bytes)))
        .map_err(NatErr::Fatal)
}

fn execute(vm: &mut Vm, args: &[JValue]) -> R {
    let token = match vm.payload_of(args[1]) {
        Some(Native::Array(ArrayData::Byte(bytes))) => {
            bytes.iter().map(|&b| b as u8).collect::<Vec<u8>>()
        }
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    let host = host(vm, args[0])?;
    let script = match token.strip_prefix(COMPILED) {
        Some(text) => String::from_utf8(text.to_vec()).ok(),
        None => host.scripts.borrow().get(&token).map(|s| s.0.clone()),
    };
    match script {
        Some(source) => run(vm, &host, source),
        None => Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/IllegalArgumentException;",
            "Unknown compiled QuickJS script",
        ))),
    }
}

fn exception_init(vm: &mut Vm, args: &[JValue]) -> R {
    let message = args.get(1).and_then(|v| vm.str_of_jvalue(*v));
    vm.arena.objects[args[0].as_obj() as usize].native = Some(Native::Throwable {
        message,
        cause: JValue::Null,
    });
    Ok(JValue::Null)
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for (class, name, sig, f) in [
        (
            QUICKJS,
            "evaluate",
            "(Ljava/lang/String;)Ljava/lang/Object;",
            evaluate as dexvm::vm::NativeFn,
        ),
        (
            QUICKJS,
            "evaluate",
            "(Ljava/lang/String;Ljava/lang/String;)Ljava/lang/Object;",
            evaluate,
        ),
        (
            QUICKJS,
            "compile",
            "(Ljava/lang/String;Ljava/lang/String;)[B",
            compile,
        ),
        (QUICKJS, "execute", "([B)Ljava/lang/Object;", execute),
        (
            EXCEPTION,
            "<init>",
            "(Ljava/lang/String;Ljava/lang/String;)V",
            exception_init,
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
    let exception = vm.ensure_class_by_desc(EXCEPTION)?;
    vm.classes[exception as usize].superclass =
        Some(vm.ensure_class_by_desc("Ljava/lang/RuntimeException;")?);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn engine(vm: &mut Vm) -> JValue {
        let rt = rquickjs::Runtime::new().unwrap();
        let ctx = rquickjs::Context::full(&rt).unwrap();
        let host = QuickJsHost {
            rt: Rc::new(rt),
            ctx: Rc::new(ctx),
            next: std::cell::RefCell::new(1),
            scripts: std::cell::RefCell::new(std::collections::HashMap::new()),
        };
        vm.alloc_native(QUICKJS, Native::QuickJs(Rc::new(host)))
            .unwrap()
    }

    #[test]
    fn arrays_numbers_and_errors_reach_java_as_the_library_returns_them() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let js = engine(&mut vm);
        let source = vm.alloc_string(
            "var urls = []; for (var j = 1; j <= 3; j++) urls.push('https://img/' + j); \
             [urls, 7, 0.5, true, null, {a: 1}]",
        );
        let result = evaluate(&mut vm, &[js, source]).unwrap();
        let Some(Native::Array(ArrayData::Obj(items))) = vm.payload_of(result) else {
            panic!("expected Object[]");
        };
        let Some(Native::Array(ArrayData::Obj(urls))) = vm.payload_of(items[0]) else {
            panic!("expected nested Object[]");
        };
        assert_eq!(vm.str_of_jvalue(urls[2]).as_deref(), Some("https://img/3"));
        assert!(matches!(vm.payload_of(items[1]), Some(Native::IntBox(7))));
        assert!(matches!(vm.payload_of(items[2]), Some(Native::DoubleBox(v)) if v == 0.5));
        assert!(matches!(
            vm.payload_of(items[3]),
            Some(Native::BoolBox(true))
        ));
        assert_eq!(items[4], JValue::Null);
        assert_eq!(items[5], JValue::Null);

        let bad = vm.alloc_string("missing()");
        let Err(NatErr::Throw(thrown)) = evaluate(&mut vm, &[js, bad]) else {
            panic!("a throwing script must raise QuickJsException");
        };
        let class = vm.arena.objects[thrown as usize].class;
        assert_eq!(vm.str_of(vm.classes[class as usize].descriptor), EXCEPTION);
        assert!(matches!(
            &vm.arena.objects[thrown as usize].native,
            Some(Native::Throwable { message: Some(m), .. }) if m.contains("ReferenceError")
        ));
    }

    /// Mangago 1.6.46 compiles `replacePos` with an engine it closes at once,
    /// then runs the bytes on a new engine for each chapter.
    #[test]
    fn compiled_scripts_run_on_another_engine_after_the_first_is_closed() {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        let first = engine(&mut vm);
        let source = vm.alloc_string(
            "function replacePos(strObj, pos, replacetext) {\n    var str = strObj.substr(0, pos) + replacetext + strObj.substring(pos + 1, strObj.length);\n    return str;\n}",
        );
        let name = vm.alloc_string("?");
        let compiled = compile(&mut vm, &[first, source, name]).unwrap();
        if let Some(Native::QuickJs(host)) = vm.payload_of(first) {
            host.scripts.borrow_mut().clear();
        }
        drop(vm.arena.objects[first.as_obj() as usize].native.take());

        let second = engine(&mut vm);
        assert_eq!(execute(&mut vm, &[second, compiled]).unwrap(), JValue::Null);
        let call = vm.alloc_string("replacePos('abcd', 1, 'X')");
        let result = evaluate(&mut vm, &[second, call]).unwrap();
        assert_eq!(vm.str_of_jvalue(result).as_deref(), Some("aXcd"));
    }
}
