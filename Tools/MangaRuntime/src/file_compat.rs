//! A persistent, size-capped cache folder per source, and the kotlin.io
//! file helpers sources use on it (readText, readBytes, writeText,
//! writeBytes, appendText, deleteRecursively).
//!
//! Filesystem access stays revoked unless the host names a cache folder for
//! the operation; then `Context.getCacheDir()` is that folder and file access
//! is granted inside it only. Sources that store a token or a decoded key in
//! one operation and read it in a later one keep working, while a source can
//! never reach another source's folder or anything else on the device.
use dexvm::permission::{FilesystemPermission, Permission};
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, Native},
    NatErr, NativeEntry, NativeFn, Vm,
};
use dexvm::JValue;
use std::path::{Component, Path, PathBuf};
type R = Result<JValue, NatErr>;

const FILES: &str = "Lkotlin/io/FilesKt;";
const IO_EXCEPTION: &str = "Ljava/io/IOException;";
const FILE_NOT_FOUND: &str = "Ljava/io/FileNotFoundException;";
/// Largest file a source may read or write in one call.
const MAX_FILE: usize = 16 * 1024 * 1024;
/// A source's folder is trimmed back to this size after each operation.
pub(crate) const FOLDER_BUDGET: u64 = 64 * 1024 * 1024;

fn register(
    vm: &mut Vm,
    name: &'static str,
    sig: &'static str,
    f: NativeFn,
) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class: FILES,
        name,
        sig,
        instance: false,
        f,
    })
}

fn charge(vm: &mut Vm, bytes: usize) -> Result<(), NatErr> {
    let cost = 1 + (bytes / 4096) as i64;
    if vm.budget <= cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}

fn fail(vm: &mut Vm, class: &str, message: impl Into<String>) -> NatErr {
    NatErr::Throw(vm.throwable_of(class, message))
}

fn path_of(vm: &mut Vm, file: JValue) -> Result<String, NatErr> {
    match vm.payload_of(file) {
        Some(Native::File { path }) => Ok(path),
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}

/// The file's path once the grant covers it; a source without a cache
/// folder gets the same IOException a read-only device would give.
fn permitted(vm: &mut Vm, file: JValue, write: bool) -> Result<String, NatErr> {
    let path = path_of(vm, file)?;
    let request = if write {
        FilesystemPermission::WritePath(path.clone())
    } else {
        FilesystemPermission::ReadPath(path.clone())
    };
    if vm.has_permission(&Permission::Filesystem(request)) {
        Ok(path)
    } else {
        Err(fail(vm, IO_EXCEPTION, format!("{path}: permission denied")))
    }
}

fn text_of(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    vm.str_of_jvalue(value)
        .ok_or_else(|| NatErr::Throw(vm.err_npe()))
}

fn bytes_of(vm: &mut Vm, value: JValue) -> Result<Vec<u8>, NatErr> {
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Byte(data))) => {
            Ok(data.into_iter().map(|b| b as u8).collect())
        }
        _ => Err(NatErr::Throw(vm.err_npe())),
    }
}

fn read(vm: &mut Vm, file: JValue) -> Result<Vec<u8>, NatErr> {
    let path = permitted(vm, file, false)?;
    match std::fs::metadata(&path) {
        Ok(metadata) if metadata.is_file() && metadata.len() as usize > MAX_FILE => {
            return Err(fail(vm, IO_EXCEPTION, format!("{path}: file too large")))
        }
        Ok(metadata) if metadata.is_file() => {}
        _ => {
            return Err(fail(
                vm,
                FILE_NOT_FOUND,
                format!("{path} (No such file or directory)"),
            ))
        }
    }
    let data =
        std::fs::read(&path).map_err(|error| fail(vm, IO_EXCEPTION, format!("{path}: {error}")))?;
    charge(vm, data.len())?;
    Ok(data)
}

