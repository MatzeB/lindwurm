//! LLVM text generated from linked values rather than retained instruction text.
use crate::llvm_ir::metadata_kinds::MD_DBG;
mod constant_plan;
mod global_summary;
mod metadata_slots;
mod type_summary;
use crate::bytes::ByteStrExt;
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{
    AsmDialect, AtomicOrdering, Attribute, AttributeKind, BlockItem, CallingConvention, Constant,
    DllStorage, FastMathFlags, GepInRange, IndirectSymbolKind, InstructionOperands, IrError,
    Linkage, MetadataAsValueData, MetadataId, MetadataNodeData, MetadataValue, Module, ModuleItem,
    Opcode, SummaryDefinition, SyncScopeId, ThreadLocalMode, Type, UnnamedAddr, UseListOrderId,
    UseListTarget, ValueId, ValueKind, ValueName, Visibility,
};
use crate::llvm_print::{format_llvm_bytes, format_llvm_string};
use std::fmt::Write;

/// Assembly slots are derived from current module order, never value identity.
struct ValuePrintContext<'a> {
    module: &'a Module,
    names: HashMap<ValueId, ValueName>,
    metadata: metadata_slots::MetadataSlots,
    /// Made on first use: printing only symbols never needs it.
    constants: std::cell::OnceCell<constant_plan::ConstantPlan>,
    /// Whether the plan keeps the uses of each constant, which only `uselistorder` directives
    /// need: a printer of values ([`ValuePrinter`]) prints none.
    use_lists: bool,
}

impl<'a> ValuePrintContext<'a> {
    fn constants(&self) -> Result<&constant_plan::ConstantPlan, IrError> {
        if let Some(plan) = self.constants.get() {
            return Ok(plan);
        }
        let plan = constant_plan::ConstantPlan::new(self.module, &self.metadata, self.use_lists)?;
        Ok(self.constants.get_or_init(|| plan))
    }

    /// A context from what one worked out before ([`ValuePrinter::resume`]).
    fn resume(module: &'a Module, state: PrintState) -> Self {
        ValuePrintContext {
            module,
            names: state.names,
            metadata: state.metadata,
            constants: state.constants,
            use_lists: state.use_lists,
        }
    }

    fn into_state(self) -> PrintState {
        PrintState {
            names: self.names,
            metadata: self.metadata,
            constants: self.constants,
            use_lists: self.use_lists,
        }
    }

    /// The naming of a module's values. Without `bodies`, the locals of functions are left
    /// unnamed, for printing declarations alone.
    fn new(module: &'a Module, bodies: bool, block_positions: bool) -> Result<Self, IrError> {
        let metadata = metadata_slots::MetadataSlots::new(module)?;
        let mut context = Self {
            module,
            names: HashMap::default(),
            metadata,
            constants: std::cell::OnceCell::new(),
            use_lists: true,
        };
        let mut number = 0;
        for item in module.items() {
            let value = match *item {
                ModuleItem::Function(id) => module.function(id)?.value,
                ModuleItem::Global(id) => module.global(id)?.value,
                ModuleItem::IndirectSymbol(id) => module.indirect_symbol(id)?.value,
                _ => continue,
            };
            context.assign(value, &mut number)?;
        }
        for (_, function) in module.functions().filter(|_| bodies) {
            let mut locals = function.arguments().to_vec();
            for &block in function.blocks() {
                let block = module.block(block)?;
                locals.push(block.value);
                for &instruction in block.instructions() {
                    locals.extend(module.instruction(instruction)?.result);
                }
            }
            let mut reserved = HashSet::default();
            for &value in &locals {
                if let Some(ValueName::Named(bytes)) = module.value_name(value)? {
                    reserved.insert(bytes.clone());
                }
            }
            let mut used = HashSet::default();
            let mut suffixes = HashMap::default();
            for value in locals {
                let Some(ValueName::Named(bytes)) = module.value_name(value)? else {
                    continue;
                };
                let name = if used.insert(bytes.clone()) {
                    bytes.clone()
                } else {
                    let serial = suffixes.entry(bytes.clone()).or_insert(1_u64);
                    loop {
                        let mut candidate = bytes.clone();
                        candidate.extend_from_slice(format!(".{serial}").as_bytes());
                        *serial += 1;
                        if !reserved.contains(&candidate) && used.insert(candidate.clone()) {
                            break candidate;
                        }
                    }
                };
                context.names.insert(value, ValueName::Named(name));
            }
            let mut number = 0;
            for &argument in function.arguments() {
                if function.declaration && module.value_name(argument)?.is_none() {
                    number += 1;
                } else {
                    context.assign(argument, &mut number)?;
                }
            }
            for (block, position) in function.block_address_labels() {
                let block = module.block(block)?;
                // The labels of a declaration keep the number they were given: a stripped
                // definition's (Python's `BlockLabel`).
                if function.declaration
                    && let Some(name @ ValueName::Number(_)) = module.value_name(block.value)?
                {
                    context.names.insert(block.value, name.clone());
                    continue;
                }
                // MIR uses this table for blockaddress constants, indirect branches
                // and longjmp receivers. Only LLVM text uses the local spelling.
                if block_positions && !function.declaration {
                    if context
                        .names
                        .insert(block.value, ValueName::Number(position))
                        .is_none()
                    {
                        number += 1;
                    }
                } else {
                    context.assign(block.value, &mut number)?;
                }
                for &instruction in block.instructions() {
                    if let Some(value) = module.instruction(instruction)?.result {
                        context.assign(value, &mut number)?;
                    }
                }
            }
        }
        Ok(context)
    }

    fn assign(&mut self, value: ValueId, number: &mut u64) -> Result<(), IrError> {
        if self.names.contains_key(&value) {
            return Ok(());
        }
        let name = match self.module.value_name(value)? {
            Some(name @ ValueName::Named(_)) => name.clone(),
            _ => {
                let name = ValueName::Number(*number);
                *number += 1;
                name
            }
        };
        self.names.insert(value, name);
        Ok(())
    }

    fn name(&self, value: ValueId) -> Result<&ValueName, IrError> {
        self.names.get(&value).ok_or(IrError::MissingName)
    }
}

fn write_atomic_tail(
    out: &mut String,
    module: &Module,
    scope: Option<SyncScopeId>,
    orderings: &[AtomicOrdering],
) -> Result<(), IrError> {
    if let Some(scope) = scope {
        write!(
            out,
            " syncscope({})",
            format_llvm_bytes(module.sync_scope(scope)?)
        )
        .unwrap();
    }
    for ordering in orderings {
        write!(out, " {}", ordering.as_str()).unwrap();
    }
    Ok(())
}

fn print_summary_definition(
    module: &Module,
    definition: &SummaryDefinition,
) -> Result<String, IrError> {
    Ok(match definition {
        SummaryDefinition::Module { path, hash } => {
            let [a, b, c, d, e] = hash;
            format!(
                "(path: {}, hash: ({a}, {b}, {c}, {d}, {e}))",
                format_llvm_bytes(path)
            )
        }
        SummaryDefinition::Flags(value) | SummaryDefinition::BlockCount(value) => value.to_string(),
        SummaryDefinition::GlobalValue(value) => global_summary::print(module, value)?,
        SummaryDefinition::TypeId(value) => type_summary::print_type_id(value),
        SummaryDefinition::CompatibleVTable(value) => {
            type_summary::print_compatible(module, value)?
        }
    })
}

fn print_use_list_order(
    context: &ValuePrintContext<'_>,
    id: UseListOrderId,
) -> Result<Option<String>, IrError> {
    let module = context.module;
    if !module.use_list_order_is_active(id)? {
        return Ok(None);
    }
    let order = module.use_list_order(id)?;
    let target = order.target.ok_or(IrError::InvalidUseListOrder)?;
    let value = match target {
        UseListTarget::Value(value) => value,
        UseListTarget::Block(block) => module.block(block)?.value,
    };
    if !context.constants()?.preserves_uses(module, value)? {
        return Ok(None);
    }
    let mut out = match target {
        UseListTarget::Value(value) => format!(
            "uselistorder {} {}, ",
            super::display_type(module, module.value_type(value)?)?,
            spelling(context, value)?
        ),
        UseListTarget::Block(block) => {
            let function = module.function(module.block(block)?.parent)?.value;
            format!(
                "uselistorder_bb {}, {}, ",
                spelling(context, function)?,
                spelling(context, module.block(block)?.value)?
            )
        }
    };
    out.push_str("{ ");
    for (index, value) in order.indices.iter().enumerate() {
        if index != 0 {
            out.push_str(", ");
        }
        write!(out, "{value}").unwrap();
    }
    out.push_str(" }");
    Ok(Some(out))
}

fn print_attribute(
    module: &Module,
    attribute: &Attribute,
    in_group: bool,
) -> Result<String, IrError> {
    Ok(match attribute {
        Attribute::Flag(kind) => kind.to_string(),
        Attribute::String { name, value } => {
            let mut out = format_llvm_bytes(name);
            if let Some(value) = value {
                out.push('=');
                out.push_str(&format_llvm_bytes(value));
            }
            out
        }
        Attribute::Integer { kind, value }
            if in_group
                && matches!(
                    kind,
                    AttributeKind::Alignment
                        | AttributeKind::StackAlignment
                        | AttributeKind::Dereferenceable
                        | AttributeKind::DereferenceableOrNull
                ) =>
        {
            format!("{kind}={value}")
        }
        Attribute::Integer { kind, value } if *kind == AttributeKind::Alignment => {
            format!("{kind} {value}")
        }
        Attribute::Integer { kind, value } => format!("{kind}({value})"),
        Attribute::Type { kind, ty } => {
            format!("{kind}({})", super::display_type_ref(module, *ty)?)
        }
        Attribute::AllocationSize {
            element_size_argument,
            number_of_elements_argument,
        } => match number_of_elements_argument {
            Some(count) => format!("allocsize({element_size_argument}, {count})"),
            None => format!("allocsize({element_size_argument})"),
        },
        Attribute::VScaleRange { minimum, maximum } => {
            if *maximum == Some(*minimum) {
                format!("vscale_range({minimum})")
            } else {
                format!("vscale_range({minimum}, {})", maximum.unwrap_or(0))
            }
        }
        Attribute::Memory(effects) => {
            let mut fields = Vec::new();
            if effects.locations.is_empty() || effects.default != crate::llvm_ir::MemoryAccess::None
            {
                fields.push(effects.default.to_string());
            }
            fields.extend(
                effects
                    .locations
                    .iter()
                    .map(|(location, access)| format!("{location}: {access}")),
            );
            format!("memory({})", fields.join(", "))
        }
        Attribute::NoFpClass(mask) => format!("nofpclass({})", super::format_fp_class_mask(*mask)),
        Attribute::UnwindTable(crate::llvm_ir::UnwindTableKind::Asynchronous) => "uwtable".into(),
        Attribute::UnwindTable(kind) => format!("uwtable({kind})"),
        Attribute::AllocationKind(kinds) => format!(
            "allockind({})",
            format_llvm_bytes(
                kinds
                    .iter()
                    .map(ToString::to_string)
                    .collect::<Vec<_>>()
                    .join(",")
                    .as_bytes()
            )
        ),
        Attribute::Captures(clauses) => format!(
            "captures({})",
            clauses
                .iter()
                .map(|clause| {
                    let components = clause
                        .components
                        .iter()
                        .map(ToString::to_string)
                        .collect::<Vec<_>>()
                        .join(", ");
                    if clause.location == crate::llvm_ir::CaptureLocation::Return {
                        format!("ret: {components}")
                    } else {
                        components
                    }
                })
                .collect::<Vec<_>>()
                .join(", ")
        ),
        Attribute::Initializes(ranges) => format!(
            "initializes({})",
            ranges
                .iter()
                .map(|range| format!("({}, {})", range.lower, range.upper))
                .collect::<Vec<_>>()
                .join(", ")
        ),
        Attribute::Range {
            bit_width,
            lower,
            upper,
        } => format!("range(i{bit_width} {lower}, {upper})"),
        Attribute::Written { name, argument } => match argument {
            Some(argument) => format!("{name}({})", argument.escaped()),
            None => name.clone(),
        },
    })
}

