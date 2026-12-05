//! Android value objects extensions read fields from (ApplicationInfo,
//! Configuration, DisplayMetrics), Locale.Builder, the ICU collator
//! (RuleBasedCollator with numeric ordering) and the SuspendFunction marker.
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use std::cmp::Ordering;
type R = Result<JValue, NatErr>;

const APPLICATION_INFO: &str = "Landroid/content/pm/ApplicationInfo;";
const CONFIGURATION: &str = "Landroid/content/res/Configuration;";
const DISPLAY_METRICS: &str = "Landroid/util/DisplayMetrics;";
const LOCALE_BUILDER: &str = "Ljava/util/Locale$Builder;";
const ICU_COLLATOR: &str = "Landroid/icu/text/Collator;";
const RULE_COLLATOR: &str = "Landroid/icu/text/RuleBasedCollator;";
const PACKAGE: &str = "eu.kanade.tachiyomi";

enum Value {
    Int(i32),
    Float(f32),
    Text(&'static str),
    Locale,
    Null,
}

const APPLICATION_FIELDS: &[(&str, &str, Value)] = &[
    ("flags", "I", Value::Int(0)),
    ("packageName", "Ljava/lang/String;", Value::Text(PACKAGE)),
    ("processName", "Ljava/lang/String;", Value::Text(PACKAGE)),
    (
        "dataDir",
        "Ljava/lang/String;",
        Value::Text("/data/user/0/eu.kanade.tachiyomi"),
    ),
    (
        "nativeLibraryDir",
        "Ljava/lang/String;",
        Value::Text("/data/app/eu.kanade.tachiyomi/lib"),
    ),
    (
        "sourceDir",
        "Ljava/lang/String;",
        Value::Text("/data/app/eu.kanade.tachiyomi/base.apk"),
    ),
    ("targetSdkVersion", "I", Value::Int(34)),
    ("minSdkVersion", "I", Value::Int(26)),
    ("uid", "I", Value::Int(10_000)),
    ("enabled", "Z", Value::Int(1)),
    ("metaData", "Landroid/os/Bundle;", Value::Null),
];

// A light-mode phone in portrait.
const CONFIGURATION_FIELDS: &[(&str, &str, Value)] = &[
    ("uiMode", "I", Value::Int(0x11)),
    ("orientation", "I", Value::Int(1)),
    ("screenWidthDp", "I", Value::Int(393)),
    ("screenHeightDp", "I", Value::Int(852)),
    ("smallestScreenWidthDp", "I", Value::Int(393)),
    ("densityDpi", "I", Value::Int(480)),
    ("fontScale", "F", Value::Float(1.0)),
    ("screenLayout", "I", Value::Int(0x12)),
    ("touchscreen", "I", Value::Int(3)),
    ("keyboard", "I", Value::Int(1)),
    ("navigation", "I", Value::Int(1)),
    ("locale", "Ljava/util/Locale;", Value::Locale),
];

const DISPLAY_FIELDS: &[(&str, &str, Value)] = &[
    ("widthPixels", "I", Value::Int(1179)),
    ("heightPixels", "I", Value::Int(2556)),
    ("density", "F", Value::Float(3.0)),
    ("scaledDensity", "F", Value::Float(3.0)),
    ("densityDpi", "I", Value::Int(480)),
    ("xdpi", "F", Value::Float(460.0)),
    ("ydpi", "F", Value::Float(460.0)),
];

fn charge(vm: &mut Vm, cost: i64) -> Result<(), NatErr> {
    if vm.budget <= cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}

fn register(
    vm: &mut Vm,
    class: &'static str,
    name: &'static str,
    sig: &'static str,
    instance: bool,
    f: NativeFn,
) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class,
        name,
        sig,
        instance,
        f,
    })
}

fn existing(vm: &mut Vm, class: &str, name: &str, sig: &str) -> Option<NativeFn> {
    let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
    vm.natives.get(&key).copied()
}

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}

fn this(_vm: &mut Vm, args: &[JValue]) -> R {
    Ok(args[0])
}

fn nothing(_vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(JValue::Null)
}

fn missing(what: &str) -> NatErr {
    NatErr::Fatal(JvmError::Resolution(format!("no method {what}")))
}

