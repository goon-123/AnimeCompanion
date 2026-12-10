//! Encoding side of kotlinx.serialization for extensions that write their own
//! formats (form bodies, protobuf requests, signed query strings).
//!
//! The bundled `AbstractEncoder` is JetBrains' class, unmodified. Its interface
//! defaults are reached through `invoke-super` on `Encoder`/`CompositeEncoder`,
//! which the pinned VM cannot resolve, so those five methods are bridged here
//! with the upstream behaviour. Primitive serializers gain `serialize`, and
//! `object` declarations (`ObjectSerializer`) encode as an empty structure.

use dexvm::vm::error::JvmError;
use dexvm::vm::object::{Native, PrimitiveSerializerKind};
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;

const ABSTRACT_ENCODER: &str = "Lkotlinx/serialization/encoding/AbstractEncoder;";
const OBJECT_SERIALIZER: &str = "Lkotlinx/serialization/internal/ObjectSerializer;";
const DESCRIPTOR: &str = "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;";
const BEGIN: &str = "(Lkotlinx/serialization/descriptors/SerialDescriptor;)Lkotlinx/serialization/encoding/CompositeEncoder;";
const END: &str = "(Lkotlinx/serialization/descriptors/SerialDescriptor;)V";
const SERIALIZE: &str = "(Lkotlinx/serialization/encoding/Encoder;Ljava/lang/Object;)V";

fn thrown(error: JvmError) -> NatErr {
    match error {
        JvmError::Uncaught(id) => NatErr::Throw(id),
        other => NatErr::Fatal(other),
    }
}

/// `Encoder.encodeNotNullMark()`: formats without null markers do nothing.
fn encode_not_null_mark(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Null)
}

/// `Encoder.beginCollection(descriptor, size)` = `beginStructure(descriptor)`.
fn begin_collection(vm: &mut Vm, args: &[JValue]) -> R {
    vm.invoke_virtual_args(args[0], "beginStructure", BEGIN, vec![args[1]])
        .map_err(thrown)
}

/// `Encoder.encodeSerializableValue(serializer, value)` = `serializer.serialize(this, value)`.
fn encode_serializable_value(vm: &mut Vm, args: &[JValue]) -> R {
    if args[1].is_null() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.invoke_virtual_args(args[1], "serialize", SERIALIZE, vec![args[0], args[2]])
        .map_err(thrown)?;
    Ok(JValue::Null)
}

/// `Encoder.encodeNullableSerializableValue`: `getNullable` hands back the
/// inner serializer here, so null is always written by the encoder itself.
fn encode_nullable_serializable_value(vm: &mut Vm, args: &[JValue]) -> R {
    if args[2].is_null() {
        vm.invoke_virtual(args[0], "encodeNull", "()V")
            .map_err(thrown)?;
        return Ok(JValue::Null);
    }
    vm.invoke_virtual(args[0], "encodeNotNullMark", "()V")
        .map_err(thrown)?;
    vm.invoke_virtual_args(
        args[0],
        "encodeSerializableValue",
        "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)V",
        vec![args[1], args[2]],
    )
    .map_err(thrown)?;
    Ok(JValue::Null)
}

/// `CompositeEncoder.shouldEncodeElementDefault` is `true` upstream.
fn should_encode_element_default(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Int(1))
}

fn boxed(vm: &mut Vm, value: JValue) -> Option<Native> {
    vm.payload_of(value)
}

/// `StringSerializer.serialize` and friends: `encoder.encodeX(value)`.
fn primitive_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::PrimitiveSerializer(kind)) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_iae("Unknown primitive serializer")));
    };
    if args[2].is_null() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let (name, sig, value) = match (kind, boxed(vm, args[2])) {
        (PrimitiveSerializerKind::String, _) => ("encodeString", "(Ljava/lang/String;)V", args[2]),
        (PrimitiveSerializerKind::Int, Some(Native::IntBox(v))) => {
            ("encodeInt", "(I)V", JValue::Int(v))
        }
        (PrimitiveSerializerKind::Long, Some(Native::LongBox(v))) => {
            ("encodeLong", "(J)V", JValue::Long(v))
        }
        (PrimitiveSerializerKind::Long, Some(Native::IntBox(v))) => {
            ("encodeLong", "(J)V", JValue::Long(v.into()))
        }
        (PrimitiveSerializerKind::Float, Some(Native::FloatBox(v))) => {
            ("encodeFloat", "(F)V", JValue::Float(v))
        }
        (PrimitiveSerializerKind::Double, Some(Native::DoubleBox(v))) => {
            ("encodeDouble", "(D)V", JValue::Double(v))
        }
        (PrimitiveSerializerKind::Double, Some(Native::FloatBox(v))) => {
            ("encodeDouble", "(D)V", JValue::Double(v.into()))
        }
        _ => {
            return Err(NatErr::Throw(vm.throwable_of(
                "Ljava/lang/ClassCastException;",
                "Value does not match its serializer",
            )))
        }
    };
    vm.invoke_virtual_args(args[1], name, sig, vec![value])
        .map_err(thrown)?;
    Ok(JValue::Null)
}

