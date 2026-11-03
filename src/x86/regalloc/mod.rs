//! The default register allocator (Python `regalloc/regalloc.py` and its support modules, and
//! `x86/regalloc.py`): `x86_allocate_registers`.
//!
//! Plan: `doc/x86_pass_port.md`. The modules are faithful ports of the Python ones, named as
//! the Python modules and functions are (without a leading underscore).

pub mod analysis_support;
pub mod alloc;
pub mod class_constraints;
pub mod entry;
pub mod evex;
pub mod finish;
pub mod edges;
pub mod flow;
pub mod hooks;
pub mod hooks_support;
pub mod loop_invariants;
pub mod nextuse;
pub mod operation;
pub mod ordered;
pub mod prelude;
pub mod prelude_support;
pub mod trap;
pub mod vex;