fn write(vm: &mut Vm, file: JValue, data: &[u8], append: bool) -> R {
    let path = permitted(vm, file, true)?;
    charge(vm, data.len())?;
    let existing = if append {
        std::fs::metadata(&path)
            .map(|m| m.len() as usize)
            .unwrap_or(0)
    } else {
        0
    };
    if existing + data.len() > MAX_FILE {
        return Err(fail(vm, IO_EXCEPTION, format!("{path}: file too large")));
    }
    let result = if append {
        use std::io::Write as _;
        std::fs::OpenOptions::new()
            .create(true)
            .append(true)
            .open(&path)
            .and_then(|mut handle| handle.write_all(data))
    } else {
        std::fs::write(&path, data)
    };
    result.map_err(|error| fail(vm, FILE_NOT_FOUND, format!("{path}: {error}")))?;
    Ok(JValue::Null)
}

fn byte_array(vm: &mut Vm, data: Vec<u8>) -> R {
    vm.alloc_native(
        "[B",
        Native::Array(ArrayData::Byte(data.into_iter().map(|b| b as i8).collect())),
    )
    .map_err(NatErr::Fatal)
}

/// `readText(file, charset)` and `readText$default(file, charset, mask, marker)`.
fn read_text(vm: &mut Vm, args: &[JValue]) -> R {
    let data = read(vm, args[0])?;
    Ok(vm.alloc_string(&String::from_utf8_lossy(&data)))
}

fn read_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    let data = read(vm, args[0])?;
    byte_array(vm, data)
}

fn write_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    let data = bytes_of(vm, args[1])?;
    write(vm, args[0], &data, false)
}

fn append_bytes(vm: &mut Vm, args: &[JValue]) -> R {
    let data = bytes_of(vm, args[1])?;
    write(vm, args[0], &data, true)
}

/// `writeText(file, text, charset)` and its `$default` form: UTF-8.
fn write_text(vm: &mut Vm, args: &[JValue]) -> R {
    let text = text_of(vm, args[1])?;
    write(vm, args[0], text.as_bytes(), false)
}

fn append_text(vm: &mut Vm, args: &[JValue]) -> R {
    let text = text_of(vm, args[1])?;
    write(vm, args[0], text.as_bytes(), true)
}

/// Removes a file or folder tree; true when nothing is left behind.
fn delete_recursively(vm: &mut Vm, args: &[JValue]) -> R {
    let path = permitted(vm, args[0], true)?;
    let target = Path::new(&path);
    let removed = match std::fs::symlink_metadata(target) {
        Err(_) => true,
        Ok(metadata) if metadata.is_dir() => std::fs::remove_dir_all(target).is_ok(),
        Ok(_) => std::fs::remove_file(target).is_ok(),
    };
    Ok(JValue::Int(removed as i32))
}

/// `File.createTempFile(prefix, suffix)`: on Android the temporary folder is
/// the app's cache folder, so here it is the source's own (the system one is
/// not granted). MangaMachina saves each site font there before loading it.
fn create_temp_file(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(root) = vm.cache_root.clone() else {
        return Err(fail(vm, IO_EXCEPTION, "No folder for temporary files"));
    };
    let key = (
        vm.intern("Ljava/io/File;"),
        vm.intern("createTempFile"),
        vm.intern("(Ljava/lang/String;Ljava/lang/String;Ljava/io/File;)Ljava/io/File;"),
    );
    let Some(create) = vm.natives.get(&key).copied() else {
        return Err(fail(vm, IO_EXCEPTION, "No folder for temporary files"));
    };
    let folder = vm
        .alloc_native("Ljava/io/File;", Native::File { path: root })
        .map_err(NatErr::Fatal)?;
    create(vm, &[args[0], args[1], folder])
}