/// `ObjectSerializer(serialName, objectInstance, annotations)`: keeps both,
/// with the same opaque payload the VM gives other plugin serializers.
fn object_serializer_init(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Obj(this) = args[0] else {
        return Err(NatErr::Throw(vm.err_npe()));
    };
    let object = &mut vm.arena.objects[this as usize];
    object.native = Some(Native::Opaque);
    object.fields = vec![args[1], args[2]];
    Ok(JValue::Null)
}

fn object_field(vm: &Vm, this: JValue, index: usize) -> JValue {
    match this {
        JValue::Obj(id) => vm.arena.objects[id as usize]
            .fields
            .get(index)
            .copied()
            .unwrap_or(JValue::Null),
        JValue::Null | JValue::Int(_) | JValue::Long(_) | JValue::Float(_) | JValue::Double(_) => {
            JValue::Null
        }
    }
}

fn object_descriptor(vm: &mut Vm, args: &[JValue]) -> R {
    let name = object_field(vm, args[0], 0);
    let name = vm.str_of_jvalue(name).unwrap_or_default();
    vm.alloc_native(
        DESCRIPTOR,
        Native::SerialDescriptor {
            name,
            elements: vec![],
            element_annotations: vec![],
        },
    )
    .map_err(NatErr::Fatal)
}

/// Upstream: `encoder.beginStructure(descriptor).endStructure(descriptor)`.
fn object_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    if args[1].is_null() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let descriptor = object_descriptor(vm, args)?;
    let composite = vm
        .invoke_virtual_args(args[1], "beginStructure", BEGIN, vec![descriptor])
        .map_err(thrown)?;
    if composite.is_null() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    vm.invoke_virtual_args(composite, "endStructure", END, vec![descriptor])
        .map_err(thrown)?;
    Ok(JValue::Null)
}

/// An `object` has no state to read: the decoders here are tree based, so
/// leaving its (empty) structure unread does not shift later fields.
fn object_deserialize(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(object_field(vm, args[0], 1))
}

const ELEMENT: &str = "(Lkotlinx/serialization/descriptors/SerialDescriptor;ILkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)V";

/// Items of a collection value, without iterating copies of known payloads.
fn items_of(vm: &mut Vm, value: JValue) -> Result<Vec<JValue>, NatErr> {
    use dexvm::vm::object::ArrayData;
    match vm.payload_of(value) {
        Some(
            Native::List(items)
            | Native::Set(items)
            | Native::ArrayDeque(items)
            | Native::SFilterList(items),
        ) => Ok(items),
        Some(Native::Array(ArrayData::Obj(items))) => Ok(items),
        _ => {
            let iterator = vm
                .invoke_virtual(value, "iterator", "()Ljava/util/Iterator;")
                .map_err(thrown)?;
            let mut items = Vec::new();
            while vm
                .invoke_virtual(iterator, "hasNext", "()Z")
                .map_err(thrown)?
                .as_int()
                != 0
            {
                if items.len() >= 100_000 {
                    return Err(NatErr::Fatal(JvmError::BudgetExceeded));
                }
                items.push(
                    vm.invoke_virtual(iterator, "next", "()Ljava/lang/Object;")
                        .map_err(thrown)?,
                );
            }
            Ok(items)
        }
    }
}

