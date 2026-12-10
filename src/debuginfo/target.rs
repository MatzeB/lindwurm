//! `DebugTarget`: what the DWARF writer needs to know about a target and its object format
//! (Python `debuginfo/target.py`).
//!
//! The writer produces assembler directives; a target says how to spell sections, private
//! labels, addresses and the symbols of LLVM globals. x86 implements it in
//! `x86/debug_info.rs`.

use crate::bytes::ByteString;

pub trait DebugTarget {
    /// Bytes of a code or data address.
    fn address_size(&self) -> usize;
    /// What starts a comment at the end of a directive.
    fn comment(&self) -> &str;
    /// The directive that switches to the debug section `name`, as `debug_info`.
    fn section(&self, name: &str) -> String;
    /// An assembler-local label named after `name`.
    fn private_label(&self, name: &str) -> String;
    /// The assembly spelling of the LLVM global `name`.
    fn symbol(&self, name: &[u8]) -> ByteString;
    /// A directive for the address `expression`, address_size bytes.
    fn address(&self, expression: &[u8]) -> ByteString;
    /// A 4-byte directive for the offset of `label` in the debug section `section`.
    fn section_offset(&self, label: &str, section: &str) -> String;
    /// An address-sized directive for the offset of the thread-local `symbol` in its module's
    /// block, or None where unsupported.
    fn thread_local_offset(&self, symbol: &[u8]) -> Option<ByteString>;
}
