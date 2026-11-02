//! Target-independent foundations for llparse. See the README for port coverage.
pub mod driver;
pub mod graph;
pub mod ir;
pub mod isel;
pub mod llvm_analysis;
pub mod llvm_ir;
pub mod llvm_parse;
pub mod llvm_passes;
pub mod llvm_print;
pub mod mir;

mod llvm_text;
pub mod x86;
