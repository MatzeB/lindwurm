//! Debug information: DWARF for the compile units, types, subprograms and globals of a module
//! (Python's `debuginfo/` package, milestone 1).
//!
//! * `dwarf`: the constants; `metadata`: typed views of the DI nodes; `die`: the DIE tree;
//!   `leb128`.
//! * `builder`: a compile unit's DIE tree from the metadata, after llc's `DwarfUnit`.
//! * `emit`: the debug sections' directives; `module`: [`module::ModuleDebug`], the file table
//!   and line-table rows of a module as it is emitted; `target`: what a target supplies.
//! * `reader`, `dump`, `verify`: read an ELF object's DWARF back, print it normalized and check
//!   it, for `cg_test --dwarf-dump`.

pub mod builder;
pub mod die;
pub mod dump;
pub mod dwarf;
pub mod elf;
pub mod emit;
pub mod leb128;
pub mod md5;
pub mod metadata;
pub mod module;
pub mod reader;
pub mod target;
pub mod verify;
