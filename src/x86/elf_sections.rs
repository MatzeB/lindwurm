//! ELF section naming and identities for the opt-in section layout (Python
//! `x86/elf_sections.py`): `-function-sections`, `-data-sections` and
//! `-unique-section-names=false`, spelled as LLVM's backend spells them.

use crate::bytes::ByteString;
use crate::graph::block_frequency::compute_block_frequencies;
use crate::graph::loops::compute_loopinfo;
use crate::hash::{HashMap, HashSet};
use crate::llvm_analysis::branch_probability::{
    COLD_CUTOFF, HOT_CUTOFF, branch_weights, function_entry_count, metadata_int,
    profile_count_at_cutoff, profile_summary, tuple_of, tuple_operands,
};
use crate::llvm_ir::{
    Attribute, ComdatId, ComdatSelectionKind, Constant, FunctionId, Linkage, MetadataValue,
    Module as IrModule, Opcode, ValueId, ValueKind,
};
use crate::mir::{Context, MIFunction};

/// The section layout switches (Python `SectionOptions`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SectionOptions {
    pub functions: bool,
    pub data: bool,
    pub unique_names: bool,
    /// `-nozero-initialized-in-bss`: zero-initialized variables in `.data` and `.tdata`.
    pub nozero_bss: bool,
    /// `-separate-named-sections`: explicitly named sections get an identity per symbol.
    pub separate_named: bool,
}

impl Default for SectionOptions {
    fn default() -> Self {
        Self {
            functions: false,
            data: false,
            unique_names: true,
            nozero_bss: false,
            separate_named: false,
        }
    }
}

impl SectionOptions {
    pub fn enabled(&self) -> bool {
        self.functions || self.data || !self.unique_names || self.nozero_bss || self.separate_named
    }

    /// The options as the command line spells them.
    pub fn arguments(&self) -> Vec<&'static str> {
        let mut options = Vec::new();
        if self.functions {
            options.push("-function-sections");
        }
        if self.data {
            options.push("-data-sections");
        }
        if !self.unique_names {
            options.push("-unique-section-names=false");
        }
        options
    }
}

/// Quote an assembler section or symbol when its spelling requires it (Python
/// `quote_elf_name`).
pub fn quote_elf_name(name: &[u8]) -> ByteString {
    if !name.is_empty()
        && name
            .iter()
            .all(|&c| c.is_ascii_alphanumeric() || matches!(c, b'.' | b'_' | b'$'))
    {
        return name.into();
    }
    let mut out = ByteString::from("\"");
    for &c in name {
        if c == b'\\' || c == b'"' {
            out.push('\\');
        }
        out.push_bytes(&[c]);
    }
    out.push('"');
    out
}

/// What section naming needs of a global value: its LLVM name and linkage.
#[derive(Clone, Debug)]
pub struct SectionSymbol {
    pub name: ByteString,
    pub linkage: Linkage,
}

impl SectionSymbol {
    /// LLVM's ELF name with permission to use the private-label prefix (Python
    /// `section_symbol`).
    fn section_name(&self) -> ByteString {
        if let Some(rest) = self.name.strip_prefix(b"\x01") {
            return rest.into();
        }
        if self.linkage == Linkage::Private {
            let mut name = ByteString::from(".L");
            name.push_bytes(&self.name);
            return name;
        }
        self.name.clone()
    }
}

/// A COMDAT group as section directives name it.
#[derive(Clone, Debug)]
pub struct SectionComdat {
    pub name: ByteString,
    pub no_deduplicate: bool,
}

impl SectionComdat {
    pub fn of(module: &IrModule, comdat: Option<ComdatId>) -> Option<Self> {
        let named = module.named_comdat(comdat?).ok()?;
        Some(Self {
            name: named.name.as_bytes().into(),
            no_deduplicate: named.selection_kind == Some(ComdatSelectionKind::NoDeduplicate),
        })
    }
}

