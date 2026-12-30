//! Assembly formats and symbol naming (Python `asm_emit/format.py`).
//!
//! Public API:
//! * `assembly_format``(ObjectFormat) -> Result<&'static AssemblyFormat, String>`: ELF and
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
use crate::bytes::{ByteStr, ByteStrExt, ByteString, Raw};
use crate::hash::HashMap;
use crate::llvm_ir::{
    ComdatId, ComdatSelectionKind, Constant, Linkage, Module as IrModule, ValueId, ValueKind,
    Visibility,
};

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
    /// `-use-ctors`: `.ctors`/`.dtors`, whose priority suffix is 65535 minus the priority in
    /// five digits.
    pub legacy: bool,
}

impl StructorSections {
    /// The directive for an entry of `priority`, keyed to the symbol `group` if it is not None.
    pub fn section(&self, priority: u64, group: Option<&[u8]>) -> ByteString {
        let suffix = if self.priorities && priority != 65535 {
            if self.legacy {
                format!(".{:05}", 65535 - priority)
            } else {
                format!(".{priority}")
            }
        } else {
            String::new()
        };
        // The group last: a symbol is not searched for fields.
        match (group, self.grouped) {
            (Some(group), Some(grouped)) => grouped
                .replace("{priority}", &suffix)
                .as_bytes()
                .replace_bytes(b"{group}", group),
            _ => self.directive.replace("{priority}", &suffix).into(),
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
}

fn used_operands(module: &IrModule) -> Option<&[crate::llvm_ir::OperandId]> {
    let used = module.named_global(b"llvm.used")?;
    let ValueKind::Global(id) = module.value(used).ok()?.kind else {
        return None;
    };
    let initializer = module
        .operand(module.global(id).ok()?.initializer?)
        .ok()?
        .value?;
    let value = module.value(initializer).ok()?;
    if !matches!(module.ty(value.ty), crate::llvm_ir::Type::Array { .. }) {
        return None;
    }
    let Constant::Aggregate(operands) = value.constant()? else {
        return None;
    };
    Some(&operands[..])
}

/// The symbols in llvm.used in initializer order, including functions.
pub fn retained_symbols(module: &IrModule) -> impl Iterator<Item = ValueId> + '_ {
    let operands = used_operands(module).unwrap_or_default();
    operands.iter().filter_map(move |&operand| {
        let mut value = module.operand(operand).ok()?.value?;
        while let Some(first) = module
            .value(value)
            .ok()?
            .constant()
            .filter(|c| is_constant_expr(c))
            .and_then(|c| c.operands().first().copied())
            .and_then(|operand| module.operand(operand).ok()?.value)
        {
            value = first;
        }
        matches!(
            module.value(value).ok()?.kind,
            ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_)
        )
        .then_some(value)
    })
}

/// Whether `constant` is one of Python's `ConstantExpr`s.
pub fn is_constant_expr(constant: &Constant) -> bool {
    matches!(
        constant,
        Constant::GetElementPtr { .. }
            | Constant::Cast { .. }
            | Constant::Binary { .. }
            | Constant::Compare { .. }
            | Constant::VectorOperation { .. }
    )
}

/// Fill `{name}`.
pub fn fill_name(template: &str, name: &[u8]) -> ByteString {
    template.as_bytes().replace_bytes(b"{name}", name)
}
/// Fill `{name}` and `{size}`.
pub fn fill_size(template: &str, name: &[u8], size: u64) -> ByteString {
    template
        .as_bytes()
        .replace_bytes(b"{name}", name)
        .replace_bytes(b"{size}", size.to_string().as_bytes())
}
/// Fill `{name}` and `{end_label}`.
pub fn fill_function_size(template: &str, name: &[u8], end_label: &[u8]) -> ByteString {
    template
        .as_bytes()
        .replace_bytes(b"{name}", name)
        .replace_bytes(b"{end_label}", end_label)
}

