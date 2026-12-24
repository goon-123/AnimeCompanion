//! Calls the 0.62.80 catalog check listed as missing: kotlin.uuid.Uuid,
//! java.util.TreeMap writes, the certificate classes an extension uses to
//! trust one more root, and WebView's scroll bar switches.
//!
//! The certificate classes only carry objects around. The website connection
//! belongs to the host, which verifies every certificate itself with the
//! device's own trust store: nothing an extension passes here can add a root,
//! remove one or skip a check.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::{ArrayData, Native};
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use getrandom::rand_core::TryRng;
use getrandom::SysRng;

type R = Result<JValue, NatErr>;
const UUID: &str = "Lkotlin/uuid/Uuid;";
const UUID_COMPANION: &str = "Lkotlin/uuid/Uuid$Companion;";
const TREE: &str = "Ljava/util/TreeMap;";
const TRUST_FACTORY: &str = "Ljavax/net/ssl/TrustManagerFactory;";
const KEY_STORE: &str = "Ljava/security/KeyStore;";
const CERTIFICATES: &str = "Ljava/security/cert/CertificateFactory;";
const CERTIFICATE: &str = "Ljava/security/cert/Certificate;";
const X509: &str = "Ljava/security/cert/X509Certificate;";
const HELD: &str = "Lapp/animecompanion/runtime/HeldCertificate;";
const WEB: &str = "Landroid/webkit/WebView;";
const OBJECT_TO_OBJECT: &str = "(Ljava/lang/Object;)Ljava/lang/Object;";
const LIMIT: usize = 100_000;

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}
fn charge(vm: &mut Vm, units: usize) -> Result<(), NatErr> {
    let cost = 1 + units as i64 / 8;
    if vm.budget < cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}
fn rethrow(error: JvmError) -> NatErr {
    match error {
        JvmError::Uncaught(object) => NatErr::Throw(object),
        other => NatErr::Fatal(other),
    }
}
fn opaque(vm: &mut Vm, class: &str) -> R {
    vm.alloc_native(class, Native::Opaque)
        .map_err(NatErr::Fatal)
}
fn nothing(vm: &mut Vm, args: &[JValue]) -> R {
    if args.first().is_some_and(|this| this.is_null_ref()) {
        return Err(npe(vm));
    }
    charge(vm, 1)?;
    Ok(JValue::Null)
}

// MARK: kotlin.uuid.Uuid