/// The function whose constant pool is being written: pool entries follow its sections.
#[derive(Clone, Debug)]
pub struct PoolFunction {
    pub symbol: SectionSymbol,
    pub comdat: Option<SectionComdat>,
}

/// The symbols in `llvm.used`, which remain roots for linker GC (Python `retained_names`):
/// their names as `name` gives them.
pub fn retained_names(
    module: &IrModule,
    name: impl Fn(ValueId) -> ByteString,
) -> HashSet<ByteString> {
    let mut names = HashSet::default();
    let Some(used) = module.named_global(b"llvm.used") else {
        return names;
    };
    let Ok(ValueKind::Global(id)) = module.value(used).map(|v| v.kind) else {
        return names;
    };
    let Some(initializer) = module
        .global(id)
        .ok()
        .and_then(|g| g.initializer)
        .and_then(|operand| module.operand(operand).ok()?.value)
    else {
        return names;
    };
    let constant = |value: ValueId| module.value(value).ok()?.constant.as_ref();
    let is_array = module
        .value(initializer)
        .is_ok_and(|v| matches!(module.ty(v.ty), crate::llvm_ir::Type::Array { .. }));
    let Some(Constant::Aggregate(operands)) = constant(initializer) else {
        return names;
    };
    if !is_array {
        return names;
    }
    for &operand in operands {
        let Some(mut value) = module.operand(operand).ok().and_then(|o| o.value) else {
            continue;
        };
        // Down the first operands of constant expressions.
        while let Some(first) = constant(value)
            .filter(|c| is_constant_expr(c))
            .and_then(|c| c.operands().first().copied())
            .and_then(|operand| module.operand(operand).ok()?.value)
        {
            value = first;
        }
        if matches!(
            module.value(value).map(|v| v.kind),
            Ok(ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_))
        ) {
            names.insert(name(value));
        }
    }
    names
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

/// A section's name and kind (Python `SectionKind`).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SectionKind {
    pub name: ByteString,
    pub flags: &'static str,
    pub kind: &'static str,
    pub entry_size: u64,
}

impl SectionKind {
    pub fn new(name: impl Into<ByteString>, flags: &'static str) -> Self {
        Self {
            name: name.into(),
            flags,
            kind: "progbits",
            entry_size: 0,
        }
    }

    pub fn nobits(name: impl Into<ByteString>, flags: &'static str) -> Self {
        Self {
            kind: "nobits",
            ..Self::new(name, flags)
        }
    }

    pub fn merged(name: impl Into<ByteString>, flags: &'static str, entry_size: u64) -> Self {
        Self {
            entry_size,
            ..Self::new(name, flags)
        }
    }

    /// Names with ABI meaning can override the inferred kind.
    pub fn explicit(&self, name: &[u8]) -> SectionKind {
        let is = |exact: &[u8], prefixes: &[&[u8]]| {
            name == exact || prefixes.iter().any(|p| name.starts_with(p))
        };
        if is(
            b".bss",
            &[b".bss.", b".gnu.linkonce.b.", b".llvm.linkonce.b."],
        ) || is(
            b".sbss",
            &[b".sbss.", b".gnu.linkonce.sb.", b".llvm.linkonce.sb."],
        ) {
            return SectionKind::nobits(name, "aw");
        }
        if is(
            b".tbss",
            &[b".tbss.", b".gnu.linkonce.tb.", b".llvm.linkonce.tb."],
        ) {
            return SectionKind::nobits(name, "awT");
        }
        if is(
            b".tdata",
            &[b".tdata.", b".gnu.linkonce.td.", b".llvm.linkonce.td."],
        ) {
            return SectionKind::new(name, "awT");
        }
        for (prefix, kind) in [
            (&b".init_array"[..], "init_array"),
            (b".fini_array", "fini_array"),
            (b".preinit_array", "preinit_array"),
        ] {
            if name == prefix || (name.starts_with(prefix) && name.get(prefix.len()) == Some(&b'.'))
            {
                return SectionKind {
                    name: name.into(),
                    flags: self.flags,
                    kind,
                    entry_size: self.entry_size,
                };
            }
        }
        SectionKind {
            name: name.into(),
            flags: self.flags,
            kind: if name.starts_with(b".note") {
                "note"
            } else {
                self.kind
            },
            entry_size: self.entry_size,
        }
    }
}