fn print_metadata_value(
    context: &ValuePrintContext<'_>,
    value: &MetadataValue,
) -> Result<String, IrError> {
    let module = context.module;
    Ok(match value {
        MetadataValue::Null => "null".into(),
        MetadataValue::String(value) => format!("!{}", format_llvm_bytes(value)),
        MetadataValue::FieldString(value) => format_llvm_bytes(value),
        MetadataValue::Integer(value) => value.to_string(),
        MetadataValue::Boolean(value) => value.to_string(),
        MetadataValue::Symbols(words) => words
            .iter()
            .map(ToString::to_string)
            .collect::<Vec<_>>()
            .join(" | "),
        MetadataValue::Node(id) => print_metadata_node(context, *id, false)?,
        MetadataValue::TypedValue { ty, operand } => {
            let value = module.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
            format!(
                "{} {}",
                super::display_type_ref(context.module, *ty)?,
                spelling(context, value)?
            )
        }
    })
}

fn print_metadata_node(
    context: &ValuePrintContext<'_>,
    id: MetadataId,
    definition: bool,
) -> Result<String, IrError> {
    let module = context.module;
    let node = module.metadata_node(id)?;
    if let Some(number) = context.metadata.numbers.get(&id)
        && !definition
    {
        return Ok(format!("!{number}"));
    }
    let mut out = String::new();
    if node.distinct {
        out.push_str("distinct ");
    }
    match node.data.as_ref().ok_or(IrError::InvalidMetadata)? {
        MetadataNodeData::Tuple { operands } => {
            out.push_str("!{");
            for (index, operand) in operands.iter().enumerate() {
                if index > 0 {
                    out.push_str(", ");
                }
                out.push_str(&print_metadata_value(context, operand)?);
            }
            out.push('}');
        }
        MetadataNodeData::Specialized { kind, fields } => {
            write!(out, "!{kind}(").unwrap();
            for (index, (name, value)) in fields.iter().enumerate() {
                if index > 0 {
                    out.push_str(", ");
                }
                if let Some(name) = name {
                    write!(out, "{name}: ").unwrap();
                }
                let text = print_metadata_value(context, value)?;
                // `operands: {!0, !1}` of a GenericDINode is a bare list.
                let bare = *kind == crate::llvm_ir::DebugNodeKind::Generic
                    && *name == Some(crate::llvm_ir::DebugField::Operands);
                match text.strip_prefix("!{") {
                    Some(rest) if bare => write!(out, "{{{rest}").unwrap(),
                    _ => out.push_str(&text),
                }
            }
            out.push(')');
        }
    }
    Ok(out)
}

fn write_fast_math_flags(out: &mut String, flags: FastMathFlags) {
    if flags == FastMathFlags::fast() {
        out.push_str(" fast");
        return;
    }
    for (enabled, name) in [
        (flags.reassoc, "reassoc"),
        (flags.nnan, "nnan"),
        (flags.ninf, "ninf"),
        (flags.nsz, "nsz"),
        (flags.arcp, "arcp"),
        (flags.contract, "contract"),
        (flags.afn, "afn"),
    ] {
        if enabled {
            out.push(' ');
            out.push_str(name);
        }
    }
}

fn spelling(context: &ValuePrintContext<'_>, id: ValueId) -> Result<String, IrError> {
    let module = context.module;
    let value = module.value(id)?;
    if let ValueKind::MetadataAsValue(id) = value.kind {
        return Ok(match module.metadata_as_value(id)?.data() {
            MetadataAsValueData::Null => "null".into(),
            MetadataAsValueData::String(bytes) => format!("!{}", format_llvm_bytes(bytes)),
            MetadataAsValueData::Node(node) => print_metadata_node(context, *node, false)?,
            MetadataAsValueData::Value { ty, operand } => {
                let value = module.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
                format!(
                    "{} {}",
                    super::display_type_ref(context.module, *ty)?,
                    spelling(context, value)?
                )
            }
        });
    }
    if let ValueKind::InlineAsm(id) = value.kind {
        let properties = &module.inline_asm(id)?.properties;
        let mut out = String::from("asm ");
        for (enabled, name) in [
            (properties.side_effects, "sideeffect"),
            (properties.align_stack, "alignstack"),
            (properties.dialect == AsmDialect::Intel, "inteldialect"),
            (properties.can_unwind, "unwind"),
        ] {
            if enabled {
                write!(out, "{name} ").unwrap();
            }
        }
        write!(
            out,
            "{}, {}",
            format_llvm_bytes(&properties.assembly),
            format_llvm_bytes(&properties.constraints)
        )
        .unwrap();
        return Ok(out);
    }
    if value.kind == ValueKind::Constant {
        if let Some(key) = context.constants()?.keys.get(&id) {
            match key {
                constant_plan::CanonicalValue::Literal(ty, atom) => {
                    return atom.spelling(module.ty(*ty));
                }
                constant_plan::CanonicalValue::Native(target) if *target != id => {
                    return spelling(context, *target);
                }
                _ => {}
            }
        }
        let constant = value.constant().ok_or(IrError::InvalidConstant)?;
        if let Constant::BlockAddress([function, block]) = constant {
            let function = module
                .operand(*function)?
                .value
                .ok_or(IrError::BrokenLink)?;
            let block = module.operand(*block)?.value.ok_or(IrError::BrokenLink)?;
            return Ok(format!(
                "blockaddress({}, {})",
                spelling(context, function)?,
                spelling(context, block)?
            ));
        }
        if let Constant::Splat(slot) = constant {
            let child = module.operand(*slot)?.value.ok_or(IrError::BrokenLink)?;
            return Ok(format!(
                "splat ({} {})",
                super::display_type(module, module.value_type(child)?)?,
                spelling(context, child)?
            ));
        }
        if let Constant::Floating(bits) = constant {
            return crate::llvm_print::format_floating_bits(module.ty(value.ty), *bits)
                .ok_or(IrError::InvalidConstant);
        }
        if let Constant::Binary {
            opcode,
            flags,
            operands,
        } = constant
        {
            let mut output = opcode.as_str().to_string();
            if flags.nuw {
                output.push_str(" nuw");
            }
            if flags.nsw {
                output.push_str(" nsw");
            }
            output.push_str(" (");
            for (index, &slot) in operands.iter().enumerate() {
                if index != 0 {
                    output.push_str(", ");
                }
                let child = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                write!(
                    output,
                    "{} {}",
                    super::display_type(module, module.value_type(child)?)?,
                    spelling(context, child)?
                )
                .unwrap();
            }
            output.push(')');
            return Ok(output);
        }
        if let Constant::Compare {
            predicate,
            operands,
        } = constant
        {
            let mut output = format!("{} {} (", predicate.opcode().as_str(), predicate.as_str());
            for (index, &slot) in operands.iter().enumerate() {
                if index != 0 {
                    output.push_str(", ");
                }
                let child = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                write!(
                    output,
                    "{} {}",
                    super::display_type(module, module.value_type(child)?)?,
                    spelling(context, child)?
                )
                .unwrap();
            }
            output.push(')');
            return Ok(output);
        }
        if let Constant::Cast { opcode, operand } = constant {
            let child = module.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
            return Ok(format!(
                "{} ({} {} to {})",
                opcode.as_str(),
                super::display_type(module, module.value_type(child)?)?,
                spelling(context, child)?,
                super::display_type_ref(module, value.ty)?
            ));
        }
        if let Constant::VectorOperation { opcode, operands } = constant {
            let mut output = format!("{} (", opcode.as_str());
            for (index, &slot) in operands.iter().enumerate() {
                if index != 0 {
                    output.push_str(", ");
                }
                let child = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                write!(
                    output,
                    "{} {}",
                    super::display_type(module, module.value_type(child)?)?,
                    spelling(context, child)?
                )
                .unwrap();
            }
            output.push(')');
            return Ok(output);
        }
        if let Constant::SymbolModifier { kind, operand } = constant {
            let target = module.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
            return Ok(format!("{} {}", kind.as_str(), spelling(context, target)?));
        }
        if let Constant::PtrAuth(operands) = constant {
            let mut output = String::from("ptrauth (");
            for (index, &slot) in operands.iter().enumerate() {
                if index != 0 {
                    output.push_str(", ");
                }
                let target = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                write!(
                    output,
                    "{} {}",
                    super::display_type(module, module.value_type(target)?)?,
                    spelling(context, target)?
                )
                .unwrap();
            }
            output.push(')');
            return Ok(output);
        }
        if let Constant::GetElementPtr {
            properties,
            operands,
        } = constant
        {
            let mut output = String::from("getelementptr");
            if properties.inbounds {
                output.push_str(" inbounds");
            } else if properties.nusw {
                output.push_str(" nusw");
            }
            if properties.nuw {
                output.push_str(" nuw");
            }
            if let Some(GepInRange::Range { start, end }) = &properties.inrange {
                write!(output, " inrange({start}, {end})").unwrap();
            }
            write!(
                output,
                " ({}",
                super::display_type_ref(module, properties.source_element_type)?
            )
            .unwrap();
            for (index, &slot) in operands.iter().enumerate() {
                let child = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                output.push_str(", ");
                if matches!(&properties.inrange, Some(GepInRange::Index(marked)) if index > 0 && *marked == index - 1)
                {
                    output.push_str("inrange ");
                }
                write!(
                    output,
                    "{} {}",
                    super::display_type(module, module.value_type(child)?)?,
                    spelling(context, child)?
                )
                .unwrap();
            }
            output.push(')');
            return Ok(output);
        }
        if let Constant::Aggregate(elements) = constant {
            let ty = module
                .resolve_type(module.ty(value.ty))
                .map_err(|_| IrError::InvalidConstant)?;
            let (open, close) = match ty {
                Type::Array { .. } => ("[", "]"),
                Type::Vector { .. } => ("<", ">"),
                Type::Struct { packed: false, .. } if elements.is_empty() => ("{", "}"),
                Type::Struct { packed: true, .. } if elements.is_empty() => ("<{", "}>"),
                Type::Struct { packed: false, .. } => ("{ ", " }"),
                Type::Struct { packed: true, .. } => ("<{ ", " }>"),
                _ => return Err(IrError::InvalidConstant),
            };
            let mut output = String::from(open);
            for (index, &slot) in elements.iter().enumerate() {
                if index != 0 {
                    output.push_str(", ");
                }
                let child = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                write!(
                    output,
                    "{} {}",
                    super::display_type(module, module.value_type(child)?)?,
                    spelling(context, child)?
                )
                .unwrap();
            }
            output.push_str(close);
            return Ok(output);
        }
        return super::literal_spelling(constant).ok_or(IrError::InvalidConstant);
    }
    let name = context.name(id)?;
    let sigil = match value.kind {
        ValueKind::Global(_) | ValueKind::Function(_) | ValueKind::IndirectSymbol(_) => '@',
        ValueKind::Argument { .. } | ValueKind::Block(_) | ValueKind::Instruction(_) => '%',
        ValueKind::Constant
        | ValueKind::InlineAsm(_)
        | ValueKind::MetadataAsValue(_)
        | ValueKind::Erased => {
            return Err(IrError::UnsupportedOpcode);
        }
    };
    Ok(format!("{sigil}{name}"))
}