/// Upstream `CollectionSerializer.serialize`: `beginCollection(descriptor,
/// size)`, one `encodeSerializableElement` per item, then `endStructure`.
fn list_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::ArrayListSerializer { child }) = vm.payload_of(args[0]) else {
        return Err(NatErr::Throw(vm.err_iae("Unknown list serializer")));
    };
    if args[1].is_null() || args[2].is_null() {
        return Err(NatErr::Throw(vm.err_npe()));
    }
    let root = args[0].as_obj() as usize;
    let base = vm.arena.objects[root].fields.len();
    let result = (|| {
        let descriptor = super::serialization_compat::list_descriptor(vm, &args[..1])?;
        vm.arena.objects[root].fields.push(descriptor);
        let items = items_of(vm, args[2])?;
        vm.arena.objects[root].fields.extend(items.iter().copied());
        let size = JValue::Int(i32::try_from(items.len()).unwrap_or(i32::MAX));
        let begin = "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Lkotlinx/serialization/encoding/CompositeEncoder;";
        let composite = vm
            .invoke_virtual_args(args[1], "beginCollection", begin, vec![descriptor, size])
            .map_err(thrown)?;
        if composite.is_null() {
            return Err(NatErr::Throw(vm.err_npe()));
        }
        vm.arena.objects[root].fields.push(composite);
        for (index, item) in items.into_iter().enumerate() {
            let index = JValue::Int(index as i32);
            vm.invoke_virtual_args(
                composite,
                "encodeSerializableElement",
                ELEMENT,
                vec![descriptor, index, child, item],
            )
            .map_err(thrown)?;
        }
        vm.invoke_virtual_args(composite, "endStructure", END, vec![descriptor])
            .map_err(thrown)?;
        Ok(JValue::Null)
    })();
    vm.arena.objects[root].fields.truncate(base);
    result
}

/// `LinkedHashSetSerializer.serialize`: a set encodes as its elements in
/// order, as a list does.
fn set_serialize(vm: &mut Vm, args: &[JValue]) -> R {
    let child = vm.arena.objects[args[0].as_obj() as usize]
        .fields
        .first()
        .copied()
        .unwrap_or(JValue::Null);
    if child.is_null() || args[1].is_null() || args[2].is_null() {
        return Err(NatErr::Throw(vm.err_iae("Unknown set serializer")));
    }
    // The JSON encoder builds objects only: encode each element as a member,
    // then keep the members' values as the array.
    if let JValue::Obj(encoder) = args[1] {
        if matches!(vm.payload_of(args[1]), Some(Native::JsonEncoder { .. })) {
            let root = args[0].as_obj() as usize;
            let base = vm.arena.objects[root].fields.len();
            let result = (|| {
                let items = items_of(vm, args[2])?;
                vm.arena.objects[root].fields.extend(items.iter().copied());
                if let Some(Native::JsonEncoder { value, elements }) =
                    vm.arena.objects[encoder as usize].native.as_mut()
                {
                    *value = None;
                    elements.clear();
                }
                for (index, item) in items.into_iter().enumerate() {
                    vm.invoke_virtual_args(
                        args[1],
                        "encodeSerializableElement",
                        ELEMENT,
                        vec![JValue::Null, JValue::Int(index as i32), child, item],
                    )
                    .map_err(thrown)?;
                }
                if let Some(Native::JsonEncoder { value, elements }) =
                    vm.arena.objects[encoder as usize].native.as_mut()
                {
                    let values = std::mem::take(elements)
                        .into_iter()
                        .map(|(_, v)| v)
                        .collect();
                    *value = Some(dexvm::vm::object::JsonVal::Array(values));
                }
                Ok(JValue::Null)
            })();
            vm.arena.objects[root].fields.truncate(base);
            return result;
        }
    }
    let list = vm
        .alloc_native(
            "Lkotlinx/serialization/internal/ArrayListSerializer;",
            Native::ArrayListSerializer { child },
        )
        .map_err(NatErr::Fatal)?;
    list_serialize(vm, &[list, args[1], args[2]])
}

