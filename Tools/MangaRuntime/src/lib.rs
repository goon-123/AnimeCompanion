//! On-device Keiyoushi APK execution. The Swift host owns networking and storage.
use base64::{engine::general_purpose::STANDARD, Engine};
use dexvm::keiyoushi::{Chapter, HttpData, HttpResp, Keiyoushi, Manga, Source};
use dexvm::permission::{FilesystemPermission, NetworkPermission, Permission, ProcessPermission};
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;
use serde::Deserialize;
use serde_json::{json, Value};
use std::ffi::{c_char, c_void, CStr, CString};
use std::io::Cursor;
use std::panic::{catch_unwind, AssertUnwindSafe};

const MAX_APK: usize = 32 * 1024 * 1024;
const MAX_EXPANDED: u64 = 96 * 1024 * 1024;

mod android_data_compat;
mod array_compat;
mod authenticator_compat;
mod browser_compat;
mod cancellable_compat;
mod canvas_text_compat;
mod catalog_gap_compat;
mod chapter_wire;
mod charset_compat;
mod collection_compat;
#[cfg(test)]
mod collection_extension_tests;
#[cfg(test)]
mod comix_tests;
mod continuation_compat;
mod coroutine_compat;
mod coroutine_event_compat;
mod date_amount_compat;
mod date_compat;
mod date_fields_compat;
mod date_parts_compat;
mod date_zone_compat;
#[cfg(test)]
mod debug_probe_tests;
mod diagnostics;
mod duration_compat;
mod encoder_compat;
mod executable_reflection_compat;
mod extension_gap_compat;
mod file_compat;
#[cfg(test)]
mod filter_tests;
mod filter_wire;
mod graphics_compat;
mod headers_compat;
mod http_query_compat;
mod http_wire;
mod image_filter_compat;
mod image_io_compat;
mod iso_date_compat;
mod java_compat;
#[cfg(test)]
mod java_kotlin_extension_tests;
mod java_math_compat;
mod json_compat;
mod json_serializer_compat;
mod jsoup_compat;
mod jsoup_xml_compat;
mod keiyoushi_runtime_compat;
mod kotlin_base64_compat;
mod kotlin_collection_compat;
mod kotlin_runtime_compat;
mod kotlin_text_compat;
mod kotlin_type_compat;
mod listed_gap_compat;
#[cfg(test)]
mod listed_source_tests;
#[cfg(test)]
mod live_probe_tests;
mod local_date_compat;
mod locale_compat;
mod lock_wait_compat;
mod lru_cache_compat;
mod manga_wire;
#[cfg(test)]
mod mangafire_tests;
mod message_digest_compat;
mod method_reflection_compat;
mod multipart_compat;
mod number_format_compat;
mod okio_binary_compat;
mod okio_compat;
mod okio_peek_compat;
mod platform_compat;
mod platform_gap_compat;
mod property_reference_compat;
mod proto_encode_compat;
mod proxy_compat;
mod public_suffix_compat;
mod quickjs_compat;
mod redirect_compat;
mod reflection_annotations;
mod reflection_compat;
mod regex_compat;
mod request_body_compat;
mod request_tag_compat;
#[cfg(test)]
mod requested_source_tests;
mod response_body_compat;
mod response_budget_compat;
#[cfg(test)]
mod search_regression_tests;
mod security_compat;
mod sequence_compat;
mod serialization_compat;
mod serialization_elements_compat;
mod session_cache;
mod shared_gap_compat;
#[cfg(test)]
mod shared_jvm_extension_tests;
#[cfg(test)]
mod shared_jvm_probe_tests;
mod site_check_compat;
mod source_framework_compat;
mod source_settings;
mod time_source_compat;
mod time_unit_compat;
mod uri_compat;
mod url_resolve_compat;
mod vararg_null_compat;
use serialization_compat::*;

#[cfg(test)]
mod compatibility_inventory;
#[cfg(test)]
mod compatibility_tests;
#[cfg(test)]
mod date_extension_tests;
#[cfg(test)]
mod extension_reader_tests;
#[cfg(test)]
mod framework_extension_tests;
#[cfg(test)]
mod hentainexus_tests;
#[cfg(test)]
mod http_body_tests;
#[cfg(test)]
mod json_extension_tests;
#[cfg(test)]
mod kotlin_extension_tests;
mod kotlin_helpers_compat;
#[cfg(test)]
mod network_extension_tests;
mod scan_gaps_compat;
mod string_view_compat;
mod text_index_compat;
mod unsafe_compat;

// The extension supplies these functional-interface implementations itself.
// Register the host type so DEX lambdas can resolve their Java 8 interfaces;
// invoking an unimplemented abstract method must fail, never return fake data.
fn abstract_function(_vm: &mut Vm, _args: &[JValue]) -> Result<JValue, NatErr> {
    Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
        "Unimplemented Java functional interface".into(),
    )))
}

// App-owned task lifecycle and error retention for the interpreted guest thread.
fn coroutine_async(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    coroutine_compat::async_task(vm, args)
}
fn coroutine_await(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    coroutine_compat::await_task(vm, args)
}

