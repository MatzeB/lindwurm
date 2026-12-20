//! Per-function pass runner and analysis lifetime rules (Python `doc/analysis_manager.md`).
//! Each invocation gets fresh marks. Unmarked passes drop everything. A query
//! after a destructive edit requires immediate invalidation, even if the pass
//! drops all results on return. Cached objects are read-only, so local changes
//! such as placement penalties use a private copy.

pub mod analysis;
pub mod run;

#[cfg(test)]
mod tests;
