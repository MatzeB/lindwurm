//! Analyses over the native LLVM value graph.
pub mod branch_probability;
pub mod iv_users;
pub mod lsr_candidates;
pub mod lsr_chains;
pub mod lsr_fixups;
pub mod lsr_formula;
pub mod lsr_policy;
pub mod lsr_registers;
mod lsr_scev;
pub mod lsr_selection;
pub mod lsr_uses;
pub mod poison;
pub mod profile_summary;
pub mod python_intrinsics;
pub mod recurrence;