/// The variants of one explicitly named section: group, flags, type and entry size.
type NamedVariant = (Option<ByteString>, String, &'static str, u64);

/// The module's section identities (Python `ELFSections`).
#[derive(Clone, Debug)]
pub struct ElfSections {
    pub options: SectionOptions,
    pub retained: HashSet<ByteString>,
    pub static_relocation: bool,
    next_unique: u64,
    named: HashMap<ByteString, Vec<(NamedVariant, u64)>>,
    separated: HashMap<(ByteString, ByteString), u64>,
}

/// The optional parts of a section directive (the keywords of Python's `directive`).
#[derive(Default)]
pub struct DirectiveOptions<'a> {
    pub comdat: Option<&'a SectionComdat>,
    pub number: u64,
    pub retained: bool,
    pub linked_to: Option<&'a [u8]>,
    pub named: bool,
    pub separate_named: bool,
}

impl ElfSections {
    pub fn new(
        options: SectionOptions,
        retained: HashSet<ByteString>,
        static_relocation: bool,
    ) -> Self {
        Self {
            options,
            retained,
            static_relocation,
            next_unique: 1,
            named: HashMap::default(),
            separated: HashMap::default(),
        }
    }

    fn unique(&mut self) -> u64 {
        let number = self.next_unique;
        self.next_unique += 1;
        number
    }

    pub fn directive(&mut self, kind: &SectionKind, options: DirectiveOptions<'_>) -> ByteString {
        let mut flags = String::from(kind.flags);
        if options.linked_to.is_some() {
            flags.push('o');
        }
        if options.comdat.is_some() {
            flags.push('G');
        }
        if options.retained {
            flags.push('R');
        }
        let mut directive = ByteString::from(".section\t");
        directive.push_bytes(&quote_elf_name(&kind.name));
        directive.push_str(&format!(",\"{flags}\",@{}", kind.kind));
        if kind.entry_size != 0 {
            directive.push_str(&format!(",{}", kind.entry_size));
        }
        if let Some(linked_to) = options.linked_to {
            directive.push(',');
            directive.push_bytes(linked_to);
        }
        let mut group = None;
        if let Some(comdat) = options.comdat {
            group = Some(comdat.name.clone());
            directive.push(',');
            directive.push_bytes(&quote_elf_name(&comdat.name));
            if !comdat.no_deduplicate {
                directive.push_str(",comdat");
            }
        }
        let mut number = options.number;
        if options.named && number == 0 {
            let key: NamedVariant = (group.clone(), flags.clone(), kind.kind, kind.entry_size);
            let existing = self
                .named
                .get(&kind.name)
                .and_then(|variants| variants.iter().find(|(k, _)| *k == key))
                .map(|&(_, n)| n);
            number = match existing {
                Some(n) => n,
                None => {
                    // A group already distinguishes a section from other groups. An ungrouped
                    // section following a group needs an ID in GNU as.
                    let conflict = self.named.get(&kind.name).is_some_and(|variants| {
                        variants
                            .iter()
                            .any(|(other, n)| *n == 0 && (other.0 == group || group.is_none()))
                    });
                    let n = if conflict || options.separate_named {
                        self.unique()
                    } else {
                        0
                    };
                    self.named
                        .entry(kind.name.clone())
                        .or_default()
                        .push((key, n));
                    n
                }
            };
        }
        if number != 0 {
            directive.push_str(&format!(",unique,{number}"));
        }
        directive
    }