fn uuid(vm: &mut Vm, text: &str) -> R {
    let text = vm.alloc_string(text);
    let value = opaque(vm, UUID)?;
    vm.arena.objects[value.as_obj() as usize].fields = vec![text];
    Ok(value)
}
fn format_uuid(bytes: [u8; 16]) -> String {
    let hex: String = bytes.iter().map(|byte| format!("{byte:02x}")).collect();
    format!(
        "{}-{}-{}-{}-{}",
        &hex[..8],
        &hex[8..12],
        &hex[12..16],
        &hex[16..20],
        &hex[20..]
    )
}
/// Version 4 from the device's own randomness.
fn uuid_random(vm: &mut Vm, _: &[JValue]) -> R {
    charge(vm, 16)?;
    let mut bytes = [0u8; 16];
    SysRng
        .try_fill_bytes(&mut bytes)
        .map_err(|_| NatErr::Fatal(JvmError::Resolution("no system randomness".into())))?;
    bytes[6] = bytes[6] & 0x0f | 0x40;
    bytes[8] = bytes[8] & 0x3f | 0x80;
    uuid(vm, &format_uuid(bytes))
}
fn uuid_text(vm: &mut Vm, value: JValue) -> Result<Option<String>, NatErr> {
    let known = vm
        .object_class(value)
        .is_some_and(|class| vm.str_of(vm.classes[class as usize].descriptor) == UUID);
    if !known {
        return Ok(None);
    }
    let text = vm.arena.objects[value.as_obj() as usize].fields.first();
    Ok(text.copied().and_then(|text| vm.str_of_jvalue(text)))
}
/// 32 hexadecimal digits, with dashes in the standard places when `dashes`.
fn parse_digits(text: &str, dashes: Option<bool>) -> Option<[u8; 16]> {
    let marked = text.len() == 36;
    if !text.is_ascii()
        || !(marked || text.len() == 32)
        || dashes.is_some_and(|expected| expected != marked)
        || marked
            && [8, 13, 18, 23]
                .iter()
                .any(|&at| text.as_bytes()[at] != b'-')
    {
        return None;
    }
    let digits: Vec<u8> = text
        .bytes()
        .enumerate()
        .filter(|(at, _)| !marked || ![8, 13, 18, 23].contains(at))
        .map(|(_, digit)| (digit as char).to_digit(16).map(|value| value as u8))
        .collect::<Option<_>>()?;
    let mut bytes = [0u8; 16];
    for (index, byte) in bytes.iter_mut().enumerate() {
        *byte = digits[index * 2] << 4 | digits[index * 2 + 1];
    }
    Some(bytes)
}
fn parsed(vm: &mut Vm, value: JValue, dashes: Option<bool>) -> R {
    let text = vm.str_of_jvalue(value).ok_or_else(|| npe(vm))?;
    charge(vm, text.len())?;
    match parse_digits(&text, dashes) {
        Some(bytes) => uuid(vm, &format_uuid(bytes)),
        None => Err(NatErr::Throw(vm.err_iae("Not a UUID"))),
    }
}
fn uuid_parse(vm: &mut Vm, args: &[JValue]) -> R {
    parsed(vm, args[1], None)
}
fn uuid_parse_hex(vm: &mut Vm, args: &[JValue]) -> R {
    parsed(vm, args[1], Some(false))
}
fn uuid_parse_dashed(vm: &mut Vm, args: &[JValue]) -> R {
    parsed(vm, args[1], Some(true))
}
fn uuid_string(vm: &mut Vm, args: &[JValue]) -> R {
    let text = uuid_text(vm, args[0])?.ok_or_else(|| npe(vm))?;
    Ok(vm.alloc_string(&text))
}
fn uuid_hex(vm: &mut Vm, args: &[JValue]) -> R {
    let text = uuid_text(vm, args[0])?.ok_or_else(|| npe(vm))?;
    Ok(vm.alloc_string(&text.replace('-', "")))
}
fn uuid_equals(vm: &mut Vm, args: &[JValue]) -> R {
    let text = uuid_text(vm, args[0])?;
    let same = text.is_some() && text == uuid_text(vm, args[1])?;
    Ok(JValue::Int(i32::from(same)))
}
fn uuid_hash(vm: &mut Vm, args: &[JValue]) -> R {
    let text = uuid_text(vm, args[0])?.ok_or_else(|| npe(vm))?;
    let bytes = parse_digits(&text, None).ok_or_else(|| npe(vm))?;
    let half = |at: usize| i64::from_be_bytes(bytes[at..at + 8].try_into().unwrap());
    let mixed = half(0) ^ half(8);
    Ok(JValue::Int((mixed ^ (mixed >> 32)) as i32))
}

// MARK: java.util.TreeMap