fn install_host_fields(vm: &mut Vm) -> Result<(), dexvm::vm::error::JvmError> {
    let owner = vm.ensure_class_by_desc("Lkotlin/time/Instant;")?;
    let name = vm.intern("Companion");
    let ty = vm.intern("Lkotlin/time/Instant$Companion;");
    if !vm.classes[owner as usize]
        .static_fields
        .contains_key(&(name, ty))
    {
        let value = vm.alloc_native(
            "Lkotlin/time/Instant$Companion;",
            dexvm::vm::object::Native::Opaque,
        )?;
        let class = &mut vm.classes[owner as usize];
        let offset = class.statics.len() as u32;
        class.statics.push(value);
        class.statics_lazy.push(None);
        class.static_fields.insert((name, ty), (owner, offset));
    }
    Ok(())
}
fn compute_if_absent(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let existing = vm
        .invoke_virtual_args(
            args[0],
            "get",
            "(Ljava/lang/Object;)Ljava/lang/Object;",
            vec![args[1]],
        )
        .map_err(NatErr::Fatal)?;
    if !existing.is_null() {
        return Ok(existing);
    }
    let value = vm
        .invoke_virtual_args(
            args[2],
            "apply",
            "(Ljava/lang/Object;)Ljava/lang/Object;",
            vec![args[1]],
        )
        .map_err(NatErr::Fatal)?;
    if !value.is_null() {
        vm.invoke_virtual_args(
            args[0],
            "put",
            "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
            vec![args[1], value],
        )
        .map_err(NatErr::Fatal)?;
    }
    Ok(value)
}
fn descriptor_kind(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let name = vm
        .invoke_virtual(args[0], "getSerialName", "()Ljava/lang/String;")
        .map_err(NatErr::Fatal)?;
    let name = vm.str_of_jvalue(name).unwrap_or_default();
    let class = match serialization_compat::base_name(&name) {
        "kotlin.String"
        | "kotlinx.serialization.json.JsonPrimitive"
        | "kotlinx.serialization.json.JsonLiteral" => {
            "Lkotlinx/serialization/descriptors/PrimitiveKind$STRING;"
        }
        "kotlin.Int" => "Lkotlinx/serialization/descriptors/PrimitiveKind$INT;",
        "kotlin.Long" => "Lkotlinx/serialization/descriptors/PrimitiveKind$LONG;",
        "kotlin.Boolean" => "Lkotlinx/serialization/descriptors/PrimitiveKind$BOOLEAN;",
        "kotlin.Float" => "Lkotlinx/serialization/descriptors/PrimitiveKind$FLOAT;",
        "kotlin.Double" => "Lkotlinx/serialization/descriptors/PrimitiveKind$DOUBLE;",
        "kotlin.collections.ArrayList"
        | "kotlin.collections.LinkedHashSet"
        | "kotlin.ByteArray"
        | "kotlinx.serialization.json.JsonArray" => {
            "Lkotlinx/serialization/descriptors/StructureKind$LIST;"
        }
        "kotlin.collections.LinkedHashMap" | "kotlinx.serialization.json.JsonObject" => {
            "Lkotlinx/serialization/descriptors/StructureKind$MAP;"
        }
        "kotlinx.serialization.json.JsonElement" => {
            "Lkotlinx/serialization/descriptors/PolymorphicKind$SEALED;"
        }
        "kotlinx.serialization.json.JsonNull" => {
            "Lkotlinx/serialization/descriptors/SerialKind$ENUM;"
        }
        _ => "Lkotlinx/serialization/descriptors/StructureKind$CLASS;",
    };
    let field = dexvm::vm::FieldRef {
        class_desc: vm.intern(class),
        name: vm.intern("INSTANCE"),
        ty: vm.intern(class),
    };
    vm.static_field_get(field).map_err(NatErr::Fatal)
}
fn element_annotations(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let JValue::Int(index) = args[1] else {
        return Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
            "Invalid descriptor index".into(),
        )));
    };
    let annotations = match vm.payload_of(args[0]) {
        Some(dexvm::vm::object::Native::SerialDescriptor {
            element_annotations,
            ..
        }) => element_annotations.get(index as usize).cloned(),
        _ => None,
    }
    .ok_or_else(|| {
        NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
            "Descriptor index out of range".into(),
        ))
    })?;
    vm.alloc_native(
        "Ljava/util/ArrayList;",
        dexvm::vm::object::Native::List(annotations),
    )
    .map_err(NatErr::Fatal)
}
fn progression_iterator(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::Native;
    let (first, last, step) = match vm.payload_of(args[0]) {
        Some(Native::IntProgression(a, b, c)) => (a, b, c),
        Some(Native::IntRange(a, b)) => (a, b, 1),
        _ => {
            return Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
                "Invalid integer progression".into(),
            )))
        }
    };
    if step == 0 {
        return Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
            "Zero progression step".into(),
        )));
    }
    let iterator = vm
        .alloc_native(
            "Lkotlin/collections/IntIterator;",
            Native::IntProgression(first, last, step),
        )
        .map_err(NatErr::Fatal)?;
    vm.arena.objects[iterator.as_obj() as usize]
        .fields
        .push(JValue::Int(i32::from(if step > 0 {
            first <= last
        } else {
            first >= last
        })));
    Ok(iterator)
}
fn integer_iterator_has_next(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let object = &vm.arena.objects[args[0].as_obj() as usize];
    if let Some(value) = object.fields.first() {
        return Ok(*value);
    }
    match object.native {
        Some(dexvm::vm::object::Native::IntRange(first, last)) => {
            Ok(JValue::Int(i32::from(first <= last)))
        }
        _ => Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
            "Invalid integer iterator".into(),
        ))),
    }
}
fn integer_iterator_next(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    if integer_iterator_has_next(vm, args)?.is_zero() {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/util/NoSuchElementException;",
            "Integer iterator is exhausted",
        )));
    }
    let object = &mut vm.arena.objects[args[0].as_obj() as usize];
    let (first, last, step) = match object.native {
        Some(dexvm::vm::object::Native::IntProgression(a, b, c)) => (a, b, c),
        Some(dexvm::vm::object::Native::IntRange(a, b)) => (a, b, 1),
        _ => {
            return Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
                "Invalid integer iterator".into(),
            )))
        }
    };
    let next = i64::from(first) + i64::from(step);
    let more = if step > 0 {
        next <= i64::from(last)
    } else {
        next >= i64::from(last)
    };
    object.native = Some(dexvm::vm::object::Native::IntProgression(
        if more { next as i32 } else { first },
        last,
        step,
    ));
    object.fields = vec![JValue::Int(i32::from(more))];
    Ok(JValue::Int(first))
}
fn integer_iterator_boxed(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let value = integer_iterator_next(vm, args)?.as_int();
    vm.alloc_native(
        "Ljava/lang/Integer;",
        dexvm::vm::object::Native::IntBox(value),
    )
    .map_err(NatErr::Fatal)
}
// The pinned host maps Regex.findAll$default to a single MatchResult. Sequence
// operations need every match. Materialize the host's collection representation
// with an aggregate bound instead of returning a malformed sequence.
//
// Each match keeps only its own span of the text (from its first group to its
// last), with the span's UTF-16 offset and the following match in its fields
// (see `regex_compat::span_base`). A copy of the whole text per match stopped
// Infinite-Scan after a few matches in its multi-megabyte script.
fn regex_find_all(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::{MatcherState, Native};
    let invalid = || {
        NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
            "Invalid regex sequence".into(),
        ))
    };
    let re = match vm.arena.objects[args[0].as_obj() as usize].native.as_ref() {
        Some(Native::Pattern { re, .. }) => re.clone(),
        _ => return Err(invalid()),
    };
    let text = vm.str_of_jvalue(args[1]).ok_or_else(invalid)?;
    let start = args[2].as_int();
    if start < 0 || start as usize > text.encode_utf16().count() {
        return Err(invalid());
    }
    vm.budget -= text.len() as i64;
    let mut utf16 = 0;
    let byte_start = text
        .char_indices()
        .find_map(|(byte, ch)| {
            let hit = utf16 >= start as usize;
            utf16 += ch.len_utf16();
            hit.then_some(byte)
        })
        .unwrap_or(text.len());
    let mut items: Vec<JValue> = Vec::new();
    let mut kept = 0usize;
    // UTF-16 length of text[..cursor.0], counted forward as matches advance.
    let mut cursor = (0usize, 0usize);
    for matched in re.captures_iter(&text) {
        let matched = matched.map_err(|_| invalid())?;
        let range = matched.get(0).ok_or_else(invalid)?;
        if range.start() < byte_start {
            continue;
        }
        let groups: Vec<Option<(usize, usize)>> = (0..matched.len())
            .map(|i| matched.get(i).map(|m| (m.start(), m.end())))
            .collect();
        let lo = groups
            .iter()
            .flatten()
            .map(|g| g.0)
            .min()
            .unwrap_or(range.start());
        let hi = groups
            .iter()
            .flatten()
            .map(|g| g.1)
            .max()
            .unwrap_or(range.end());
        kept += hi - lo;
        if items.len() >= 10000 || kept > 32_000_000 {
            return Err(invalid());
        }
        if lo < cursor.0 {
            cursor = (0, 0);
        }
        cursor = (lo, cursor.1 + text[cursor.0..lo].encode_utf16().count());
        vm.budget -= (hi - lo) as i64 + 16;
        if vm.budget <= 0 {
            return Err(NatErr::Fatal(dexvm::vm::error::JvmError::BudgetExceeded));
        }
        let shift = |g: (usize, usize)| (g.0 - lo, g.1 - lo);
        let state = MatcherState {
            pattern: re.clone(),
            text: text[lo..hi].to_string(),
            pos: range.end() - lo,
            last: Some(shift((range.start(), range.end()))),
            groups: groups.iter().map(|g| g.map(shift)).collect(),
        };
        let item = vm
            .alloc_native("Lkotlin/text/MatcherMatchResult;", Native::Matcher(state))
            .map_err(NatErr::Fatal)?;
        vm.arena.objects[item.as_obj() as usize].fields =
            vec![JValue::Int(cursor.1 as i32), JValue::Null];
        if let Some(JValue::Obj(previous)) = items.last() {
            vm.arena.objects[*previous as usize].fields[1] = item;
        }
        items.push(item);
    }
    vm.alloc_native("Ljava/util/ArrayList;", Native::List(items))
        .map_err(NatErr::Fatal)
}
fn regex_find_all_default(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    regex_find_all(
        vm,
        &[
            args[0],
            args[1],
            if args[3].as_int() & 2 != 0 {
                JValue::Int(0)
            } else {
                args[2]
            },
        ],
    )
}
fn image_url_request(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    use dexvm::vm::object::Native;
    let Some(Native::SPPage { url, .. }) = vm.payload_of(args[1]) else {
        return Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
            "Invalid source page".into(),
        )));
    };
    let headers = vm
        .invoke_virtual(args[0], "getHeaders", "()Lokhttp3/Headers;")
        .map_err(NatErr::Fatal)?;
    let Some(Native::Headers(headers)) = vm.payload_of(headers) else {
        return Err(NatErr::Fatal(dexvm::vm::error::JvmError::Resolution(
            "Invalid source headers".into(),
        )));
    };
    vm.alloc_native(
        "Lokhttp3/Request;",
        Native::Request {
            url,
            method: "GET".into(),
            headers,
            body: None,
        },
    )
    .map_err(NatErr::Fatal)
}
static FUNCTION_INTERFACES: &[NativeEntry] = &[
    NativeEntry { class: "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;", name: "addElement", sig: "(Ljava/lang/String;Z)V", instance: true, f: descriptor_add_element },
    NativeEntry { class: "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;", name: "isElementOptional", sig: "(I)Z", instance: true, f: descriptor_element_optional },
    NativeEntry { class: "Lokio/BufferedSource;", name: "readUtf8", sig: "(J)Ljava/lang/String;", instance: true, f: buffered_read_utf8 },
    NativeEntry { class: "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;", name: "isInline", sig: "()Z", instance: true, f: descriptor_not_nullable },
    NativeEntry { class: "Lkotlinx/serialization/internal/ArrayListSerializer;", name: "getDescriptor", sig: "()Lkotlinx/serialization/descriptors/SerialDescriptor;", instance: true, f: list_descriptor },
    NativeEntry { class: "Lkotlinx/serialization/internal/ArrayListSerializer;", name: "deserialize", sig: "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;", instance: true, f: list_deserialize },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/AbstractCollectionSerializer;",
        name: "merge",
        sig: "(Lkotlinx/serialization/encoding/Decoder;Ljava/lang/Object;)Ljava/lang/Object;",
        instance: true,
        f: unsupported_serialization,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/builtins/BuiltinSerializersKt;",
        name: "ByteArraySerializer",
        sig: "()Lkotlinx/serialization/KSerializer;",
        instance: false,
        f: byte_array_serializer,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/ByteArraySerializer;",
        name: "getDescriptor",
        sig: "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
        instance: true,
        f: serialization_compat::byte_array_descriptor,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/ByteArraySerializer;",
        name: "deserialize",
        sig: "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
        instance: true,
        f: unsupported_serialization,
    },
    NativeEntry {
        class: "Lokio/BufferedSource;",
        name: "readByte",
        sig: "()B",
        instance: true,
        f: buffered_read_byte,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/encoding/AbstractDecoder;",
        name: "decodeSequentially",
        sig: "()Z",
        instance: true,
        f: descriptor_not_nullable,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/encoding/AbstractDecoder;",
        name: "decodeSerializableValue",
        sig: "(Lkotlinx/serialization/DeserializationStrategy;)Ljava/lang/Object;",
        instance: true,
        f: decode_serializable_value,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/modules/SerializersModuleBuildersKt;",
        name: "EmptySerializersModule",
        sig: "()Lkotlinx/serialization/modules/SerializersModule;",
        instance: false,
        f: empty_serializers_module,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        name: "isNullable",
        sig: "()Z",
        instance: true,
        f: serialization_compat::descriptor_nullable,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        name: "<init>",
        sig: "(Ljava/lang/String;Lkotlinx/serialization/internal/GeneratedSerializer;I)V",
        instance: true,
        f: descriptor_init,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        name: "getElementDescriptor",
        sig: "(I)Lkotlinx/serialization/descriptors/SerialDescriptor;",
        instance: true,
        f: element_descriptor,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/builtins/BuiltinSerializersKt;",
        name: "getNullable",
        sig: "(Lkotlinx/serialization/KSerializer;)Lkotlinx/serialization/KSerializer;",
        instance: false,
        f: serialization_compat::nullable_serializer,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/PluginExceptionsKt;",
        name: "throwMissingFieldException",
        sig: "(IILkotlinx/serialization/descriptors/SerialDescriptor;)V",
        instance: false,
        f: serialization_compat::throw_missing_field,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/PluginExceptionsKt;",
        name: "throwArrayMissingFieldException",
        sig: "([I[ILkotlinx/serialization/descriptors/SerialDescriptor;)V",
        instance: false,
        f: serialization_compat::throw_array_missing_field,
    },
    NativeEntry {
        class: "Lkotlinx/coroutines/BuildersKt;",
        name: "async$default",
        sig: "(Lkotlinx/coroutines/CoroutineScope;Lkotlin/coroutines/CoroutineContext;Lkotlinx/coroutines/CoroutineStart;Lkotlin/jvm/functions/Function2;ILjava/lang/Object;)Lkotlinx/coroutines/Deferred;",
        instance: false,
        f: coroutine_async,
    },
    NativeEntry {
        class: "Lkotlinx/coroutines/Deferred;",
        name: "await",
        sig: "(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;",
        instance: true,
        f: coroutine_await,
    },
    NativeEntry {
        class: "Leu/kanade/tachiyomi/source/online/HttpSource;",
        name: "imageUrlRequest",
        sig: "(Leu/kanade/tachiyomi/source/model/Page;)Lokhttp3/Request;",
        instance: true,
        f: image_url_request,
    },
    NativeEntry {
        class: "Lkotlin/text/Regex;",
        name: "findAll$default",
        sig: "(Lkotlin/text/Regex;Ljava/lang/CharSequence;IILjava/lang/Object;)Lkotlin/sequences/Sequence;",
        instance: false,
        f: regex_find_all_default,
    },
    NativeEntry {
        class: "Lkotlin/text/Regex;",
        name: "findAll",
        sig: "(Ljava/lang/CharSequence;I)Lkotlin/sequences/Sequence;",
        instance: true,
        f: regex_find_all,
    },
    NativeEntry {
        class: "Lkotlin/collections/IntIterator;",
        name: "hasNext",
        sig: "()Z",
        instance: true,
        f: integer_iterator_has_next,
    },
    NativeEntry {
        class: "Lkotlin/collections/IntIterator;",
        name: "nextInt",
        sig: "()I",
        instance: true,
        f: integer_iterator_next,
    },
    NativeEntry {
        class: "Lkotlin/collections/IntIterator;",
        name: "next",
        sig: "()Ljava/lang/Integer;",
        instance: true,
        f: integer_iterator_boxed,
    },
    NativeEntry {
        class: "Lkotlin/collections/IntIterator;",
        name: "next",
        sig: "()Ljava/lang/Object;",
        instance: true,
        f: integer_iterator_boxed,
    },
    NativeEntry {
        class: "Lkotlin/ranges/IntProgression;",
        name: "iterator",
        sig: "()Ljava/util/Iterator;",
        instance: true,
        f: progression_iterator,
    },
    NativeEntry {
        class: "Ljava/lang/annotation/Annotation;",
        name: "annotationType",
        sig: "()Ljava/lang/Class;",
        instance: true,
        f: abstract_function,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        name: "getElementAnnotations",
        sig: "(I)Ljava/util/List;",
        instance: true,
        f: element_annotations,
    },
    NativeEntry {
        class: "Lkotlinx/serialization/internal/PluginGeneratedSerialDescriptor;",
        name: "getKind",
        sig: "()Lkotlinx/serialization/descriptors/SerialKind;",
        instance: true,
        f: descriptor_kind,
    },
    NativeEntry {
        class: "Ljava/util/concurrent/ConcurrentHashMap;",
        name: "computeIfAbsent",
        sig: "(Ljava/lang/Object;Ljava/util/function/Function;)Ljava/lang/Object;",
        instance: true,
        f: compute_if_absent,
    },
    NativeEntry {
        class: "Ljava/util/HashMap;",
        name: "computeIfAbsent",
        sig: "(Ljava/lang/Object;Ljava/util/function/Function;)Ljava/lang/Object;",
        instance: true,
        f: compute_if_absent,
    },
    NativeEntry {
        class: "Ljava/util/function/Function;",
        name: "apply",
        sig: "(Ljava/lang/Object;)Ljava/lang/Object;",
        instance: true,
        f: abstract_function,
    },
    NativeEntry {
        class: "Ljava/util/function/BiFunction;",
        name: "apply",
        sig: "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
        instance: true,
        f: abstract_function,
    },
    NativeEntry {
        class: "Ljava/util/function/Consumer;",
        name: "accept",
        sig: "(Ljava/lang/Object;)V",
        instance: true,
        f: abstract_function,
    },
    NativeEntry {
        class: "Ljava/util/function/Predicate;",
        name: "test",
        sig: "(Ljava/lang/Object;)Z",
        instance: true,
        f: abstract_function,
    },
    NativeEntry {
        class: "Ljava/util/function/Supplier;",
        name: "get",
        sig: "()Ljava/lang/Object;",
        instance: true,
        f: abstract_function,
    },
];
/// Instructions one operation may run.
const BUDGET: i64 = 30_000_000;
type HttpCallback = unsafe extern "C" fn(*mut c_void, *const c_char) -> *mut c_char;
type ReleaseCallback = unsafe extern "C" fn(*mut c_char);

