//! Read LLVM's debug metadata: typed field access on `DI*` nodes (Python
//! `debuginfo/metadata.py`).
//!
//! The module keeps a specialized node as its kind and labeled fields; a [`DI`] view reads them
//! as debug info: `string("name")` is the bytes of `name: "x"`, `integer("line")` the line or
//! 0, `node("type")` the type node or None, `words("flags")` the flag words of
//! `flags: DIFlagPrototyped | DIFlagArtificial`.
//!
//! [`debug_units`] gives the compile units of a module, [`dwarf_version`] the version its
//! module flag asks for, and [`subprogram_of`] the subprogram attached to a function.
use crate::llvm_ir::metadata_kinds::{MD_DBG, MetadataKind};
use crate::llvm_ir::{
    Constant, DebugNodeKind, DebugSymbol, IntegerValue, MetadataAttachment, MetadataId,
    MetadataNodeData, MetadataValue, Module,
};

/// A view of one debug-info node; a tuple's view has no kind and no fields.
#[derive(Clone, Copy)]
pub struct DI<'m> {
    pub module: &'m Module,
    pub id: MetadataId,
    pub kind: Option<DebugNodeKind>,
    fields: &'m [(Option<crate::llvm_ir::DebugField>, MetadataValue)],
}

impl<'m> DI<'m> {
    pub fn new(module: &'m Module, id: MetadataId) -> Self {
        let (kind, fields): (_, &[_]) =
            match module.metadata_node(id).ok().and_then(|n| n.data.as_ref()) {
                Some(MetadataNodeData::Specialized { kind, fields }) => (Some(*kind), fields),
                _ => (None, &[]),
            };
        Self {
            module,
            id,
            kind,
            fields,
        }
    }

    pub fn is(&self, kind: DebugNodeKind) -> bool {
        self.kind == Some(kind)
    }

    /// The value of field `name`; the last one where it repeats, as Python's dictionary.
    pub fn field(&self, name: &str) -> Option<&'m MetadataValue> {
        self.fields
            .iter()
            .rev()
            .find(|(field, _)| field.is_some_and(|f| f.as_str() == name))
            .map(|(_, value)| value)
    }

    /// The fields in order, labeled or not.
    pub fn fields(&self) -> &'m [(Option<crate::llvm_ir::DebugField>, MetadataValue)] {
        self.fields
    }

    /// A string field, empty when absent.
    pub fn string(&self, name: &str) -> &'m [u8] {
        match self.field(name) {
            Some(MetadataValue::FieldString(bytes) | MetadataValue::String(bytes)) => bytes,
            _ => b"",
        }
    }

    pub fn integer(&self, name: &str) -> i128 {
        self.integer_or(name, 0)
    }

    pub fn integer_or(&self, name: &str, default: i128) -> i128 {
        match self.field(name) {
            Some(MetadataValue::Integer(value)) => big(value),
            Some(MetadataValue::Boolean(value)) => i128::from(*value),
            Some(MetadataValue::TypedValue { operand, .. }) => {
                constant_integer(self.module, *operand).unwrap_or(default)
            }
            _ => default,
        }
    }

    /// An integer field of any width.
    pub fn wide_integer(&self, name: &str) -> IntegerValue {
        match self.field(name) {
            Some(MetadataValue::Integer(value)) => value.clone(),
            _ => self.integer(name).into(),
        }
    }

    /// The integer of a field that is a plain integer (Python's `MDInteger`), None otherwise.
    pub fn plain_integer(&self, name: &str) -> Option<i128> {
        match self.field(name) {
            Some(MetadataValue::Integer(value)) => Some(big(value)),
            _ => None,
        }
    }

    pub fn boolean(&self, name: &str) -> bool {
        matches!(self.field(name), Some(MetadataValue::Boolean(true)))
    }

    /// The words of a keyword field: `DW_TAG_member`, or flags joined by `|`; empty when
    /// absent.
    pub fn words(&self, name: &str) -> Vec<String> {
        self.field(name).map(words).unwrap_or_default()
    }

    pub fn has_word(&self, name: &str, word: &str) -> bool {
        self.words(name).iter().any(|w| w == word)
    }

    pub fn keyword(&self, name: &str) -> Option<String> {
        let mut words = self.words(name);
        if words.len() == 1 { words.pop() } else { None }
    }

    /// A node field, None for `null` or absent.
    pub fn node(&self, name: &str) -> Option<MetadataId> {
        match self.field(name) {
            Some(MetadataValue::Node(id)) => Some(*id),
            _ => None,
        }
    }

    /// The operands of a tuple field such as `elements: !{...}`.
    pub fn operands(&self, name: &str) -> &'m [MetadataValue] {
        match self.node(name) {
            Some(id) => tuple_operands(self.module, id),
            None => &[],
        }
    }

    /// The nodes of a tuple field, skipping `null`.
    pub fn nodes(&self, name: &str) -> Vec<MetadataId> {
        self.operands(name)
            .iter()
            .filter_map(|value| match value {
                MetadataValue::Node(id) => Some(*id),
                _ => None,
            })
            .collect()
    }
}

