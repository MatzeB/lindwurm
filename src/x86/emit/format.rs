//! Assembly formats and symbol naming (Python `x86/emit.py` lines ~134-433).
//!
//! Public API:
//! * [`assembly_format`]`(ObjectFormat) -> Result<&'static AssemblyFormat, String>`: ELF and
//!   Mach-O (COFF is an error, as in Python). The struct's fields are the format strings; the
//!   `{name}`-style templates are applied with [`fill_name`] (`{name}`), [`fill_size`]
//!   (`{name}`, `{size}`) and [`fill_function_size`] (`{name}`, `{end_label}`);
//!   [`StructorSections::section`] the directives of the constructors and destructors.
//! * [`AssemblyFormat::private_label`], [`AssemblyFormat::symbol_name`].
//! * [`quoted`]: a symbol as the assembler reads it.
//! * [`name_unnamed_globals`]: the names `__unnamed_N` (call before anything else; the
//!   Rust IR may leave `@0` unnamed; see its doc).
//! * [`SymbolNames`]: the map from global name to assembly symbol, with [`SymbolNames::symbol_name`]
//!   (Python `_symbol_name`, including block-address labels).
//! * [`block_address_assembly_label`], [`jump_table_label`], [`function_comdat_group`],
//!   [`symbol_directives`], [`begin_function`].
use crate::hash::HashMap;
use crate::llvm_ir::{ComdatId, ComdatSelectionKind, Linkage, Module as IrModule, Visibility};
use crate::x86::policy::ObjectFormat;

/// Python `_StructorSections`: the sections of the functions `llvm.global_ctors` or
/// `llvm.global_dtors` lists, which the C runtime calls before or after `main`, as LLVM's
/// getStaticCtorSection() and getStaticDtorSection() choose them. `{priority}` in a directive is
/// the suffix of a priority other than the default 65535, such as `.101`, and empty for the
/// default. For example the ELF constructor of priority 101 keyed to `x` is in
///
/// ```text
///     .section .init_array.101,"awG",@init_array,x,comdat
/// ```
#[derive(Debug)]
pub struct StructorSections {
    /// An entry without a key, or every entry where `grouped` is None.
    pub directive: &'static str,
    /// An entry with a key: in the section group `{group}`, the key's symbol, so that the linker
    /// drops it with the copy of the key it drops. None where the format has no section groups.
    pub grouped: Option<&'static str>,
    /// Whether an entry of a priority other than the default goes to a section of its own, which
    /// the linker orders by priority. Without, all go to one section, in the order of their
    /// priorities.
    pub priorities: bool,
}

impl StructorSections {
    /// The directive for an entry of `priority`, keyed to the symbol `group` if it is not None.
    pub fn section(&self, priority: u64, group: Option<&str>) -> String {
        let suffix = if self.priorities && priority != 65535 {
            format!(".{priority}")
        } else {
            String::new()
        };
        // The group last: a symbol is not searched for fields.
        match (group, self.grouped) {
            (Some(group), Some(grouped)) => grouped
                .replace("{priority}", &suffix)
                .replace("{group}", group),
            _ => self.directive.replace("{priority}", &suffix),
        }
    }
}

#[derive(Debug)]
pub struct AssemblyFormat {
    pub global_prefix: &'static str,
    pub private_label_prefix: &'static str,
    pub constant_section: &'static str,
    pub function_type: &'static str,
    pub object_type: &'static str,
    pub function_size: &'static str,
    pub object_size: &'static str,
    pub plt_suffix: &'static str,
    pub module_footer: &'static str,
    pub relro_section: &'static str,
    pub data_section: &'static str,
    pub bss_section: Option<&'static str>,
    pub weak_definition: &'static str,
    pub weak_reference: &'static str,
    pub hidden: &'static str,
    pub protected: Option<&'static str>,
    pub alt_entry: Option<&'static str>,
    pub comdat_groups: bool,
    /// Where global constructors and destructors go; None where the format has no destructors.
    pub constructors: StructorSections,
    pub destructors: Option<StructorSections>,
    pub thread_local_descriptors: bool,
    pub lsda_section: &'static str,
    pub lsda_encoding: u32,
    pub eh_stubs: bool,
}

/// Fill `{name}`.
pub fn fill_name(template: &str, name: &str) -> String {
    template.replace("{name}", name)
}
/// Fill `{name}` and `{size}`.
pub fn fill_size(template: &str, name: &str, size: u64) -> String {
    template
        .replace("{name}", name)
        .replace("{size}", &size.to_string())
}
/// Fill `{name}` and `{end_label}`.
pub fn fill_function_size(template: &str, name: &str, end_label: &str) -> String {
    template
        .replace("{name}", name)
        .replace("{end_label}", end_label)
}

impl AssemblyFormat {
    /// Whether this is the ELF format.
    pub fn is_elf(&self) -> bool {
        std::ptr::eq(self, &ELF)
    }
}