#[derive(Deserialize, Clone)]
#[serde(rename_all = "camelCase")]
struct Command {
    op: String,
    #[serde(default)]
    source: usize,
    #[serde(default = "first_page")]
    page: i32,
    #[serde(default)]
    query: String,
    #[serde(default)]
    modern: bool,
    #[serde(default = "default_time_zone", rename = "timeZoneID")]
    time_zone_id: String,
    #[serde(default = "default_locale", rename = "localeID")]
    locale_id: String,
    #[serde(default = "default_http_agent")]
    http_user_agent: String,
    #[serde(default)]
    manga: MangaInput,
    #[serde(default)]
    chapter: ChapterInput,
    #[serde(default)]
    image: ImageInput,
    #[serde(default, rename = "settingsSourceID")]
    settings_source_id: Option<String>,
    #[serde(default)]
    settings: std::collections::HashMap<String, source_settings::SettingValue>,
    /// A folder the host keeps for this source; `Context.getCacheDir()`
    /// points there and file access is granted inside it only.
    #[serde(default, rename = "cacheDirectory")]
    cache_directory: Option<String>,
    /// Bulk search may borrow a warm source without filling the reader's cache.
    #[serde(default)]
    bulk_search: bool,
    /// The reader's filter choices for a search, shaped as `filters`
    /// described them; absent means the source's own defaults.
    #[serde(default)]
    filters: Option<Vec<Value>>,
}

/// `"keepSession": true` asks to keep the source loaded for the next
/// operation (`session_cache`); someone is reading, not a batch check.
#[derive(Deserialize)]
struct KeepFlag {
    #[serde(default, rename = "keepSession")]
    keep: bool,
    #[serde(default, rename = "bulkSearch")]
    bulk: bool,
    #[serde(default, rename = "settingsSourceID")]
    source_id: Option<String>,
}

/// Trims a source's cache folder once its operation ends, however it ends.
struct CacheFolderTrim(Option<String>);
impl Drop for CacheFolderTrim {
    fn drop(&mut self) {
        if let Some(folder) = &self.0 {
            file_compat::trim_folder(folder, file_compat::FOLDER_BUDGET);
        }
    }
}
fn first_page() -> i32 {
    1
}
fn default_time_zone() -> String {
    "UTC".into()
}
fn default_locale() -> String {
    "en_US".into()
}
fn default_http_agent() -> String {
    "AnimeCompanion/MangaRuntime".into()
}

#[derive(Default, Deserialize, Clone)]
#[serde(default, rename_all = "camelCase")]
struct MangaInput {
    url: String,
    title: String,
    author: String,
    artist: String,
    description: String,
    genre: String,
    status: i32,
    #[serde(rename = "thumbnailURL")]
    thumbnail_url: String,
    memo: Option<String>,
}
#[derive(Default, Deserialize, Clone)]
#[serde(default, rename_all = "camelCase")]
struct ChapterInput {
    url: String,
    name: String,
    uploaded_at: i64,
    scanlator: String,
    chapter_number: Option<f32>,
    memo: Option<String>,
}

#[derive(Default, Deserialize, Clone)]
#[serde(default, rename_all = "camelCase")]
struct ImageInput {
    index: i32,
    url: String,
    #[serde(rename = "imageURL")]
    image_url: String,
}

fn chapter_numbers(ext: &mut Keiyoushi) -> std::collections::HashMap<String, f32> {
    ext.ctx()
        .vm()
        .arena
        .objects
        .iter()
        .filter_map(|object| {
            if let Some(dexvm::vm::object::Native::SChapter {
                url,
                chapter_number,
                ..
            }) = &object.native
            {
                if chapter_number.is_finite() && *chapter_number >= 0.0 {
                    return Some((url.clone(), *chapter_number));
                }
            }
            None
        })
        .collect()
}