/// Print the structured opcode subset using the current operand links.
pub fn print_module(module: &Module) -> Result<String, IrError> {
    print_module_impl(module, true)
}

/// Print a linked intermediate module without requiring semantic validity.
pub fn print_module_unverified(module: &Module) -> Result<String, IrError> {
    print_module_impl(module, false)
}

fn print_module_impl(module: &Module, verify: bool) -> Result<String, IrError> {
    if verify {
        module.verify()?;
    } else {
        module.verify_links()?;
    }
    print_items(module, module.items().to_vec(), false)
}

/// LLVM output between naked functions when only the latter reach emission.
pub(crate) fn stopped_functions(
    module: &Module,
    groups: Vec<Vec<ModuleItem>>,
) -> Result<Vec<String>, IrError> {
    let context = ValuePrintContext::new(module, true, false)?;
    groups
        .into_iter()
        .map(|items| print_items_in(&context, items, false))
        .collect()
}

/// Print `items` as a module's text. With `symbol_only`, functions print as declarations of
/// their symbol: no body, no argument names, nothing attached.
fn print_items(
    module: &Module,
    items: Vec<ModuleItem>,
    symbol_only: bool,
) -> Result<String, IrError> {
    // The labels of blocks a `blockaddress` names are the one thing of a body that data prints.
    let bodies = !symbol_only || has_block_address(module, &items)?;
    let context = ValuePrintContext::new(module, bodies, symbol_only)?;
    print_items_in(&context, items, symbol_only)
}