    /// The section of `value`'s definition (Python `for_symbol`).
    #[allow(clippy::too_many_arguments)] // Python's keywords
    pub fn for_symbol(
        &mut self,
        kind: &SectionKind,
        value: &SectionSymbol,
        mut separate: bool,
        explicit: Option<&[u8]>,
        comdat: Option<&SectionComdat>,
        prefix: Option<&[u8]>,
        retain: bool,
    ) -> ByteString {
        let retained = retain && self.retained.contains(&value.name);
        if let Some(explicit) = explicit {
            let mut named_kind = kind.explicit(explicit);
            let native_merge =
                named_kind.entry_size != 0 && named_kind.name.starts_with(&kind.name);
            let numeric_group = comdat.is_none_or(|comdat| !comdat.no_deduplicate);
            let separate =
                (retained || (self.options.separate_named && !native_merge)) && numeric_group;
            if self.options.separate_named && !native_merge && !numeric_group {
                // The assemblers require COMDAT selection for a grouped section with a numeric
                // identifier.
                named_kind.name.push('.');
                named_kind.name.push_bytes(&value.section_name());
            }
            let number = if separate { self.unique() } else { 0 };
            let separate_named = named_kind.entry_size != 0 && !native_merge && numeric_group;
            return self.directive(
                &named_kind,
                DirectiveOptions {
                    comdat,
                    number,
                    retained,
                    named: true,
                    separate_named,
                    ..Default::default()
                },
            );
        }
        separate |= comdat.is_some() || retained;
        let mut name = kind.name.clone();
        if let Some(prefix) = prefix {
            name.push('.');
            name.push_bytes(prefix);
        }
        // Both assemblers require COMDAT selection for a group with an explicit unique ID. A
        // non-deduplicating group keeps symbol suffixes.
        let unique_name =
            self.options.unique_names || comdat.is_some_and(|comdat| comdat.no_deduplicate);
        if separate && unique_name {
            name.push('.');
            name.push_bytes(&value.section_name());
        } else if prefix.is_some() {
            name.push('.');
        }
        let mut number = 0;
        if separate && !unique_name {
            let key = (name.clone(), value.name.clone());
            number = match self.separated.get(&key) {
                Some(&n) => n,
                None => {
                    let n = self.unique();
                    self.separated.insert(key, n);
                    n
                }
            };
        }
        self.directive(
            &SectionKind {
                name,
                flags: kind.flags,
                kind: kind.kind,
                entry_size: kind.entry_size,
            },
            DirectiveOptions {
                comdat,
                number,
                retained,
                ..Default::default()
            },
        )
    }
}

/// The names of a function's attributes, inline and from groups.
fn attribute_names(module: &IrModule, function: FunctionId) -> Vec<String> {
    module
        .function_attributes(function)
        .unwrap_or_default()
        .into_iter()
        .filter_map(|attribute| match attribute {
            Attribute::Flag(kind) => Some(kind.to_string()),
            Attribute::String { name, .. } => Some(String::from_utf8_lossy(name).into_owned()),
            _ => None,
        })
        .collect()
}

fn recorded_section_prefix(module: &IrModule, function: FunctionId) -> Option<ByteString> {
    for attachment in module.function(function).ok()?.metadata() {
        if attachment.kind.as_bytes() != b"section_prefix" {
            continue;
        }
        if let Some([_, MetadataValue::String(prefix)]) = tuple_of(module, attachment.node) {
            return Some(prefix.as_slice().into());
        }
    }
    None
}