fn chapters_json(ext: &mut Keiyoushi, list: Vec<Chapter>) -> Result<Value, String> {
    let numbers = chapter_numbers(ext);
    let rows: Vec<_> = ext
        .ctx()
        .vm()
        .arena
        .objects
        .iter()
        .filter_map(|object| {
            if let Some(dexvm::vm::object::Native::SChapter { url, memo, .. }) = &object.native {
                Some((url.clone(), *memo))
            } else {
                None
            }
        })
        .collect();
    let mut memos = std::collections::HashMap::new();
    for (url, value) in rows {
        memos.insert(url, chapter_wire::memo(ext.ctx().vm(), value)?);
    }
    Ok(json!(list
        .into_iter()
        .map(
            |c| json!({"url":c.url,"name":c.name,"uploadedAt":c.date_upload,
        "scanlator":c.scanlator,"chapterNumber":numbers.get(&c.url),"memo":memos.get(&c.url).cloned().flatten()})
        )
        .collect::<Vec<_>>()))
}

fn modern_book(
    ext: &mut Keiyoushi,
    src: &Source,
    manga: &MangaInput,
    details: bool,
    chapters: bool,
) -> Result<Value, String> {
    use dexvm::vm::object::Native;
    let update = manga_wire::update(ext, src, manga, details, chapters)?;
    let m = ext
        .ctx()
        .invoke_on(
            update.as_obj(),
            "getManga",
            "()Leu/kanade/tachiyomi/source/model/SManga;",
            &[],
        )
        .map_err(|e| ext.describe_error(&e))?;
    let data = if details {
        let mut data = manga_wire::title(ext, m)?;
        // Mihon keeps its own URL for a title; sources may leave it unset.
        if data["url"].as_str().is_some_and(str::is_empty) {
            data["url"] = json!(manga.url);
        }
        data
    } else {
        Value::Null
    };
    if !chapters {
        return Ok(json!({"manga":data,"chapters":[]}));
    }
    let list = ext
        .ctx()
        .invoke_on(update.as_obj(), "getChapters", "()Ljava/util/List;", &[])
        .map_err(|e| ext.describe_error(&e))?;
    let Some(Native::List(items)) = ext.ctx().vm().payload_of(list) else {
        return Err("The source returned an invalid chapter list.".into());
    };
    if items.len() > 10000 {
        return Err("This title has too many chapters.".into());
    }
    let chapters: Vec<Value> = items.into_iter().map(|item| {
        match ext.ctx().vm().payload_of(item) {
            Some(Native::SChapter { name, url, date_upload, scanlator, chapter_number, memo }) =>
                Ok(json!({"name":name,"url":url,"uploadedAt":date_upload,"scanlator":scanlator,
                    "memo":chapter_wire::memo(ext.ctx().vm(), memo)?,
                    "chapterNumber":if chapter_number.is_finite() && chapter_number >= 0.0 {Some(chapter_number)}else{None}})),
            _ => Err("The source returned an invalid chapter.".to_owned()),
        }
    }).collect::<Result<_, String>>()?;
    Ok(json!({"manga":data,"chapters":chapters}))
}

/// Keep the source Page, imageRequest, headers and OkHttp interceptors together.
/// URL resolution is lazy; source image bytes can be decrypted by its own client.
/// Sources that set every image in their page list refuse to resolve one
/// later (`imageUrlParse` throws "Not used", or there is none and Mihon's
/// default throws): that page had no image.
fn unresolved_image(error: String) -> String {
    if error.starts_with("uncaught java.lang.UnsupportedOperationException")
        || error.starts_with("resolution error: no method getImageUrl ")
        || error.starts_with("resolution error: no method imageUrlParse ")
    {
        dexvm::keiyoushi::take_last_throw_site();
        diagnostics::NO_PAGE_IMAGE.into()
    } else {
        error
    }
}
fn source_image(
    ext: &mut Keiyoushi,
    src: &Source,
    input: ImageInput,
    modern: bool,
) -> Result<Vec<u8>, String> {
    use dexvm::vm::object::Native;
    // A page with no image and no page address carries nothing to resolve:
    // the extension found no image in what the site sent.
    if input.image_url.is_empty() && input.url.trim().is_empty() {
        return Err(diagnostics::NO_PAGE_IMAGE.into());
    }
    let page = ext
        .ctx()
        .vm()
        .alloc_native(
            "Leu/kanade/tachiyomi/source/model/Page;",
            Native::SPPage {
                index: input.index,
                name: String::new(),
                url: input.url,
                image_url: input.image_url.clone(),
            },
        )
        .map_err(|e| ext.describe_error(&e))?;
    if input.image_url.is_empty() {
        let resolved = if modern {
            let cid = ext
                .ctx()
                .vm()
                .ensure_class_by_desc("Lkotlin/coroutines/jvm/internal/ContinuationImpl;")
                .map_err(|e| ext.describe_error(&e))?;
            let continuation = JValue::Obj(
                ext.ctx()
                    .vm()
                    .alloc_instance(cid)
                    .map_err(|e| ext.describe_error(&e))?,
            );
            ext.ctx().invoke_on(src.inst(), "getImageUrl",
                "(Leu/kanade/tachiyomi/source/model/Page;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;", &[page, continuation])
                .map_err(|e| unresolved_image(ext.describe_error(&e)))?
        } else {
            let observable = ext
                .ctx()
                .invoke_on(
                    src.inst(),
                    "fetchImageUrl",
                    "(Leu/kanade/tachiyomi/source/model/Page;)Lrx/Observable;",
                    &[page],
                )
                .map_err(|e| unresolved_image(ext.describe_error(&e)))?;
            let blocking = ext
                .ctx()
                .invoke_on(
                    observable.as_obj(),
                    "toBlocking",
                    "()Lrx/observables/BlockingObservable;",
                    &[],
                )
                .map_err(|e| ext.describe_error(&e))?;
            ext.ctx()
                .invoke_on(blocking.as_obj(), "first", "()Ljava/lang/Object;", &[])
                .map_err(|e| unresolved_image(ext.describe_error(&e)))?
        };
        let url = ext
            .ctx()
            .string_of(resolved.as_obj())
            .filter(|s| !s.is_empty())
            .ok_or(diagnostics::NO_PAGE_IMAGE)?;
        if let Some(Native::SPPage { image_url, .. }) = ext.ctx().vm().arena.objects
            [page.as_obj() as usize]
            .native
            .as_mut()
        {
            *image_url = url;
        }
    }
    let source_headers = ext
        .ctx()
        .invoke_on(src.inst(), "getHeaders", "()Lokhttp3/Headers;", &[])
        .map_err(|e| ext.describe_error(&e))?;
    let additions = match ext.ctx().vm().payload_of(source_headers) {
        Some(Native::Headers(headers)) => headers,
        _ => return Err("The source returned invalid image headers.".into()),
    };
    let request = ext
        .ctx()
        .invoke_on(
            src.inst(),
            "imageRequest",
            "(Leu/kanade/tachiyomi/source/model/Page;)Lokhttp3/Request;",
            &[page],
        )
        .map_err(|e| ext.describe_error(&e))?;
    let Some(Native::Request { headers, .. }) = ext.ctx().vm().arena.objects
        [request.as_obj() as usize]
        .native
        .as_mut()
    else {
        return Err("The source returned an invalid image request.".into());
    };
    merge_image_request_headers(headers, additions);
    let client = ext
        .ctx()
        .invoke_on(src.inst(), "getClient", "()Lokhttp3/OkHttpClient;", &[])
        .map_err(|e| ext.describe_error(&e))?;
    let call = ext
        .ctx()
        .invoke_on(
            client.as_obj(),
            "newCall",
            "(Lokhttp3/Request;)Lokhttp3/Call;",
            &[request],
        )
        .map_err(|e| ext.describe_error(&e))?;
    let response = ext
        .ctx()
        .invoke_on(call.as_obj(), "execute", "()Lokhttp3/Response;", &[])
        .map_err(|e| ext.describe_error(&e))?;
    match ext.ctx().vm().payload_of(response) {
        Some(Native::Response {
            code: 200..=299,
            body: Some(data),
            ..
        }) if !data.is_empty() && data.len() <= 16_000_000 => Ok(data),
        _ => Err("The source image could not be loaded.".into()),
    }
}

/// Honor extension-declared image headers without inventing a Referer.
/// Some sources (such as Kiutaku) intentionally remove Referer because their
/// image CDN rejects hotlinked requests carrying the site's origin.
fn merge_image_request_headers(request: &mut Vec<(String, String)>, source: Vec<(String, String)>) {
    for (name, value) in source {
        if !request
            .iter()
            .any(|(existing, _)| existing.eq_ignore_ascii_case(&name))
        {
            request.push((name, value));
        }
    }
}

#[cfg(test)]
mod image_header_contract_tests {
    use super::merge_image_request_headers;

    #[test]
    fn absent_referer_remains_absent_when_source_removes_it() {
        let mut request = vec![("User-Agent".into(), "Owned".into())];
        merge_image_request_headers(&mut request, vec![("Accept".into(), "image/*".into())]);
        assert!(!request
            .iter()
            .any(|(name, _)| name.eq_ignore_ascii_case("referer")));
    }

    #[test]
    fn source_referer_and_other_headers_are_preserved() {
        let mut request = vec![("User-Agent".into(), "Owned".into())];
        merge_image_request_headers(
            &mut request,
            vec![
                ("Referer".into(), "https://owned.example/".into()),
                ("Accept".into(), "image/webp".into()),
            ],
        );
        assert!(request.contains(&("Referer".into(), "https://owned.example/".into())));
        assert!(request.contains(&("Accept".into(), "image/webp".into())));
    }