/// Print `items` as a module's text with the naming of `context`.
fn print_items_in(
    context: &ValuePrintContext<'_>,
    items: Vec<ModuleItem>,
    symbol_only: bool,
) -> Result<String, IrError> {
    let module = context.module;
    let program_address_space = module.data_layout().program_address_space();
    let mut out = String::new();
    for item in &items {
        let function = match item {
            ModuleItem::Summary(id) => {
                let entry = module.summary_entry(*id)?;
                let definition = entry.definition.as_ref().ok_or(IrError::InvalidSummary)?;
                writeln!(
                    out,
                    "^{} = {}: {}",
                    entry.number,
                    definition.kind().as_str(),
                    print_summary_definition(module, definition)?
                )
                .unwrap();
                continue;
            }
            ModuleItem::UseListOrder(id) => {
                if let Some(text) = print_use_list_order(context, *id)? {
                    writeln!(out, "{text}").unwrap();
                }
                continue;
            }
            ModuleItem::SourceFilename => {
                let value = module.source_filename().ok_or(IrError::BrokenLink)?;
                writeln!(out, "source_filename = {}", format_llvm_bytes(value)).unwrap();
                continue;
            }
            ModuleItem::TargetDataLayout => {
                let value = module.target_data_layout().ok_or(IrError::BrokenLink)?;
                writeln!(
                    out,
                    "target datalayout = {}",
                    format_llvm_string(
                        &module
                            .target_data_layout_text()
                            .map_or_else(|| super::format_data_layout(value), str::to_owned)
                    )
                )
                .unwrap();
                continue;
            }
            ModuleItem::TargetTriple => {
                let value = module.target_triple().ok_or(IrError::BrokenLink)?;
                writeln!(out, "target triple = {}", format_llvm_bytes(value)).unwrap();
                continue;
            }
            ModuleItem::ModuleAsm(index) => {
                let value = module.module_asm().get(*index).ok_or(IrError::BrokenLink)?;
                let options = &module.module_asm_options()[*index];
                if options.is_empty() {
                    writeln!(out, "module asm {}", format_llvm_bytes(value)).unwrap();
                } else {
                    let options: Vec<_> = options
                        .iter()
                        .map(|(key, value)| {
                            format!("{}: {}", key.escaped(), format_llvm_bytes(value))
                        })
                        .collect();
                    writeln!(
                        out,
                        "module asm({}) {}",
                        options.join(", "),
                        format_llvm_bytes(value)
                    )
                    .unwrap();
                }
                continue;
            }
            ModuleItem::Comdat(index) => {
                let value = module.named_comdat(*index)?;
                writeln!(
                    out,
                    "${} = comdat {}",
                    value.name,
                    value.selection_kind.ok_or(IrError::InvalidComdat)?.as_str()
                )
                .unwrap();
                continue;
            }
            ModuleItem::TypeDefinition(id) => {
                let definition = module.named_type(*id)?;
                write!(out, "{} = type ", super::display_named_type(module, *id)?).unwrap();
                if let Some(body) = definition.body {
                    writeln!(out, "{}", super::display_type_ref(module, body)?).unwrap();
                } else {
                    out.push_str("opaque\n");
                }
                continue;
            }
            ModuleItem::NamedMetadata(index) => {
                let named = module.named_metadata(*index)?;
                write!(out, "!{} = !{{", named.name).unwrap();
                for (index, &node) in named.operands.iter().enumerate() {
                    if index > 0 {
                        out.push_str(", ");
                    }
                    out.push_str(&print_metadata_node(context, node, false)?);
                }
                out.push_str("}\n");
                continue;
            }
            ModuleItem::Metadata(id) => {
                let number = module
                    .metadata_node(*id)?
                    .number
                    .ok_or(IrError::InvalidMetadata)?;
                writeln!(
                    out,
                    "!{number} = {}",
                    print_metadata_node(context, *id, true)?
                )
                .unwrap();
                continue;
            }
            ModuleItem::AttributeGroup(id) => {
                let group = module.attribute_group(*id)?;
                let attributes = group.attributes.as_ref().ok_or(IrError::InvalidAttribute)?;
                if attributes.is_empty() {
                    continue;
                }
                write!(out, "attributes #{} = {{", group.number).unwrap();
                for attribute in attributes {
                    write!(out, " {}", print_attribute(module, attribute, true)?).unwrap();
                }
                out.push_str(" }\n");
                continue;
            }
            ModuleItem::Function(id) => module.function(*id)?,
            ModuleItem::Global(id) => {
                let global = module.global(*id)?;
                let properties = global.properties();
                write!(out, "{} = ", spelling(context, global.value)?).unwrap();
                if global.initializer.is_none() && properties.linkage == Linkage::External {
                    out.push_str("external ");
                }
                if properties.linkage != Linkage::External {
                    out.push_str(properties.linkage.as_str());
                    out.push(' ');
                }
                if properties.dso_local && !properties.implicit_dso_local() {
                    out.push_str("dso_local ");
                }
                match properties.visibility {
                    Visibility::Default => {}
                    Visibility::Hidden => out.push_str("hidden "),
                    Visibility::Protected => out.push_str("protected "),
                }
                match properties.dll_storage {
                    DllStorage::Default => {}
                    DllStorage::Import => out.push_str("dllimport "),
                    DllStorage::Export => out.push_str("dllexport "),
                }
                if let Some(mode) = properties.thread_local {
                    out.push_str(match mode {
                        ThreadLocalMode::GeneralDynamic => "thread_local ",
                        ThreadLocalMode::LocalDynamic => "thread_local(localdynamic) ",
                        ThreadLocalMode::InitialExec => "thread_local(initialexec) ",
                        ThreadLocalMode::LocalExec => "thread_local(localexec) ",
                    });
                }
                match properties.unnamed_addr {
                    UnnamedAddr::None => {}
                    UnnamedAddr::Global => out.push_str("unnamed_addr "),
                    UnnamedAddr::Local => out.push_str("local_unnamed_addr "),
                }
                if properties.address_space != 0 {
                    write!(out, "addrspace({}) ", properties.address_space).unwrap();
                }
                if properties.externally_initialized {
                    out.push_str("externally_initialized ");
                }
                out.push_str(if global.constant {
                    "constant "
                } else {
                    "global "
                });
                write!(
                    out,
                    "{}",
                    super::display_type_ref(module, global.value_type)?
                )
                .unwrap();
                if let Some(slot) = global.initializer {
                    let value = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                    write!(out, " {}", spelling(context, value)?).unwrap();
                }
                if let Some(section) = &properties.section {
                    write!(out, ", section {}", format_llvm_bytes(section)).unwrap();
                }
                if let Some(partition) = &properties.partition {
                    write!(out, ", partition {}", format_llvm_bytes(partition)).unwrap();
                }
                if let Some(code_model) = &properties.code_model {
                    write!(
                        out,
                        ", code_model {}",
                        format_llvm_string(code_model.as_str())
                    )
                    .unwrap();
                }
                if let Some(index) = properties.comdat {
                    let comdat = module.named_comdat(index)?;
                    out.push_str(", comdat");
                    if module
                        .value_name(global.value)?
                        .and_then(ValueName::as_bytes)
                        .filter(|bytes| !bytes.is_empty())
                        != Some(comdat.name.as_bytes())
                    {
                        write!(out, "(${})", comdat.name).unwrap();
                    }
                }
                for flag in &properties.sanitizers {
                    write!(out, ", {}", flag.as_str()).unwrap();
                }
                if let Some(align) = global.alignment {
                    write!(out, ", align {align}").unwrap();
                }
                // The data of MIR keeps a global's debug information only (Python's
                // `attachments=("dbg",)`).
                for attachment in global
                    .metadata()
                    .iter()
                    .filter(|a| !symbol_only || a.kind == MD_DBG)
                {
                    write!(
                        out,
                        ", !{} {}",
                        super::names::AttachmentName(module.metadata_kinds.name(attachment.kind)),
                        print_metadata_node(context, attachment.node, false)?
                    )
                    .unwrap();
                }
                for &group in global.attribute_groups() {
                    let group = module.attribute_group(group)?;
                    if !group.attributes.as_ref().is_some_and(Vec::is_empty) {
                        write!(out, " #{}", group.number).unwrap();
                    }
                }
                for attribute in global.attributes() {
                    write!(out, " {}", print_attribute(module, attribute, false)?).unwrap();
                }
                out.push('\n');
                continue;
            }
            ModuleItem::IndirectSymbol(id) => {
                let symbol = module.indirect_symbol(*id)?;
                let properties = &symbol.properties;
                write!(out, "{} = ", spelling(context, symbol.value)?).unwrap();
                if properties.linkage != Linkage::External {
                    write!(out, "{} ", properties.linkage.as_str()).unwrap();
                }
                if properties.dso_local {
                    out.push_str("dso_local ");
                }
                match properties.visibility {
                    Visibility::Default => {}
                    Visibility::Hidden => out.push_str("hidden "),
                    Visibility::Protected => out.push_str("protected "),
                }
                match properties.dll_storage {
                    DllStorage::Default => {}
                    DllStorage::Import => out.push_str("dllimport "),
                    DllStorage::Export => out.push_str("dllexport "),
                }
                if let Some(mode) = properties.thread_local {
                    out.push_str(match mode {
                        ThreadLocalMode::GeneralDynamic => "thread_local ",
                        ThreadLocalMode::LocalDynamic => "thread_local(localdynamic) ",
                        ThreadLocalMode::InitialExec => "thread_local(initialexec) ",
                        ThreadLocalMode::LocalExec => "thread_local(localexec) ",
                    });
                }
                match properties.unnamed_addr {
                    UnnamedAddr::None => {}
                    UnnamedAddr::Global => out.push_str("unnamed_addr "),
                    UnnamedAddr::Local => out.push_str("local_unnamed_addr "),
                }
                out.push_str(if symbol.kind == IndirectSymbolKind::Alias {
                    "alias "
                } else {
                    "ifunc "
                });
                write!(
                    out,
                    "{}, ",
                    super::display_type_ref(module, symbol.value_type)?
                )
                .unwrap();
                let target = module
                    .operand(symbol.target)?
                    .value
                    .ok_or(IrError::BrokenLink)?;
                // The constant plan may replace an expression with a symbol or
                // literal. Choose the target's grammar from that semantic form.
                let canonical = context.constants()?.keys.get(&target);
                let printed_target = match canonical {
                    Some(constant_plan::CanonicalValue::Native(value)) => *value,
                    _ => target,
                };
                let expression =
                    !matches!(canonical, Some(constant_plan::CanonicalValue::Literal(..)))
                        && matches!(
                            module.value(printed_target)?.constant(),
                            Some(
                                Constant::GetElementPtr { .. }
                                    | Constant::Cast { .. }
                                    | Constant::Binary { .. }
                                    | Constant::BlockAddress(_)
                            )
                        );
                if !expression {
                    write!(
                        out,
                        "{} ",
                        super::display_type(module, module.value_type(target)?)?
                    )
                    .unwrap();
                }
                out.push_str(&spelling(context, target)?);
                if let Some(partition) = &properties.partition {
                    write!(out, ", partition {}", format_llvm_bytes(partition)).unwrap();
                }
                // The data of MIR keeps no alias attachments (Python's `attachments=False`).
                for attachment in symbol.metadata().iter().filter(|_| !symbol_only) {
                    write!(
                        out,
                        ", !{} {}",
                        super::names::AttachmentName(module.metadata_kinds.name(attachment.kind)),
                        print_metadata_node(context, attachment.node, false)?
                    )
                    .unwrap();
                }
                out.push('\n');
                continue;
            }
        };
        let declaration = function.declaration || symbol_only;
        write!(out, "{} ", if declaration { "declare" } else { "define" }).unwrap();
        // The data of MIR keeps no function metadata, which would need its nodes (Python's data
        // printer leaves the attachments out).
        if declaration && !symbol_only {
            for attachment in function.metadata() {
                write!(
                    out,
                    "!{} {} ",
                    super::names::AttachmentName(module.metadata_kinds.name(attachment.kind)),
                    print_metadata_node(context, attachment.node, false)?
                )
                .unwrap();
            }
        }
        let properties = function.properties();
        if properties.linkage != Linkage::External {
            write!(out, "{} ", properties.linkage.as_str()).unwrap();
        }
        if properties.dso_local && !properties.implicit_dso_local() {
            out.push_str("dso_local ");
        }
        match properties.visibility {
            Visibility::Default => {}
            Visibility::Hidden => out.push_str("hidden "),
            Visibility::Protected => out.push_str("protected "),
        }
        match properties.dll_storage {
            DllStorage::Default => {}
            DllStorage::Import => out.push_str("dllimport "),
            DllStorage::Export => out.push_str("dllexport "),
        }
        if function.calling_convention != CallingConvention::C {
            write!(
                out,
                "{} ",
                super::format_calling_convention(function.calling_convention)
            )
            .unwrap();
        }
        for attribute in function.return_attributes() {
            write!(out, "{} ", print_attribute(module, attribute, false)?).unwrap();
        }
        write!(
            out,
            "{} {}(",
            super::display_type_ref(module, function.return_type)?,
            spelling(context, function.value)?
        )
        .unwrap();
        for (index, &argument) in function.arguments().iter().enumerate() {
            if index != 0 {
                out.push_str(", ");
            }
            write!(
                out,
                "{}",
                super::display_type(module, module.value_type(argument)?)?
            )
            .unwrap();
            for attribute in function
                .argument_attributes(index)
                .ok_or(IrError::BrokenLink)?
            {
                write!(out, " {}", print_attribute(module, attribute, false)?).unwrap();
            }
            if !symbol_only && context.names.contains_key(&argument) {
                write!(out, " {}", spelling(context, argument)?).unwrap();
            } else if !declaration {
                return Err(IrError::MissingName);
            }
        }
        if function.variadic {
            if !function.arguments().is_empty() {
                out.push_str(", ");
            }
            out.push_str("...");
        }
        out.push(')');
        match properties.unnamed_addr {
            UnnamedAddr::None => {}
            UnnamedAddr::Global => out.push_str(" unnamed_addr"),
            UnnamedAddr::Local => out.push_str(" local_unnamed_addr"),
        }
        if properties.address_space != program_address_space {
            write!(out, " addrspace({})", properties.address_space).unwrap();
        }
        // Inline legacy alignment attributes and the separate property share
        // one source spelling. Emit only the winning inline entry, or reparsing
        // the later property would overwrite it. Groups still override this
        // alignment when LLVM resolves their attributes at end of module.
        let mut function_alignment = properties.alignment;
        for attribute in function.attributes() {
            if let Attribute::Integer {
                kind: AttributeKind::Alignment,
                value,
            } = attribute
            {
                function_alignment = Some(*value);
                continue;
            }
            write!(out, " {}", print_attribute(module, attribute, false)?).unwrap();
        }
        for &group in function.attribute_groups() {
            let group = module.attribute_group(group)?;
            if !group.attributes.as_ref().is_some_and(Vec::is_empty) {
                write!(out, " #{}", group.number).unwrap();
            }
        }
        if let Some(section) = &properties.section {
            write!(out, " section {}", format_llvm_bytes(section)).unwrap();
        }
        if let Some(partition) = &properties.partition {
            write!(out, " partition {}", format_llvm_bytes(partition)).unwrap();
        }
        if let Some(index) = properties.comdat {
            let comdat = module.named_comdat(index)?;
            out.push_str(" comdat");
            if module
                .value_name(function.value)?
                .and_then(ValueName::as_bytes)
                .filter(|bytes| !bytes.is_empty())
                != Some(comdat.name.as_bytes())
            {
                write!(out, "(${})", comdat.name).unwrap();
            }
        }
        if let Some(alignment) = function_alignment {
            write!(out, " align {alignment}").unwrap();
        }
        if let Some(alignment) = properties.preferred_alignment {
            write!(out, " prefalign({alignment})").unwrap();
        }
        if let Some(gc) = &properties.gc {
            write!(out, " gc {}", format_llvm_bytes(gc)).unwrap();
        }
        for data in function
            .data()
            .iter()
            .filter(|_| function.declaration || !symbol_only)
        {
            let value = module
                .operand(data.operand)?
                .value
                .ok_or(IrError::BrokenLink)?;
            write!(
                out,
                " {} {} {}",
                data.kind.as_str(),
                super::display_type_ref(module, data.ty)?,
                spelling(context, value)?
            )
            .unwrap();
        }
        if declaration {
            out.push('\n');
            continue;
        }
        for attachment in function.metadata() {
            write!(
                out,
                " !{} {}",
                super::names::AttachmentName(module.metadata_kinds.name(attachment.kind)),
                print_metadata_node(context, attachment.node, false)?
            )
            .unwrap();
        }
        out.push_str(" {\n");
        for &block_id in function.blocks() {
            let block = module.block(block_id)?;
            writeln!(out, "{}:", context.name(block.value)?).unwrap();
            for item in block.items() {
                let instruction_id = match *item {
                    BlockItem::Instruction(id) => id,
                    BlockItem::DebugRecord(id) => {
                        let record = module.debug_record(id)?;
                        write!(out, "  #{}(", record.kind.as_str()).unwrap();
                        for (index, &slot) in record.operands().iter().enumerate() {
                            if index != 0 {
                                out.push_str(", ");
                            }
                            let value = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                            out.push_str(&spelling(context, value)?);
                        }
                        out.push_str(")\n");
                        continue;
                    }
                };
                let instruction = module.instruction(instruction_id)?;
                let operand_value = |slot| module.operand(slot)?.value.ok_or(IrError::BrokenLink);
                let operands: Vec<_> = instruction
                    .operands()
                    .iter()
                    .map(|&id| operand_value(id))
                    .collect::<Result<_, _>>()?;
                out.push_str("  ");
                if let Some(result) = instruction.result {
                    write!(out, "{} = ", spelling(context, result)?).unwrap();
                }
                match (&instruction.opcode, operands.as_slice()) {
                    (Opcode::Unreachable, []) => out.push_str("unreachable"),
                    (Opcode::Ret, []) => out.push_str("ret void"),
                    (Opcode::Ret, [value]) => {
                        write!(
                            out,
                            "ret {} {}",
                            super::display_type(module, module.value_type(*value)?)?,
                            spelling(context, *value)?
                        )
                        .unwrap();
                    }
                    (Opcode::Br, [target]) => {
                        write!(out, "br label {}", spelling(context, *target)?).unwrap();
                    }
                    (Opcode::Br, [condition, yes, no]) => {
                        write!(
                            out,
                            "br i1 {}, label {}, label {}",
                            spelling(context, *condition)?,
                            spelling(context, *yes)?,
                            spelling(context, *no)?
                        )
                        .unwrap();
                    }
                    (Opcode::Switch, _) => {
                        let switch = instruction
                            .switch_operands()
                            .ok_or(IrError::InvalidSwitch)?;
                        let condition = operand_value(switch.condition)?;
                        let default = operand_value(switch.default_destination)?;
                        writeln!(
                            out,
                            "switch {} {}, label {} [",
                            super::display_type(module, module.value_type(condition)?)?,
                            spelling(context, condition)?,
                            spelling(context, default)?
                        )
                        .unwrap();
                        for case in switch.cases() {
                            let value = operand_value(case.value)?;
                            let destination = operand_value(case.destination)?;
                            writeln!(
                                out,
                                "    {} {}, label {}",
                                super::display_type(module, module.value_type(value)?)?,
                                spelling(context, value)?,
                                spelling(context, destination)?
                            )
                            .unwrap();
                        }
                        out.push_str("  ]");
                    }
                    (Opcode::IndirectBr, [address, targets @ ..]) => {
                        write!(
                            out,
                            "indirectbr {} {}, [",
                            super::display_type(module, module.value_type(*address)?)?,
                            spelling(context, *address)?
                        )
                        .unwrap();
                        for (index, &target) in targets.iter().enumerate() {
                            if index != 0 {
                                out.push_str(", ");
                            }
                            write!(out, "label {}", spelling(context, target)?).unwrap();
                        }
                        out.push(']');
                    }
                    (Opcode::Phi, _) => {
                        let incoming = instruction.phi_incomings().ok_or(IrError::InvalidPhi)?;
                        let result = instruction.result.ok_or(IrError::BrokenLink)?;
                        out.push_str("phi");
                        write_fast_math_flags(
                            &mut out,
                            instruction.fast_math_flags().ok_or(IrError::InvalidFlags)?,
                        );
                        write!(
                            out,
                            " {}",
                            super::display_type(module, module.value_type(result)?)?
                        )
                        .unwrap();
                        if incoming.len() != 0 {
                            out.push(' ');
                        }
                        for (index, input) in incoming.enumerate() {
                            if index != 0 {
                                out.push_str(", ");
                            }
                            write!(
                                out,
                                "[ {}, {} ]",
                                spelling(context, operand_value(input.value)?)?,
                                spelling(context, operand_value(input.predecessor)?)?
                            )
                            .unwrap();
                        }
                    }
                    (Opcode::ICmp, [left, right]) => {
                        let properties = instruction
                            .icmp_properties()
                            .ok_or(IrError::InvalidPredicate)?;
                        out.push_str("icmp ");
                        if properties.samesign {
                            out.push_str("samesign ");
                        }
                        write!(
                            out,
                            "{} {} {}, {}",
                            properties.predicate.as_str(),
                            super::display_type(module, module.value_type(*left)?)?,
                            spelling(context, *left)?,
                            spelling(context, *right)?
                        )
                        .unwrap();
                    }
                    (Opcode::FCmp, [left, right]) => {
                        let properties = instruction
                            .fcmp_properties()
                            .ok_or(IrError::InvalidPredicate)?;
                        out.push_str("fcmp");
                        write_fast_math_flags(&mut out, properties.flags);
                        write!(
                            out,
                            " {} {} {}, {}",
                            properties.predicate.as_str(),
                            super::display_type(module, module.value_type(*left)?)?,
                            spelling(context, *left)?,
                            spelling(context, *right)?
                        )
                        .unwrap();
                    }
                    (Opcode::FNeg, [value]) => {
                        let flags = instruction.fast_math_flags().ok_or(IrError::InvalidFlags)?;
                        out.push_str("fneg");
                        write_fast_math_flags(&mut out, flags);
                        write!(
                            out,
                            " {} {}",
                            super::display_type(module, module.value_type(*value)?)?,
                            spelling(context, *value)?
                        )
                        .unwrap();
                    }
                    (
                        Opcode::FAdd | Opcode::FSub | Opcode::FMul | Opcode::FDiv | Opcode::FRem,
                        [left, right],
                    ) => {
                        let flags = instruction.fast_math_flags().ok_or(IrError::InvalidFlags)?;
                        out.push_str(instruction.opcode.as_str());
                        write_fast_math_flags(&mut out, flags);
                        write!(
                            out,
                            " {} {}, {}",
                            super::display_type(module, module.value_type(*left)?)?,
                            spelling(context, *left)?,
                            spelling(context, *right)?
                        )
                        .unwrap();
                    }
                    (Opcode::Select, _) => {
                        let Some(InstructionOperands::Select {
                            condition,
                            true_value,
                            false_value,
                        }) = instruction.operand_roles()
                        else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        let condition = operand_value(condition)?;
                        let yes = operand_value(true_value)?;
                        let no = operand_value(false_value)?;
                        let flags = instruction.fast_math_flags().ok_or(IrError::InvalidFlags)?;
                        out.push_str("select");
                        write_fast_math_flags(&mut out, flags);
                        write!(
                            out,
                            " {} {}, {} {}, {} {}",
                            super::display_type(module, module.value_type(condition)?)?,
                            spelling(context, condition)?,
                            super::display_type(module, module.value_type(yes)?)?,
                            spelling(context, yes)?,
                            super::display_type(module, module.value_type(no)?)?,
                            spelling(context, no)?
                        )
                        .unwrap();
                    }
                    (Opcode::Freeze, [value]) => {
                        write!(
                            out,
                            "freeze {} {}",
                            super::display_type(module, module.value_type(*value)?)?,
                            spelling(context, *value)?
                        )
                        .unwrap();
                    }
                    (Opcode::ExtractValue, _) => {
                        let Some(InstructionOperands::ExtractValue { aggregate }) =
                            instruction.operand_roles()
                        else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        let aggregate = operand_value(aggregate)?;
                        write!(
                            out,
                            "extractvalue {} {}",
                            super::display_type(module, module.value_type(aggregate)?)?,
                            spelling(context, aggregate)?
                        )
                        .unwrap();
                        for index in instruction
                            .aggregate_indices()
                            .ok_or(IrError::InvalidAggregateIndex)?
                        {
                            write!(out, ", {index}").unwrap();
                        }
                    }
                    (Opcode::InsertValue, _) => {
                        let Some(InstructionOperands::InsertValue { aggregate, element }) =
                            instruction.operand_roles()
                        else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        let aggregate = operand_value(aggregate)?;
                        let member = operand_value(element)?;
                        write!(
                            out,
                            "insertvalue {} {}, {} {}",
                            super::display_type(module, module.value_type(aggregate)?)?,
                            spelling(context, aggregate)?,
                            super::display_type(module, module.value_type(member)?)?,
                            spelling(context, member)?
                        )
                        .unwrap();
                        for index in instruction
                            .aggregate_indices()
                            .ok_or(IrError::InvalidAggregateIndex)?
                        {
                            write!(out, ", {index}").unwrap();
                        }
                    }
                    (Opcode::ExtractElement, [vector, _])
                    | (Opcode::InsertElement, [vector, _, _])
                    | (Opcode::ShuffleVector, [vector, _, _]) => {
                        write!(
                            out,
                            "{} {} {}",
                            instruction.opcode.as_str(),
                            super::display_type(module, module.value_type(*vector)?)?,
                            spelling(context, *vector)?
                        )
                        .unwrap();
                        for &value in operands.iter().skip(1) {
                            write!(
                                out,
                                ", {} {}",
                                super::display_type(module, module.value_type(value)?)?,
                                spelling(context, value)?
                            )
                            .unwrap();
                        }
                    }
                    (
                        Opcode::Trunc
                        | Opcode::ZExt
                        | Opcode::SExt
                        | Opcode::FPTrunc
                        | Opcode::FPExt
                        | Opcode::FPToUI
                        | Opcode::FPToSI
                        | Opcode::UIToFP
                        | Opcode::SIToFP
                        | Opcode::IntToPtr
                        | Opcode::PtrToInt
                        | Opcode::PtrToAddr
                        | Opcode::BitCast
                        | Opcode::AddrSpaceCast,
                        [value],
                    ) => {
                        let result = instruction.result.ok_or(IrError::BrokenLink)?;
                        out.push_str(instruction.opcode.as_str());
                        let properties =
                            instruction.cast_properties().ok_or(IrError::InvalidFlags)?;
                        write_fast_math_flags(&mut out, properties.fast_math);
                        let flags = properties.flags;
                        if flags.nuw {
                            out.push_str(" nuw");
                        }
                        if flags.nsw {
                            out.push_str(" nsw");
                        }
                        if flags.nneg {
                            out.push_str(" nneg");
                        }
                        if flags.nonnull {
                            out.push_str(" nonnull");
                        }
                        write!(
                            out,
                            " {} {} to {}",
                            super::display_type(module, module.value_type(*value)?)?,
                            spelling(context, *value)?,
                            super::display_type(module, module.value_type(result)?)?
                        )
                        .unwrap();
                    }
                    (Opcode::GetElementPtr, [base, indices @ ..]) => {
                        let properties = instruction.gep_properties().ok_or(IrError::InvalidGep)?;
                        out.push_str("getelementptr ");
                        if properties.inbounds {
                            out.push_str("inbounds ");
                        } else if properties.nusw {
                            out.push_str("nusw ");
                        }
                        if properties.nuw {
                            out.push_str("nuw ");
                        }
                        write!(
                            out,
                            "{}, {} {}",
                            super::display_type_ref(module, properties.source_element_type)?,
                            super::display_type(module, module.value_type(*base)?)?,
                            spelling(context, *base)?
                        )
                        .unwrap();
                        for &value in indices {
                            out.push_str(", ");
                            write!(
                                out,
                                "{} {}",
                                super::display_type(module, module.value_type(value)?)?,
                                spelling(context, value)?
                            )
                            .unwrap();
                        }
                    }
                    (Opcode::Alloca, _) => {
                        let Some(InstructionOperands::Alloca { count }) =
                            instruction.operand_roles()
                        else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        let count = count.map(operand_value).transpose()?;
                        let properties = instruction
                            .alloca_properties()
                            .ok_or(IrError::InvalidAlloca)?;
                        out.push_str("alloca ");
                        if properties.inalloca {
                            out.push_str("inalloca ");
                        }
                        if properties.swifterror {
                            out.push_str("swifterror ");
                        }
                        write!(
                            out,
                            "{}",
                            super::display_type_ref(module, properties.allocated_type)?
                        )
                        .unwrap();
                        if let Some(count) = count
                            && !(*module.value_type(count)? == Type::Integer(32)
                                && matches!(module.value(count)?.constant(), Some(Constant::Integer(value)) if value.to_usize() == Some(1)))
                        {
                            write!(
                                out,
                                ", {} {}",
                                super::display_type(module, module.value_type(count)?)?,
                                spelling(context, count)?
                            )
                            .unwrap();
                        }
                        if let Some(align) = properties.alignment {
                            write!(out, ", align {align}").unwrap();
                        }
                        if properties.address_space != 0 {
                            write!(out, ", addrspace({})", properties.address_space).unwrap();
                        }
                    }
                    (Opcode::Load, _) => {
                        let Some(InstructionOperands::Load { address }) =
                            instruction.operand_roles()
                        else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        let pointer = operand_value(address)?;
                        let result = instruction.result.ok_or(IrError::BrokenLink)?;
                        let properties =
                            instruction.memory_properties().ok_or(IrError::BrokenLink)?;
                        out.push_str("load ");
                        if properties.atomic.is_some() {
                            out.push_str("atomic ");
                        }
                        if properties.volatile {
                            out.push_str("volatile ");
                        }
                        if properties.atomic.is_some_and(|atomic| atomic.elementwise) {
                            out.push_str("elementwise ");
                        }
                        write!(
                            out,
                            "{}, {} {}",
                            super::display_type(module, module.value_type(result)?)?,
                            super::display_type(module, module.value_type(pointer)?)?,
                            spelling(context, pointer)?
                        )
                        .unwrap();
                        if let Some(atomic) = properties.atomic {
                            write_atomic_tail(
                                &mut out,
                                module,
                                atomic.sync_scope,
                                &[atomic.ordering],
                            )?;
                        }
                        if let Some(align) = properties.alignment {
                            write!(out, ", align {align}").unwrap();
                        }
                    }
                    (Opcode::Store, _) => {
                        let Some(InstructionOperands::Store { value, address }) =
                            instruction.operand_roles()
                        else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        let value = operand_value(value)?;
                        let pointer = operand_value(address)?;
                        let properties =
                            instruction.memory_properties().ok_or(IrError::BrokenLink)?;
                        out.push_str("store ");
                        if properties.atomic.is_some() {
                            out.push_str("atomic ");
                        }
                        if properties.volatile {
                            out.push_str("volatile ");
                        }
                        if properties.atomic.is_some_and(|atomic| atomic.elementwise) {
                            out.push_str("elementwise ");
                        }
                        write!(
                            out,
                            "{} {}, {} {}",
                            super::display_type(module, module.value_type(value)?)?,
                            spelling(context, value)?,
                            super::display_type(module, module.value_type(pointer)?)?,
                            spelling(context, pointer)?
                        )
                        .unwrap();
                        if let Some(atomic) = properties.atomic {
                            write_atomic_tail(
                                &mut out,
                                module,
                                atomic.sync_scope,
                                &[atomic.ordering],
                            )?;
                        }
                        if let Some(align) = properties.alignment {
                            write!(out, ", align {align}").unwrap();
                        }
                    }
                    (Opcode::CatchSwitch, [parent, destinations @ ..]) => {
                        let properties = instruction
                            .catch_switch_properties()
                            .ok_or(IrError::InvalidException)?;
                        let handler_count = instruction
                            .catch_switch_handlers()
                            .ok_or(IrError::InvalidException)?
                            .len();
                        write!(out, "catchswitch within {} [", spelling(context, *parent)?)
                            .unwrap();
                        for (index, &target) in destinations[..handler_count].iter().enumerate() {
                            if index != 0 {
                                out.push_str(", ");
                            }
                            write!(out, "label {}", spelling(context, target)?).unwrap();
                        }
                        out.push_str("] unwind ");
                        if properties.unwind_to_caller {
                            out.push_str("to caller");
                        } else {
                            write!(
                                out,
                                "label {}",
                                spelling(context, destinations[handler_count])?
                            )
                            .unwrap();
                        }
                    }
                    (
                        opcode @ (Opcode::CatchPad | Opcode::CleanupPad),
                        [parent, arguments @ ..],
                    ) => {
                        write!(
                            out,
                            "{} within {} [",
                            opcode.as_str(),
                            spelling(context, *parent)?
                        )
                        .unwrap();
                        for (index, &argument) in arguments.iter().enumerate() {
                            if index != 0 {
                                out.push_str(", ");
                            }
                            write!(
                                out,
                                "{} {}",
                                super::display_type(module, module.value_type(argument)?)?,
                                spelling(context, argument)?
                            )
                            .unwrap();
                        }
                        out.push(']');
                    }
                    (Opcode::CatchRet, [pad, destination]) => {
                        write!(
                            out,
                            "catchret from {} to label {}",
                            spelling(context, *pad)?,
                            spelling(context, *destination)?
                        )
                        .unwrap();
                    }
                    (Opcode::CleanupRet, [pad, destination @ ..]) => {
                        write!(out, "cleanupret from {} unwind ", spelling(context, *pad)?)
                            .unwrap();
                        if let Some(&destination) = destination.first() {
                            write!(out, "label {}", spelling(context, destination)?).unwrap();
                        } else {
                            out.push_str("to caller");
                        }
                    }
                    (Opcode::Resume, [value]) => {
                        write!(
                            out,
                            "resume {} {}",
                            super::display_type(module, module.value_type(*value)?)?,
                            spelling(context, *value)?
                        )
                        .unwrap();
                    }
                    (Opcode::LandingPad, clauses) => {
                        let result = instruction.result.ok_or(IrError::InvalidException)?;
                        let properties = instruction
                            .landing_pad_properties()
                            .ok_or(IrError::InvalidException)?;
                        write!(
                            out,
                            "landingpad {}",
                            super::display_type(module, module.value_type(result)?)?
                        )
                        .unwrap();
                        if properties.cleanup {
                            out.push_str("\n          cleanup");
                        }
                        for (kind, &value) in properties.clauses.iter().zip(clauses) {
                            write!(
                                out,
                                "\n          {} {} {}",
                                kind.as_str(),
                                super::display_type(module, module.value_type(value)?)?,
                                spelling(context, value)?
                            )
                            .unwrap();
                        }
                    }
                    (Opcode::VAArg, [pointer]) => {
                        let result = instruction.result.ok_or(IrError::BrokenLink)?;
                        write!(
                            out,
                            "va_arg {} {}, {}",
                            super::display_type(module, module.value_type(*pointer)?)?,
                            spelling(context, *pointer)?,
                            super::display_type(module, module.value_type(result)?)?
                        )
                        .unwrap();
                    }
                    (Opcode::Fence, []) => {
                        let properties = instruction
                            .fence_properties()
                            .ok_or(IrError::InvalidAtomic)?;
                        out.push_str("fence");
                        write_atomic_tail(
                            &mut out,
                            module,
                            properties.sync_scope,
                            &[properties.ordering],
                        )?;
                    }
                    (Opcode::CmpXchg, _) => {
                        let Some(InstructionOperands::CmpXchg {
                            address,
                            expected,
                            replacement,
                        }) = instruction.operand_roles()
                        else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        let pointer = operand_value(address)?;
                        let old = operand_value(expected)?;
                        let new = operand_value(replacement)?;
                        let properties = instruction
                            .cmpxchg_properties()
                            .ok_or(IrError::InvalidAtomic)?;
                        out.push_str("cmpxchg ");
                        if properties.weak {
                            out.push_str("weak ");
                        }
                        if properties.volatile {
                            out.push_str("volatile ");
                        }
                        for (index, value) in [pointer, old, new].into_iter().enumerate() {
                            if index != 0 {
                                out.push_str(", ");
                            }
                            write!(
                                out,
                                "{} {}",
                                super::display_type(module, module.value_type(value)?)?,
                                spelling(context, value)?
                            )
                            .unwrap();
                        }
                        write_atomic_tail(
                            &mut out,
                            module,
                            properties.sync_scope,
                            &[properties.success, properties.failure],
                        )?;
                        if let Some(alignment) = properties.alignment {
                            write!(out, ", align {alignment}").unwrap();
                        }
                    }
                    (Opcode::AtomicRmw, _) => {
                        let Some(InstructionOperands::AtomicRmw { address, value }) =
                            instruction.operand_roles()
                        else {
                            return Err(IrError::InvalidOperandCount);
                        };
                        let pointer = operand_value(address)?;
                        let value = operand_value(value)?;
                        let properties = instruction
                            .atomic_rmw_properties()
                            .ok_or(IrError::InvalidAtomic)?;
                        out.push_str("atomicrmw ");
                        if properties.volatile {
                            out.push_str("volatile ");
                        }
                        if properties.atomic.elementwise {
                            out.push_str("elementwise ");
                        }
                        write!(
                            out,
                            "{} {} {}, {} {}",
                            properties.operation.as_str(),
                            super::display_type(module, module.value_type(pointer)?)?,
                            spelling(context, pointer)?,
                            super::display_type(module, module.value_type(value)?)?,
                            spelling(context, value)?
                        )
                        .unwrap();
                        write_atomic_tail(
                            &mut out,
                            module,
                            properties.atomic.sync_scope,
                            &[properties.atomic.ordering],
                        )?;
                        if let Some(alignment) = properties.alignment {
                            write!(out, ", align {alignment}").unwrap();
                        }
                    }
                    (
                        opcode @ (Opcode::Call | Opcode::Invoke | Opcode::CallBr),
                        [callee, arguments @ ..],
                    ) => {
                        let properties =
                            instruction.call_properties().ok_or(IrError::InvalidCall)?;
                        let arguments = arguments
                            .get(..properties.argument_types.len())
                            .ok_or(IrError::InvalidCall)?;
                        if properties.tail_kind != crate::llvm_ir::TailCallKind::None {
                            out.push_str(properties.tail_kind.as_str());
                            out.push(' ');
                        }
                        out.push_str(opcode.as_str());
                        write_fast_math_flags(&mut out, properties.fast_math);
                        if properties.calling_convention != CallingConvention::C {
                            write!(
                                out,
                                " {}",
                                super::format_calling_convention(properties.calling_convention)
                            )
                            .unwrap();
                        }
                        for attribute in &properties.return_attributes {
                            write!(out, " {}", print_attribute(module, attribute, false)?).unwrap();
                        }
                        if properties.address_space != program_address_space {
                            write!(out, " addrspace({})", properties.address_space).unwrap();
                        }
                        write!(
                            out,
                            " {} {}(",
                            super::display_type_ref(
                                module,
                                properties.function_type.unwrap_or(properties.return_type)
                            )?,
                            spelling(context, *callee)?
                        )
                        .unwrap();
                        for (index, &argument) in arguments.iter().enumerate() {
                            if index != 0 {
                                out.push_str(", ");
                            }
                            write!(
                                out,
                                "{}",
                                super::display_type(module, module.value_type(argument)?)?
                            )
                            .unwrap();
                            for attribute in &properties.argument_attributes[index] {
                                write!(out, " {}", print_attribute(module, attribute, false)?)
                                    .unwrap();
                            }
                            write!(out, " {}", spelling(context, argument)?).unwrap();
                        }
                        if properties.forward_varargs {
                            if !arguments.is_empty() {
                                out.push_str(", ");
                            }
                            out.push_str("...");
                        }
                        out.push(')');
                        for attribute in &properties.attributes {
                            write!(out, " {}", print_attribute(module, attribute, false)?).unwrap();
                        }
                        for &group in &properties.attribute_groups {
                            let group = module.attribute_group(group)?;
                            if !group.attributes.as_ref().is_some_and(Vec::is_empty) {
                                write!(out, " #{}", group.number).unwrap();
                            }
                        }
                        if !properties.operand_bundles.is_empty() {
                            out.push_str(" [ ");
                            for (index, bundle) in properties.operand_bundles.iter().enumerate() {
                                if index != 0 {
                                    out.push_str(", ");
                                }
                                write!(out, "{}(", format_llvm_bytes(&bundle.tag)).unwrap();
                                for (index, &slot) in instruction
                                    .bundle_inputs(index)
                                    .ok_or(IrError::InvalidCall)?
                                    .iter()
                                    .enumerate()
                                {
                                    if index != 0 {
                                        out.push_str(", ");
                                    }
                                    let value =
                                        module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
                                    write!(
                                        out,
                                        "{} {}",
                                        super::display_type(module, module.value_type(value)?)?,
                                        spelling(context, value)?
                                    )
                                    .unwrap();
                                }
                                out.push(')');
                            }
                            out.push_str(" ]");
                        }
                        if let Some(destinations) = instruction.call_destinations() {
                            let mut values = Vec::new();
                            for &slot in destinations {
                                values
                                    .push(module.operand(slot)?.value.ok_or(IrError::BrokenLink)?);
                            }
                            let normal = *values.first().ok_or(IrError::InvalidCall)?;
                            write!(out, "\n          to label {}", spelling(context, normal)?)
                                .unwrap();
                            if *opcode == Opcode::Invoke {
                                let unwind = *values.get(1).ok_or(IrError::InvalidCall)?;
                                write!(out, " unwind label {}", spelling(context, unwind)?)
                                    .unwrap();
                            } else {
                                out.push_str(" [");
                                for (index, &target) in values.iter().skip(1).enumerate() {
                                    if index != 0 {
                                        out.push_str(", ");
                                    }
                                    write!(out, "label {}", spelling(context, target)?).unwrap();
                                }
                                out.push(']');
                            }
                        }
                    }
                    (
                        opcode @ (Opcode::Add
                        | Opcode::Sub
                        | Opcode::Mul
                        | Opcode::UDiv
                        | Opcode::SDiv
                        | Opcode::URem
                        | Opcode::SRem
                        | Opcode::Shl
                        | Opcode::LShr
                        | Opcode::AShr
                        | Opcode::And
                        | Opcode::Or
                        | Opcode::Xor),
                        [left, right],
                    ) => {
                        let result = instruction.result.ok_or(IrError::BrokenLink)?;
                        out.push_str(opcode.as_str());
                        let flags = instruction.integer_flags().unwrap_or_default();
                        if flags.nuw {
                            out.push_str(" nuw");
                        }
                        if flags.nsw {
                            out.push_str(" nsw");
                        }
                        if flags.exact {
                            out.push_str(" exact");
                        }
                        if flags.disjoint {
                            out.push_str(" disjoint");
                        }
                        write!(
                            out,
                            " {} {}, {}",
                            super::display_type(module, module.value_type(result)?)?,
                            spelling(context, *left)?,
                            spelling(context, *right)?
                        )
                        .unwrap();
                    }
                    _ => return Err(IrError::UnsupportedOpcode),
                }
                for attachment in instruction.metadata() {
                    write!(
                        out,
                        ", !{} {}",
                        super::names::AttachmentName(module.metadata_kinds.name(attachment.kind)),
                        print_metadata_node(context, attachment.node, false)?
                    )
                    .unwrap();
                }
                out.push('\n');
            }
        }
        for &order in function.use_list_orders() {
            if let Some(text) = print_use_list_order(context, order)? {
                writeln!(out, "  {text}").unwrap();
            }
        }
        out.push_str("}\n");
    }
    for &id in &context.metadata.definitions {
        writeln!(
            out,
            "!{} = {}",
            context.metadata.numbers[&id],
            print_metadata_node(context, id, true)?
        )
        .unwrap();
    }
    Ok(out)
}