pub(crate) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class: "Ljava/io/File;",
        name: "createTempFile",
        sig: "(Ljava/lang/String;Ljava/lang/String;)Ljava/io/File;",
        instance: false,
        f: create_temp_file,
    })?;
    let charset = "(Ljava/io/File;Ljava/nio/charset/Charset;)Ljava/lang/String;";
    register(vm, "readText", charset, read_text)?;
    register(
        vm,
        "readText$default",
        "(Ljava/io/File;Ljava/nio/charset/Charset;ILjava/lang/Object;)Ljava/lang/String;",
        read_text,
    )?;
    register(vm, "readBytes", "(Ljava/io/File;)[B", read_bytes)?;
    register(vm, "writeBytes", "(Ljava/io/File;[B)V", write_bytes)?;
    register(vm, "appendBytes", "(Ljava/io/File;[B)V", append_bytes)?;
    register(
        vm,
        "writeText",
        "(Ljava/io/File;Ljava/lang/String;Ljava/nio/charset/Charset;)V",
        write_text,
    )?;
    register(
        vm,
        "writeText$default",
        "(Ljava/io/File;Ljava/lang/String;Ljava/nio/charset/Charset;ILjava/lang/Object;)V",
        write_text,
    )?;
    register(
        vm,
        "appendText",
        "(Ljava/io/File;Ljava/lang/String;Ljava/nio/charset/Charset;)V",
        append_text,
    )?;
    register(
        vm,
        "appendText$default",
        "(Ljava/io/File;Ljava/lang/String;Ljava/nio/charset/Charset;ILjava/lang/Object;)V",
        append_text,
    )?;
    register(
        vm,
        "deleteRecursively",
        "(Ljava/io/File;)Z",
        delete_recursively,
    )?;
    Ok(())
}

/// A host-named cache folder: an absolute path with no `..` or `.` parts
/// that is not a filesystem root, created if missing.
pub(crate) fn cache_folder(path: &str) -> Result<String, String> {
    let candidate = Path::new(path);
    let clean = candidate.is_absolute()
        && candidate.components().all(|part| {
            matches!(
                part,
                Component::RootDir | Component::Prefix(_) | Component::Normal(_)
            )
        })
        && candidate
            .components()
            .filter(|part| matches!(part, Component::Normal(_)))
            .count()
            >= 2;
    if !clean {
        return Err("Invalid source cache folder.".into());
    }
    std::fs::create_dir_all(candidate)
        .map_err(|_| "Source cache folder unavailable.".to_string())?;
    Ok(candidate
        .to_string_lossy()
        .trim_end_matches('/')
        .to_string())
}

