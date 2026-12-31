//! Target-independent foundations for llparse. See the README for port coverage.
#![allow(non_upper_case_globals)] // the generated x86 opcode constants keep LLVM's spelling (`ADD32rr`)
#[cfg(feature = "aarch64")]
pub mod aarch64;
pub mod asm_emit;
pub mod bytes;
pub mod debuginfo;
pub mod deep_stack;
pub mod driver;
pub mod graph;
pub mod hash;
pub mod ir;
pub mod isel;
pub mod llvm_analysis;
pub mod llvm_ir;
pub mod llvm_parse;
pub mod llvm_print;
pub mod llvm_transform;
pub mod mir;
pub mod mir_parse;
pub mod mir_print;
pub mod output_file;
pub mod passes;
pub mod raise;

mod llvm_text;
pub mod version;
pub mod x86;

/// jemalloc as the global allocator, with the `jemalloc` feature (on by default).
#[cfg(feature = "jemalloc")]
mod allocator;
pub mod regalloc;
pub mod scheduler;
