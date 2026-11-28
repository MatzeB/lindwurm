//! Instruction simplification of generic MIR (Python's `isel/simplify/`): the rules, one
//! module per combinespec specification, and what they share.
pub mod add_sub;
pub mod binary;
pub mod bitops;
pub mod bitshifts;
pub mod calls;
pub mod casts;
pub mod conditions;
pub mod constant;
pub mod constant_range;
pub mod context;
pub mod fcmp;
pub mod floating;
pub mod fp_arithmetic;
pub mod get_element_pointer;
pub mod icmp;
pub mod insert_extract_value;
pub mod integer_builtins;
pub mod load;
pub mod mul_div_mod;
pub mod phi;
pub mod poison;
pub mod predicates;
pub mod select;
pub mod value_tracking;
pub mod vectors;
#[cfg(test)]
mod tests;