/// Sample PGO may count calls in a function with a low entry count.
fn sample_call_count(module: &IrModule, function: FunctionId) -> u128 {
    let mut total: u128 = 0;
    let Ok(function) = module.function(function) else {
        return 0;
    };
    for &block in function.blocks() {
        let Ok(block) = module.block(block) else {
            continue;
        };
        for &instruction in block.instructions() {
            let Ok(data) = module.instruction(instruction) else {
                continue;
            };
            if !matches!(data.opcode, Opcode::Call | Opcode::Invoke) {
                continue;
            }
            if let Some(weights) = branch_weights(module, instruction) {
                total += weights.iter().map(|&w| u128::from(w)).sum::<u128>();
                continue;
            }
            for attachment in data.metadata() {
                if attachment.kind.as_bytes() != b"prof" {
                    continue;
                }
                let Some(operands) = tuple_of(module, attachment.node) else {
                    continue;
                };
                if operands.len() <= 3 {
                    continue;
                }
                if let MetadataValue::String(name) = &operands[0]
                    && name == b"VP"
                    && let Some(count) = metadata_int(module, &operands[2])
                {
                    let masked = count & num_bigint::BigInt::from(u64::MAX);
                    total += u128::from(u64::try_from(masked).unwrap_or(0));
                }
            }
        }
    }
    total
}

fn profile_section_prefix(
    module: &IrModule,
    function: FunctionId,
    context: &Context,
    mir: &MIFunction,
) -> Option<&'static [u8]> {
    let summary = profile_summary(module, b"CSProfileSummary")
        .or_else(|| profile_summary(module, b"ProfileSummary"))?;
    let hot = profile_count_at_cutoff(module, summary, HOT_CUTOFF);
    let cold = profile_count_at_cutoff(module, summary, COLD_CUTOFF);
    let entry = function_entry_count(module, function);
    if let (Some(entry), Some(hot)) = (entry, hot)
        && entry >= hot
    {
        return Some(b"hot");
    }
    let sample = summary.iter().any(|node| {
        matches!(
            tuple_operands(module, node),
            Some([MetadataValue::String(name), MetadataValue::String(value)])
                if name == b"ProfileFormat" && value == b"SampleProfile"
        )
    });
    let calls = if sample {
        sample_call_count(module, function)
    } else {
        0
    };
    if sample
        && let Some(hot) = hot
        && calls >= u128::from(hot)
    {
        return Some(b"hot");
    }
    let entry = entry?;
    if hot.is_none() && cold.is_none_or(|cold| u128::from(entry).max(calls) > u128::from(cold)) {
        return None;
    }
    let maximum = if entry != 0 {
        let entry_block = mir.entry(context)?;
        let loops = compute_loopinfo(
            entry_block,
            |b| context.predecessors_iter(b),
            |b| context.successors_iter(b),
        );
        let branches =
            crate::mir::branch_probability::mir_branch_probabilities(context, mir, &loops);
        let frequencies = compute_block_frequencies(&loops, &branches);
        // Python's max(): the first of the largest, 1.0 for none.
        let largest = frequencies
            .frequencies
            .values()
            .copied()
            .reduce(|best, f| if f > best { f } else { best })
            .unwrap_or(1.0);
        entry as f64 * largest
    } else {
        0.0
    };
    if let Some(hot) = hot
        && maximum >= hot as f64
    {
        return Some(b"hot");
    }
    if let Some(cold) = cold {
        // Python's max(maximum, calls): the float unless the count is larger.
        let largest = if (calls as f64) > maximum {
            calls as f64
        } else {
            maximum
        };
        if largest <= cold as f64 {
            return Some(b"unlikely");
        }
    }
    None
}

/// Choose the CodeGenPrepare prefix from attributes and profile hotness (Python
/// `function_section_prefix`).
pub fn function_section_prefix(
    module: &IrModule,
    function: FunctionId,
    context: &Context,
    mir: &MIFunction,
) -> Option<ByteString> {
    let names = attribute_names(module, function);
    if names.iter().any(|n| n == "hot") {
        return Some("hot".into());
    }
    if let Some(profiled) = profile_section_prefix(module, function, context, mir) {
        return Some(profiled.into());
    }
    if names.iter().any(|n| n == "cold") {
        return Some("unlikely".into());
    }
    recorded_section_prefix(module, function)
}