/// Deletes the oldest files until the folder fits `budget` bytes.
pub(crate) fn trim_folder(root: &str, budget: u64) {
    fn walk(dir: &Path, depth: usize, files: &mut Vec<(std::time::SystemTime, u64, PathBuf)>) {
        if depth > 16 {
            return;
        }
        let Ok(entries) = std::fs::read_dir(dir) else {
            return;
        };
        for entry in entries.flatten() {
            let Ok(metadata) = entry.metadata() else {
                continue;
            };
            if metadata.is_dir() {
                walk(&entry.path(), depth + 1, files);
            } else if metadata.is_file() {
                let modified = metadata.modified().unwrap_or(std::time::UNIX_EPOCH);
                files.push((modified, metadata.len(), entry.path()));
            }
        }
    }
    let mut files = Vec::new();
    walk(Path::new(root), 0, &mut files);
    let mut total: u64 = files.iter().map(|(_, size, _)| size).sum();
    if total <= budget {
        return;
    }
    files.sort();
    for (_, size, path) in files {
        if total <= budget {
            break;
        }
        if std::fs::remove_file(&path).is_ok() {
            total = total.saturating_sub(size);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn folder(name: &str) -> String {
        let dir =
            std::env::temp_dir().join(format!("manga-file-compat-{}-{name}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        dir.to_string_lossy().into_owned()
    }

    fn vm_with(root: Option<&str>) -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm.perms
            .revoke(&Permission::Filesystem(FilesystemPermission::Any));
        if let Some(root) = root {
            vm.cache_root = Some(root.to_string());
            vm.perms
                .grant(Permission::Filesystem(FilesystemPermission::Path(
                    root.to_string(),
                )));
        }
        vm
    }

    fn file(vm: &mut Vm, path: &str) -> JValue {
        vm.alloc_native(
            "Ljava/io/File;",
            Native::File {
                path: path.to_string(),
            },
        )
        .unwrap()
    }

    #[test]
    fn a_source_keeps_text_and_bytes_in_its_folder_between_operations() {
        let root = cache_folder(&folder("persist")).unwrap();
        let path = format!("{root}/token.json");
        {
            let mut vm = vm_with(Some(&root));
            let target = file(&mut vm, &path);
            let text = vm.alloc_string("{\"token\":\"abc\"}");
            write_text(
                &mut vm,
                &[target, text, JValue::Null, JValue::Int(2), JValue::Null],
            )
            .unwrap();
            let more = vm.alloc_string("\n");
            append_text(&mut vm, &[target, more, JValue::Null]).unwrap();
        }
        let mut vm = vm_with(Some(&root));
        let target = file(&mut vm, &path);
        let read = read_text(
            &mut vm,
            &[target, JValue::Null, JValue::Int(1), JValue::Null],
        )
        .unwrap();
        assert_eq!(
            vm.str_of_jvalue(read).as_deref(),
            Some("{\"token\":\"abc\"}\n")
        );
        let image = file(&mut vm, &format!("{root}/key.bin"));
        let data = byte_array(&mut vm, vec![1, 2, 3]).unwrap();
        write_bytes(&mut vm, &[image, data]).unwrap();
        let back = read_bytes(&mut vm, &[image]).unwrap();
        assert_eq!(bytes_of(&mut vm, back).unwrap(), [1, 2, 3]);
        let whole = file(&mut vm, &root);
        assert_eq!(
            delete_recursively(&mut vm, &[whole]).unwrap(),
            JValue::Int(1)
        );
        assert!(!Path::new(&root).exists());
    }

    #[test]
    fn temporary_files_go_in_the_source_folder() {
        let root = cache_folder(&folder("temp")).unwrap();
        let mut vm = vm_with(Some(&root));
        let prefix = vm.alloc_string("font");
        let suffix = vm.alloc_string(".ttf");
        let made = create_temp_file(&mut vm, &[prefix, suffix]).unwrap();
        let path = path_of(&mut vm, made).unwrap();
        assert!(path.starts_with(&root) && path.ends_with(".ttf"), "{path}");
        assert!(Path::new(&path).exists());
        let data = byte_array(&mut vm, vec![7, 8]).unwrap();
        write_bytes(&mut vm, &[made, data]).unwrap();
        let _ = std::fs::remove_dir_all(&root);

        let mut without = vm_with(None);
        let prefix = without.alloc_string("font");
        assert!(matches!(
            create_temp_file(&mut without, &[prefix, JValue::Null]),
            Err(NatErr::Throw(_))
        ));
    }

    #[test]
    fn files_outside_the_folder_or_without_one_are_refused() {
        let root = cache_folder(&folder("scoped")).unwrap();
        let mut vm = vm_with(Some(&root));
        for outside in [
            format!("{root}/../escape.txt"),
            "/etc/hosts".to_string(),
            format!("{root}-sibling/x"),
        ] {
            let target = file(&mut vm, &outside);
            assert!(
                matches!(
                    read_text(&mut vm, &[target, JValue::Null]),
                    Err(NatErr::Throw(_))
                ),
                "{outside}"
            );
            let text = vm.alloc_string("x");
            assert!(
                matches!(
                    write_text(&mut vm, &[target, text, JValue::Null]),
                    Err(NatErr::Throw(_))
                ),
                "{outside}"
            );
        }
        let mut denied = vm_with(None);
        let target = file(&mut denied, &format!("{root}/a.txt"));
        assert!(matches!(
            read_bytes(&mut denied, &[target]),
            Err(NatErr::Throw(_))
        ));
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn host_folders_are_validated_and_trimmed_oldest_first() {
        assert!(cache_folder("relative/path").is_err());
        assert!(cache_folder("/").is_err());
        assert!(cache_folder("/tmp").is_err());
        assert!(cache_folder("/tmp/a/../b").is_err());
        let root = cache_folder(&folder("trim")).unwrap();
        for (index, name) in ["old", "middle", "new"].iter().enumerate() {
            let path = format!("{root}/{name}");
            std::fs::write(&path, vec![0u8; 1000]).unwrap();
            let time =
                std::time::UNIX_EPOCH + std::time::Duration::from_secs(1_000_000 + index as u64);
            std::fs::File::options()
                .write(true)
                .open(&path)
                .unwrap()
                .set_modified(time)
                .unwrap();
        }
        trim_folder(&root, 2000);
        assert!(!Path::new(&format!("{root}/old")).exists());
        assert!(
            Path::new(&format!("{root}/middle")).exists()
                && Path::new(&format!("{root}/new")).exists()
        );
        let _ = std::fs::remove_dir_all(&root);
    }
}