fn escape_html(vm: &mut Vm, args: &[JValue]) -> R {
    use std::fmt::Write;
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    let text = match vm.str_of_jvalue(args[0]) {
        Some(text) => text,
        None => {
            let string = vm
                .invoke_virtual(args[0], "toString", "()Ljava/lang/String;")
                .map_err(|error| match error {
                    JvmError::Uncaught(id) => NatErr::Throw(id),
                    other => NatErr::Fatal(other),
                })?;
            vm.str_of_jvalue(string).ok_or_else(|| npe(vm))?
        }
    };
    let mut result = String::new();
    let mut chars = text.chars().peekable();
    while let Some(ch) = chars.next() {
        charge(vm, 1)?;
        match ch {
            '<' => result.push_str("&lt;"),
            '>' => result.push_str("&gt;"),
            '&' => result.push_str("&amp;"),
            ' ' if chars.peek() == Some(&' ') => result.push_str("&nbsp;"),
            ' '..='~' => result.push(ch),
            _ => write!(result, "&#{};", u32::from(ch)).unwrap(),
        }
        if result.len() > 16 * 1024 * 1024 {
            return Err(NatErr::Fatal(JvmError::Resolution(
                "HTML output exceeds size limit".into(),
            )));
        }
    }
    Ok(vm.alloc_string(&result))
}

/// Gives a host class public instance fields so guest `iget`/`iput` work.
fn data_class(vm: &mut Vm, desc: &str, fields: &[(&str, &str, Value)]) -> Result<(), JvmError> {
    let id = vm.ensure_class_by_desc(desc)?;
    if !vm.classes[id as usize].instance_fields.is_empty() {
        return Ok(());
    }
    for (offset, (name, ty, _)) in fields.iter().enumerate() {
        let (name, ty) = (vm.intern(name), vm.intern(ty));
        vm.classes[id as usize]
            .instance_fields
            .push((name, ty, 0x0001));
        vm.classes[id as usize]
            .field_offsets
            .insert((name, ty), offset as u32);
    }
    Ok(())
}

fn data_object(vm: &mut Vm, desc: &str, fields: &[(&str, &str, Value)]) -> R {
    charge(vm, 1)?;
    let class = vm.ensure_class_by_desc(desc).map_err(NatErr::Fatal)?;
    let object = vm.alloc_instance(class).map_err(NatErr::Fatal)?;
    let mut values = Vec::with_capacity(fields.len());
    for (_, _, value) in fields {
        values.push(match value {
            Value::Int(v) => JValue::Int(*v),
            Value::Float(v) => JValue::Float(*v),
            Value::Text(text) => vm.alloc_string(text),
            Value::Locale => default_locale(vm)?,
            Value::Null => JValue::Null,
        });
    }
    let slots = &mut vm.arena.objects[object as usize].fields;
    if slots.len() == values.len() {
        *slots = values;
    }
    Ok(JValue::Obj(object))
}

fn default_locale(vm: &mut Vm) -> R {
    let f = existing(
        vm,
        "Ljava/util/Locale;",
        "getDefault",
        "()Ljava/util/Locale;",
    )
    .ok_or_else(|| missing("Locale.getDefault"))?;
    f(vm, &[])
}

fn application_info(vm: &mut Vm, _args: &[JValue]) -> R {
    data_object(vm, APPLICATION_INFO, APPLICATION_FIELDS)
}

fn configuration(vm: &mut Vm, _args: &[JValue]) -> R {
    data_object(vm, CONFIGURATION, CONFIGURATION_FIELDS)
}

fn display_metrics(vm: &mut Vm, _args: &[JValue]) -> R {
    data_object(vm, DISPLAY_METRICS, DISPLAY_FIELDS)
}

fn configuration_locales(vm: &mut Vm, _args: &[JValue]) -> R {
    let f = existing(
        vm,
        "Landroid/os/LocaleList;",
        "getDefault",
        "()Landroid/os/LocaleList;",
    )
    .ok_or_else(|| missing("LocaleList.getDefault"))?;
    f(vm, &[])
}

// ---- java.util.Locale.Builder: [language, script, region, variant] ----

