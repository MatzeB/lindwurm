//! Merged test crate `compiler`: one module per former test file (scripts/merge_tests.py).
mod assembly_bytes;
mod block_merging;
mod byte_keywords;
mod cg_profile;
mod cold_blocks;
mod debuginfo;
mod driver;
mod graph;
mod ir;
mod llpc_backend;
mod llvm2mir_golden;
mod lower_memops;
mod memory_disambiguate;
mod mir;
mod mir_corpus;
mod mir_generic_ops;
mod mir_machine;
mod mir_machine_corpus;
mod mir_passes;
mod output_blocks;
mod output_files;
mod raised_errors;
mod rewrite;
mod rewrite_passes;
mod simplify_cram;
mod stack_coloring;
mod stack_probe;
mod strength_reduction;
mod structor_comdat;
mod verify_quick;
mod verify_registers;
mod x86_builder;
mod x86_builder_corpus;
mod x86_flag_rematerialization;
mod x86_select;

/// Compile a Python test and its matching _check.ll, then link and run both.
#[cfg(all(target_os = "linux", target_arch = "x86_64"))]
fn run_with_checker(name: &str, options: &[&str]) {
    use std::path::Path;
    use std::process::Command;
    let dir =
        std::env::temp_dir().join(format!("{}_{}", name.replace('/', "_"), std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let mut link = Command::new("cc");
    for suffix in ["", "_check"] {
        let file = format!("{name}{suffix}");
        let source = dir.join(format!("test{suffix}.s"));
        let mut compiler = Command::new(env!("CARGO_BIN_EXE_cg_test"));
        if suffix.is_empty() {
            compiler.args(options);
        }
        let input = Path::new(env!("CARGO_MANIFEST_DIR")).join(format!("python/test/{file}.ll"));
        assert!(
            compiler
                .arg(input)
                .arg("-o")
                .arg(&source)
                .status()
                .unwrap()
                .success()
        );
        link.arg(source);
    }
    let program = dir.join("check");
    assert!(link.arg("-o").arg(&program).status().unwrap().success());
    let status = Command::new(&program).status().unwrap();
    std::fs::remove_dir_all(dir).unwrap();
    assert!(status.success());
}