/// Value-class descriptors are plugin descriptors that report `isInline`.
fn inline_descriptor_is_inline(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Int(1))
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // Load the bundled class first so these replace its invoke-super bodies.
    // A VM without the support library (unit tests) synthesizes the class.
    let _ = vm.ensure_class_by_desc(ABSTRACT_ENCODER);
    for (name, sig, f) in [
        ("encodeNotNullMark", "()V", encode_not_null_mark as dexvm::vm::NativeFn),
        ("beginCollection", "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Lkotlinx/serialization/encoding/CompositeEncoder;", begin_collection),
        ("encodeSerializableValue", "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)V", encode_serializable_value),
        ("encodeNullableSerializableValue", "(Lkotlinx/serialization/SerializationStrategy;Ljava/lang/Object;)V", encode_nullable_serializable_value),
        ("shouldEncodeElementDefault", "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Z", should_encode_element_default),
    ] {
        vm.register_native(NativeEntry { class: ABSTRACT_ENCODER, name, sig, instance: true, f })?;
    }
    for class in [
        "Lkotlinx/serialization/internal/StringSerializer;",
        "Lkotlinx/serialization/internal/IntSerializer;",
        "Lkotlinx/serialization/internal/LongSerializer;",
        "Lkotlinx/serialization/internal/FloatSerializer;",
        "Lkotlinx/serialization/internal/DoubleSerializer;",
    ] {
        vm.register_native(NativeEntry {
            class,
            name: "serialize",
            sig: SERIALIZE,
            instance: true,
            f: primitive_serialize,
        })?;
    }
    vm.register_native(NativeEntry {
        class: "Lkotlinx/serialization/internal/ArrayListSerializer;",
        name: "serialize",
        sig: SERIALIZE,
        instance: true,
        f: list_serialize,
    })?;
    vm.register_native(NativeEntry {
        class: "Lkotlinx/serialization/internal/LinkedHashSetSerializer;",
        name: "serialize",
        sig: SERIALIZE,
        instance: true,
        f: set_serialize,
    })?;
    for (name, sig, f) in [
        (
            "<init>",
            "(Ljava/lang/String;Ljava/lang/Object;[Ljava/lang/annotation/Annotation;)V",
            object_serializer_init as dexvm::vm::NativeFn,
        ),
        (
            "getDescriptor",
            "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
            object_descriptor,
        ),
        ("serialize", SERIALIZE, object_serialize),
        (
            "deserialize",
            "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
            object_deserialize,
        ),
    ] {
        vm.register_native(NativeEntry {
            class: OBJECT_SERIALIZER,
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    // Upstream InlineClassDescriptor extends PluginGeneratedSerialDescriptor;
    // keep its layout so element names, descriptors and annotations resolve.
    const INLINE: &str = "Lkotlinx/serialization/internal/InlineClassDescriptor;";
    use super::serialization_compat::{descriptor_add_element, descriptor_init};
    for (name, sig, f) in [
        (
            "<init>",
            "(Ljava/lang/String;Lkotlinx/serialization/internal/GeneratedSerializer;)V",
            descriptor_init as dexvm::vm::NativeFn,
        ),
        (
            "addElement",
            "(Ljava/lang/String;Z)V",
            descriptor_add_element,
        ),
        ("isInline", "()Z", inline_descriptor_is_inline),
    ] {
        vm.register_native(NativeEntry {
            class: INLINE,
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    let inline = vm.ensure_class_by_desc(INLINE)?;
    let parent = vm.ensure_class_by_desc(DESCRIPTOR)?;
    vm.classes[inline as usize].superclass = Some(parent);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;

    const RECORDER: &str = "Ltest/RecordingEncoder;";
    thread_local! { static LOG: RefCell<Vec<String>> = const { RefCell::new(Vec::new()) }; }
    fn log(entry: String) {
        LOG.with(|log| log.borrow_mut().push(entry));
    }
    fn element(vm: &mut Vm, args: &[JValue]) -> R {
        log(format!("element {}", args[2].as_int()));
        let _ = vm;
        Ok(JValue::Int(1))
    }
    fn value(vm: &mut Vm, args: &[JValue]) -> R {
        let text = match vm.payload_of(args[1]) {
            Some(Native::IntBox(v)) => v.to_string(),
            Some(Native::LongBox(v)) => format!("{v}L"),
            _ => vm.str_of_jvalue(args[1]).unwrap_or_else(|| "?".into()),
        };
        log(format!("value {text}"));
        Ok(JValue::Null)
    }
    fn null(_: &mut Vm, _: &[JValue]) -> R {
        log("null".into());
        Ok(JValue::Null)
    }
    fn begin(vm: &mut Vm, args: &[JValue]) -> R {
        let name = match vm.payload_of(args[1]) {
            Some(Native::SerialDescriptor { name, .. }) => name,
            _ => "?".into(),
        };
        log(format!("begin {name}"));
        Ok(args[0])
    }
    fn end(_: &mut Vm, _: &[JValue]) -> R {
        log("end".into());
        Ok(JValue::Null)
    }

    fn vm() -> Vm {
        let dex =
            dexvm::dex::DexFile::parse(include_bytes!("../support/serialization-decoder.dex"))
                .unwrap();
        let mut vm = Vm::new(vec![dex], Box::new(std::io::sink())).unwrap();
        super::super::java_compat::install(&mut vm).unwrap();
        super::super::kotlin_runtime_compat::install(&mut vm).unwrap();
        install(&mut vm).unwrap();
        for (name, sig, f) in [
            (
                "encodeElement",
                "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Z",
                element as dexvm::vm::NativeFn,
            ),
            ("encodeValue", "(Ljava/lang/Object;)V", value),
            ("encodeNull", "()V", null),
            ("beginStructure", BEGIN, begin),
            ("endStructure", END, end),
        ] {
            vm.register_native(NativeEntry {
                class: RECORDER,
                name,
                sig,
                instance: true,
                f,
            })
            .unwrap();
        }
        let parent = vm.ensure_class_by_desc(ABSTRACT_ENCODER).unwrap();
        let recorder = vm.ensure_class_by_desc(RECORDER).unwrap();
        vm.classes[recorder as usize].superclass = Some(parent);
        vm
    }

    #[test]
    fn extension_encoders_reach_upstream_element_methods_and_interface_defaults() {
        LOG.with(|log| log.borrow_mut().clear());
        let mut vm = vm();
        let encoder = vm.alloc_native(RECORDER, Native::Opaque).unwrap();
        let descriptor = vm
            .alloc_native(
                DESCRIPTOR,
                Native::SerialDescriptor {
                    name: "Request".into(),
                    elements: vec![],
                    element_annotations: vec![],
                },
            )
            .unwrap();
        let text = vm.alloc_string("abc");
        vm.invoke_virtual_args(
            encoder,
            "encodeStringElement",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;ILjava/lang/String;)V",
            vec![descriptor, JValue::Int(0), text],
        )
        .unwrap();
        let int_serializer = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/IntSerializer;",
                Native::PrimitiveSerializer(PrimitiveSerializerKind::Int),
            )
            .unwrap();
        let five = vm
            .alloc_native("Ljava/lang/Integer;", Native::IntBox(5))
            .unwrap();
        let element_sig = ELEMENT;
        vm.invoke_virtual_args(
            encoder,
            "encodeSerializableElement",
            element_sig,
            vec![descriptor, JValue::Int(1), int_serializer, five],
        )
        .unwrap();
        let long_serializer = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/LongSerializer;",
                Native::PrimitiveSerializer(PrimitiveSerializerKind::Long),
            )
            .unwrap();
        let seven = vm
            .alloc_native("Ljava/lang/Long;", Native::LongBox(7))
            .unwrap();
        vm.invoke_virtual_args(
            encoder,
            "encodeNullableSerializableElement",
            element_sig,
            vec![descriptor, JValue::Int(2), long_serializer, seven],
        )
        .unwrap();
        vm.invoke_virtual_args(
            encoder,
            "encodeNullableSerializableElement",
            element_sig,
            vec![descriptor, JValue::Int(3), long_serializer, JValue::Null],
        )
        .unwrap();
        let keep = vm
            .invoke_virtual_args(
                encoder,
                "shouldEncodeElementDefault",
                "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Z",
                vec![descriptor, JValue::Int(0)],
            )
            .unwrap();
        assert_eq!(keep.as_int(), 1);
        let composite = vm
            .invoke_virtual_args(encoder, "beginCollection", "(Lkotlinx/serialization/descriptors/SerialDescriptor;I)Lkotlinx/serialization/encoding/CompositeEncoder;", vec![descriptor, JValue::Int(4)])
            .unwrap();
        assert_eq!(composite, encoder);
        let entries = LOG.with(|log| log.borrow().clone());
        assert_eq!(
            entries,
            [
                "element 0",
                "value abc",
                "element 1",
                "value 5",
                "element 2",
                "value 7L",
                "element 3",
                "null",
                "begin Request"
            ]
        );
    }

    #[test]
    fn object_declarations_encode_an_empty_structure_and_decode_to_the_instance() {
        LOG.with(|log| log.borrow_mut().clear());
        let mut vm = vm();
        let serializer = vm.alloc_native(OBJECT_SERIALIZER, Native::Opaque).unwrap();
        let name = vm.alloc_string("app.Query.All");
        let instance = vm
            .alloc_native("Ljava/lang/Object;", Native::Opaque)
            .unwrap();
        object_serializer_init(&mut vm, &[serializer, name, instance, JValue::Null]).unwrap();
        let encoder = vm.alloc_native(RECORDER, Native::Opaque).unwrap();
        vm.invoke_virtual_args(serializer, "serialize", SERIALIZE, vec![encoder, instance])
            .unwrap();
        assert_eq!(
            LOG.with(|log| log.borrow().clone()),
            ["begin app.Query.All", "end"]
        );
        let decoded = vm
            .invoke_virtual_args(
                serializer,
                "deserialize",
                "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
                vec![JValue::Null],
            )
            .unwrap();
        assert_eq!(decoded, instance);
        assert!(matches!(
            object_serialize(&mut vm, &[serializer, JValue::Null, instance]),
            Err(NatErr::Throw(_))
        ));
    }

    #[test]
    fn lists_encode_as_a_sized_collection_of_elements() {
        LOG.with(|log| log.borrow_mut().clear());
        let mut vm = vm();
        let child = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/StringSerializer;",
                Native::PrimitiveSerializer(PrimitiveSerializerKind::String),
            )
            .unwrap();
        let serializer = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/ArrayListSerializer;",
                Native::ArrayListSerializer { child },
            )
            .unwrap();
        let (a, b) = (vm.alloc_string("a"), vm.alloc_string("b"));
        let list = vm
            .alloc_native("Ljava/util/ArrayList;", Native::List(vec![a, b]))
            .unwrap();
        let encoder = vm.alloc_native(RECORDER, Native::Opaque).unwrap();
        vm.invoke_virtual_args(serializer, "serialize", SERIALIZE, vec![encoder, list])
            .unwrap();
        assert_eq!(
            LOG.with(|log| log.borrow().clone()),
            [
                "begin kotlin.collections.ArrayList",
                "element 0",
                "value a",
                "element 1",
                "value b",
                "end"
            ]
        );
        assert!(vm.arena.objects[serializer.as_obj() as usize]
            .fields
            .is_empty());
    }

    #[test]
    fn inline_class_descriptors_answer_the_plugin_descriptor_questions() {
        let mut vm = vm();
        // Registered on the parent by the runtime's serialization table.
        let not_nullable: dexvm::vm::NativeFn = |_, _| Ok(JValue::Int(0));
        vm.register_native(NativeEntry {
            class: DESCRIPTOR,
            name: "isNullable",
            sig: "()Z",
            instance: true,
            f: not_nullable,
        })
        .unwrap();
        let descriptor = vm
            .alloc_native(
                "Lkotlinx/serialization/internal/InlineClassDescriptor;",
                Native::Opaque,
            )
            .unwrap();
        let name = vm.alloc_string("app.Id");
        vm.invoke_virtual_args(
            descriptor,
            "<init>",
            "(Ljava/lang/String;Lkotlinx/serialization/internal/GeneratedSerializer;)V",
            vec![name, JValue::Null],
        )
        .unwrap();
        let element = vm.alloc_string("value");
        vm.invoke_virtual_args(
            descriptor,
            "addElement",
            "(Ljava/lang/String;Z)V",
            vec![element, JValue::Int(0)],
        )
        .unwrap();
        assert_eq!(
            vm.invoke_virtual(descriptor, "isInline", "()Z")
                .unwrap()
                .as_int(),
            1
        );
        assert_eq!(
            vm.invoke_virtual(descriptor, "isNullable", "()Z")
                .unwrap()
                .as_int(),
            0
        );
        assert!(
            matches!(vm.payload_of(descriptor), Some(Native::SerialDescriptor { elements, .. }) if elements == ["value"])
        );
    }
}
