//! Shared ELF64 debug directives. Each target supplies its comment and TLS spelling.
use crate::bytes::{ByteString, Raw};
use crate::debuginfo::target::DebugTarget;
use crate::hash::HashMap;

pub type ThreadLocalLocation = fn(&[u8]) -> Option<(ByteString, u8)>;

/// `symbols` gives the assembly spelling of an LLVM global, as emission decides it; a name it
/// does not hold is spelled as it is.
pub struct ELFDebugTarget<'a> {
    pub comment: &'static str,
    pub tls: ThreadLocalLocation,
    pub symbols: &'a HashMap<ByteString, ByteString>,
}

impl DebugTarget for ELFDebugTarget<'_> {
    fn address_size(&self) -> usize {
        8
    }
    fn comment(&self) -> &str {
        self.comment
    }
    fn section(&self, name: &str) -> String {
        // Sections other than these have no flags. Split DWARF's sections (`.dwo` suffix) are
        // SHF_EXCLUDE: the linker drops them, and LLVM's assembler moves them into the `.dwo`
        // file.
        let flags = match name {
            "debug_str" => "\"MS\",@progbits,1",
            "debug_str.dwo" => "\"eMS\",@progbits,1",
            _ if name.ends_with(".dwo") => "\"e\",@progbits",
            _ => "\"\",@progbits",
        };
        format!(".section\t.{name},{flags}")
    }
    fn private_label(&self, name: &str) -> String {
        format!(".L{name}")
    }
    fn symbol(&self, name: &[u8]) -> ByteString {
        self.symbols
            .get(name)
            .cloned()
            .unwrap_or_else(|| name.into())
    }
    fn address(&self, expression: &[u8]) -> ByteString {
        crate::bformat!(".quad\t{}", Raw(expression))
    }
    fn section_offset(&self, label: &str, _section: &str) -> String {
        // The assembler relocates a label of another section.
        format!(".long\t{label}")
    }
    fn thread_local_location(&self, symbol: &[u8]) -> Option<(ByteString, u8)> {
        (self.tls)(symbol)
    }
}