fn tree(vm: &mut Vm, map: JValue) -> Result<Vec<(JValue, JValue)>, NatErr> {
    if map.is_null_ref() {
        return Err(npe(vm));
    }
    match vm.payload_of(map) {
        Some(Native::Map(entries)) => Ok(entries),
        _ => Ok(vec![]),
    }
}
fn comparator(vm: &Vm, map: JValue) -> JValue {
    vm.arena.objects[map.as_obj() as usize]
        .fields
        .first()
        .copied()
        .unwrap_or(JValue::Null)
}
fn compare(vm: &mut Vm, comparator: JValue, a: JValue, b: JValue) -> Result<i32, NatErr> {
    charge(vm, 1)?;
    if comparator.is_null_ref() {
        if a.is_null_ref() || b.is_null_ref() {
            return Err(npe(vm));
        }
        if let (Some(a), Some(b)) = (vm.str_of_jvalue(a), vm.str_of_jvalue(b)) {
            return Ok(a.encode_utf16().cmp(b.encode_utf16()) as i32);
        }
        return Ok(vm
            .invoke_virtual_args(a, "compareTo", "(Ljava/lang/Object;)I", vec![b])
            .map_err(rethrow)?
            .as_int());
    }
    Ok(vm
        .invoke_virtual_args(
            comparator,
            "compare",
            "(Ljava/lang/Object;Ljava/lang/Object;)I",
            vec![a, b],
        )
        .map_err(rethrow)?
        .as_int())
}
/// The key's place: `Ok` where it is, `Err` where it would go.
fn place(
    vm: &mut Vm,
    comparator: JValue,
    entries: &[(JValue, JValue)],
    key: JValue,
) -> Result<Result<usize, usize>, NatErr> {
    let (mut low, mut high) = (0, entries.len());
    while low < high {
        let middle = (low + high) / 2;
        match compare(vm, comparator, entries[middle].0, key)? {
            0 => return Ok(Ok(middle)),
            order if order < 0 => low = middle + 1,
            _ => high = middle,
        }
    }
    Ok(Err(low))
}
fn insert(
    vm: &mut Vm,
    order: JValue,
    entries: &mut Vec<(JValue, JValue)>,
    key: JValue,
    value: JValue,
) -> R {
    if entries.is_empty() {
        // Java checks the first key against itself.
        compare(vm, order, key, key)?;
    }
    if entries.len() >= LIMIT {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    Ok(match place(vm, order, entries, key)? {
        Ok(index) => std::mem::replace(&mut entries[index].1, value),
        Err(index) => {
            entries.insert(index, (key, value));
            JValue::Null
        }
    })
}
fn store(vm: &mut Vm, map: JValue, entries: Vec<(JValue, JValue)>) {
    vm.arena.objects[map.as_obj() as usize].native = Some(Native::Map(entries));
}
fn tree_new(vm: &mut Vm, args: &[JValue]) -> R {
    store(vm, args[0], vec![]);
    Ok(JValue::Null)
}
fn tree_new_ordered(vm: &mut Vm, args: &[JValue]) -> R {
    store(vm, args[0], vec![]);
    vm.arena.objects[args[0].as_obj() as usize].fields = vec![args[1]];
    Ok(JValue::Null)
}
fn tree_put(vm: &mut Vm, args: &[JValue]) -> R {
    let mut entries = tree(vm, args[0])?;
    charge(vm, entries.len())?;
    let order = comparator(vm, args[0]);
    let previous = insert(vm, order, &mut entries, args[1], args[2])?;
    store(vm, args[0], entries);
    Ok(previous)
}
fn tree_put_all(vm: &mut Vm, args: &[JValue]) -> R {
    let added = tree(vm, args[1])?;
    let mut entries = tree(vm, args[0])?;
    charge(vm, entries.len() + added.len())?;
    let order = comparator(vm, args[0]);
    for (key, value) in added {
        insert(vm, order, &mut entries, key, value)?;
    }
    store(vm, args[0], entries);
    Ok(JValue::Null)
}
fn tree_copy(vm: &mut Vm, args: &[JValue]) -> R {
    store(vm, args[0], vec![]);
    tree_put_all(vm, args)
}
fn tree_remove(vm: &mut Vm, args: &[JValue]) -> R {
    let mut entries = tree(vm, args[0])?;
    charge(vm, entries.len())?;
    let order = comparator(vm, args[0]);
    let Ok(index) = place(vm, order, &entries, args[1])? else {
        return Ok(JValue::Null);
    };
    let (_, previous) = entries.remove(index);
    store(vm, args[0], entries);
    Ok(previous)
}
fn tree_clear(vm: &mut Vm, args: &[JValue]) -> R {
    tree(vm, args[0])?;
    store(vm, args[0], vec![]);
    Ok(JValue::Null)
}
fn end_key(vm: &mut Vm, args: &[JValue], last: bool) -> R {
    let entries = tree(vm, args[0])?;
    let entry = if last {
        entries.last()
    } else {
        entries.first()
    };
    match entry {
        Some((key, _)) => Ok(*key),
        None => Err(NatErr::Throw(vm.throwable_of(
            "Ljava/util/NoSuchElementException;",
            "the map is empty",
        ))),
    }
}
fn tree_first(vm: &mut Vm, args: &[JValue]) -> R {
    end_key(vm, args, false)
}
fn tree_last(vm: &mut Vm, args: &[JValue]) -> R {
    end_key(vm, args, true)
}

// MARK: Certificates

fn trust_algorithm(vm: &mut Vm, _: &[JValue]) -> R {
    Ok(vm.alloc_string("PKIX"))
}
fn store_type(vm: &mut Vm, _: &[JValue]) -> R {
    Ok(vm.alloc_string("BKS"))
}
fn trust_factory(vm: &mut Vm, args: &[JValue]) -> R {
    vm.str_of_jvalue(args[0]).ok_or_else(|| npe(vm))?;
    opaque(vm, TRUST_FACTORY)
}
fn key_store(vm: &mut Vm, args: &[JValue]) -> R {
    vm.str_of_jvalue(args[0]).ok_or_else(|| npe(vm))?;
    opaque(vm, KEY_STORE)
}
/// The host's own verification stands behind every trust manager.
fn trust_managers(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    let system = opaque(vm, super::catalog_gap_compat::TRUST)?;
    vm.alloc_native(
        "[Ljavax/net/ssl/TrustManager;",
        Native::Array(ArrayData::Obj(vec![system])),
    )
    .map_err(NatErr::Fatal)
}
fn certificate_factory(vm: &mut Vm, args: &[JValue]) -> R {
    let kind = vm.str_of_jvalue(args[0]).ok_or_else(|| npe(vm))?;
    if !matches!(kind.to_ascii_uppercase().as_str(), "X.509" | "X509") {
        return Err(NatErr::Throw(vm.throwable_of(
            "Ljava/security/cert/CertificateException;",
            format!("{kind} not found"),
        )));
    }
    opaque(vm, CERTIFICATES)
}
fn certificate(vm: &mut Vm, args: &[JValue]) -> R {
    if args[1].is_null_ref() {
        return Err(npe(vm));
    }
    charge(vm, 1)?;
    opaque(vm, HELD)
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    for class in [
        KEY_STORE,
        TRUST_FACTORY,
        CERTIFICATES,
        HELD,
        UUID,
        UUID_COMPANION,
    ] {
        vm.register_native(NativeEntry {
            class,
            name: "__marker",
            sig: "()V",
            instance: true,
            f: super::abstract_function,
        })?;
    }
    let entries: &[(&'static str, &'static str, &'static str, bool, NativeFn)] = &[
        (
            UUID_COMPANION,
            "random",
            "()Lkotlin/uuid/Uuid;",
            true,
            uuid_random,
        ),
        (
            UUID_COMPANION,
            "generateV4",
            "()Lkotlin/uuid/Uuid;",
            true,
            uuid_random,
        ),
        (
            UUID_COMPANION,
            "parse",
            "(Ljava/lang/String;)Lkotlin/uuid/Uuid;",
            true,
            uuid_parse,
        ),
        (
            UUID_COMPANION,
            "parseHex",
            "(Ljava/lang/String;)Lkotlin/uuid/Uuid;",
            true,
            uuid_parse_hex,
        ),
        (
            UUID_COMPANION,
            "parseHexDash",
            "(Ljava/lang/String;)Lkotlin/uuid/Uuid;",
            true,
            uuid_parse_dashed,
        ),
        (UUID, "toString", "()Ljava/lang/String;", true, uuid_string),
        (
            UUID,
            "toHexDashString",
            "()Ljava/lang/String;",
            true,
            uuid_string,
        ),
        (UUID, "toHexString", "()Ljava/lang/String;", true, uuid_hex),
        (UUID, "equals", "(Ljava/lang/Object;)Z", true, uuid_equals),
        (UUID, "hashCode", "()I", true, uuid_hash),
        (TREE, "<init>", "()V", true, tree_new),
        (
            TREE,
            "<init>",
            "(Ljava/util/Comparator;)V",
            true,
            tree_new_ordered,
        ),
        (TREE, "<init>", "(Ljava/util/Map;)V", true, tree_copy),
        (
            TREE,
            "put",
            "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;",
            true,
            tree_put,
        ),
        (TREE, "putAll", "(Ljava/util/Map;)V", true, tree_put_all),
        (TREE, "remove", OBJECT_TO_OBJECT, true, tree_remove),
        (TREE, "clear", "()V", true, tree_clear),
        (TREE, "firstKey", "()Ljava/lang/Object;", true, tree_first),
        (TREE, "lastKey", "()Ljava/lang/Object;", true, tree_last),
        (
            TRUST_FACTORY,
            "getDefaultAlgorithm",
            "()Ljava/lang/String;",
            false,
            trust_algorithm,
        ),
        (
            TRUST_FACTORY,
            "getInstance",
            "(Ljava/lang/String;)Ljavax/net/ssl/TrustManagerFactory;",
            false,
            trust_factory,
        ),
        (
            TRUST_FACTORY,
            "init",
            "(Ljava/security/KeyStore;)V",
            true,
            nothing,
        ),
        (
            TRUST_FACTORY,
            "getTrustManagers",
            "()[Ljavax/net/ssl/TrustManager;",
            true,
            trust_managers,
        ),
        (
            KEY_STORE,
            "getDefaultType",
            "()Ljava/lang/String;",
            false,
            store_type,
        ),
        (
            KEY_STORE,
            "getInstance",
            "(Ljava/lang/String;)Ljava/security/KeyStore;",
            false,
            key_store,
        ),
        (
            KEY_STORE,
            "load",
            "(Ljava/security/KeyStore$LoadStoreParameter;)V",
            true,
            nothing,
        ),
        (
            KEY_STORE,
            "load",
            "(Ljava/io/InputStream;[C)V",
            true,
            nothing,
        ),
        (
            KEY_STORE,
            "setCertificateEntry",
            "(Ljava/lang/String;Ljava/security/cert/Certificate;)V",
            true,
            nothing,
        ),
        (
            CERTIFICATES,
            "getInstance",
            "(Ljava/lang/String;)Ljava/security/cert/CertificateFactory;",
            false,
            certificate_factory,
        ),
        (
            CERTIFICATES,
            "generateCertificate",
            "(Ljava/io/InputStream;)Ljava/security/cert/Certificate;",
            true,
            certificate,
        ),
        // WebKit draws no scroll bars into a page AniNext reads.
        (WEB, "setVerticalScrollBarEnabled", "(Z)V", true, nothing),
        (WEB, "setHorizontalScrollBarEnabled", "(Z)V", true, nothing),
    ];
    for &(class, name, sig, instance, f) in entries {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f,
        })?;
    }
    let object = vm.ensure_class_by_desc("Ljava/lang/Object;")?;
    let base = super::kotlin_type_compat::marker(vm, CERTIFICATE);
    let x509 = super::kotlin_type_compat::marker(vm, X509);
    let held = vm.ensure_class_by_desc(HELD)?;
    vm.classes[held as usize].superclass = Some(object);
    for parent in [base, x509] {
        if !vm.classes[held as usize].interfaces.contains(&parent) {
            vm.classes[held as usize].interfaces.push(parent);
        }
    }
    // A CompletableDeferred is the Deferred it completes.
    let deferred = vm.ensure_class_by_desc("Lkotlinx/coroutines/Deferred;")?;
    let completable = vm.ensure_class_by_desc("Lkotlinx/coroutines/CompletableDeferred;")?;
    if !vm.is_assignable(completable, deferred)? {
        vm.classes[completable as usize].interfaces.push(deferred);
    }
    let companion = opaque(vm, UUID_COMPANION).map_err(|error| match error {
        NatErr::Fatal(error) => error,
        NatErr::Throw(object) => JvmError::Uncaught(object),
    })?;
    super::multipart_compat::static_value(vm, UUID, "Companion", UUID_COMPANION, companion)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    #[test]
    fn uuids_are_version_4_and_parse_like_kotlins() {
        let mut vm = vm();
        let one = uuid_random(&mut vm, &[]).unwrap();
        let text = uuid_text(&mut vm, one).unwrap().unwrap();
        assert_eq!((text.len(), &text[14..15]), (36, "4"));
        assert!("89ab".contains(&text[19..20]), "{text}");
        let two = uuid_random(&mut vm, &[]).unwrap();
        assert_eq!(uuid_equals(&mut vm, &[one, two]).unwrap(), JValue::Int(0));
        let hex = uuid_hex(&mut vm, &[one]).unwrap();
        let same = uuid_parse(&mut vm, &[JValue::Null, hex]).unwrap();
        assert_eq!(uuid_equals(&mut vm, &[one, same]).unwrap(), JValue::Int(1));
        assert_eq!(
            uuid_hash(&mut vm, &[one]).unwrap(),
            uuid_hash(&mut vm, &[same]).unwrap()
        );
        assert!(uuid_parse_dashed(&mut vm, &[JValue::Null, hex]).is_err());
        let wrong = vm.alloc_string("0b0e7a52-6c1d-4f65-9b61_2f6d1a7f2f11");
        assert!(uuid_parse(&mut vm, &[JValue::Null, wrong]).is_err());
    }
    #[test]
    fn a_tree_map_keeps_its_keys_in_order_and_replaces_equal_ones() {
        let mut vm = vm();
        let map = opaque(&mut vm, TREE).unwrap();
        tree_new(&mut vm, &[map]).unwrap();
        for (key, value) in [("b", 1), ("a", 2), ("c", 3), ("b", 4)] {
            let key = vm.alloc_string(key);
            tree_put(&mut vm, &[map, key, JValue::Int(value)]).unwrap();
        }
        let entries = tree(&mut vm, map).unwrap();
        let entries: Vec<_> = entries
            .into_iter()
            .map(|(key, value)| (vm.str_of_jvalue(key).unwrap(), value))
            .collect();
        assert_eq!(
            entries,
            [
                ("a".to_string(), JValue::Int(2)),
                ("b".to_string(), JValue::Int(4)),
                ("c".to_string(), JValue::Int(3))
            ]
        );
        assert!(tree_put(&mut vm, &[map, JValue::Null, JValue::Null]).is_err());
    }
}