/// The words of a keyword value (Python's `MDKeyword.words`).
pub fn words(value: &MetadataValue) -> Vec<String> {
    match value {
        MetadataValue::Symbols(symbols) => symbols
            .iter()
            .map(|symbol| match symbol {
                DebugSymbol::Integer(number) => number.to_string(),
                symbol => symbol.as_str().unwrap_or_default().to_string(),
            })
            .collect(),
        MetadataValue::Boolean(value) => vec![value.to_string()],
        _ => Vec::new(),
    }
}

fn big(value: &IntegerValue) -> i128 {
    num_traits::ToPrimitive::to_i128(value).unwrap_or(0)
}

/// The integer of a typed value operand that is an integer constant.
pub fn constant_integer(module: &Module, operand: crate::llvm_ir::OperandId) -> Option<i128> {
    let value = module.operand(operand).ok()?.value?;
    match module.value(value).ok()?.constant() {
        Some(Constant::Integer(value)) => Some(big(value)),
        Some(Constant::Bool(value)) => Some(i128::from(*value)),
        _ => None,
    }
}

/// The operands of a tuple node, none for a node of another kind.
pub fn tuple_operands(module: &Module, id: MetadataId) -> &[MetadataValue] {
    match module.metadata_node(id).ok().and_then(|n| n.data.as_ref()) {
        Some(MetadataNodeData::Tuple { operands }) => operands,
        _ => &[],
    }
}

pub fn is_kind(module: &Module, node: Option<MetadataId>, kind: DebugNodeKind) -> bool {
    node.is_some_and(|id| DI::new(module, id).is(kind))
}

/// The compile units `!llvm.dbg.cu` lists, in order.
pub fn debug_units(module: &Module) -> Vec<MetadataId> {
    let mut units = Vec::new();
    for (_, named) in module.named_metadata_entries() {
        if named.name.as_bytes() == b"llvm.dbg.cu" {
            units.extend(
                named
                    .operands
                    .iter()
                    .copied()
                    .filter(|&node| is_kind(module, Some(node), DebugNodeKind::CompileUnit)),
            );
        }
    }
    units
}

/// Compile units whose emission kind asks for debug information.
pub fn emitted_units(module: &Module) -> Vec<MetadataId> {
    debug_units(module)
        .into_iter()
        .filter(|&unit| {
            DI::new(module, unit)
                .keyword("emissionKind")
                .is_some_and(|kind| kind != "NoDebug")
        })
        .collect()
}

/// The keys and values of the `!llvm.module.flags` entries, `!{i32 behavior, !"name", value}`.
/// They are read as they are, without the checks of [`Module::module_flags`]: those decode
/// every flag, a call graph profile included, which is too much to do for each function.
pub fn module_flag_entries(module: &Module) -> impl Iterator<Item = (&[u8], &MetadataValue)> {
    module
        .named_metadata_entries()
        .filter(|(_, named)| named.name.as_bytes() == b"llvm.module.flags")
        .flat_map(|(_, named)| &named.operands)
        .filter_map(|&node| match tuple_operands(module, node) {
            [_, MetadataValue::String(key), value] => Some((&**key, value)),
            _ => None,
        })
}

/// The integer value of the module flag `name` (Python's `Module.module_flag`).
pub fn module_flag(module: &Module, name: &[u8]) -> Option<i128> {
    module_flag_entries(module)
        .filter(|&(key, _)| key == name)
        .find_map(|(_, value)| match value {
            MetadataValue::TypedValue { operand, .. } => constant_integer(module, *operand),
            _ => None,
        })
}

/// The version the `"Dwarf Version"` flag asks for, 4 without one, as llc.
pub fn dwarf_version(module: &Module) -> i128 {
    module_flag(module, b"Dwarf Version").unwrap_or(4)
}

pub fn attachment(metadata: &[MetadataAttachment], kind: MetadataKind) -> Option<MetadataId> {
    metadata.iter().find(|a| a.kind == kind).map(|a| a.node)
}

pub fn is_definition(module: &Module, subprogram: MetadataId) -> bool {
    DI::new(module, subprogram).has_word("spFlags", "DISPFlagDefinition")
}

/// The subprogram a local scope, such as a lexical block, is in.
pub fn scope_subprogram(module: &Module, mut scope: Option<MetadataId>) -> Option<MetadataId> {
    while let Some(node) = scope
        && !is_kind(module, Some(node), DebugNodeKind::Subprogram)
    {
        scope = DI::new(module, node).node("scope");
    }
    scope
}

/// The `DISubprogram` attached to a function as `!dbg`, if any.
pub fn subprogram_of(module: &Module, function: crate::llvm_ir::FunctionId) -> Option<MetadataId> {
    let node = attachment(module.function(function).ok()?.metadata(), MD_DBG)?;
    is_kind(module, Some(node), DebugNodeKind::Subprogram).then_some(node)
}