/// Spells types and values the way the module printer does, for text kept elsewhere (MIR
/// payloads), with block addresses numbered by position. Builds the module's naming and constant plan once.
pub struct ValuePrinter<'a> {
    context: ValuePrintContext<'a>,
}

/// What a [`ValuePrinter`] works out about its module (the names of its values, its metadata
/// slots and, once needed, its constants), kept without the module ([`ValuePrinter::into_state`]).
pub struct PrintState {
    names: HashMap<ValueId, ValueName>,
    metadata: metadata_slots::MetadataSlots,
    constants: std::cell::OnceCell<constant_plan::ConstantPlan>,
    use_lists: bool,
}

impl std::fmt::Debug for PrintState {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("PrintState")
    }
}

impl<'a> ValuePrinter<'a> {
    pub fn new(module: &'a Module) -> Result<Self, IrError> {
        let mut context = ValuePrintContext::new(module, true, true)?;
        context.use_lists = false;
        Ok(Self { context })
    }

    /// What the printer worked out, for [`Self::resume`].
    pub fn into_state(self) -> PrintState {
        self.context.into_state()
    }

    /// A printer of `module` from what one worked out before. Values the module gained since
    /// have no names and constants made since no place: the caller prints only what was there.
    pub fn resume(module: &'a Module, state: PrintState) -> Self {
        Self {
            context: ValuePrintContext::resume(module, state),
        }
    }

