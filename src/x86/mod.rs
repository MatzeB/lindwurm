//! The x86-64 backend's passes.
pub mod abi;
pub mod branch_conditions;
pub mod call_rewrites;
pub mod features;
pub mod integer_minmax;
pub mod integer_multiply;
pub mod lower_generic;
pub mod gen_tables;
pub mod policy;
pub mod vector_actions;
pub mod vector_legalize;
pub mod vector_masks;
pub mod vector_policy;
pub mod vector_saturation;
pub mod vector_ymm;
pub mod ymm_shuffle;
pub mod zero_tests;
