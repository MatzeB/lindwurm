//! Generic MIR analyses shared by simplification, rewrites and selection (Python's
//! `isel/generic_analysis/`).

pub mod bounds;
pub mod demanded_bits;
pub mod known_bits;
pub mod loop_values;
pub mod vector_demanded_bits;
