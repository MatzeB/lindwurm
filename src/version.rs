//! The compiler's name and version, as its output records them (Python `passes/version.py`).
//!
//! `IDENT` marks what this code generator wrote: the ELF assembly's `.ident` (a `.comment` entry in
//! the object and in every binary linked from it, `readelf -p .comment`) and the debug info's
//! `DW_AT_producer`. For example, `.ident "lindwurm 0.1.0"`.
//!
//! Benchmark caches key executables by their bytes, so the string must stay the same from commit
//! to commit: change `VERSION` by hand on a release, and never derive it from the Git revision.

pub const NAME: &str = "lindwurm";
pub const VERSION: &str = "0.1.0";
/// `NAME VERSION`, spelled out so that `x86/emit/format.rs` can take it into a literal.
pub const IDENT: &str = "lindwurm 0.1.0";

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ident_is_name_and_version() {
        assert_eq!(IDENT, format!("{NAME} {VERSION}"));
    }
}