fn builder_parts(vm: &mut Vm, builder: JValue) -> Result<&mut Vec<JValue>, NatErr> {
    if builder.is_null_ref() {
        return Err(npe(vm));
    }
    let object = &mut vm.arena.objects[builder.as_obj() as usize];
    if !matches!(object.native, Some(Native::List(ref parts)) if parts.len() == 4) {
        object.native = Some(Native::List(vec![JValue::Null; 4]));
    }
    match object.native.as_mut() {
        Some(Native::List(parts)) => Ok(parts),
        _ => unreachable!(),
    }
}

fn builder_init(vm: &mut Vm, args: &[JValue]) -> R {
    builder_parts(vm, args[0])?;
    Ok(JValue::Null)
}

fn builder_set(vm: &mut Vm, args: &[JValue], slot: usize) -> R {
    let value = args[1];
    if !value.is_null_ref() {
        let text = vm.str_of_jvalue(value).unwrap_or_default();
        let valid = match slot {
            0 => {
                text.is_empty()
                    || (2..=8).contains(&text.len())
                        && text.bytes().all(|b| b.is_ascii_alphabetic())
            }
            1 => {
                text.is_empty() || text.len() == 4 && text.bytes().all(|b| b.is_ascii_alphabetic())
            }
            2 => {
                text.is_empty()
                    || (text.len() == 2 && text.bytes().all(|b| b.is_ascii_alphabetic()))
                    || (text.len() == 3 && text.bytes().all(|b| b.is_ascii_digit()))
            }
            _ => {
                text.len() <= 64
                    && text
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
            }
        };
        if !valid {
            return Err(NatErr::Throw(vm.throwable_of(
                "Ljava/util/IllformedLocaleException;",
                format!("Ill-formed locale part: {text}"),
            )));
        }
    }
    builder_parts(vm, args[0])?[slot] = value;
    Ok(args[0])
}

fn builder_language(vm: &mut Vm, args: &[JValue]) -> R {
    builder_set(vm, args, 0)
}

fn builder_script(vm: &mut Vm, args: &[JValue]) -> R {
    builder_set(vm, args, 1)
}

fn builder_region(vm: &mut Vm, args: &[JValue]) -> R {
    builder_set(vm, args, 2)
}

fn builder_variant(vm: &mut Vm, args: &[JValue]) -> R {
    builder_set(vm, args, 3)
}

fn builder_clear(vm: &mut Vm, args: &[JValue]) -> R {
    *builder_parts(vm, args[0])? = vec![JValue::Null; 4];
    Ok(args[0])
}

fn builder_set_locale(vm: &mut Vm, args: &[JValue]) -> R {
    let tag = existing(
        vm,
        "Ljava/util/Locale;",
        "toLanguageTag",
        "()Ljava/lang/String;",
    )
    .ok_or_else(|| missing("Locale.toLanguageTag"))?;
    let text = tag(vm, &[args[1]])?;
    builder_tag(vm, &[args[0], text])
}

fn builder_tag(vm: &mut Vm, args: &[JValue]) -> R {
    let text = vm.str_of_jvalue(args[1]).unwrap_or_default();
    let mut parts = vec![JValue::Null; 4];
    for (index, piece) in text
        .split(['-', '_'])
        .filter(|p| !p.is_empty())
        .take(3)
        .enumerate()
    {
        let slot = match (index, piece.len()) {
            (0, _) => 0,
            (_, 4) => 1,
            _ => 2,
        };
        parts[slot] = vm.alloc_string(piece);
    }
    *builder_parts(vm, args[0])? = parts;
    Ok(args[0])
}

fn builder_build(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 1)?;
    let parts = builder_parts(vm, args[0])?.clone();
    let pieces: Vec<String> = parts
        .iter()
        .take(3)
        .map(|part| vm.str_of_jvalue(*part).unwrap_or_default())
        .collect();
    let mut tag = pieces[0].to_ascii_lowercase();
    if tag.is_empty() {
        tag = "und".into();
    }
    if !pieces[1].is_empty() {
        let mut script = pieces[1].to_ascii_lowercase();
        script[..1].make_ascii_uppercase();
        tag = format!("{tag}-{script}");
    }
    if !pieces[2].is_empty() {
        tag = format!("{tag}-{}", pieces[2].to_ascii_uppercase());
    }
    let for_tag = existing(
        vm,
        "Ljava/util/Locale;",
        "forLanguageTag",
        "(Ljava/lang/String;)Ljava/util/Locale;",
    )
    .ok_or_else(|| missing("Locale.forLanguageTag"))?;
    let text = vm.alloc_string(&tag);
    for_tag(vm, &[text])
}

