//! x86's `DebugTarget` (debuginfo/target.rs): how DWARF directives are spelled in x86-64 ELF
//! assembly (Python `x86/debug_info.py`). Mach-O, whose debug sections are `__DWARF,__debug_*`
//! and whose offsets are differences from a section start label, is a later step.
use crate::debuginfo::target::DebugTarget;
use crate::hash::HashMap;

/// `symbols` gives the assembly spelling of an LLVM global, as emission decides it; a name it
/// does not hold is spelled as it is.
pub struct X86DebugTarget<'a> {
    pub symbols: &'a HashMap<String, String>,
}

impl DebugTarget for X86DebugTarget<'_> {
    fn address_size(&self) -> usize {
        8
    }
    fn comment(&self) -> &str {
        "#"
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
    fn symbol(&self, name: &str) -> String {
        self.symbols
            .get(name)
            .cloned()
            .unwrap_or_else(|| name.to_string())
    }
    fn address(&self, expression: &str) -> String {
        format!(".quad\t{expression}")
    }
    fn section_offset(&self, label: &str, _section: &str) -> String {
        // The assembler relocates a label of another section.
        format!(".long\t{label}")
    }
    fn thread_local_offset(&self, symbol: &str) -> Option<String> {
        Some(format!(".quad\t{symbol}@DTPOFF"))
    }
}

/// The lines of x86 `assembly` that debug information must not change: all but `.file`,
/// `.loc`, the function begin labels and the debug sections, which the module writer puts
/// last (doc/debug_info.md, "Debug info must not change code").
pub fn code_lines(assembly: &str) -> Vec<&str> {
    let mut lines = Vec::new();
    for line in assembly.lines() {
        if line.starts_with(".section\t.debug_") {
            break;
        }
        if line.starts_with("\t.file\t") || line.starts_with("\t.loc\t") {
            continue;
        }
        if line.starts_with(".Lfunc_begin") && line.ends_with(':') {
            continue;
        }
        lines.push(line);
    }
    lines
}