impl AssemblyFormat {
    /// Whether this is the ELF format.
    pub fn is_elf(&self) -> bool {
        std::ptr::eq(self, &ELF)
    }
}

pub(crate) static ELF: AssemblyFormat = AssemblyFormat {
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
        legacy: false,
    },
    destructors: Some(StructorSections {
        directive: ".section\t.fini_array{priority},\"aw\",@fini_array",
        grouped: Some(".section\t.fini_array{priority},\"awG\",@fini_array,{group},comdat"),
        priorities: true,
        legacy: false,
    }),
    thread_local_descriptors: false,
};

pub(crate) static MACHO: AssemblyFormat = AssemblyFormat {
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
        legacy: false,
    },
    destructors: None,
    thread_local_descriptors: true,
};

impl AssemblyFormat {
    /// A temporary label omitted from the object symbol table.
    pub fn private_label(&self, name: &str) -> String {
        format!("{}{name}", self.private_label_prefix)
    }

    /// A temporary label omitted from the object symbol table, named after bytes.
    pub fn private_symbol(&self, name: &[u8]) -> ByteString {
        crate::bformat!("{}{}", self.private_label_prefix, Raw(name))
    }

    /// The assembly symbol of a global named `name`.
    pub fn symbol_name(&self, name: &[u8], linkage: Linkage) -> ByteString {
        if let Some(rest) = name.strip_prefix(b"\x01") {
            return quoted(rest);
        }
        if linkage == Linkage::Private {
            return quoted(&self.private_symbol(name));
        }
        quoted(&crate::bformat!("{}{}", self.global_prefix, Raw(name)))
    }
}

fn is_plain_symbol(symbol: &[u8]) -> bool {
    let mut bytes = symbol.iter().copied();
    match bytes.next() {
        Some(b) if b.is_ascii_alphabetic() || matches!(b, b'_' | b'.' | b'$') => {}
        _ => return false,
    }
    bytes.all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'.' | b'$'))
}

/// `symbol` as the assembler reads it: in quotes unless it is plain.
pub fn quoted(symbol: &[u8]) -> ByteString {
    if is_plain_symbol(symbol) {
        return symbol.into();
    }
    let escaped = symbol
        .replace_bytes(b"\\", b"\\\\")
        .replace_bytes(b"\"", b"\\\"");
    crate::bformat!("\"{}\"", escaped)
}

/// The function and label of `blockaddress(@function, %label)` (Python
/// `split_block_address_symbol`); None for any other symbol.
pub fn split_block_address_symbol(symbol: &[u8]) -> Option<(&ByteStr, &ByteStr)> {
    let rest = symbol.strip_prefix(b"blockaddress(@")?.strip_suffix(b")")?;
    let (function, label) = if let Some(quoted) = rest.strip_prefix(b"\"") {
        let end = quoted.iter().position(|&c| c == b'"')? + 2;
        let function = &rest[..end];
        (function, rest[end..].strip_prefix(b", %")?)
    } else {
        let comma = rest.iter().position(|&c| c == b',')?;
        (&rest[..comma], rest[comma..].strip_prefix(b", %")?)
    };
    Some((function, label))
}

/// The private label of a block-address symbol, where an indirect branch lands.
pub fn block_address_assembly_label(format: &AssemblyFormat, symbol: &[u8]) -> Option<ByteString> {
    let (function, label) = split_block_address_symbol(symbol)?;
    Some(quoted(&format.private_symbol(&crate::bformat!(
        "BA{}_{}_{}",
        crate::bytes::python_len(function),
        Raw(function),
        Raw(label)
    ))))
}

/// The symbol-name table: global name to assembly symbol.
#[derive(Debug, Default, Clone)]
pub struct SymbolNames {
    pub names: HashMap<ByteString, ByteString>,
}

impl SymbolNames {
    /// Python `x86_symbol_names` over `(name, linkage)` pairs.
    pub fn new<'a>(
        format: &AssemblyFormat,
        globals: impl IntoIterator<Item = (&'a [u8], Linkage)>,
    ) -> Self {
        let names = globals
            .into_iter()
            .map(|(name, linkage)| (name.into(), format.symbol_name(name, linkage)))
            .collect();
        Self { names }
    }

