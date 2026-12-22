//! File replacement for the drivers (Python `cg_test._replacement`).
//! Keep links, and follow a descriptor name only as far as the descriptor.

use std::fs::{self, File};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

#[cfg(unix)]
mod descriptors {
    use super::*;
    use std::os::fd::{FromRawFd, IntoRawFd, RawFd};

    unsafe extern "C" {
        fn dup(fd: RawFd) -> RawFd;
        fn close(fd: RawFd) -> i32;
    }

    // A numeric descriptor may come from the command line and need not be
    // open, so it is not safe to borrow it as a BorrowedFd.
    fn duplicate(fd: RawFd) -> io::Result<File> {
        // SAFETY: dup accepts any integer, returning -1 on error.
        let copy = unsafe { dup(fd) };
        if copy == -1 {
            return Err(io::Error::last_os_error());
        }
        // SAFETY: dup returned a new descriptor owned by this call.
        Ok(unsafe { File::from_raw_fd(copy) })
    }

    pub(super) fn finish(file: File) -> io::Result<()> {
        // Check for delayed write errors before renaming. Never retry close.
        // SAFETY: into_raw_fd hands ownership to this call.
        if unsafe { close(file.into_raw_fd()) } == -1 {
            return Err(io::Error::last_os_error());
        }
        Ok(())
    }

    pub(super) fn through_descriptor(path: &Path) -> Option<io::Result<File>> {
        let path = path.to_str()?;
        let fd = match path {
            "/dev/stdin" => 0,
            "/dev/stdout" => 1,
            "/dev/stderr" => 2,
            _ => {
                let (directory, number) = path.rsplit_once("/fd/")?;
                if directory != "/dev" {
                    let process = directory.strip_prefix("/proc/")?;
                    let process = match process.split_once("/task/") {
                        Some((pid, tid)) => {
                            tid.parse::<u32>().ok()?;
                            pid
                        }
                        None => process,
                    };
                    if !matches!(process, "self" | "thread-self")
                        && process.parse::<u32>().ok()? != std::process::id()
                    {
                        // A different process's descriptor must be opened by path.
                        number.parse::<u32>().ok()?;
                        return Some(File::create(path));
                    }
                }
                number.parse::<u32>().ok()?.try_into().ok()?
            }
        };
        Some(duplicate(fd))
    }
}

fn write_file(mut file: File, data: &[u8]) -> io::Result<()> {
    file.write_all(data)?;
    #[cfg(unix)]
    descriptors::finish(file)?;
    Ok(())
}

/// Replace a regular file only on success. Devices, pipes and open descriptors
/// are streams and must be written directly.
pub fn write(path: impl AsRef<Path>, data: impl AsRef<[u8]>) -> io::Result<()> {
    let mut target = std::path::absolute(path)?;
    let data = data.as_ref();
    // Resolving the last component with canonicalize would turn /dev/stdout
    // into the name of the file behind a redirect, losing its current offset.
    for _ in 0..40 {
        let Some(name) = target.file_name() else {
            return write_file(File::create(&target)?, data);
        };
        let directory = target.parent().unwrap().canonicalize()?;
        target = directory.join(name);
        #[cfg(unix)]
        if let Some(file) = descriptors::through_descriptor(&target) {
            return write_file(file?, data);
        }
        match fs::symlink_metadata(&target) {
            Ok(m) if m.is_symlink() => {
                target = directory.join(fs::read_link(target)?);
            }
            Ok(m) if !m.is_file() => return write_file(File::create(target)?, data),
            Ok(m) => return replacement(&target, Some(m.permissions()), data),
            Err(e) if e.kind() == io::ErrorKind::NotFound => {
                return replacement(&target, None, data);
            }
            Err(e) => return Err(e),
        }
    }
    Err(io::Error::other("too many symbolic links"))
}

fn temporary(target: &Path, existing: bool) -> io::Result<(File, PathBuf)> {
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let mut options = File::options();
    options.write(true).create_new(true);
    // Keep the temporary private until the old permissions have been applied.
    // New outputs get mode 0666 under the caller's umask from open itself.
    #[cfg(unix)]
    if existing {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    loop {
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        let mut name = std::ffi::OsString::from(".");
        name.push(target.file_name().unwrap());
        name.push(format!(".{}.{id}.tmp", std::process::id()));
        let path = target.with_file_name(name);
        match options.open(&path) {
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => continue,
            result => return Ok((result?, path)),
        }
    }
}

fn replacement(target: &Path, mode: Option<fs::Permissions>, data: &[u8]) -> io::Result<()> {
    let (file, path) = temporary(target, mode.is_some())?;
    let result = (|| {
        if let Some(mode) = mode {
            file.set_permissions(mode)?;
        }
        write_file(file, data)?;
        fs::rename(&path, target)
    })();
    if result.is_err() {
        let _ = fs::remove_file(path);
    }
    result
}

/// Both command-line drivers use a dash for standard output.
pub fn write_output(path: &str, data: impl AsRef<[u8]>) -> io::Result<()> {
    if path == "-" {
        let mut output = io::stdout().lock();
        output.write_all(data.as_ref())?;
        output.flush()
    } else {
        write(path, data)
    }
}
