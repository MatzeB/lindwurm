//! Python's `test/x86/emit/cg.structor_comdat.t`: a constructor keyed to a comdat is in the key's
//! section group, so that the linker drops it with the copy of the group it drops
//! (`structor_comdat_asm.mi` has the assembly). Python checks the group with `readelf -g`; here
//! the group's members are read off the `.section` directives, as the assembler makes them, and
//! the program of two modules sharing a keyed initializer is linked and run where an ELF x86-64
//! toolchain is at hand.

use std::path::{Path, PathBuf};
use std::process::Command;

fn input(name: &str) -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("python/test/x86/emit/{name}.ll"))
}

fn compile(name: &str) -> String {
    let output = Command::new(env!("CARGO_BIN_EXE_cg_test"))
        .arg(input(name))
        .output()
        .unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stderr)
    );
    String::from_utf8(output.stdout).unwrap()
}

/// The sections of the group `group`, in the order of the directives that first put them there.
fn members(assembly: &str, group: &str) -> Vec<String> {
    let mut members: Vec<String> = Vec::new();
    for line in assembly.lines() {
        let Some(arguments) = line.trim().strip_prefix(".section\t") else {
            continue;
        };
        let fields: Vec<&str> = arguments.split(',').collect();
        if fields.len() == 5
            && fields[1].contains('G')
            && fields[3] == group
            && fields[4] == "comdat"
            && !members.iter().any(|m| m == fields[0])
        {
            members.push(fields[0].to_string());
        }
    }
    members
}

#[test]
fn keyed_entries_are_in_the_group_of_their_key() {
    let assembly = compile("structor_comdat");
    assert_eq!(
        members(&assembly, "_ZN1SIiE1xE"),
        [
            ".text.init_x",
            ".bss",
            ".init_array.101",
            ".init_array",
            ".fini_array.200",
            ".fini_array",
        ]
    );
    assert_eq!(
        members(&assembly, "keyed_function"),
        [".text.keyed_function", ".init_array"]
    );
}

/// Two modules define the inline variable `@shared` and its initializer, keyed to it: the program
/// runs one of the two initializers, and both unkeyed ones.
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
#[test]
fn one_copy_of_a_keyed_initializer_runs() {
    let directory = std::env::temp_dir().join(format!("structor_comdat_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&directory);
    std::fs::create_dir_all(&directory).unwrap();
    let mut sources = Vec::new();
    for name in [
        "structor_comdat_a",
        "structor_comdat_b",
        "structor_comdat_check",
    ] {
        let source = directory.join(format!("{name}.s"));
        std::fs::write(&source, compile(name)).unwrap();
        sources.push(source);
    }
    let program = directory.join("check");
    let status = Command::new("cc")
        .arg("-w")
        .args(&sources)
        .arg("-o")
        .arg(&program)
        .status()
        .unwrap();
    assert!(status.success());
    assert!(Command::new(&program).status().unwrap().success());
    let _ = std::fs::remove_dir_all(&directory);
}