    /// Python `_symbol_name`.
    pub fn symbol_name(&self, format: &AssemblyFormat, name: &[u8]) -> ByteString {
        if let Some(known) = self.names.get(name) {
            return known.clone();
        }
        if let Some(label) = block_address_assembly_label(format, name) {
            return label;
        }
        crate::bformat!("{}{}", format.global_prefix, Raw(name))
    }
}

/// The name of the unnamed global number `n` (1-based among unnamed ones): `__unnamed_N`.
/// `names` are the names in module order, `""` for an unnamed one; returns the new names.
pub fn name_unnamed_globals(names: &[ByteString]) -> Vec<ByteString> {
    let taken: crate::hash::HashSet<&[u8]> = names.iter().map(|n| n.as_bytes()).collect();
    let mut number = 1;
    let mut result = Vec::with_capacity(names.len());
    for name in names {
        if !name.is_empty() {
            result.push(name.clone());
            continue;
        }
        while taken.contains(format!("__unnamed_{number}").as_bytes()) {
            number += 1;
        }
        result.push(format!("__unnamed_{number}").into());
        number += 1;
    }
    result
}

/// `.LJTI<function_number>_<index>_<name>` (Python `_jump_table_label`).
pub fn jump_table_label(
    format: &AssemblyFormat,
    function_number: usize,
    function_name: &[u8],
    index: usize,
) -> ByteString {
    let name = function_name.strip_prefix(b"\x01").unwrap_or(function_name);
    quoted(&format.private_symbol(&crate::bformat!(
        "JTI{}_{}_{}",
        function_number,
        index,
        Raw(name)
    )))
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
pub fn function_comdat_group(module: &IrModule, comdat: Option<ComdatId>) -> Option<ByteString> {
    let named = module.named_comdat(comdat?).ok()?;
    if named.selection_kind == Some(ComdatSelectionKind::NoDeduplicate) {
        return None;
    }
    Some(named.name.as_bytes().into())
}

/// How a definition's symbol is visible (Python `symbol_directives`).
pub fn symbol_directives(
    format: &AssemblyFormat,
    name: &[u8],
    linkage: Linkage,
    visibility: Visibility,
    alias: bool,
) -> ByteString {
    if linkage.is_local() {
        return ByteString::new();
    }
    let mut directives = if is_weak_linkage(linkage) {
        let weak = if alias {
            format.weak_reference
        } else {
            format.weak_definition
        };
        fill_name(weak, name)
    } else {
        crate::bformat!(".globl\t{}\n", Raw(name))
    };
    match visibility {
        Visibility::Hidden => directives.push_bytes(&fill_name(format.hidden, name)),
        Visibility::Protected => {
            if let Some(protected) = format.protected {
                directives.push_bytes(&fill_name(protected, name));
            }
        }
        Visibility::Default => {}
    }
    directives
}

/// The start of a function: section, visibility, alignment, type, label (Python
/// `_begin_function`).
pub fn begin_function(
    out: &mut ByteString,
    name: &[u8],
    linkage: Linkage,
    alignment: u64,
    format: &AssemblyFormat,
    visibility: Visibility,
    section: &[u8],
) {
    let global = symbol_directives(format, name, linkage, visibility, false);
    let align = if alignment > 1 {
        format!(".p2align\t{}, 0x90\n", 63 - alignment.leading_zeros())
    } else {
        String::new()
    };
    let type_directive = fill_name(format.function_type, name);
    crate::bwrite!(
        out,
        "{}\n{}{}{}{}:\n",
        Raw(section),
        global,
        align,
        type_directive,
        Raw(name)
    );
}

/// The escapes of `.ascii` strings.
pub(crate) const ASCII_ESCAPES: &[(u8, &str)] = &[
    (b'\\', "\\\\"),
    (b'"', "\\\""),
    (b'\n', "\\n"),
    (b'\t', "\\t"),
    (b'\r', "\\r"),
];

/// The escapes of `.ident` strings: those of `.ascii` and `\\b`, `\\f`, as llc writes them.
const IDENT_ESCAPES: &[(u8, &str)] = &[
    (b'\\', "\\\\"),
    (b'"', "\\\""),
    (b'\n', "\\n"),
    (b'\t', "\\t"),
    (b'\r', "\\r"),
    (8, "\\b"),
    (12, "\\f"),
];

/// `data` inside the quotes of an assembler string: the `escapes`, printable ASCII, else an
/// octal escape (Python `_asm_string`).
pub(crate) fn asm_string(data: &[u8], escapes: &[(u8, &str)]) -> String {
    use std::fmt::Write as _;
    let mut out = String::new();
    for &byte in data {
        if let Some((_, escape)) = escapes.iter().find(|(b, _)| *b == byte) {
            out.push_str(escape);
        } else if (0x20..0x7f).contains(&byte) {
            out.push(byte as char);
        } else {
            write!(out, "\\{byte:03o}").unwrap();
        }
    }
    out
}

/// The module footer, on ELF after the frontend's identities: the strings of `!llvm.ident` in
/// metadata order, each once (Python `x86_emit_module_footer`).
pub fn emit_module_footer(
    out: &mut ByteString,
    format: &AssemblyFormat,
    module: Option<&crate::llvm_ir::Module>,
) {
    if format.is_elf()
        && let Some(module) = module
    {
        let mut seen = crate::hash::HashSet::<&[u8]>::default();
        for (_, named) in module.named_metadata_entries() {
            if named.name.as_bytes() != b"llvm.ident" {
                continue;
            }
            for &node in &named.operands {
                if let [crate::llvm_ir::MetadataValue::String(value)] =
                    crate::debuginfo::metadata::tuple_operands(module, node)
                    && seen.insert(value)
                {
                    out.push_str(&format!(
                        "\t.ident\t\"{}\"\n",
                        asm_string(value, IDENT_ESCAPES)
                    ));
                }
            }
        }
    }
    out.push_str(format.module_footer);
}

/// ELF code, jump tables and LSDA in one section group. The group includes the
/// quoted key and the comdat marker.
pub fn comdat_sections(name: &[u8], group: &ByteString) -> (ByteString, ByteString, ByteString) {
    let stem = name.strip_prefix(b"\x01").unwrap_or(name);
    let text_section = crate::bformat!(
        ".section\t{},\"axG\",@progbits,{}",
        quoted(&crate::bformat!(".text.{}", Raw(stem))),
        group
    );
    let table_section = crate::bformat!(
        ".section\t{},\"aG\",@progbits,{}",
        quoted(&crate::bformat!(".rodata.{}", Raw(stem))),
        group
    );
    let lsda_section = crate::bformat!(
        ".section\t{},\"aG\",@progbits,{}",
        quoted(&crate::bformat!(".gcc_except_table.{}", Raw(stem))),
        group
    );
    (text_section, table_section, lsda_section)
}

#[cfg(test)]
mod tests {
    #[test]
    fn retained_symbols_keep_initializer_order_and_duplicates() {
        let module = crate::llvm_parse::parse_module(
            r#"
@data = global i32 0
@llvm.used = appending global [3 x ptr] [ptr @f, ptr @data, ptr @f], section "llvm.metadata"
define void @f() { ret void }
"#,
        )
        .unwrap();
        let names: Vec<_> = super::retained_symbols(&module)
            .map(|v| module.name(v).unwrap().unwrap())
            .collect();
        assert_eq!(names, [b"f".as_slice(), b"data", b"f"]);
    }

    #[test]
    fn elf_footer_names_the_code_generator() {
        let ident = format!(".ident\t\"{}\"\n", crate::version::IDENT);
        assert!(super::ELF.module_footer.starts_with(&ident));
    }
}
