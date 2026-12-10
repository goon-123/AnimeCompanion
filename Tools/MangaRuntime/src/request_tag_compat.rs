//! OkHttp's typed request tags.
//!
//! Extensions mark their own requests with `Request.Builder.tag(type, value)`
//! and look for the mark in interceptors. Comix tags the requests its
//! site-check handler sends, so its interceptor lets them through instead of
//! starting the check again while the handler holds its lock. A request keeps
//! the tags of the builder it was built from and hands them to
//! `newBuilder()`; a null value removes a tag, as in OkHttp.
//!
//! Tags live in the object's `fields` as (Class, value) pairs. Neither class
//! declares fields of its own, and the collector traces `fields`.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ClassOrPrim, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::sync::OnceLock;

type R = Result<JValue, NatErr>;
const REQUEST: &str = "Lokhttp3/Request;";
const BUILDER: &str = "Lokhttp3/Request$Builder;";
const BUILD: (&str, &str, &str) = (BUILDER, "build", "()Lokhttp3/Request;");
const NEW_BUILDER: (&str, &str, &str) = (REQUEST, "newBuilder", "()Lokhttp3/Request$Builder;");

static ORIGINAL_BUILD: OnceLock<NativeFn> = OnceLock::new();
static ORIGINAL_NEW_BUILDER: OnceLock<NativeFn> = OnceLock::new();

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}

fn class_of(vm: &Vm, value: JValue) -> Option<ClassOrPrim> {
    let JValue::Obj(id) = value else {
        return None;
    };
    match &vm.arena.objects.get(id as usize)?.native {
        Some(Native::ClassObj(class)) => Some(*class),
        _ => None,
    }
}

fn tags_of(vm: &Vm, object: JValue) -> Vec<JValue> {
    match object {
        JValue::Obj(id) => vm.arena.objects[id as usize].fields.clone(),
        _ => Vec::new(),
    }
}

/// Copies the tags of `from` onto `to`, replacing any `to` already had.
pub(crate) fn copy_tags(vm: &mut Vm, from: JValue, to: JValue) {
    let tags = tags_of(vm, from);
    if let JValue::Obj(id) = to {
        vm.arena.objects[id as usize].fields = tags;
    }
}

fn position(vm: &Vm, tags: &[JValue], kind: ClassOrPrim) -> Option<usize> {
    tags.as_chunks::<2>()
        .0
        .iter()
        .position(|pair| class_of(vm, pair[0]) == Some(kind))
}

fn object_class(vm: &mut Vm) -> R {
    let class = vm
        .ensure_class_by_desc("Ljava/lang/Object;")
        .map_err(NatErr::Fatal)?;
    vm.class_obj(class).map_err(NatErr::Fatal)
}

fn java_class(vm: &mut Vm, kotlin_class: JValue) -> R {
    if kotlin_class.is_null_ref() {
        return Err(npe(vm));
    }
    vm.invoke_static(
        "Lkotlin/jvm/JvmClassMappingKt;",
        "getJavaClass",
        "(Lkotlin/reflect/KClass;)Ljava/lang/Class;",
        vec![kotlin_class],
    )
    .map_err(NatErr::Fatal)
}

fn put(vm: &mut Vm, builder: JValue, kind_object: JValue, value: JValue) -> R {
    let Some(kind) = class_of(vm, kind_object) else {
        return Err(npe(vm));
    };
    let JValue::Obj(id) = builder else {
        return Err(npe(vm));
    };
    let mut tags = tags_of(vm, builder);
    if let Some(index) = position(vm, &tags, kind) {
        tags.drain(index * 2..index * 2 + 2);
    }
    if !value.is_null_ref() {
        tags.push(kind_object);
        tags.push(value);
    }
    vm.arena.objects[id as usize].fields = tags;
    Ok(builder)
}

fn get(vm: &mut Vm, request: JValue, kind_object: JValue) -> R {
    let Some(kind) = class_of(vm, kind_object) else {
        return Err(npe(vm));
    };
    let tags = tags_of(vm, request);
    Ok(position(vm, &tags, kind)
        .map(|index| tags[index * 2 + 1])
        .unwrap_or(JValue::Null))
}

/// `Request.Builder.tag(Object)`: filed under `Object`.
fn builder_tag_object(vm: &mut Vm, args: &[JValue]) -> R {
    let kind = object_class(vm)?;
    put(vm, args[0], kind, args[1])
}
/// `Request.Builder.tag(Class, Object)`.
fn builder_tag_class(vm: &mut Vm, args: &[JValue]) -> R {
    put(vm, args[0], args[1], args[2])
}
/// `Request.Builder.tag(KClass, Object)` (OkHttp 5).
fn builder_tag_kotlin_class(vm: &mut Vm, args: &[JValue]) -> R {
    let kind = java_class(vm, args[1])?;
    put(vm, args[0], kind, args[2])
}
/// `Request.tag()`: the tag filed under `Object`.
fn request_tag_object(vm: &mut Vm, args: &[JValue]) -> R {
    let kind = object_class(vm)?;
    get(vm, args[0], kind)
}
/// `Request.tag(Class)`.
fn request_tag_class(vm: &mut Vm, args: &[JValue]) -> R {
    get(vm, args[0], args[1])
}
/// `Request.tag(KClass)` (OkHttp 5).
fn request_tag_kotlin_class(vm: &mut Vm, args: &[JValue]) -> R {
    let kind = java_class(vm, args[1])?;
    get(vm, args[0], kind)
}

fn build(vm: &mut Vm, args: &[JValue]) -> R {
    let original = *ORIGINAL_BUILD.get().ok_or_else(|| missing(BUILD))?;
    let request = original(vm, args)?;
    copy_tags(vm, args[0], request);
    Ok(request)
}

