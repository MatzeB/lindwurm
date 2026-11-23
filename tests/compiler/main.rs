//! Merged test crate `compiler`: one module per former test file (scripts/merge_tests.py).
mod driver;
mod graph;
mod ir;
mod llvm2mir_golden;
mod memory_disambiguate;
mod mir;
mod mir_corpus;
mod mir_generic_ops;
mod mir_machine;
mod mir_machine_corpus;
mod mir_passes;
mod output_blocks;
mod rewrite;
mod rewrite_passes;
mod x86_builder;
mod x86_builder_corpus;
mod x86_select;