/// `Locale.toLanguageTag()` from the language and country natives.
fn language_tag(vm: &mut Vm, args: &[JValue]) -> R {
    let language = existing(
        vm,
        "Ljava/util/Locale;",
        "getLanguage",
        "()Ljava/lang/String;",
    )
    .ok_or_else(|| missing("Locale.getLanguage"))?;
    let country = existing(
        vm,
        "Ljava/util/Locale;",
        "getCountry",
        "()Ljava/lang/String;",
    )
    .ok_or_else(|| missing("Locale.getCountry"))?;
    let language = language(vm, args)?;
    let language = vm.str_of_jvalue(language).unwrap_or_default();
    let country = country(vm, args)?;
    let country = vm.str_of_jvalue(country).unwrap_or_default();
    let mut tag = if language.is_empty() {
        "und".to_owned()
    } else {
        language.replace('_', "-")
    };
    if !country.is_empty() {
        tag = format!("{tag}-{country}");
    }
    Ok(vm.alloc_string(&tag))
}

// ---- android.icu.text.Collator ----
// Android returns a RuleBasedCollator; payload AtomicBool = numeric ordering.

fn icu_collator(vm: &mut Vm, _args: &[JValue]) -> R {
    charge(vm, 1)?;
    vm.alloc_native(RULE_COLLATOR, Native::AtomicBool(false))
        .map_err(NatErr::Fatal)
}

fn numeric_collation(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    vm.arena.objects[args[0].as_obj() as usize].native =
        Some(Native::AtomicBool(args[1].as_int() != 0));
    Ok(JValue::Null)
}

fn natural(a: &str, b: &str) -> Ordering {
    let (mut x, mut y) = (a.chars().peekable(), b.chars().peekable());
    loop {
        match (x.peek().copied(), y.peek().copied()) {
            (None, None) => return Ordering::Equal,
            (None, Some(_)) => return Ordering::Less,
            (Some(_), None) => return Ordering::Greater,
            (Some(p), Some(q)) if p.is_ascii_digit() && q.is_ascii_digit() => {
                let mut left = String::new();
                while let Some(c) = x.peek().copied().filter(char::is_ascii_digit) {
                    left.push(c);
                    x.next();
                }
                let mut right = String::new();
                while let Some(c) = y.peek().copied().filter(char::is_ascii_digit) {
                    right.push(c);
                    y.next();
                }
                let (l, r) = (left.trim_start_matches('0'), right.trim_start_matches('0'));
                let order = l.len().cmp(&r.len()).then_with(|| l.cmp(r));
                if order != Ordering::Equal {
                    return order;
                }
            }
            (Some(p), Some(q)) => {
                let order = p.to_lowercase().cmp(q.to_lowercase());
                if order != Ordering::Equal {
                    return order;
                }
                x.next();
                y.next();
            }
        }
    }
}