fn new_builder(vm: &mut Vm, args: &[JValue]) -> R {
    let original = *ORIGINAL_NEW_BUILDER
        .get()
        .ok_or_else(|| missing(NEW_BUILDER))?;
    let builder = original(vm, args)?;
    copy_tags(vm, args[0], builder);
    Ok(builder)
}

fn missing((class, name, sig): (&str, &str, &str)) -> NatErr {
    NatErr::Fatal(JvmError::Resolution(format!(
        "no native {class}.{name}{sig} to extend"
    )))
}

/// Wraps an existing native once; a second install finds the wrapper and
/// keeps the original it already saved.
fn wrap(
    vm: &mut Vm,
    (class, name, sig): (&'static str, &'static str, &'static str),
    slot: &OnceLock<NativeFn>,
    wrapper: NativeFn,
) -> Result<(), JvmError> {
    let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
    let current =
        vm.natives.get(&key).copied().ok_or_else(|| {
            JvmError::Resolution(format!("no native {class}.{name}{sig} to extend"))
        })?;
    if current as usize != wrapper as usize {
        let _ = slot.set(current);
    }
    vm.register_native(NativeEntry {
        class,
        name,
        sig,
        instance: true,
        f: wrapper,
    })
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    wrap(vm, BUILD, &ORIGINAL_BUILD, build)?;
    wrap(vm, NEW_BUILDER, &ORIGINAL_NEW_BUILDER, new_builder)?;
    for (class, sig, f) in [
        (
            BUILDER,
            "(Ljava/lang/Object;)Lokhttp3/Request$Builder;",
            builder_tag_object as NativeFn,
        ),
        (
            BUILDER,
            "(Ljava/lang/Class;Ljava/lang/Object;)Lokhttp3/Request$Builder;",
            builder_tag_class,
        ),
        (
            BUILDER,
            "(Lkotlin/reflect/KClass;Ljava/lang/Object;)Lokhttp3/Request$Builder;",
            builder_tag_kotlin_class,
        ),
        (REQUEST, "()Ljava/lang/Object;", request_tag_object),
        (
            REQUEST,
            "(Ljava/lang/Class;)Ljava/lang/Object;",
            request_tag_class,
        ),
        (
            REQUEST,
            "(Lkotlin/reflect/KClass;)Ljava/lang/Object;",
            request_tag_kotlin_class,
        ),
    ] {
        vm.register_native(NativeEntry {
            class,
            name: "tag",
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

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm
    }

    fn class(vm: &mut Vm, desc: &str) -> JValue {
        let id = vm.ensure_class_by_desc(desc).unwrap();
        vm.class_obj(id).unwrap()
    }

    fn builder(vm: &mut Vm) -> JValue {
        vm.alloc_native(
            BUILDER,
            Native::RequestBuilder {
                url: "https://example.org/api".into(),
                method: "GET".into(),
                headers: vec![],
                body: None,
            },
        )
        .unwrap()
    }

    /// Comix's site-check requests carry a tag its interceptor looks for;
    /// without it the interceptor re-entered the handler that held the lock.
    #[test]
    fn typed_tags_survive_build_and_new_builder() {
        let mut vm = vm();
        let marker = class(&mut vm, "Ljava/lang/Integer;");
        let other = class(&mut vm, "Ljava/lang/Long;");
        let mark = vm.alloc_string("site check");
        let note = vm.alloc_string("cache key");
        let first = builder(&mut vm);
        builder_tag_class(&mut vm, &[first, marker, mark]).unwrap();
        builder_tag_class(&mut vm, &[first, other, note]).unwrap();
        let request = build(&mut vm, &[first]).unwrap();
        assert_eq!(
            request_tag_class(&mut vm, &[request, marker]).unwrap(),
            mark
        );
        assert_eq!(request_tag_class(&mut vm, &[request, other]).unwrap(), note);
        let untagged = class(&mut vm, "Ljava/lang/String;");
        assert!(request_tag_class(&mut vm, &[request, untagged])
            .unwrap()
            .is_null_ref());

        // newBuilder keeps the tags; a null value removes one, and the
        // request already built keeps its own copy.
        let second = new_builder(&mut vm, &[request]).unwrap();
        builder_tag_class(&mut vm, &[second, marker, JValue::Null]).unwrap();
        let rebuilt = build(&mut vm, &[second]).unwrap();
        assert!(request_tag_class(&mut vm, &[rebuilt, marker])
            .unwrap()
            .is_null_ref());
        assert_eq!(request_tag_class(&mut vm, &[rebuilt, other]).unwrap(), note);
        assert_eq!(
            request_tag_class(&mut vm, &[request, marker]).unwrap(),
            mark
        );

        // Setting a type again replaces its value.
        let replaced = vm.alloc_string("again");
        builder_tag_class(&mut vm, &[second, other, replaced]).unwrap();
        let again = build(&mut vm, &[second]).unwrap();
        assert_eq!(
            request_tag_class(&mut vm, &[again, other]).unwrap(),
            replaced
        );
    }

    #[test]
    fn untyped_tag_is_filed_under_object() {
        let mut vm = vm();
        let value = vm.alloc_string("plain");
        let first = builder(&mut vm);
        builder_tag_object(&mut vm, &[first, value]).unwrap();
        let request = build(&mut vm, &[first]).unwrap();
        assert_eq!(request_tag_object(&mut vm, &[request]).unwrap(), value);
        let object = class(&mut vm, "Ljava/lang/Object;");
        assert_eq!(
            request_tag_class(&mut vm, &[request, object]).unwrap(),
            value
        );
    }
}