static ELF: AssemblyFormat = AssemblyFormat {
    global_prefix: "",
    private_label_prefix: ".L",
    constant_section: ".section\t.rodata",
    function_type: ".type\t{name},@function\n",
    object_type: ".type\t{name},@object\n",
    function_size: ".size\t{name}, {end_label}-{name}\n",
    object_size: ".size\t{name}, {size}\n",
    plt_suffix: "@PLT",
    // `.ident` names this code generator in `.comment`, which the linker concatenates, so a binary
    // only partly compiled by it shows it too. `crate::version::IDENT`, which a test checks.
    module_footer: ".ident\t\"lindwurm 0.1.0\"\n.section\t.note.GNU-stack,\"\",@progbits\n",
    relro_section: ".section\t.data.rel.ro,\"aw\",@progbits",
    data_section: ".data",
    bss_section: Some(".bss"),
    weak_definition: ".weak\t{name}\n",
    weak_reference: ".weak\t{name}\n",
    hidden: ".hidden\t{name}\n",
    protected: Some(".protected\t{name}\n"),
    alt_entry: None,
    comdat_groups: true,
    constructors: StructorSections {
        directive: ".section\t.init_array{priority},\"aw\",@init_array",
        grouped: Some(".section\t.init_array{priority},\"awG\",@init_array,{group},comdat"),
        priorities: true,
    },
    destructors: Some(StructorSections {
        directive: ".section\t.fini_array{priority},\"aw\",@fini_array",
        grouped: Some(".section\t.fini_array{priority},\"awG\",@fini_array,{group},comdat"),
        priorities: true,
    }),
    thread_local_descriptors: false,
    lsda_section: ".section\t.gcc_except_table,\"a\",@progbits",
    lsda_encoding: 0x1B,
    eh_stubs: true,
};

static MACHO: AssemblyFormat = AssemblyFormat {
    global_prefix: "_",
    private_label_prefix: "L",
    constant_section: ".section\t__TEXT,__const",
    function_type: "",
    object_type: "",
    function_size: "",
    object_size: "",
    plt_suffix: "",
    // No `.ident`: Mach-O has no `.comment`, and LLVM's assembler drops it.
    module_footer: ".subsections_via_symbols\n",
    relro_section: ".section\t__DATA,__const",
    data_section: ".data",
    bss_section: None,
    weak_definition: ".globl\t{name}\n.weak_definition\t{name}\n",
    weak_reference: ".weak_reference\t{name}\n",
    hidden: ".private_extern\t{name}\n",
    protected: None,
    alt_entry: Some(".alt_entry\t{name}\n"),
    comdat_groups: false,
    constructors: StructorSections {
        directive: ".section\t__DATA,__mod_init_func,mod_init_funcs",
        grouped: None,
        priorities: false,
    },
    destructors: None,
    thread_local_descriptors: true,
    lsda_section: ".section\t__TEXT,__gcc_except_tab",
    lsda_encoding: 0x10,
    eh_stubs: false,
};

pub fn assembly_format(object_format: ObjectFormat) -> Result<&'static AssemblyFormat, String> {
    match object_format {
        ObjectFormat::Elf => Ok(&ELF),
        ObjectFormat::MachO => Ok(&MACHO),
        ObjectFormat::Coff => Err("x86 emission does not support coff".into()),
    }
}

impl AssemblyFormat {
    /// A temporary label omitted from the object symbol table.
    pub fn private_label(&self, name: &str) -> String {
        format!("{}{name}", self.private_label_prefix)
    }

    /// The assembly symbol of a global named `name` (bytes decoded as UTF-8, lossy).
    pub fn symbol_name(&self, name: &str, linkage: Linkage) -> String {
        if let Some(rest) = name.strip_prefix('\x01') {
            return quoted(rest);
        }
        if linkage == Linkage::Private {
            return quoted(&self.private_label(name));
        }
        quoted(&format!("{}{name}", self.global_prefix))
    }
}

fn is_plain_symbol(symbol: &str) -> bool {
    let mut bytes = symbol.bytes();
    match bytes.next() {
        Some(b) if b.is_ascii_alphabetic() || matches!(b, b'_' | b'.' | b'$') => {}
        _ => return false,
    }
    bytes.all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b'$'))
}

/// `symbol` as the assembler reads it: in quotes unless it is plain.
pub fn quoted(symbol: &str) -> String {
    if is_plain_symbol(symbol) {
        return symbol.to_string();
    }
    let escaped = symbol.replace('\\', "\\\\").replace('"', "\\\"");
    format!("\"{escaped}\"")
}

/// The function and label of `blockaddress(@function, %label)` (Python
/// `split_block_address_symbol`); None for any other symbol.
pub fn split_block_address_symbol(symbol: &str) -> Option<(&str, &str)> {
    let rest = symbol.strip_prefix("blockaddress(@")?.strip_suffix(')')?;
    let (function, label) = if let Some(quoted) = rest.strip_prefix('"') {
        let end = quoted.find('"')? + 2;
        let function = &rest[..end];
        (function, rest[end..].strip_prefix(", %")?)
    } else {
        let comma = rest.find(',')?;
        (&rest[..comma], rest[comma..].strip_prefix(", %")?)
    };
    Some((function, label))
}