    #[test]
    fn explicit_image_request_headers_take_precedence_case_insensitively() {
        let mut request = vec![("referer".into(), "https://cdn.owned.example/".into())];
        merge_image_request_headers(
            &mut request,
            vec![("Referer".into(), "https://owned.example/".into())],
        );
        assert_eq!(
            request,
            vec![("referer".into(), "https://cdn.owned.example/".into())]
        );
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct HostResponse {
    code: i32,
    /// Where the host's redirect chain ended, when it followed any.
    #[serde(default)]
    url: Option<String>,
    #[serde(default)]
    headers: Vec<(String, String)>,
    #[serde(default)]
    body_base64: String,
}

fn validate_apk(apk: &[u8]) -> Result<(), String> {
    if apk.is_empty() || apk.len() > MAX_APK {
        return Err("Extension exceeds the package size limit.".into());
    }
    let mut archive =
        zip::ZipArchive::new(Cursor::new(apk)).map_err(|_| "Invalid extension archive.")?;
    if archive.len() > 2048 {
        return Err("Extension contains too many resources.".into());
    }
    let mut total = 0_u64;
    let mut has_dex = false;
    for i in 0..archive.len() {
        let file = archive
            .by_index(i)
            .map_err(|_| "Invalid extension archive entry.")?;
        total = total
            .checked_add(file.size())
            .ok_or("Invalid extension resource size.")?;
        if total > MAX_EXPANDED || file.size() > MAX_APK as u64 {
            return Err("Extension expands beyond the resource limit.".into());
        }
        has_dex |= file.name() == "classes.dex";
    }
    if !has_dex {
        return Err("This package contains no Android extension bytecode.".into());
    }
    Ok(())
}

fn manga_json(m: Manga) -> Value {
    json!({"url":m.url,"title":m.title,"author":m.author,"artist":m.artist,
        "description":m.description,"genre":m.genre,"status":m.status,"thumbnailURL":m.thumbnail_url})
}

fn source_json(ext: &mut Keiyoushi, source: &Source, index: usize) -> Result<Value, String> {
    // Source IDs remain strings throughout the C/Swift bridge (they exceed JS's integer range).
    let name = ext
        .source_name(source)
        .map_err(|e| ext.describe_error(&e))?;
    let language = ext
        .source_lang(source)
        .map_err(|e| ext.describe_error(&e))?;
    let id = ext
        .source_id(source)
        .map_err(|e| ext.describe_error(&e))?
        .to_string();
    let home_url = ext
        .source_base_url(source)
        .map_err(|e| ext.describe_error(&e))?;
    let supports_latest = ext.supports_latest(source).unwrap_or(false);
    Ok(
        json!({"index":index,"id":id,"name":name,"language":language,
        "homeURL":home_url,"supportsLatest":supports_latest}),
    )
}

/// The URL a request is sent to, as OkHttp writes it: without a fragment,
/// and with "/" as the path of a bare `scheme://host`.
fn network_url(url: &str) -> String {
    let url = url.split_once('#').map_or(url, |(url, _)| url);
    let Some((scheme, rest)) = url.split_once("://") else {
        return url.to_owned();
    };
    if !matches!(scheme.to_ascii_lowercase().as_str(), "http" | "https") {
        return url.to_owned();
    }
    let end = rest.find(['/', '?']).unwrap_or(rest.len());
    if rest[end..].starts_with('/') {
        url.to_owned()
    } else {
        format!("{scheme}://{}/{}", &rest[..end], &rest[end..])
    }
}
#[cfg(test)]
thread_local! {
    /// Lets a test replace a native after every compat module is installed.
    static TEST_VM_HOOK: std::cell::Cell<Option<fn(&mut dexvm::vm::Vm)>> =
        const { std::cell::Cell::new(None) };
}
fn execute<F>(apk: &[u8], command: Command, http: F) -> Result<Value, String>
where
    F: Fn(&HttpData) -> HttpResp + 'static,
{
    check_command(&command)?;
    let _trim = cache_trim(&command)?;
    let mut ext = prepare(apk, &command)?;
    connect(&mut ext, http);
    #[cfg(test)]
    if command.op == "auditRuntimeInventory" {
        return Ok(compatibility_inventory::inventory(ext.ctx().vm()));
    }
    let opened = open(&mut ext, &command)?;
    perform(&mut ext, &opened, command)
}

/// Limits every operation's request, kept session or not.
fn check_command(command: &Command) -> Result<(), String> {
    if command.page < 1 || command.page > 10000 || command.query.len() > 4096 {
        return Err("Invalid source request.".into());
    }
    Ok(())
}

/// Trims the source's cache folder when the operation ends.
fn cache_trim(command: &Command) -> Result<CacheFolderTrim, String> {
    let folder = command
        .cache_directory
        .as_deref()
        .map(file_compat::cache_folder)
        .transpose()?;
    Ok(CacheFolderTrim(folder))
}

/// A VM for the extension with every compatibility module installed and the
/// source's settings seeded; no extension code has run yet.
fn prepare(apk: &[u8], command: &Command) -> Result<Keiyoushi, String> {
    validate_apk(apk)?;
    let mut ext = Keiyoushi::new_with_libraries(
        apk,
        &[include_bytes!("../support/serialization-decoder.dex")],
    )
    .map_err(|e| e.to_string())?;
    // The convenience constructor grants all capabilities. Remove them before
    // executing any extension constructor or method; only host-mediated HTTP remains.
    for permission in [
        Permission::Filesystem(FilesystemPermission::Any),
        Permission::Process(ProcessPermission::Any),
        Permission::Env,
        Permission::Network(NetworkPermission::Any),
    ] {
        ext.ctx().revoke(&permission);
    }
    ext.ctx().grant(Permission::Network(NetworkPermission::Any));
    let cache_folder = command
        .cache_directory
        .as_deref()
        .map(file_compat::cache_folder)
        .transpose()?;
    if let Some(folder) = cache_folder {
        ext.ctx().vm().cache_root = Some(folder.clone());
        ext.ctx()
            .grant(Permission::Filesystem(FilesystemPermission::Path(folder)));
    }
    ext.ctx().vm().budget = BUDGET;
    ext.ctx().vm().depth_limit = 256;
    // Load the bundled boot class first so registration replaces its default
    // method. The pinned VM cannot resolve its interface invoke-super path.
    ext.ctx()
        .vm()
        .ensure_class_by_desc("Lkotlinx/serialization/encoding/AbstractDecoder;")
        .map_err(|e| e.to_string())?;
    let vm = ext.ctx().vm();
    let list_key = (
        vm.intern("Lkotlinx/serialization/internal/ArrayListSerializer;"),
        vm.intern("deserialize"),
        vm.intern("(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;"),
    );
    let original = *vm
        .natives
        .get(&list_key)
        .ok_or("Missing built-in list decoder")?;
    let _ = ORIGINAL_LIST_DECODER.set(original);
    ext.ctx()
        .register_natives(&[FUNCTION_INTERFACES])
        .map_err(|e| e.to_string())?;
    for class in [
        "Lkotlinx/serialization/internal/StringSerializer;",
        "Lkotlinx/serialization/internal/IntSerializer;",
        "Lkotlinx/serialization/internal/LongSerializer;",
        "Lkotlinx/serialization/internal/FloatSerializer;",
        "Lkotlinx/serialization/internal/DoubleSerializer;",
    ] {
        ext.ctx()
            .vm()
            .register_native(NativeEntry {
                class,
                name: "getDescriptor",
                sig: "()Lkotlinx/serialization/descriptors/SerialDescriptor;",
                instance: true,
                f: primitive_descriptor,
            })
            .map_err(|e| e.to_string())?;
        ext.ctx()
            .vm()
            .register_native(NativeEntry {
                class,
                name: "deserialize",
                sig: "(Lkotlinx/serialization/encoding/Decoder;)Ljava/lang/Object;",
                instance: true,
                f: primitive_deserialize,
            })
            .map_err(|e| e.to_string())?;
    }
    install_host_fields(ext.ctx().vm()).map_err(|e| e.to_string())?;
    source_framework_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    authenticator_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    array_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    java_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    java_math_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    locale_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    locale_compat::set_default(&command.locale_id);
    number_format_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    date_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    date_amount_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    time_unit_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    date_zone_compat::install(ext.ctx().vm(), &command.time_zone_id).map_err(|e| e.to_string())?;
    local_date_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    date_fields_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    date_parts_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    reflection_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    method_reflection_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    executable_reflection_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    property_reference_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    kotlin_type_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    kotlin_runtime_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    time_source_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    duration_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    multipart_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    headers_compat::install(ext.ctx().vm(), &command.http_user_agent).map_err(|e| e.to_string())?;
    redirect_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    request_tag_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    regex_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    uri_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    json_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    json_serializer_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    serialization_elements_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    http_query_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    public_suffix_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    request_body_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    for (name, sig, f) in [
        (
            "decodeSequentially",
            "()Z",
            json_decode_sequentially as dexvm::vm::NativeFn,
        ),
        (
            "decodeBoolean",
            "()Z",
            json_decode_boolean as dexvm::vm::NativeFn,
        ),
        (
            "decodeElementIndex",
            "(Lkotlinx/serialization/descriptors/SerialDescriptor;)I",
            json_element_index as dexvm::vm::NativeFn,
        ),
    ] {
        ext.ctx()
            .vm()
            .register_native(NativeEntry {
                class: "Lkotlinx/serialization/json/internal/StreamingJsonDecoder;",
                name,
                sig,
                instance: true,
                f,
            })
            .map_err(|e| e.to_string())?;
    }
    serialization_compat::install_absent_required(ext.ctx().vm())?;
    serialization_compat::install_byte_array_instance(ext.ctx().vm())?;
    jsoup_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    okio_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    okio_peek_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    okio_binary_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    image_io_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    graphics_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    collection_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    kotlin_collection_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    kotlin_text_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    kotlin_helpers_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    sequence_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    source_settings::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    filter_wire::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    browser_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    coroutine_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    platform_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    site_check_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    catalog_gap_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    android_data_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    image_filter_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    canvas_text_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    jsoup_xml_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    security_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    message_digest_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    encoder_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    file_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    url_resolve_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    quickjs_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    lru_cache_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    vararg_null_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    platform_gap_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    proto_encode_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    charset_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    response_body_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    scan_gaps_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    cancellable_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    unsafe_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    text_index_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    string_view_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    lock_wait_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    extension_gap_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    shared_gap_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    proxy_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    keiyoushi_runtime_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    listed_gap_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    kotlin_base64_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    // Last: wraps whatever HTTP natives the modules above settled on.
    response_budget_compat::install(ext.ctx().vm()).map_err(|e| e.to_string())?;
    #[cfg(test)]
    if let Some(hook) = TEST_VM_HOOK.with(std::cell::Cell::get) {
        hook(ext.ctx().vm());
    }
    source_settings::seed(
        &mut ext,
        command.settings_source_id.as_deref(),
        &command.settings,
    )?;
    Ok(ext)
}

/// Sends the extension's requests to `http` until the next call replaces it.
fn connect<F>(ext: &mut Keiyoushi, http: F)
where
    F: Fn(&HttpData) -> HttpResp + 'static,
{
    response_budget_compat::begin();
    ext.set_http(move |request| {
        // A source may retain an image-decryption key in the URL fragment.
        // HTTP never transmits fragments; keep it in the VM for interceptors,
        // while the Swift transport receives only the network URL, in
        // OkHttp's form (a bare host gets its "/" path).
        let url = network_url(&request.url);
        let response = if url != request.url {
            let mut transport = request.clone();
            transport.url = url;
            http(&transport)
        } else {
            http(request)
        };
        if request.method != "AC_BROWSER" {
            response_budget_compat::received(response.body.as_ref().map_or(0, Vec::len));
        }
        response
    });
}

/// The extension's package and sources, once constructed, and the source the
/// command names (none for `inspect`, which lists them all).
struct Opened {
    package_id: String,
    version_name: Option<String>,
    sources: Vec<Source>,
    selected: Option<Source>,
}

/// Constructs the extension's sources and checks the selected one.
fn open(ext: &mut Keiyoushi, command: &Command) -> Result<Opened, String> {
    let manifest = ext.manifest().map_err(|e| e.to_string())?;
    if !manifest
        .package_id
        .starts_with("eu.kanade.tachiyomi.extension.")
    {
        return Err("This APK is not a Mihon source extension.".into());
    }
    let sources = ext.sources().map_err(|e| ext.describe_error(&e))?;
    if sources.is_empty() || sources.len() > 512 {
        return Err("Extension declared an invalid source list.".into());
    }
    if command.op == "inspect" {
        return Ok(Opened {
            package_id: manifest.package_id,
            version_name: manifest.version_name,
            sources,
            selected: None,
        });
    }
    let src = sources
        .get(command.source)
        .copied()
        .ok_or("This extension no longer contains the selected source.")?;
    let src = &src;
    if let Some(expected) = &command.settings_source_id {
        let actual = ext
            .source_id(src)
            .map_err(|e| ext.describe_error(&e))?
            .to_string();
        if &actual != expected {
            return Err("Source settings identity does not match".into());
        }
    }
    // Generated URL tracking is initialized lazily. Retain the explicit
    // native override after that first-run migration in every fresh VM.
    if command.settings.contains_key("overrideBaseUrl") {
        ext.source_base_url(src)
            .map_err(|e| ext.describe_error(&e))?;
        source_settings::retain_explicit_base_url(
            ext,
            command.settings_source_id.as_deref(),
            &command.settings,
        );
    }
    Ok(Opened {
        package_id: manifest.package_id,
        version_name: manifest.version_name,
        selected: Some(*src),
        sources,
    })
}

/// Runs the command's operation on an opened extension.
fn perform(ext: &mut Keiyoushi, opened: &Opened, command: Command) -> Result<Value, String> {
    serialization_compat::begin_operation();
    if command.op == "inspect" {
        let mut list = Vec::with_capacity(opened.sources.len());
        for (index, source) in opened.sources.iter().enumerate() {
            list.push(source_json(ext, source, index)?);
        }
        return Ok(
            json!({"packageName":opened.package_id,"versionName":opened.version_name,"sources":list}),
        );
    }
    let src = opened
        .selected
        .as_ref()
        .ok_or("This extension no longer contains the selected source.")?;
    if command.op == "settings" {
        return source_settings::definitions(ext, src);
    }
    if command.op == "filters" {
        return manga_wire::filters(ext, src);
    }
    if command.modern {
        match command.op.as_str() {
            "popular" | "latest" | "search" => return manga_wire::browse(ext, src, &command),
            "book" => return modern_book(ext, src, &command.manga, true, true),
            "details" => {
                return modern_book(ext, src, &command.manga, true, false)
                    .map(|mut b| b["manga"].take())
            }
            "chapters" => {
                return modern_book(ext, src, &command.manga, false, true)
                    .map(|mut b| b["chapters"].take())
            }
            _ => {}
        }
    }
    let manga = Manga {
        url: command.manga.url,
        title: command.manga.title,
        ..Default::default()
    };
    let chapter = Chapter {
        url: command.chapter.url.clone(),
        name: command.chapter.name.clone(),
        ..Default::default()
    };
    match command.op.as_str() {
        "image" => {
            let data = source_image(ext, src, command.image, command.modern)?;
            Ok(json!({"bodyBase64":STANDARD.encode(data)}))
        }
        "book" => {
            let details = ext
                .manga_details(src, &manga)
                .map_err(|e| ext.describe_error(&e))?;
            let chapters = ext
                .chapters(src, &manga)
                .map_err(|e| ext.describe_error(&e))?;
            if chapters.len() > 10000 {
                return Err("This title has too many chapters.".into());
            }
            let chapters = chapters_json(ext, chapters)?;
            Ok(json!({"manga":manga_json(details),"chapters":chapters}))
        }
        "popular" | "latest" | "search" => {
            let result = match (command.op.as_str(), command.modern) {
                ("popular", true) => ext.popular_coro(src, command.page),
                ("popular", false) => ext.popular(src, command.page),
                ("latest", true) => ext.latest_coro(src, command.page),
                ("latest", false) => ext.latest(src, command.page),
                (_, true) => ext.search_coro(src, command.page, &command.query, &[]),
                (_, false) => ext.search(src, command.page, &command.query, &[]),
            }
            .map_err(|e| ext.describe_error(&e))?;
            Ok(
                json!({"mangas":result.mangas.into_iter().map(manga_json).collect::<Vec<_>>(),"hasNext":result.has_next}),
            )
        }
        "details" => {
            let m = if command.modern {
                ext.manga_update_details(src, &manga)
            } else {
                ext.manga_details(src, &manga)
            }
            .map_err(|e| ext.describe_error(&e))?;
            Ok(manga_json(m))
        }
        "chapters" => {
            let list = if command.modern {
                ext.manga_update_chapters(src, &manga)
            } else {
                ext.chapters(src, &manga)
            }
            .map_err(|e| ext.describe_error(&e))?;
            chapters_json(ext, list)
        }
        "pages" => {
            if command.modern {
                return chapter_wire::pages(ext, src, &command.chapter);
            }
            let list = ext
                .pages(src, &chapter)
                .map_err(|e| ext.describe_error(&e))?;
            if list.len() > 5000 {
                return Err("This chapter has too many pages.".into());
            }
            Ok(json!(list
                .into_iter()
                .map(|p| json!({"index":p.index,"url":p.url,"imageURL":p.image_url}))
                .collect::<Vec<_>>()))
        }
        _ => Err("Unknown manga runtime operation.".into()),
    }
}

/// # Safety
/// apk points to apk_length readable bytes; command_json is NUL-terminated.
/// Host callbacks and context remain valid until this synchronous call returns.
#[no_mangle]
pub unsafe extern "C" fn ac_manga_execute(
    apk: *const u8,
    apk_length: usize,
    command_json: *const c_char,
    http: Option<HttpCallback>,
    release_http: Option<ReleaseCallback>,
    context: *mut c_void,
) -> *mut c_char {
    let call = HostCall {
        apk,
        apk_length,
        command_json,
        http,
        release_http,
        context,
    };
    let keep = !command_json.is_null()
        && serde_json::from_slice::<KeepFlag>(CStr::from_ptr(command_json).to_bytes()).is_ok_and(
            |flag| {
                flag.keep
                    || (flag.bulk
                        && flag
                            .source_id
                            .as_deref()
                            .is_some_and(session_cache::is_warm))
            },
        );
    let response = if keep {
        // SAFETY: this call blocks until the session thread answers.
        session_cache::on_worker(move |sessions| unsafe { call.respond(Some(sessions)) })
            .unwrap_or_else(|| {
                json!({"ok":false,"diagnostic":{"kind":"runtimeGap","api":null},"error":"The on-device runtime could not start."})
            })
    } else {
        call.respond(None)
    };
    CString::new(response.to_string())
        .unwrap_or_default()
        .into_raw()
}

/// Releases every source kept loaded between operations; the next operation
/// for each builds it again. For memory warnings, resets and extension
/// changes. Returns at once, without waiting for a running operation.
#[no_mangle]
pub extern "C" fn ac_manga_release_sessions() {
    session_cache::release(None);
}

/// Drops just the source whose website session the reader changed.
///
/// # Safety
/// source_id is a NUL-terminated UTF-8 string, valid for this call.
#[no_mangle]
pub unsafe extern "C" fn ac_manga_release_source(source_id: *const c_char) {
    if !source_id.is_null() {
        if let Ok(id) = CStr::from_ptr(source_id).to_str() {
            session_cache::release(Some(id.to_owned()));
        }
    }
}

/// One host call's arguments, as `ac_manga_execute` received them.
struct HostCall {
    apk: *const u8,
    apk_length: usize,
    command_json: *const c_char,
    http: Option<HttpCallback>,
    release_http: Option<ReleaseCallback>,
    context: *mut c_void,
}
// SAFETY: the host keeps every pointer valid until `ac_manga_execute`
// returns, and that call waits for the thread the call is handed to.
unsafe impl Send for HostCall {}

impl HostCall {
    /// # Safety
    /// The pointers are valid as `ac_manga_execute` documents.
    unsafe fn respond(self, sessions: Option<&mut session_cache::Sessions>) -> Value {
        let HostCall {
            apk,
            apk_length,
            command_json,
            http,
            release_http,
            context,
        } = self;
        install_panic_location_hook();
        PANIC_LOCATION.with(|last| last.take());
        dexvm::keiyoushi::take_last_throw_site();
        let outcome = catch_unwind(AssertUnwindSafe(|| -> Result<Value, String> {
            if apk.is_null() || command_json.is_null() || apk_length == 0 || apk_length > MAX_APK {
                return Err("Invalid extension input.".into());
            }
            let command: Command = serde_json::from_slice(CStr::from_ptr(command_json).to_bytes())
                .map_err(|_| "Invalid extension command.")?;
            let bytes = std::slice::from_raw_parts(apk, apk_length);
            let host = move |request: &HttpData| {
                let fallback = || HttpResp {
                    code: 599,
                    message: "Source request failed".into(),
                    headers: vec![],
                    body: None,
                };
                let (Some(callback), Some(release)) = (http, release_http) else {
                    return fallback();
                };
                let Ok(input) = CString::new(http_wire::request_json(request).to_string()) else {
                    return fallback();
                };
                let result = callback(context, input.as_ptr());
                if result.is_null() {
                    return fallback();
                }
                let decoded =
                    serde_json::from_slice::<HostResponse>(CStr::from_ptr(result).to_bytes());
                release(result);
                let Ok(response) = decoded else {
                    return fallback();
                };
                let Ok(body) = STANDARD.decode(response.body_base64) else {
                    return fallback();
                };
                let mut headers = response.headers;
                headers.retain(|(k, _)| !k.eq_ignore_ascii_case(redirect_compat::FINAL_URL_HEADER));
                headers.extend(redirect_compat::final_url_header(
                    &request.url,
                    response.url.as_deref(),
                ));
                HttpResp {
                    code: response.code,
                    message: "HTTP response".into(),
                    headers,
                    body: Some(body),
                }
            };
            match sessions {
                Some(sessions) => session_cache::execute(sessions, bytes, command, host),
                None => execute(bytes, command, host),
            }
        }));
        match outcome {
            Ok(Ok(value)) => json!({"ok":true,"data":value}),
            Ok(Err(error)) => {
                json!({"ok":false,"diagnostic":failure_diagnostic(&error),"error":error})
            }
            Err(_) => {
                let location = PANIC_LOCATION.with(|last| last.take());
                json!({"ok":false,"diagnostic":{"kind":"runtimeGap","api":null,"location":location},"error":"This extension could not be executed by the on-device runtime."})
            }
        }
    }
}

thread_local! {
    static PANIC_LOCATION: std::cell::Cell<Option<String>> = const { std::cell::Cell::new(None) };
}

/// Remember where a host panic happened, for the next failure diagnostic.
fn install_panic_location_hook() {
    static ONCE: std::sync::Once = std::sync::Once::new();
    ONCE.call_once(|| {
        let previous = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |info| {
            let location = info
                .location()
                .and_then(|at| diagnostics::panic_location(at.file(), at.line()));
            PANIC_LOCATION.with(|last| last.set(location));
            previous(info);
        }));
    });
}

