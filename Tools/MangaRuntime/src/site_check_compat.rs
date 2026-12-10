//! A source's own site check, shown to the person.
//!
//! Keiyoushi's shared Turnstile code (MangaCloud, Comix) renders Cloudflare's
//! widget in a page of its own and takes the token from a JavaScript bridge.
//! The browser puts that page on screen for the person to complete
//! (`browser_compat` marks the load as a check); nothing here solves it.
//!
//! Around the page the code needs two Android pieces. It looks for the
//! resumed Activity before it shows the widget, and fails with "the app isn't
//! in the foreground" without one: a lifecycle listener is told at once that
//! AniNext's screen is resumed. It then shows the page in a Dialog: the page
//! is already on screen, so the dialog only keeps its content and listeners,
//! and `dismiss`/`cancel` call them as Android does.
//!
//! Dialog fields: content view, cancel listener, dismiss listener, showing.
use dexvm::vm::error::JvmError;
use dexvm::vm::object::Native;
use dexvm::vm::{NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;

type R = Result<JValue, NatErr>;
const APPLICATION: &str = "Landroid/app/Application;";
const ACTIVITY: &str = "Landroid/app/Activity;";
const DIALOG: &str = "Landroid/app/Dialog;";
const DIALOG_INTERFACE: &str = "Landroid/content/DialogInterface;";
const CALLBACKS: &str = "Landroid/app/Application$ActivityLifecycleCallbacks;";
const WEB: &str = "Landroid/webkit/WebView;";

fn invoke(vm: &mut Vm, receiver: JValue, name: &str, sig: &str, args: Vec<JValue>) -> R {
    vm.invoke_virtual_args(receiver, name, sig, args)
        .map_err(|error| match error {
            JvmError::Uncaught(object) => NatErr::Throw(object),
            other => NatErr::Fatal(other),
        })
}
fn field(vm: &Vm, object: JValue, index: usize) -> JValue {
    vm.arena.objects[object.as_obj() as usize]
        .fields
        .get(index)
        .copied()
        .unwrap_or(JValue::Null)
}
fn set(vm: &mut Vm, object: JValue, index: usize, value: JValue) {
    let fields = &mut vm.arena.objects[object.as_obj() as usize].fields;
    fields.resize(fields.len().max(index + 1), JValue::Null);
    fields[index] = value;
}
fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}
fn nothing(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Null)
}
fn no(_: &mut Vm, _: &[JValue]) -> R {
    Ok(JValue::Int(0))
}

/// AniNext's screen as the extension sees it: one Activity for the VM.
fn foreground(vm: &mut Vm) -> R {
    let class = vm.ensure_class_by_desc(ACTIVITY).map_err(NatErr::Fatal)?;
    if let Some(existing) = vm.classes[class as usize]
        .statics
        .iter()
        .copied()
        .find(|value| !value.is_null_ref())
    {
        return Ok(existing);
    }
    let activity = vm
        .alloc_native(
            ACTIVITY,
            Native::Activity {
                intent: JValue::Null,
                finished: false,
            },
        )
        .map_err(NatErr::Fatal)?;
    vm.classes[class as usize].statics.push(activity);
    vm.classes[class as usize].statics_lazy.push(None);
    Ok(activity)
}

/// The listener hears that the screen was created, started and resumed, as
/// it would had it registered before the screen came up.
fn register_callbacks(vm: &mut Vm, args: &[JValue]) -> R {
    let callbacks = args[1];
    if callbacks.is_null_ref() {
        return Err(npe(vm));
    }
    let activity = foreground(vm)?;
    invoke(
        vm,
        callbacks,
        "onActivityCreated",
        "(Landroid/app/Activity;Landroid/os/Bundle;)V",
        vec![activity, JValue::Null],
    )?;
    for name in ["onActivityStarted", "onActivityResumed"] {
        invoke(
            vm,
            callbacks,
            name,
            "(Landroid/app/Activity;)V",
            vec![activity],
        )?;
    }
    Ok(JValue::Null)
}
fn activity_application(vm: &mut Vm, _: &[JValue]) -> R {
    vm.alloc_native(APPLICATION, Native::Opaque)
        .map_err(NatErr::Fatal)
}