/// The private label of a block-address symbol, where an indirect branch lands.
pub fn block_address_assembly_label(format: &AssemblyFormat, symbol: &str) -> Option<String> {
    let (function, label) = split_block_address_symbol(symbol)?;
    Some(quoted(&format.private_label(&format!(
        "BA{}_{function}_{label}",
        function.chars().count()
    ))))
}

/// The symbol-name table: global name to assembly symbol.
#[derive(Debug, Default, Clone)]
pub struct SymbolNames {
    pub names: HashMap<String, String>,
}

impl SymbolNames {
    /// Python `x86_symbol_names` over `(name, linkage)` pairs.
    pub fn new<'a>(
        format: &AssemblyFormat,
        globals: impl IntoIterator<Item = (&'a str, Linkage)>,
    ) -> Self {
        let names = globals
            .into_iter()
            .map(|(name, linkage)| (name.to_string(), format.symbol_name(name, linkage)))
            .collect();
        Self { names }
    }

    /// Python `_symbol_name`.
    pub fn symbol_name(&self, format: &AssemblyFormat, name: &str) -> String {
        if let Some(known) = self.names.get(name) {
            return known.clone();
        }
        if let Some(label) = block_address_assembly_label(format, name) {
            return label;
        }
        format!("{}{name}", format.global_prefix)
    }
}

/// The name of the unnamed global number `n` (1-based among unnamed ones): `__unnamed_N`.
/// `names` are the names in module order, `""` for an unnamed one; returns the new names.
pub fn name_unnamed_globals(names: &[String]) -> Vec<String> {
    let taken: crate::hash::HashSet<&str> = names.iter().map(String::as_str).collect();
    let mut number = 1;
    let mut result = Vec::with_capacity(names.len());
    for name in names {
        if !name.is_empty() {
            result.push(name.clone());
            continue;
        }
        while taken.contains(format!("__unnamed_{number}").as_str()) {
            number += 1;
        }
        result.push(format!("__unnamed_{number}"));
        number += 1;
    }
    result
}

/// `.LJTI<function_number>_<index>_<name>` (Python `_jump_table_label`).
pub fn jump_table_label(
    format: &AssemblyFormat,
    function_number: usize,
    function_name: &str,
    index: usize,
) -> String {
    let name = function_name.strip_prefix('\x01').unwrap_or(function_name);
    quoted(&format.private_label(&format!("JTI{function_number}_{index}_{name}")))
}

/// Linkages whose definition another object's may replace at link time.
pub fn is_weak_linkage(linkage: Linkage) -> bool {
    matches!(
        linkage,
        Linkage::Weak | Linkage::WeakOdr | Linkage::LinkOnce | Linkage::LinkOnceOdr
    )
}

/// The section group a function's code goes into: its comdat's, unless that one asks for
/// no deduplication.
pub fn function_comdat_group(module: &IrModule, comdat: Option<ComdatId>) -> Option<String> {
    let named = module.named_comdat(comdat?).ok()?;
    if named.selection_kind == Some(ComdatSelectionKind::NoDeduplicate) {
        return None;
    }
    Some(String::from_utf8_lossy(named.name.as_bytes()).into_owned())
}

/// How a definition's symbol is visible (Python `symbol_directives`).
pub fn symbol_directives(
    format: &AssemblyFormat,
    name: &str,
    linkage: Linkage,
    visibility: Visibility,
    alias: bool,
) -> String {
    if linkage.is_local() {
        return String::new();
    }
    let mut directives = if is_weak_linkage(linkage) {
        let weak = if alias {
            format.weak_reference
        } else {
            format.weak_definition
        };
        fill_name(weak, name)
    } else {
        format!(".globl\t{name}\n")
    };
    match visibility {
        Visibility::Hidden => directives += &fill_name(format.hidden, name),
        Visibility::Protected => {
            if let Some(protected) = format.protected {
                directives += &fill_name(protected, name);
            }
        }
        Visibility::Default => {}
    }
    directives
}

/// The start of a function: section, visibility, alignment, type, label (Python
/// `_begin_function`).
pub fn begin_function(
    out: &mut String,
    name: &str,
    linkage: Linkage,
    alignment: u64,
    format: &AssemblyFormat,
    visibility: Visibility,
    section: &str,
) {
    let global = symbol_directives(format, name, linkage, visibility, false);
    let align = if alignment > 1 {
        format!(".p2align\t{}, 0x90\n", 63 - alignment.leading_zeros())
    } else {
        String::new()
    };
    let type_directive = fill_name(format.function_type, name);
    out.push_str(&format!(
        "{section}\n{global}{align}{type_directive}{name}:\n"
    ));
}

#[cfg(test)]
mod tests {
    #[test]
    fn elf_footer_names_the_code_generator() {
        let ident = format!(".ident\t\"{}\"\n", crate::version::IDENT);
        assert!(super::ELF.module_footer.starts_with(&ident));
    }
}
