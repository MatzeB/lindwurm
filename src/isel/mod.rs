//! Instruction selection stages. `llvm2mir` transfers LLVM SSA into generic MIR.
pub mod address_arguments;
pub mod aggregates;
pub mod alias_metadata;
pub mod atomic_expand;
pub mod block_arguments;
pub mod branch_conditions;
pub mod byte_combine;
pub mod call_state;
pub mod calls;
pub mod combined_halves;
pub mod constant_bytes;
pub mod constant_expr;
pub mod contraction;
pub mod cse;
pub mod debug_records;
pub mod divisibility;
pub mod expand;
pub mod extensions;
pub mod extracted_lanes;
pub mod float_bits;
pub mod fma_negation;
pub mod gather;
pub mod generic_analysis;
pub mod generic_build;
pub mod generic_rewrite;
pub mod generic_simplify;
pub mod generic_type_verify;
pub mod guarded_loads;
pub mod half_bits;
pub mod half_promotion;
pub mod indirect_dispatch;
pub mod infinite_loops;
pub mod inline_asm;
pub mod legalize;
pub mod llvm2mir;
pub mod load_window;
pub mod loaded_bytes;
pub mod lower_memops;
pub mod lower_selects;
pub mod lower_switch;
pub mod magic_division;
pub mod masked_memory;
pub mod math_intrinsics;
pub mod memcmp;
pub mod memory_disambiguate;
pub mod memory_effects;
pub mod merged_loads;
pub mod mir_state;
pub mod partial_libcalls;
pub mod permuted_reductions;
pub mod phases;
pub mod pointer_classes;
pub mod pool_entries;
pub mod pseudo_probes;
pub mod quad;
pub mod recurrences;
pub mod returns_twice;
pub mod rewrite;
pub mod shuffle_chains;
pub mod simplify;
pub mod state;
pub mod store_merging;
pub mod sum_trees;
pub mod switch;
pub mod tail_calls;
pub mod tail_returns;
pub mod thread_local;
pub mod truncated_lanes;
pub mod unread_loads;
pub mod vector_components;
pub mod vector_constants;
pub mod vector_cuts;
pub mod vector_intrinsics;
pub mod vector_legalize;
pub mod vector_masks;
pub mod wide_integers;

use crate::llvm_ir::IrError;

/// Why a transfer or plan could not be made.
#[derive(Debug)]
pub enum Error {
    Ir(IrError),
    /// An input the port does not handle yet, or LLVM the transfer rejects.
    Unsupported(String),
}
impl From<IrError> for Error {
    fn from(error: IrError) -> Self {
        Self::Ir(error)
    }
}
impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Ir(error) => write!(f, "{error:?}"),
            Self::Unsupported(message) => f.write_str(message),
        }
    }
}
impl std::error::Error for Error {}
pub mod call_signature;
pub mod carry_chain;
pub mod discarded_intrinsics;
pub mod dynamic_stack;
pub mod exceptions;
#[allow(clippy::module_inception)] // Keep the path of Python's isel/isel.py.
pub mod isel;
pub mod odd_memory;
pub mod overflow;
pub mod runtime_calls;