    /// The type as the module prints it, for example `i32` or `void (i1, ptr)`.
    pub fn type_text(
        &self,
        ty: &(impl crate::llvm_ir::TypeLike + ?Sized),
    ) -> Result<String, IrError> {
        let module = self.context.module;
        Ok(super::display_type(module, ty.get_in(module.types()))?.to_string())
    }

    /// How the value is written as an operand, without its type.
    pub fn spelling(&self, id: ValueId) -> Result<String, IrError> {
        spelling(&self.context, id)
    }

    /// The value with its type, as in `i32 5` or `ptr @g`.
    pub fn typed(&self, id: ValueId) -> Result<String, IrError> {
        let ty = self.context.module.value_type(id)?;
        Ok(format!("{} {}", self.type_text(ty)?, self.spelling(id)?))
    }
}

impl ValuePrinter<'_> {
    /// An attribute as written on a function or call, such as `nounwind` or
    /// `"target-cpu"="haswell"`.
    pub fn attribute_text(&self, attribute: &Attribute) -> Result<String, IrError> {
        print_attribute(self.context.module, attribute, false)
    }
}

/// Whether the initializer of a global among `items` contains a `blockaddress`.
fn has_block_address(module: &Module, items: &[ModuleItem]) -> Result<bool, IrError> {
    let mut pending: Vec<ValueId> = Vec::new();
    for item in items {
        match *item {
            ModuleItem::Global(id) => {
                if let Some(slot) = module.global(id)?.initializer {
                    pending.extend(module.operand(slot)?.value);
                }
            }
            ModuleItem::IndirectSymbol(id) => {
                pending.extend(module.operand(module.indirect_symbol(id)?.target)?.value)
            }
            _ => {}
        }
    }
    let mut seen = HashSet::default();
    while let Some(value) = pending.pop() {
        if !seen.insert(value) {
            continue;
        }
        if let Some(constant) = module.value(value)?.constant() {
            if matches!(constant, Constant::BlockAddress(_)) {
                return Ok(true);
            }
            for &slot in constant.operands() {
                pending.extend(module.operand(slot)?.value);
            }
        }
    }
    Ok(false)
}