/// The failure's diagnostic, with where an uncaught exception started.
fn failure_diagnostic(error: &str) -> Option<Value> {
    let site = dexvm::keiyoushi::take_last_throw_site();
    let mut diagnostic = diagnostics::diagnostic(error)?;
    if site
        .as_deref()
        .is_some_and(|site| diagnostics::refused_by_extension(error, site))
    {
        diagnostic["kind"] = json!("notOffered");
        if let Some(location) = site.as_deref().and_then(diagnostics::throw_location) {
            diagnostic["location"] = json!(location);
        }
        return Some(diagnostic);
    }
    // An exception's first throw site, or where a fatal runtime error
    // stopped the run: either names the code that needs AniNext's support.
    if error.starts_with("uncaught ") || diagnostic["kind"] == "runtimeGap" {
        if let Some(location) = site.as_deref().and_then(diagnostics::throw_location) {
            diagnostic["location"] = json!(location);
        }
    }
    Some(diagnostic)
}

/// # Safety
/// string was returned by ac_manga_execute and has not already been freed.
#[no_mangle]
pub unsafe extern "C" fn ac_manga_free_string(string: *mut c_char) {
    if !string.is_null() {
        drop(CString::from_raw(string));
    }
}

#[cfg(test)]
mod weebcentral_tests;

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn network_urls_drop_fragments_and_give_bare_hosts_a_path() {
        for (input, sent) in [
            ("https://dynasty-scans.com", "https://dynasty-scans.com/"),
            (
                "https://host.example?page=2",
                "https://host.example/?page=2",
            ),
            ("https://host.example#key", "https://host.example/"),
            (
                "https://host.example:8443/a/?b=1#k",
                "https://host.example:8443/a/?b=1",
            ),
            ("https://host.example/serie/", "https://host.example/serie/"),
            ("data:image/png;base64,AA", "data:image/png;base64,AA"),
        ] {
            assert_eq!(network_url(input), sent, "{input}");
        }
    }
    #[test]
    fn image_bytes_follow_the_real_source_client_and_headers_for_both_apis() {
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        for (file, modern) in [
            ("tachiyomi-all.akuma-v1.4.10.apk", false),
            ("tachiyomi-all.commitstrip-v1.6.1.apk", true),
        ] {
            let apk = std::fs::read(format!("{dir}/{file}")).unwrap();
            let command = serde_json::from_value(json!({"op":"image","modern":modern,
                "image":{"index":7,"url":"https://source.example/chapter#page-data","imageURL":"https://images.example/page.jpg"}})).unwrap();
            let result = execute(&apk, command, |request| {
                assert_eq!(request.method, "GET");
                assert_eq!(request.url, "https://images.example/page.jpg");
                assert!(request
                    .headers
                    .iter()
                    .any(|(key, value)| key.eq_ignore_ascii_case("referer") && !value.is_empty()));
                HttpResp {
                    code: 200,
                    message: "OK".into(),
                    headers: vec![("Content-Type".into(), "image/jpeg".into())],
                    body: Some(vec![0, 255, 10, 128, 65]),
                }
            })
            .unwrap();
            assert_eq!(
                STANDARD
                    .decode(result["bodyBase64"].as_str().unwrap())
                    .unwrap(),
                vec![0, 255, 10, 128, 65]
            );
        }
    }
    #[test]
    fn failed_image_responses_are_not_returned_as_readable_page_data() {
        use std::sync::{
            atomic::{AtomicUsize, Ordering},
            Arc,
        };
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        let apk = std::fs::read(format!("{dir}/tachiyomi-all.commitstrip-v1.6.1.apk")).unwrap();
        let command = serde_json::from_value(json!({"op":"image","modern":true,
            "image":{"imageURL":"https://images.example/unavailable.jpg"}}))
        .unwrap();
        let calls = Arc::new(AtomicUsize::new(0));
        let observed = calls.clone();
        let result = execute(&apk, command, move |_| {
            observed.fetch_add(1, Ordering::SeqCst);
            HttpResp {
                code: 403,
                message: "Forbidden".into(),
                headers: vec![],
                body: Some(b"<html>denied</html>".to_vec()),
            }
        });
        assert_eq!(calls.load(Ordering::SeqCst), 1);
        assert!(result.is_err());
    }
    #[test]
    fn a_fatal_native_error_names_where_it_stopped_the_run() {
        fn fail(_: &mut dexvm::vm::Vm, _: &[JValue]) -> Result<JValue, dexvm::vm::NatErr> {
            Err(dexvm::vm::NatErr::Fatal(dexvm::vm::error::JvmError::Fatal(
                "unsupported test native".into(),
            )))
        }
        fn hook(vm: &mut dexvm::vm::Vm) {
            vm.register_native(dexvm::vm::NativeEntry {
                class: "Lorg/jsoup/nodes/Element;",
                name: "selectFirst",
                sig: "(Ljava/lang/String;)Lorg/jsoup/nodes/Element;",
                instance: true,
                f: fail,
            })
            .unwrap();
        }
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        let apk = std::fs::read(format!("{dir}/tachiyomi-all.commitstrip-v1.6.1.apk")).unwrap();
        let command = serde_json::from_value(json!({"op":"pages","modern":true,
            "chapter":{"url":"https://www.commitstrip.com/en/2026/01/01/owned/","name":"Owned"}}))
        .unwrap();
        TEST_VM_HOOK.with(|slot| slot.set(Some(hook)));
        let error = execute(&apk, command, |_| HttpResp::ok("<html></html>")).unwrap_err();
        TEST_VM_HOOK.with(|slot| slot.set(None));
        assert_eq!(error, "fatal: unsupported test native");
        let diagnostic = failure_diagnostic(&error).unwrap();
        assert_eq!(diagnostic["kind"], "runtimeGap");
        let location = diagnostic["location"].as_str().unwrap();
        assert!(location.ends_with(" via Element.selectFirst"), "{location}");
        // The site is reported once: a later failure does not reuse it.
        assert!(failure_diagnostic(&error)
            .unwrap()
            .get("location")
            .is_none());
    }
    #[test]
    fn pages_without_an_image_are_reported_as_the_sources_failure() {
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        let apk = std::fs::read(format!("{dir}/tachiyomi-all.commitstrip-v1.6.1.apk")).unwrap();
        let command = serde_json::from_value(json!({"op":"pages","modern":true,
            "chapter":{"url":"https://www.commitstrip.com/en/2026/01/01/owned/","name":"Owned"}}))
        .unwrap();
        let pages = execute(&apk, command, |_| {
            HttpResp::ok(r#"<html><body><div class="entry-content"><figure><img data-src="/lazy.png"></figure></div></body></html>"#)
        })
        .unwrap();
        assert_eq!(pages[0]["imageURL"], "");
        for (modern, url) in [(true, ""), (false, "https://www.commitstrip.com/en/owned/")] {
            let command = serde_json::from_value(json!({"op":"image","modern":modern,
                "image":{"index":0,"url":url,"imageURL":""}}))
            .unwrap();
            let error = execute(&apk, command, |_| HttpResp::ok("<html></html>")).unwrap_err();
            assert_eq!(error, diagnostics::NO_PAGE_IMAGE);
            let diagnostic = failure_diagnostic(&error).unwrap();
            assert_eq!(diagnostic["kind"], "sourceError");
            assert!(diagnostic.get("location").is_none());
        }
    }
    #[test]
    fn modern_book_and_pages_execute_real_extension_parsers() {
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        let apk = std::fs::read(format!("{dir}/tachiyomi-all.commitstrip-v1.6.1.apk")).unwrap();
        let command = serde_json::from_value(json!({"op":"book","modern":true,
            "manga":{"url":"https://www.commitstrip.com/en/2026","title":"Owned parser fixture"}}))
        .unwrap();
        let book = execute(&apk, command, |request| {
            assert!(request.url.starts_with("https://www.commitstrip.com/"));
            HttpResp::ok(r#"<html><body><div class="excerpt"><a href="https://www.commitstrip.com/2026/09/04/second"><span>Owned second chapter</span></a><a href="https://www.commitstrip.com/2026/09/03/first"><span>Owned first chapter</span></a></div></body></html>"#)
        }).unwrap();
        assert_eq!(book["manga"]["title"], "Owned parser fixture");
        let chapters = book["chapters"].as_array().unwrap();
        assert_eq!(chapters.len(), 2);
        assert_eq!(chapters[0]["chapterNumber"], 2.0);
        assert_eq!(chapters[1]["chapterNumber"], 1.0);
        let command = serde_json::from_value(json!({"op":"pages","modern":true,
            "chapter":{"url":chapters[0]["url"],"name":chapters[0]["name"]}}))
        .unwrap();
        let pages = execute(&apk, command, |_| HttpResp::ok(r#"<html><body><div class="entry-content"><p><img src="https://images.example/owned-strip.png"></p></div></body></html>"#)).unwrap();
        assert_eq!(pages[0]["index"], 0);
        assert_eq!(
            pages[0]["imageURL"],
            "https://images.example/owned-strip.png"
        );
    }
    #[test]
    fn classic_book_pages_and_lazy_images_execute_real_extension_parsers() {
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        let apk = std::fs::read(format!("{dir}/tachiyomi-all.akuma-v1.4.10.apk")).unwrap();
        let html = r#"<html><body><h1 class="entry-title">Owned parser story</h1><span>Owned synopsis</span><img class="img-thumbnail" src="https://images.example/cover.jpg"><select class="nav-select"><option value="1">1</option><option value="2">2</option></select><div class="entry-content"><img src="https://images.example/owned-page.jpg"></div></body></html>"#;
        let command = serde_json::from_value(json!({"op":"book","modern":false,
            "manga":{"url":"/g/fixture","title":"Owned parser story"}}))
        .unwrap();
        let book = execute(&apk, command, move |_| HttpResp::ok(html)).unwrap();
        assert_eq!(book["manga"]["title"], "Owned parser story");
        let chapter = &book["chapters"][0];
        let command = serde_json::from_value(json!({"op":"pages","modern":false,
            "chapter":{"url":chapter["url"],"name":chapter["name"]}}))
        .unwrap();
        let pages = execute(&apk, command, move |_| HttpResp::ok(html)).unwrap();
        assert_eq!(pages.as_array().unwrap().len(), 2);
        assert_eq!(
            pages[0]["imageURL"],
            "https://images.example/owned-page.jpg"
        );
        assert_eq!(pages[1]["imageURL"], "");
        let command =
            serde_json::from_value(json!({"op":"image","modern":false,"image":pages[1]})).unwrap();
        let image = execute(&apk, command, move |request| {
            if request.url == "https://images.example/owned-page.jpg" {
                HttpResp {
                    code: 200,
                    message: "OK".into(),
                    headers: vec![],
                    body: Some(vec![1, 2, 255, 0]),
                }
            } else {
                HttpResp::ok(html)
            }
        })
        .unwrap();
        assert_eq!(
            STANDARD
                .decode(image["bodyBase64"].as_str().unwrap())
                .unwrap(),
            vec![1, 2, 255, 0]
        );
    }
    #[test]
    fn modern_extension_executes_its_real_catalog_and_detail_code() {
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        let apk = std::fs::read(format!("{dir}/tachiyomi-all.commitstrip-v1.6.1.apk")).unwrap();
        let command = serde_json::from_value(json!({"op":"popular","modern":true})).unwrap();
        let page = execute(&apk, command, |_| {
            panic!("This extension builds its year catalog without HTTP")
        })
        .unwrap();
        assert!(page["mangas"].as_array().unwrap().len() >= 5);
        let first = &page["mangas"][0];
        let command = serde_json::from_value(json!({"op":"details","modern":true,"manga":{"url":first["url"],"title":first["title"]}})).unwrap();
        let detail = execute(&apk, command, |_| {
            panic!("Title details are computed by the extension")
        })
        .unwrap();
        assert_eq!(detail["url"], first["url"]);
        assert!(!detail["title"].as_str().unwrap().is_empty());
    }
    #[test]
    fn classic_extension_builds_requests_and_parses_host_responses() {
        let dir = std::env::var("MANGA_TEST_APK_DIR").expect("Run test-manga-runtime.sh");
        let apk = std::fs::read(format!("{dir}/tachiyomi-all.akuma-v1.4.10.apk")).unwrap();
        let command = serde_json::from_value(json!({"op":"popular","modern":false})).unwrap();
        let result = execute(&apk, command, |request| {
            assert!(request.url.starts_with("https://"));
            assert!(["GET", "POST"].contains(&request.method.as_str()));
            HttpResp::ok(r#"<html><body><div class="post-loop"><ul><li><a href="/manga/fixture"><div class="cover"><img src="/img/fixture.jpg"></div></a><div class="overlay-title">Fixture title</div></li></ul></div></body></html>"#)
        }).unwrap();
        assert_eq!(result["mangas"][0]["title"], "Fixture title");
        assert_eq!(result["mangas"][0]["url"], "/manga/fixture");
    }
    #[test]
    fn rejects_non_extensions() {
        assert!(validate_apk(b"not an apk").is_err());
        assert!(validate_apk(&[]).is_err());
    }
    #[test]
    fn ffi_errors_are_owned_and_recoverable() {
        unsafe {
            let result = ac_manga_execute(
                std::ptr::null(),
                0,
                std::ptr::null(),
                None,
                None,
                std::ptr::null_mut(),
            );
            let value: Value = serde_json::from_slice(CStr::from_ptr(result).to_bytes()).unwrap();
            assert_eq!(value["ok"], false);
            ac_manga_free_string(result);
        }
    }
    #[test]
    fn loads_both_extension_generations_without_network() {
        let dir = std::env::var("MANGA_TEST_APK_DIR")
            .expect("Run scripts/test-manga-runtime.sh to prepare pinned fixtures");
        for (file, modern) in [
            ("tachiyomi-en.mangapill-v1.4.9.apk", false),
            ("tachiyomi-vi.cuutruyenmoe-v1.6.4.apk", true),
        ] {
            let apk = std::fs::read(format!("{dir}/{file}")).unwrap();
            let command: Command =
                serde_json::from_value(json!({"op":"inspect","modern":modern})).unwrap();
            let result = execute(&apk, command, |_| {
                panic!("Inspection must not make network requests")
            })
            .unwrap();
            assert!(result["packageName"]
                .as_str()
                .unwrap()
                .starts_with("eu.kanade.tachiyomi.extension."));
            assert!(!result["sources"].as_array().unwrap().is_empty());
            assert!(!result["sources"][0]["name"].as_str().unwrap().is_empty());
        }
    }
}