fn icu_compare(vm: &mut Vm, args: &[JValue]) -> R {
    let numeric = matches!(vm.payload_of(args[0]), Some(Native::AtomicBool(true)));
    let (Some(a), Some(b)) = (vm.str_of_jvalue(args[1]), vm.str_of_jvalue(args[2])) else {
        return Err(npe(vm));
    };
    charge(vm, 1 + ((a.len() + b.len()) / 4096) as i64)?;
    let order = if numeric {
        natural(&a, &b)
    } else {
        a.to_lowercase().cmp(&b.to_lowercase())
    }
    .then_with(|| a.cmp(&b));
    Ok(JValue::Int(order as i32))
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    register(
        vm,
        "Landroid/text/Html;",
        "escapeHtml",
        "(Ljava/lang/CharSequence;)Ljava/lang/String;",
        false,
        escape_html,
    )?;
    register(
        vm,
        APPLICATION_INFO,
        "toString",
        "()Ljava/lang/String;",
        true,
        |vm, _| Ok(vm.alloc_string("ApplicationInfo{eu.kanade.tachiyomi}")),
    )?;
    data_class(vm, APPLICATION_INFO, APPLICATION_FIELDS)?;
    for class in [
        "Landroid/content/Context;",
        "Landroid/content/ContextWrapper;",
        "Landroid/app/Application;",
    ] {
        register(
            vm,
            class,
            "getApplicationInfo",
            "()Landroid/content/pm/ApplicationInfo;",
            true,
            application_info,
        )?;
    }

    register(
        vm,
        CONFIGURATION,
        "getLocales",
        "()Landroid/os/LocaleList;",
        true,
        configuration_locales,
    )?;
    register(
        vm,
        CONFIGURATION,
        "getLayoutDirection",
        "()I",
        true,
        |_, _| Ok(JValue::Int(0)),
    )?;
    data_class(vm, CONFIGURATION, CONFIGURATION_FIELDS)?;
    register(
        vm,
        "Landroid/content/res/Resources;",
        "getConfiguration",
        "()Landroid/content/res/Configuration;",
        true,
        configuration,
    )?;
    register(vm, DISPLAY_METRICS, "setToDefaults", "()V", true, nothing)?;
    data_class(vm, DISPLAY_METRICS, DISPLAY_FIELDS)?;
    register(
        vm,
        "Landroid/content/res/Resources;",
        "getDisplayMetrics",
        "()Landroid/util/DisplayMetrics;",
        true,
        display_metrics,
    )?;

    if existing(
        vm,
        "Ljava/util/Locale;",
        "toLanguageTag",
        "()Ljava/lang/String;",
    )
    .is_none()
    {
        register(
            vm,
            "Ljava/util/Locale;",
            "toLanguageTag",
            "()Ljava/lang/String;",
            true,
            language_tag,
        )?;
    }
    register(vm, LOCALE_BUILDER, "<init>", "()V", true, builder_init)?;
    register(
        vm,
        LOCALE_BUILDER,
        "setLanguage",
        "(Ljava/lang/String;)Ljava/util/Locale$Builder;",
        true,
        builder_language,
    )?;
    register(
        vm,
        LOCALE_BUILDER,
        "setScript",
        "(Ljava/lang/String;)Ljava/util/Locale$Builder;",
        true,
        builder_script,
    )?;
    register(
        vm,
        LOCALE_BUILDER,
        "setRegion",
        "(Ljava/lang/String;)Ljava/util/Locale$Builder;",
        true,
        builder_region,
    )?;
    register(
        vm,
        LOCALE_BUILDER,
        "setVariant",
        "(Ljava/lang/String;)Ljava/util/Locale$Builder;",
        true,
        builder_variant,
    )?;
    register(
        vm,
        LOCALE_BUILDER,
        "setLanguageTag",
        "(Ljava/lang/String;)Ljava/util/Locale$Builder;",
        true,
        builder_tag,
    )?;
    register(
        vm,
        LOCALE_BUILDER,
        "setLocale",
        "(Ljava/util/Locale;)Ljava/util/Locale$Builder;",
        true,
        builder_set_locale,
    )?;
    register(
        vm,
        LOCALE_BUILDER,
        "clear",
        "()Ljava/util/Locale$Builder;",
        true,
        builder_clear,
    )?;
    register(
        vm,
        LOCALE_BUILDER,
        "build",
        "()Ljava/util/Locale;",
        true,
        builder_build,
    )?;
    vm.ensure_class_by_desc(LOCALE_BUILDER)?;

    register(
        vm,
        ICU_COLLATOR,
        "getInstance",
        "()Landroid/icu/text/Collator;",
        false,
        icu_collator,
    )?;
    register(
        vm,
        ICU_COLLATOR,
        "getInstance",
        "(Ljava/util/Locale;)Landroid/icu/text/Collator;",
        false,
        icu_collator,
    )?;
    register(
        vm,
        ICU_COLLATOR,
        "compare",
        "(Ljava/lang/String;Ljava/lang/String;)I",
        true,
        icu_compare,
    )?;
    register(
        vm,
        ICU_COLLATOR,
        "compare",
        "(Ljava/lang/Object;Ljava/lang/Object;)I",
        true,
        icu_compare,
    )?;
    register(
        vm,
        ICU_COLLATOR,
        "freeze",
        "()Landroid/icu/text/Collator;",
        true,
        this,
    )?;
    register(vm, ICU_COLLATOR, "setStrength", "(I)V", true, nothing)?;
    register(
        vm,
        RULE_COLLATOR,
        "setNumericCollation",
        "(Z)V",
        true,
        numeric_collation,
    )?;
    register(
        vm,
        RULE_COLLATOR,
        "freeze",
        "()Landroid/icu/text/Collator;",
        true,
        this,
    )?;
    let collator = vm.ensure_class_by_desc(ICU_COLLATOR)?;
    let comparator = vm.ensure_class_by_desc("Ljava/util/Comparator;")?;
    if !vm.classes[collator as usize]
        .interfaces
        .contains(&comparator)
    {
        vm.classes[collator as usize].interfaces.push(comparator);
    }

    super::kotlin_type_compat::marker(vm, "Lkotlin/coroutines/jvm/internal/SuspendFunction;");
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

    #[test]
    fn android_html_escapes_caption_text_and_preserves_runs_of_spaces() {
        let mut vm = vm();
        let caption = vm.alloc_string("<&> '  é😀\n");
        let escaped = vm
            .invoke_static(
                "Landroid/text/Html;",
                "escapeHtml",
                "(Ljava/lang/CharSequence;)Ljava/lang/String;",
                vec![caption],
            )
            .unwrap();
        assert_eq!(
            vm.str_of_jvalue(escaped).unwrap(),
            "&lt;&amp;&gt; '&nbsp; &#233;&#128512;&#10;"
        );
    }

    #[test]
    fn application_info_exposes_public_fields() {
        let mut vm = vm();
        let info = application_info(&mut vm, &[]).unwrap();
        let class = vm.ensure_class_by_desc(APPLICATION_INFO).unwrap();
        let (name, ty) = (vm.intern("dataDir"), vm.intern("Ljava/lang/String;"));
        let offset = vm.field_offset(class, name, ty).unwrap();
        let value = vm.arena.objects[info.as_obj() as usize].fields[offset as usize];
        assert_eq!(
            vm.str_of_jvalue(value).as_deref(),
            Some("/data/user/0/eu.kanade.tachiyomi")
        );
    }

    #[test]
    fn numeric_collation_orders_chapter_numbers() {
        let mut vm = vm();
        let collator = icu_collator(&mut vm, &[]).unwrap();
        let (two, ten) = (
            vm.alloc_string("Capítulo 2"),
            vm.alloc_string("Capítulo 10"),
        );
        assert_eq!(
            icu_compare(&mut vm, &[collator, two, ten]).unwrap(),
            JValue::Int(1)
        );
        numeric_collation(&mut vm, &[collator, JValue::Int(1)]).unwrap();
        assert_eq!(
            icu_compare(&mut vm, &[collator, two, ten]).unwrap(),
            JValue::Int(-1)
        );
    }

    #[test]
    fn locale_builder_composes_a_tag() {
        let mut vm = vm();
        let class = vm.ensure_class_by_desc(LOCALE_BUILDER).unwrap();
        let builder = JValue::Obj(vm.alloc_instance(class).unwrap());
        builder_init(&mut vm, &[builder]).unwrap();
        let pt = vm.alloc_string("pt");
        let br = vm.alloc_string("br");
        builder_language(&mut vm, &[builder, pt]).unwrap();
        builder_region(&mut vm, &[builder, br]).unwrap();
        let locale = builder_build(&mut vm, &[builder]).unwrap();
        let tag = existing(
            &mut vm,
            "Ljava/util/Locale;",
            "toLanguageTag",
            "()Ljava/lang/String;",
        )
        .unwrap();
        let text = tag(&mut vm, &[locale]).unwrap();
        assert_eq!(vm.str_of_jvalue(text).as_deref(), Some("pt-BR"));
        let bad = vm.alloc_string("p1");
        assert!(builder_language(&mut vm, &[builder, bad]).is_err());
    }
}