/// The data a MIR file keeps for `roots`: those globals and everything their data refers to
/// (initializers, alias targets, a declaration's personality, prefix and prologue), printed
/// as a module of its own would hold it. Functions print as their symbols. Port of Python's
/// `data_closure` and `DataPrinter`.
pub fn print_data(module: &Module, roots: &[ValueId]) -> Result<String, IrError> {
    DataPrinter::default().print(module, roots)
}

/// Prints the data of a module in parts: each holds what its globals need that no earlier part
/// held, and the parts read back as one module. The first part has module asm, the identified
/// struct types and the module flags.
#[derive(Default)]
pub struct DataPrinter {
    printed: HashSet<ValueId>,
    comdats: HashSet<crate::llvm_ir::ComdatId>,
    groups: HashSet<crate::llvm_ir::AttributeGroupId>,
    started: bool,
    printed_nodes: HashSet<MetadataId>,
    /// The naming of the module, without and with function bodies, and the
    /// `Module::arena_lengths` it was made at.
    naming: [Option<([u64; 6], PrintState)>; 2],
}

impl DataPrinter {
    /// The next part, for the globals `roots` reach.
    pub fn print(&mut self, module: &Module, roots: &[ValueId]) -> Result<String, IrError> {
        self.print_with_debug(module, roots, &[])
    }

    /// The next part, with the debug metadata its globals, `metadata` (the functions' debug
    /// nodes) and `!llvm.dbg.cu` reach that no earlier part printed.
    pub fn print_with_debug(
        &mut self,
        module: &Module,
        roots: &[ValueId],
        metadata: &[MetadataId],
    ) -> Result<String, IrError> {
        let first = !self.started;
        self.started = true;
        self.part(module, roots, metadata, first)
    }

