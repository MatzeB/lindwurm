//! Target-independent foundations for llparse. See the README for port coverage.
#![allow(non_upper_case_globals)] // the generated x86 opcode constants keep LLVM's spelling (`ADD32rr`)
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

mod llvm_text;
pub mod version;
pub mod x86;

/// jemalloc for every binary and test of the crate: the passes allocate many small, short-lived
/// sets and vectors, which it serves faster than the system allocator.
#[global_allocator]
static GLOBAL: tikv_jemallocator::Jemalloc = tikv_jemallocator::Jemalloc;