fn dialog_init(vm: &mut Vm, args: &[JValue]) -> R {
    vm.arena.objects[args[0].as_obj() as usize].fields =
        vec![JValue::Null, JValue::Null, JValue::Null, JValue::Int(0)];
    Ok(JValue::Null)
}
fn dialog_content(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], 0, args[1]);
    Ok(JValue::Null)
}
fn dialog_on_cancel(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], 1, args[1]);
    Ok(JValue::Null)
}
fn dialog_on_dismiss(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], 2, args[1]);
    Ok(JValue::Null)
}
fn dialog_show(vm: &mut Vm, args: &[JValue]) -> R {
    set(vm, args[0], 3, JValue::Int(1));
    Ok(JValue::Null)
}
fn dialog_showing(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(i32::from(!field(vm, args[0], 3).is_zero())))
}
fn dialog_dismiss(vm: &mut Vm, args: &[JValue]) -> R {
    if field(vm, args[0], 3).is_zero() {
        return Ok(JValue::Null);
    }
    set(vm, args[0], 3, JValue::Int(0));
    let listener = field(vm, args[0], 2);
    if !listener.is_null_ref() {
        invoke(
            vm,
            listener,
            "onDismiss",
            "(Landroid/content/DialogInterface;)V",
            vec![args[0]],
        )?;
    }
    Ok(JValue::Null)
}
fn dialog_cancel(vm: &mut Vm, args: &[JValue]) -> R {
    let listener = field(vm, args[0], 1);
    if !listener.is_null_ref() {
        invoke(
            vm,
            listener,
            "onCancel",
            "(Landroid/content/DialogInterface;)V",
            vec![args[0]],
        )?;
    }
    dialog_dismiss(vm, args)
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    super::kotlin_type_compat::marker(vm, CALLBACKS);
    let interface = super::kotlin_type_compat::marker(vm, DIALOG_INTERFACE);
    for listener in [
        "Landroid/content/DialogInterface$OnCancelListener;",
        "Landroid/content/DialogInterface$OnDismissListener;",
    ] {
        super::kotlin_type_compat::marker(vm, listener);
    }
    let entries: [(&'static str, &'static str, &'static str, NativeFn); 27] = [
        (
            APPLICATION,
            "registerActivityLifecycleCallbacks",
            "(Landroid/app/Application$ActivityLifecycleCallbacks;)V",
            register_callbacks,
        ),
        (
            APPLICATION,
            "unregisterActivityLifecycleCallbacks",
            "(Landroid/app/Application$ActivityLifecycleCallbacks;)V",
            nothing,
        ),
        (ACTIVITY, "isFinishing", "()Z", no),
        (ACTIVITY, "isDestroyed", "()Z", no),
        (
            ACTIVITY,
            "getApplication",
            "()Landroid/app/Application;",
            activity_application,
        ),
        (
            DIALOG,
            "<init>",
            "(Landroid/content/Context;)V",
            dialog_init,
        ),
        (
            DIALOG,
            "<init>",
            "(Landroid/content/Context;I)V",
            dialog_init,
        ),
        (DIALOG, "getWindow", "()Landroid/view/Window;", nothing),
        (
            DIALOG,
            "setContentView",
            "(Landroid/view/View;)V",
            dialog_content,
        ),
        (
            DIALOG,
            "setOnCancelListener",
            "(Landroid/content/DialogInterface$OnCancelListener;)V",
            dialog_on_cancel,
        ),
        (
            DIALOG,
            "setOnDismissListener",
            "(Landroid/content/DialogInterface$OnDismissListener;)V",
            dialog_on_dismiss,
        ),
        (DIALOG, "setCancelable", "(Z)V", nothing),
        (DIALOG, "setCanceledOnTouchOutside", "(Z)V", nothing),
        (DIALOG, "show", "()V", dialog_show),
        (DIALOG, "isShowing", "()Z", dialog_showing),
        (DIALOG, "dismiss", "()V", dialog_dismiss),
        (DIALOG, "hide", "()V", dialog_dismiss),
        (DIALOG, "cancel", "()V", dialog_cancel),
        (DIALOG_INTERFACE, "dismiss", "()V", dialog_dismiss),
        // Sizing and placing the page for the dialog. The host lays the
        // page out on screen; the logical size matches DisplayMetrics.
        (WEB, "setBackgroundColor", "(I)V", nothing),
        (WEB, "getWidth", "()I", |_, _| Ok(JValue::Int(390))),
        (WEB, "getHeight", "()I", |_, _| Ok(JValue::Int(844))),
        (WEB, "setTranslationX", "(F)V", nothing),
        (WEB, "setTranslationY", "(F)V", nothing),
        (WEB, "setImportantForAccessibility", "(I)V", nothing),
        (WEB, "measure", "(II)V", nothing),
        (WEB, "layout", "(IIII)V", nothing),
    ];
    for (class, name, sig, f) in entries {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance: true,
            f,
        })?;
    }
    // After its natives: the VM only makes framework classes it has natives for.
    let dialog = vm.ensure_class_by_desc(DIALOG)?;
    if !vm.classes[dialog as usize].interfaces.contains(&interface) {
        vm.classes[dialog as usize].interfaces.push(interface);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        vm.register_natives();
        install(&mut vm).unwrap();
        vm
    }

    #[test]
    fn a_dialog_calls_its_listeners_as_android_does() {
        let mut vm = vm();
        let vm = &mut vm;
        let dialog = vm.alloc_native(DIALOG, Native::Opaque).unwrap();
        dialog_init(vm, &[dialog, JValue::Null, JValue::Int(0)]).unwrap();
        assert!(dialog_showing(vm, &[dialog]).unwrap().is_zero());
        dialog_show(vm, &[dialog]).unwrap();
        assert!(!dialog_showing(vm, &[dialog]).unwrap().is_zero());
        // No listener: dismissing only hides it, and twice is harmless.
        dialog_dismiss(vm, &[dialog]).unwrap();
        dialog_dismiss(vm, &[dialog]).unwrap();
        assert!(dialog_showing(vm, &[dialog]).unwrap().is_zero());
        let class = vm.ensure_class_by_desc(DIALOG).unwrap();
        let interface = vm.ensure_class_by_desc(DIALOG_INTERFACE).unwrap();
        assert!(vm.is_assignable(class, interface).unwrap());
    }

    #[test]
    fn the_foreground_screen_is_one_activity_that_is_not_finishing() {
        let mut vm = vm();
        let vm = &mut vm;
        let first = foreground(vm).unwrap();
        let second = foreground(vm).unwrap();
        assert_eq!(first, second);
        assert!(no(vm, &[first]).unwrap().is_zero());
        let application = activity_application(vm, &[first]).unwrap();
        assert!(!application.is_null_ref());
    }
}