    fn part(
        &mut self,
        module: &Module,
        roots: &[ValueId],
        metadata: &[MetadataId],
        first: bool,
    ) -> Result<String, IrError> {
        let mut selected = data_closure(module, roots)?;
        with_metadata_globals(module, &mut selected, metadata, first)?;
        let global_of = |item: &ModuleItem| -> Option<ValueId> {
            match *item {
                ModuleItem::Function(id) => module.function(id).ok().map(|f| f.value),
                ModuleItem::Global(id) => module.global(id).ok().map(|g| g.value),
                ModuleItem::IndirectSymbol(id) => module.indirect_symbol(id).ok().map(|s| s.value),
                _ => None,
            }
        };
        let chosen: Vec<ModuleItem> = module
            .items()
            .iter()
            .copied()
            .filter(|item| {
                global_of(item).is_some_and(|v| selected.contains(&v) && !self.printed.contains(&v))
            })
            .collect();
        self.printed.extend(chosen.iter().filter_map(global_of));
        // Comdats and attribute groups the chosen globals use.
        let mut comdats = HashSet::default();
        let mut groups = HashSet::default();
        for item in &chosen {
            match *item {
                ModuleItem::Function(id) => {
                    let function = module.function(id)?;
                    comdats.extend(function.properties().comdat);
                    groups.extend(function.attribute_groups().iter().copied());
                }
                ModuleItem::Global(id) => {
                    let global = module.global(id)?;
                    comdats.extend(global.properties().comdat);
                    groups.extend(global.attribute_groups().iter().copied());
                }
                _ => {}
            }
        }
        let all = module.items();
        let mut ordered: Vec<ModuleItem> = Vec::new();
        if first {
            ordered.extend(
                all.iter()
                    .copied()
                    .filter(|i| matches!(i, ModuleItem::ModuleAsm(_))),
            );
            // Identified struct types; a named type of another kind is an alias, which LLVM
            // resolves where it is used and the data writes out resolved.
            ordered.extend(all.iter().copied().filter(|i| match i {
                ModuleItem::TypeDefinition(id) => module.named_type(*id).is_ok_and(|d| {
                    d.body.as_ref().is_none_or(|&body| {
                        matches!(module.ty(body), crate::llvm_ir::Type::Struct { .. })
                    })
                }),
                _ => false,
            }));
        }
        for item in all {
            if let ModuleItem::Comdat(index) = item
                && comdats.contains(index)
                && self.comdats.insert(*index)
            {
                ordered.push(*item);
            }
        }
        // The debug metadata's roots: the functions' nodes and the chosen globals' `!dbg`.
        let mut debug_roots: Vec<MetadataId> = metadata.to_vec();
        for item in &chosen {
            if let ModuleItem::Global(id) = *item {
                debug_roots.extend(
                    module
                        .global(id)?
                        .metadata()
                        .iter()
                        .filter(|a| a.kind == MD_DBG)
                        .map(|a| a.node),
                );
            }
        }
        ordered.extend(chosen);
        // By number: read back, the groups come in the order the data block refers to them.
        let mut first_use: Vec<crate::llvm_ir::AttributeGroupId> = Vec::new();
        for item in all {
            let used: &[crate::llvm_ir::AttributeGroupId] = match *item {
                ModuleItem::Function(id) => module.function(id)?.attribute_groups(),
                ModuleItem::Global(id) => module.global(id)?.attribute_groups(),
                _ => continue,
            };
            for group in used {
                if !first_use.contains(group) {
                    first_use.push(*group);
                }
            }
        }
        let mut numbers = Vec::with_capacity(first_use.len());
        for &group in &first_use {
            numbers.push(module.attribute_group(group)?.number);
        }
        let mut by_number: Vec<(u64, crate::llvm_ir::AttributeGroupId)> =
            numbers.into_iter().zip(first_use).collect();
        by_number.sort_by_key(|&(number, _)| number);
        for (_, group) in by_number {
            if groups.contains(&group)
                && !self.groups.contains(&group)
                && module
                    .attribute_group(group)?
                    .attributes
                    .as_ref()
                    .is_some_and(|a| !a.is_empty())
            {
                self.groups.insert(group);
                ordered.push(ModuleItem::AttributeGroup(group));
            }
        }
        // `!llvm.dbg.cu` and the debug nodes, then the module flags and identities, and the numbered nodes
        // they reach.
        for item in all.iter().filter(|_| first) {
            if let ModuleItem::NamedMetadata(index) = item {
                let named = module.named_metadata(*index)?;
                if named.name == "llvm.dbg.cu".into() {
                    ordered.push(*item);
                    debug_roots.extend(named.operands.iter().copied());
                }
            }
        }
        for node in reached_nodes(module, debug_roots)? {
            if self.printed_nodes.insert(node) {
                ordered.push(ModuleItem::Metadata(node));
            }
        }
        if !first {
            return self.print_items(module, ordered);
        }
        // The module flags and identities (Python `_MODULE_DATA_METADATA`), and the numbered
        // nodes they reach.
        let mut data_roots = Vec::new();
        for item in all.iter().filter(|_| first) {
            if let ModuleItem::NamedMetadata(index) = item {
                let named = module.named_metadata(*index)?;
                if named.name == "llvm.module.flags".into()
                    || named.name == "llvm.ident".into()
                    || named.name == "llvm.pseudo_probe_desc".into()
                {
                    ordered.push(*item);
                    data_roots.extend(named.operands.iter().copied());
                }
            }
        }
        for node in reached_nodes(module, data_roots)? {
            if self.printed_nodes.insert(node) {
                ordered.push(ModuleItem::Metadata(node));
            }
        }
        self.print_items(module, ordered)
    }

    /// `print_items` of a part, with the naming of the module kept from the part before
    /// while the module has gained nothing (`Module::arena_lengths`). Python's parts share the
    /// numbers of the unnamed globals the same way; names the module has are its objects'
    /// there. The stages between parts add declarations at most, which the lengths show;
    /// debug builds check the kept naming against a new one.
    fn print_items(&mut self, module: &Module, items: Vec<ModuleItem>) -> Result<String, IrError> {
        // The labels of blocks a `blockaddress` names are the one thing of a body data prints.
        let bodies = has_block_address(module, &items)?;
        let key = module.arena_lengths();
        let context = match self.naming[usize::from(bodies)].take() {
            Some((kept, state)) if kept == key => ValuePrintContext::resume(module, state),
            _ => ValuePrintContext::new(module, bodies, true)?,
        };
        #[cfg(debug_assertions)]
        {
            let fresh = ValuePrintContext::new(module, bodies, true)?;
            assert!(
                fresh.names == context.names && fresh.metadata == context.metadata,
                "the kept naming of the data is the module's"
            );
        }
        let text = print_items_in(&context, items, true);
        self.naming[usize::from(bodies)] = Some((key, context.into_state()));
        text
    }
}

/// The globals `roots` reach through their data (Python's `data_closure`): initializers, alias
/// targets, a declaration's personality, prefix and prologue.
fn data_closure(module: &Module, roots: &[ValueId]) -> Result<HashSet<ValueId>, IrError> {
    let mut selected: HashSet<ValueId> = HashSet::default();
    let mut worklist: Vec<ValueId> = roots.to_vec();
    while let Some(global) = worklist.pop() {
        if !selected.insert(global) {
            continue;
        }
        let mut constants: Vec<crate::llvm_ir::OperandId> = Vec::new();
        match module.value(global)?.kind {
            ValueKind::Function(id) => {
                let function = module.function(id)?;
                if function.declaration {
                    constants.extend(function.data().iter().map(|d| d.operand));
                }
            }
            ValueKind::Global(id) => constants.extend(module.global(id)?.initializer),
            ValueKind::IndirectSymbol(id) => constants.push(module.indirect_symbol(id)?.target),
            _ => {}
        }
        let mut seen_constants = HashSet::default();
        while let Some(operand) = constants.pop() {
            let Some(value) = module.operand(operand)?.value else {
                continue;
            };
            match module.value(value)? {
                v if matches!(
                    v.kind,
                    ValueKind::Function(_) | ValueKind::Global(_) | ValueKind::IndirectSymbol(_)
                ) =>
                {
                    worklist.push(value);
                }
                v if v.kind == ValueKind::Constant && seen_constants.insert(value) => {
                    if let Some(constant) = v.constant() {
                        constants.extend(constant.operands().iter().copied());
                    }
                }
                _ => {}
            }
        }
    }
    Ok(selected)
}

/// Adds to `selected` the globals that the debug metadata of a part names, such as a template
/// parameter's `ptr @x`, with what their data needs: the metadata is printed with them, and
/// reading it back needs them (Python's `_with_metadata_globals`).
fn with_metadata_globals(
    module: &Module,
    selected: &mut HashSet<ValueId>,
    metadata: &[MetadataId],
    first: bool,
) -> Result<(), IrError> {
    let mut roots: Vec<MetadataId> = metadata.to_vec();
    if first {
        // The first part also prints the module flags, whose `CG Profile` names functions.
        for item in module.items() {
            if let ModuleItem::NamedMetadata(index) = item {
                let named = module.named_metadata(*index)?;
                if named.name == "llvm.dbg.cu".into()
                    || named.name == "llvm.module.flags".into()
                    || named.name == "llvm.ident".into()
                    || named.name == "llvm.pseudo_probe_desc".into()
                {
                    roots.extend(named.operands.iter().copied());
                }
            }
        }
    }
    let mut attached: HashSet<ValueId> = HashSet::default();
    let mut seen: HashSet<MetadataId> = HashSet::default();
    loop {
        let fresh: Vec<ValueId> = selected.difference(&attached).copied().collect();
        for value in fresh {
            attached.insert(value);
            if let ValueKind::Global(id) = module.value(value)?.kind {
                roots.extend(
                    module
                        .global(id)?
                        .metadata()
                        .iter()
                        .filter(|a| a.kind == MD_DBG)
                        .map(|a| a.node),
                );
            }
        }
        let named = metadata_globals(module, std::mem::take(&mut roots), &mut seen)?;
        let added: Vec<ValueId> = data_closure(module, &named)?
            .into_iter()
            .filter(|v| !selected.contains(v))
            .collect();
        if added.is_empty() {
            return Ok(());
        }
        selected.extend(added);
    }
}

/// The globals that `roots` and the nodes they reach name as values, not looking into `seen`
/// again (Python's `_metadata_globals`).
fn metadata_globals(
    module: &Module,
    roots: Vec<MetadataId>,
    seen: &mut HashSet<MetadataId>,
) -> Result<Vec<ValueId>, IrError> {
    let mut found = Vec::new();
    let mut pending = roots;
    while let Some(node) = pending.pop() {
        if !seen.insert(node) {
            continue;
        }
        let Some(body) = &module.metadata_node(node)?.data else {
            continue;
        };
        for value in body.values() {
            match *value {
                MetadataValue::Node(inner) => pending.push(inner),
                MetadataValue::TypedValue { operand, .. } => {
                    // Through constant expressions, as a cast of a function.
                    let mut operands = vec![operand];
                    while let Some(operand) = operands.pop() {
                        let Some(value) = module.operand(operand)?.value else {
                            continue;
                        };
                        let data = module.value(value)?;
                        match data.kind {
                            ValueKind::Function(_)
                            | ValueKind::Global(_)
                            | ValueKind::IndirectSymbol(_) => found.push(value),
                            ValueKind::Constant => {
                                if let Some(constant) = data.constant() {
                                    operands.extend(constant.operands().iter().copied());
                                }
                            }
                            _ => {}
                        }
                    }
                }
                _ => {}
            }
        }
    }
    Ok(found)
}

/// The numbered nodes that `roots` reach, by number (Python's `_reached_nodes`).
fn reached_nodes(module: &Module, roots: Vec<MetadataId>) -> Result<Vec<MetadataId>, IrError> {
    let mut nodes: Vec<MetadataId> = Vec::new();
    let mut seen = HashSet::default();
    let mut pending = roots;
    while let Some(node) = pending.pop() {
        if !seen.insert(node) {
            continue;
        }
        let data = module.metadata_node(node)?;
        if data.number.is_some() {
            nodes.push(node);
        }
        if let Some(body) = &data.data {
            for value in body.values() {
                if let MetadataValue::Node(inner) = value {
                    pending.push(*inner);
                }
            }
        }
    }
    nodes.sort_by_key(|&n| {
        module
            .metadata_node(n)
            .ok()
            .and_then(|d| d.number)
            .unwrap_or(0)
    });
    Ok(nodes)
}
