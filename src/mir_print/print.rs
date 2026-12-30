use crate::bytes::{ByteString, Piece, join};
use crate::hash::HashMap;
use crate::ir::{BlockId, OperandId, OperationId, ValueId};
use crate::mir::*;
use crate::mir_parse::scan::{
    quote_block_name, quote_bytes, quote_name, quote_string, simple_name,
};
use crate::{bformat, bwrite};
use std::fmt::Write;

/// A type as MIR writes it: a stack slot's name in `contents(...)` keeps its bytes.
struct TypeText<'a>(&'a Type);

impl Piece for TypeText<'_> {
    fn put(&self, out: &mut ByteString) {
        match self.0 {
            Type::StackContents(name) => {
                bwrite!(out, "contents({})", format_stack_object_name(name))
            }
            ty => write!(out, "{ty}").unwrap(),
        }
    }
}

pub(super) fn format_data(value: &DataValue) -> ByteString {
    match value {
        DataValue::Null => "null".into(),
        DataValue::Bool(b) => b.to_string().into(),
        DataValue::Number(s) => s.as_str().into(),
        DataValue::String(s) => quote_string(s),
        DataValue::Symbol(s) => bformat!("@{}", format_name(s)),
        DataValue::TypedSymbol(ty, s) => bformat!("{} @{}", ty, format_name(s)),
        DataValue::Enum(s) => bformat!("${}", s),
        DataValue::Type(t) => t.to_string().into(),
        DataValue::Bytes(bytes) => quote_bytes(bytes).into(),
        DataValue::Constructor(name, fields) => {
            let fields: Vec<ByteString> = fields
                .iter()
                .map(|(k, v)| bformat!("{}={}", k, format_data(v)))
                .collect();
            bformat!("{}({})", name, join(&fields, ", "))
        }
        DataValue::List(items) => {
            let items: Vec<ByteString> = items.iter().map(format_data).collect();
            bformat!("[{}]", join(&items, ", "))
        }
        DataValue::Tuple(items) => {
            let items: Vec<ByteString> = items.iter().map(format_data).collect();
            bformat!("({})", join(&items, ", "))
        }
        DataValue::Object(items) => {
            let items: Vec<ByteString> = items
                .iter()
                .map(|(k, v)| bformat!("{}: {}", quote_name(k), format_data(v)))
                .collect();
            bformat!("{{{}}}", join(&items, ", "))
        }
    }
}
/// The dialects a function uses: (generic, x86). x86 is used by its operations, by operands
/// constrained to a fixed register and by values in a fixed or an assigned register (Python's
/// `function_dialects`).
fn function_dialects(context: &Context, function: &MIFunction) -> (bool, bool) {
    let in_register = |ty: &Type| match ty {
        Type::Fixed(..) | Type::Register(_) => true,
        Type::Class(class) => class.assigned.is_some(),
        _ => false,
    };
    let (mut generic, mut x86) = (false, false);
    for &b in function.blocks(context) {
        let block = context.block(b);
        x86 |= block
            .arguments()
            .iter()
            .any(|&a| in_register(&context.value(a).ty));
        for &o in block.operations() {
            let op = context.operation(o);
            if GenericOp::from_id(op.name).is_some() {
                generic = true;
            } else {
                x86 = true;
            }
            x86 |= op
                .results()
                .iter()
                .any(|&r| in_register(&context.value(r).ty));
            x86 |= context
                .properties::<OperationProperties>(o)
                .is_some_and(|p| {
                    p.operand_constraints
                        .iter()
                        .flatten()
                        .any(|t| matches!(t, Type::Register(_)))
                });
        }
    }
    (generic, x86)
}
/// A symbol, relocation and offset as the assembler would write them (Python's
/// `_constant_address_str`).
fn format_constant_address(address: &crate::x86::operands::ConstantAddress) -> ByteString {
    use crate::x86::operands::{AddressTarget, Relocation};
    let mut show_relocation = address.relocation != Relocation::Absolute;
    let mut result = match &address.target {
        AddressTarget::Symbol(name) => bformat!("@{}", format_name(name)),
        AddressTarget::FrameSlot(name) => {
            // The name already says this is a frame slot.
            show_relocation = address.relocation != Relocation::StackAddress;
            format_stack_object_name(name)
        }
        AddressTarget::JumpTable(table) => format!("jt({table})").into(),
        AddressTarget::None => ByteString::new(),
    };
    if show_relocation {
        write!(result, "@{}", address.relocation.name()).unwrap();
    }
    if result.is_empty() {
        write!(result, "{}", address.offset).unwrap();
    } else if address.offset != 0 {
        write!(result, " {:+}", address.offset).unwrap();
    }
    result
}
/// An addressing mode in AT&T layout; base and index are operand indices (`#1`).
fn format_address(address: &crate::x86::operands::AddressProps) -> ByteString {
    let mut result = address
        .address
        .as_ref()
        .map(format_constant_address)
        .unwrap_or_default();
    if let Some(segment) = address.segment {
        let constant = if result.is_empty() {
            "0".into()
        } else {
            result
        };
        result = bformat!("$x.segment.{}:{}", segment.name(), constant);
    }
    if address.base < 0 && address.index < 0 {
        return if result.is_empty() {
            "()".into()
        } else {
            result
        };
    }
    result.push('(');
    if address.base >= 0 {
        write!(result, "#{}", address.base).unwrap();
    }
    if address.index >= 0 {
        write!(result, ",#{}", address.index).unwrap();
        if address.scale > 0 {
            write!(result, ",{}", 1u32 << address.scale).unwrap();
        }
    }
    result.push(')');
    result
}
fn format_machine_value(value: &crate::x86::operands::PropValue) -> ByteString {
    use crate::x86::operands::PropValue;
    match value {
        PropValue::Int(n) => n.to_string().into(),
        PropValue::Address(address) => format_constant_address(address),
        PropValue::Mem(address) => format_address(address),
        PropValue::Cond(code) => match code.name() {
            Some(name) => format!("$x.{name}").into(),
            None => format!("$x.{:#x}", code.0).into(),
        },
        PropValue::Template(text) => quote_string(text),

        // Printed by name after the other fields (`attribute_texts`).
        PropValue::Probabilities(_) | PropValue::Profiled(_) | PropValue::Unpredictable(_) => {
            ByteString::new()
        }
        PropValue::TrapSlots(slots) => {
            let slots: Vec<ByteString> = slots
                .iter()
                .map(|(position, name)| {
                    bformat!("{}: {}", position, format_stack_object_name(name))
                })
                .collect();
            join(&slots, ", ")
        }
        PropValue::Asm(asm) => {
            let entries: Vec<_> = asm
                .entries
                .iter()
                .map(|e| match &e.address {
                    None => quote_string(e.text()),
                    Some(a)
                        if a.base >= 0
                            && a.index < 0
                            && a.address.is_none()
                            && a.segment.is_none() =>
                    {
                        quote_string(format!("m{}:{}", a.base, e.bits))
                    }
                    Some(a) => {
                        let frame = if e.index >= 0 {
                            format!(":{}", e.index)
                        } else {
                            String::new()
                        };
                        bformat!("\"m:{}{}\" {}", e.bits, frame, format_address(a))
                    }
                })
                .collect();
            let mut text = bformat!("({})", join(&entries, ", "));
            if !asm.ties.is_empty() {
                let ties: Vec<_> = asm
                    .ties
                    .iter()
                    .map(|(operand, result)| format!("{operand}: {result}"))
                    .collect();
                write!(text, ", ties=({})", ties.join(", ")).unwrap();
            }
            if asm.intel_dialect {
                text.push_str(", intel");
            }
            text
        }
        PropValue::Clobbers(units) => {
            let mut digits = String::new();
            for limb in units.0.iter().rev() {
                if digits.is_empty() {
                    if *limb != 0 {
                        write!(digits, "{limb:x}").unwrap();
                    }
                } else {
                    write!(digits, "{limb:016x}").unwrap();
                }
            }
            format!("0x{}", if digits.is_empty() { "0" } else { &digits }).into()
        }
    }
}
/// `value` with the key of the jump table it refers to replaced by the table's number, if it
/// refers to one that a block of `region` owns.
fn numbered_jump_table(
    context: &Context,
    region: Option<crate::ir::RegionId>,
    value: &crate::x86::operands::PropValue,
) -> Option<crate::x86::operands::PropValue> {
    use crate::x86::operands::{AddressTarget, PropValue};
    let constant = match value {
        PropValue::Mem(address) => address.address.as_ref(),
        PropValue::Address(constant) => Some(constant),
        _ => None,
    }?;
    let AddressTarget::JumpTable(key) = constant.target else {
        return None;
    };
    let number = crate::mir::jump_table_number(context, region?, key)?;
    let mut numbered = value.clone();
    match &mut numbered {
        PropValue::Mem(address) => {
            address.address.as_mut().unwrap().target = AddressTarget::JumpTable(number)
        }
        PropValue::Address(constant) => constant.target = AddressTarget::JumpTable(number),
        _ => unreachable!(),
    }
    Some(numbered)
}
/// The `[...]` entries of an operation, as Python's generic printer writes them.
fn attribute_texts(context: &Context, o: OperationId, p: &OperationProperties) -> Vec<ByteString> {
    use generic::{GenericProps, SPECIAL_CALLS};
    let op = context.operation(o);
    // `x86.cmpxchg_pair` has the properties of `cmpxchg`.
    let pair = crate::mir::x86_ops::X86Op::from_id(op.name)
        == Some(crate::mir::x86_ops::X86Op::CmpXchgPair);
    let Some(generic_op) = GenericOp::from_id(op.name).or(pair.then_some(GenericOp::AtomicCmpXchg))
    else {
        if crate::mir::x86_instructions::instruction_of(context, op.name).is_some() {
            use crate::x86::operands::PropValue;
            // A trap with nothing folded prints no entry.
            // A jump table is written with its number in block order, not its key.
            let region = op.block.map(|block| context.block(block).parent);
            let mut attrs: Vec<ByteString> = p
                .fields()
                .iter()
                .filter(|v| {
                    !matches!(
                        v,
                        PropValue::Probabilities(_)
                            | PropValue::Profiled(_)
                            | PropValue::Unpredictable(_)
                    ) && !matches!(v, PropValue::TrapSlots(slots) if slots.is_empty())
                })
                .map(|value| match numbered_jump_table(context, region, value) {
                    Some(numbered) => format_machine_value(&numbered),
                    None => format_machine_value(value),
                })
                .collect();
            // A conditional move's select hints, by name after the other fields, in the
            // spelling of successor probabilities.
            if let Some((Some(probabilities), profiled)) =
                crate::x86::operands::select_hints(p.fields())
            {
                attrs.push(probabilities_text(probabilities));
                if profiled {
                    attrs.push("profiled=true".into());
                }
            }
            if crate::x86::operands::unpredictable(p.fields()) {
                attrs.push("unpredictable=true".into());
            }
            if let Some(probe) = p.call_probe() {
                attrs.push(format!("pseudo_probe=\"{}\"", probe.text()).into());
            }
            return attrs;
        }
        // x86 preparation operations: no attributes, or keyed ones in key order.
        return match p.generic() {
            GenericProps::LlvmSource(source) => source
                .attributes
                .iter()
                .map(|(k, v)| bformat!("{}={}", k, format_data(v)))
                .collect(),
            _ => Vec::new(),
        };
    };
    let operand_type = |index: usize| {
        op.operands()
            .get(index)
            .and_then(|&operand| context.operand(operand).value)
            .map(|v| &context.value(v).ty)
    };
    let result_type = || op.results().first().map(|&v| &context.value(v).ty);
    let mut attrs = Vec::new();
    match p.generic() {
        GenericProps::IConst(c) => return vec![c.value.to_string().into()],
        GenericProps::FConst(c) => return vec![c.text.as_str().into()],
        GenericProps::LlvmSource(source) => {
            // The metadata a `g.metadata_as_value` wraps is not printed.
            if source.payload != DataValue::Null && generic_op != GenericOp::MetadataAsValue {
                attrs.push(format_data(&source.payload));
            }
            // Symbol attributes in the order of Python's DEFAULT_GLOBAL_ATTRIBUTES, then `tls`.
            const SYMBOL_ORDER: [&str; 6] = [
                "linkage",
                "visibility",
                "dll_storage_class",
                "dso_local",
                "unnamed_addr",
                "tls",
            ];
            let mut entries: Vec<_> = source.attributes.iter().collect();
            entries.sort_by_key(|(k, _)| {
                SYMBOL_ORDER
                    .iter()
                    .position(|o| o == &k.as_str())
                    .unwrap_or(SYMBOL_ORDER.len())
            });
            attrs.extend(
                entries
                    .iter()
                    .map(|(k, v)| bformat!("{}={}", k, format_data(v))),
            );
        }
        GenericProps::Arbitrary(arbitrary) => {
            return vec![match arbitrary.register_class {
                None => "state".into(),
                Some(class) => format!("x.{}", class.text_name()).into(),
            }];
        }
        generic => {
            let mut fields = generic.to_attributes();
            // The width only says something where the types do not: it prints as `bits`.
            let implied = if generic_op == GenericOp::Icmp {
                operand_type(0).and_then(Type::logical_bits)
            } else {
                result_type().and_then(Type::logical_bits)
            };
            fields.retain_mut(|(name, value)| match *name {
                "operation_bits" => {
                    *name = "bits";
                    !matches!(value, DataValue::Number(n) if n.parse::<u32>().ok() == implied)
                }
                "memory_bits" => {
                    let implied = match generic_op {
                        GenericOp::Load => result_type().and_then(Type::logical_bits),
                        GenericOp::Store => operand_type(0).and_then(Type::logical_bits),
                        _ => None,
                    };
                    !matches!(value, DataValue::Number(n) if n.parse::<u32>().ok() == implied)
                }
                "num_arguments" => {
                    // Every operand but the callee and the state is an argument.
                    let arguments = op
                        .operands()
                        .iter()
                        .filter_map(|&operand| context.operand(operand).value)
                        .filter(|&v| context.value(v).ty != Type::State)
                        .count() as i64
                        - i64::from(!SPECIAL_CALLS.contains(&generic_op));
                    generic.has_bundles()
                        || !matches!(value, DataValue::Number(n) if n.parse() == Ok(arguments))
                }
                _ => true,
            });
            fields.sort_by_key(|(name, _)| *name);
            if let GenericProps::Call(_)
            | GenericProps::BuiltinCall(_)
            | GenericProps::InlineAsmCall(_) = generic
            {
                fields.retain(|(name, value)| {
                    *name != "argument_attributes"
                        || matches!(value, DataValue::Tuple(items) if items.iter().any(|i| !matches!(i, DataValue::Tuple(t) if t.is_empty())))
                });
            }
            attrs.extend(
                fields
                    .iter()
                    .map(|(k, v)| bformat!("{}={}", k, format_data(v))),
            );
            if let GenericProps::Select(select) = generic
                && let Some(probabilities) = &select.probabilities
            {
                attrs.retain(|a| !a.starts_with("probabilities="));
                attrs.push(probabilities_text(probabilities));
            }
        }
    }
    attrs
}
/// `probabilities=(...)`: successor or select probabilities in hexadecimal.
fn probabilities_text<T: std::fmt::LowerHex>(probabilities: &[T]) -> ByteString {
    let texts: Vec<String> = probabilities.iter().map(|p| format!("0x{p:08x}")).collect();
    format!("probabilities=({})", texts.join(", ")).into()
}
/// The names of the values: unnamed definitions are numbered in the order a dump shows them
/// (`printed_operations`), independent of first use.
pub fn value_names(context: &Context, function: &MIFunction) -> HashMap<ValueId, String> {
    let printed = crate::mir::definition_order::printed_operations(context, function);
    value_names_in(context, function, &printed)
}
fn value_names_in(
    context: &Context,
    function: &MIFunction,
    printed: &HashMap<BlockId, Vec<OperationId>>,
) -> HashMap<ValueId, String> {
    let mut names = HashMap::default();
    let mut number = 0;
    for &b in function.blocks(context) {
        let block = context.block(b);
        for &v in block.arguments().iter().chain(
            printed[&b]
                .iter()
                .flat_map(|&o| context.operation(o).results()),
        ) {
            let name = match context.value_name(v) {
                Some((s, false)) => format!("%{}", format_name(s)),
                _ => {
                    let s = format!("%{number}");
                    number += 1;
                    s
                }
            };
            names.insert(v, name);
        }
    }
    names
}
fn operand_name(context: &Context, id: OperandId, names: &HashMap<ValueId, String>) -> String {
    match context.operand(id).value {
        Some(v) => names
            .get(&v)
            .cloned()
            .unwrap_or_else(|| "$INVALID_VALUE".into()),
        None => "$INVALID_VALUE".into(),
    }
}
/// A diagnostic function fragment; print_file adds mandatory target declarations and imports.
/// A type info as MIR writes it: `@symbol`, or `null` for a catch-all's.
pub fn type_info_text(name: Option<&[u8]>) -> String {
    name.map_or("null".to_string(), |name| format!("@{}", format_name(name)))
}

pub fn print_function(context: &Context, function: &MIFunction) -> ByteString {
    print_function_with_notes(context, function, &[])
}

/// The function with the notes of analyses as comment lines.
pub fn print_function_with_notes(
    context: &Context,
    function: &MIFunction,
    notes: &crate::mir::notes::NoteSet,
) -> ByteString {
    use crate::mir::notes::{NoteItem, write_notes};
    let printed = crate::mir::definition_order::printed_operations(context, function);
    let names = value_names_in(context, function, &printed);
    let mut out = ByteString::new();
    write!(out, "func @{}", format_name(&function.name)).unwrap();
    for p in &function.properties {
        write!(out, " {}", p.keyword()).unwrap();
    }
    out.push_str(" {\n");
    if let Some(prefix) = &function.section_prefix {
        writeln!(out, "  section_prefix {}", format_string(prefix)).unwrap();
    }
    if let Some(counts) = function.profile_counts {
        writeln!(out, "  profile entry={} cold={}", counts.entry, counts.cold).unwrap();
    }
    if let Some(attributes) = &function.attributes {
        writeln!(out, "  attributes {attributes}").unwrap();
    }
    if let Some(personality) = &function.personality {
        writeln!(out, "  personality {personality}").unwrap();
    }
    if let Some(type_infos) = &function.type_infos {
        let infos: Vec<_> = type_infos
            .iter()
            .map(|info| type_info_text(info.as_deref()))
            .collect();
        writeln!(out, "  type_infos [{}]", infos.join(", ")).unwrap();
    }
    if let Some(debug) = &function.debug
        && let Some(number) = debug.subprogram.number
    {
        write!(out, "  debug !{number}").unwrap();
        for (name, nodes) in [
            ("variables", &debug.variables),
            ("inlined", &debug.inlined),
            ("called", &debug.called),
        ] {
            let numbers: Vec<String> = nodes
                .iter()
                .filter_map(|node| node.number.map(|n| format!("!{n}")))
                .collect();
            if !numbers.is_empty() {
                write!(out, " {name} [{}]", numbers.join(", ")).unwrap();
            }
        }
        out.push('\n');
    }
    if !function.block_addresses.is_empty() {
        let labels: Vec<_> = function.block_addresses.iter().map(quote_string).collect();
        bwrite!(&mut out, "  block_addresses [{}]\n", join(&labels, ", "));
    }
    if let Some(pool) = &function.constant_pool {
        out.push_str("  constant_pool {\n");
        for line in pool.lines() {
            writeln!(out, "    {}", canonical_pool_line(line.trim_start())).unwrap();
        }
        out.push_str("  }\n");
    }
    if !function.context_data.is_empty() {
        bwrite!(
            &mut out,
            "  context {}\n",
            format_data(&DataValue::Object(function.context_data.clone()))
        );
    }
    for &b in function.blocks(context) {
        let block = context.block(b);
        bwrite!(&mut out, "  ^{}", quote_block_name(&block.label));
        if !block.arguments().is_empty() {
            let args: Vec<ByteString> = block
                .arguments()
                .iter()
                .map(|&v| bformat!("{}:{}", names[&v], TypeText(&context.value(v).ty)))
                .collect();
            bwrite!(&mut out, "({})", join(&args, ", "));
        }
        let p = &block.properties;
        if p.alignment != 1 {
            write!(out, " align={}", p.alignment).unwrap();
        }
        if p.line_run != 0 {
            write!(out, " line_run={}", p.line_run).unwrap();
        }
        if p.landing_pad {
            out.push_str(" landing_pad");
            if let Some(actions) = &p.landing_pad_actions {
                write!(out, "({actions})").unwrap();
            }
        }
        if p.no_edge_hoist {
            out.push_str(" no_edge_hoist");
        }
        if p.abnormal_entry {
            out.push_str(" abnormal_entry");
        }
        if let Some(label) = &p.block_address {
            bwrite!(&mut out, " block_address={}", quote_string(label));
        }
        if let Some(weight) = p.irr_loop_weight {
            write!(out, " irr_loop_weight={weight}").unwrap();
        }
        if !p.pseudo_probes.0.is_empty() {
            let texts = p
                .pseudo_probes
                .0
                .iter()
                .map(|probe| format!("\"{}\"", probe.text()))
                .collect::<Vec<_>>();
            write!(out, " pseudo_probes=({})", texts.join(", ")).unwrap();
        }
        out.push_str(":\n");
        write_notes(&mut out, notes, NoteItem::Block(b));
        for &o in &printed[&b] {
            let op = context.operation(o);
            out.push_str("    ");
            if !op.results().is_empty() {
                let results: Vec<ByteString> = op
                    .results()
                    .iter()
                    .map(|&v| bformat!("{}:{}", names[&v], TypeText(&context.value(v).ty)))
                    .collect();
                bwrite!(&mut out, "{} = ", join(&results, ", "));
            }
            let name = context.op_name(op.name);
            let alias = if name.namespace.as_deref() == Some(crate::mir::x86_ops::NAMESPACE) {
                "x"
            } else {
                "g"
            };
            write!(out, "{alias}.{}", name.name).unwrap();
            let p = context
                .properties::<OperationProperties>(o)
                .expect("MIR operation properties");
            let mut attrs = attribute_texts(context, o, p);
            // The block's probabilities print with its terminator.
            let block_properties = op
                .block
                .filter(|_| context.has_trait(o, &crate::ir::Trait::Terminator))
                .map(|block| &context.block(block).properties);
            if let Some(block_properties) = block_properties
                && let Some(probabilities) = &block_properties.successor_probabilities
            {
                attrs.push(probabilities_text(probabilities));
                if block_properties.profiled_probabilities {
                    attrs.push("profiled=true".into());
                }
            }
            if !attrs.is_empty() {
                bwrite!(&mut out, " [{}]", join(&attrs, ", "));
            }
            for (i, &operand) in op.operands().iter().enumerate() {
                write!(
                    out,
                    "{}{}",
                    if i == 0 { " " } else { ", " },
                    operand_name(context, operand, &names)
                )
                .unwrap();
                if let Some(Some(ty)) = p.operand_constraints.get(i) {
                    bwrite!(&mut out, ":{}", TypeText(ty));
                }
            }
            out.push('\n');
            write_notes(&mut out, notes, NoteItem::Operation(o));
        }
        for &e in block.outgoing() {
            let edge = context.edge(e);
            bwrite!(
                &mut out,
                "    > ^{}",
                quote_block_name(&context.block(edge.dest).label)
            );
            for (i, &operand) in edge.operands().iter().enumerate() {
                write!(
                    out,
                    "{}{}",
                    if i == 0 { " " } else { ", " },
                    operand_name(context, operand, &names)
                )
                .unwrap();
            }
            out.push('\n');
        }
    }
    if !function.stack_objects.is_empty() || function.frame_size != 0 {
        out.push_str("  frame {\n");
        for slot in &function.stack_objects {
            bwrite!(
                &mut out,
                "    {}: size={}, align={}",
                format_stack_object_name(&slot.name),
                slot.size_bytes,
                slot.alignment
            );
            if slot.does_not_escape {
                out.push_str(", does_not_escape=true");
            }
            if slot.lifetime_scoped {
                out.push_str(", lifetime_scoped=true");
            }
            match slot.model {
                StackModel::Opaque => {}
                StackModel::DirectAccesses => out.push_str(", model=direct"),
                StackModel::ContentsSSA => out.push_str(", model=ssa"),
            }
            if let Some(n) = slot.incoming_offset {
                write!(out, ", incoming={n}").unwrap();
            }
            if let Some(n) = slot.outgoing_offset {
                write!(out, ", outgoing={n}").unwrap();
            }
            if let Some(n) = slot.offset {
                write!(out, ", offset={n}").unwrap();
            }
            if let Some(register) = slot.pushed {
                write!(out, ", pushed=$x.{}", register.text_name()).unwrap();
            }
            if slot.pushed_store {
                out.push_str(", pushed_store=true");
            }
            if slot.protected_array != 0 {
                write!(out, ", protected_array={}", slot.protected_array).unwrap();
            }
            if slot.protector {
                out.push_str(", protector=true");
            }
            out.push('\n');
        }
        if function.frame_size != 0 {
            writeln!(out, "    size={}", function.frame_size).unwrap();
        }
        out.push_str("  }\n");
    }
    let tables: Vec<_> = function
        .blocks(context)
        .iter()
        .filter_map(|&b| {
            context
                .block(b)
                .properties
                .jump_table
                .as_ref()
                .map(|t| (b, t))
        })
        .collect();
    if !tables.is_empty() {
        out.push_str("  jump_tables {\n");
        for (index, (block, table)) in tables.iter().enumerate() {
            bwrite!(
                &mut out,
                "    {}: ^{}",
                index,
                quote_block_name(&context.block(*block).label)
            );
            for slot in &table.entries {
                write!(out, ", {slot}").unwrap();
            }
            out.push('\n');
        }
        out.push_str("  }\n");
    }
    out.push_str("}\n");
    out
}
/// The module's `addrsig [...]` line, if it has a snapshot (Python `print_addrsig`).
pub fn addrsig_line(module: &Module) -> ByteString {
    let mut out = ByteString::new();
    if let Some(names) = &module.addrsig {
        let symbols: Vec<String> = names.iter().map(|name| format_string(name)).collect();
        writeln!(out, "addrsig [{}]", symbols.join(", ")).unwrap();
    }
    out
}

pub fn print_file(module: &Module) -> ByteString {
    let mut out = bformat!(
        "target triple = {}\ntarget datalayout = {}\n",
        quote_string(&module.target.triple),
        quote_string(&module.target.data_layout)
    );
    out.push_bytes(&addrsig_line(module));
    if let Some(data) = &module.data {
        let text = data_text(module, data);
        if !text.is_empty() {
            out.push_str("data {\n");
            out.push_str(&text);
            out.push_str("}\n");
        }
    } else if !module.data_blocks.is_empty() {
        out.push_str("data {\n");
        let functions: ByteString = module
            .functions
            .iter()
            .zip(&module.contexts)
            .map(|(f, context)| print_function(context, f))
            .collect();
        // The search for the names the functions mention takes text; a name that is no UTF-8
        // is in its escaped spelling, which no declaration of the data blocks matches.
        let functions = functions.to_text();
        for block in &module.data_blocks {
            out.push_str(&prune_declarations(&block.text, &functions));
        }
        out.push_str("}\n");
    }
    let dialects: Vec<_> = module
        .functions
        .iter()
        .zip(&module.contexts)
        .map(|(f, context)| function_dialects(context, f))
        .collect();
    if dialects.iter().any(|d| d.0) {
        out.push_str("g = import generic\n");
    }
    if dialects.iter().any(|d| d.1) {
        out.push_str("x = import x86\n");
    }
    for (f, context) in module.functions.iter().zip(&module.contexts) {
        out.push_bytes(&print_function(context, f));
    }
    out
}

/// Interim stand-in for Python's data closure: keeps only definitions (`declare`, globals,
/// aliases, comdats, attribute groups) reachable from the MIR functions through other kept lines.
fn prune_declarations(text: &str, functions: &str) -> String {
    // An intrinsic call names its callee by `callee_name="..."`, which refers to the symbol.
    let mut named = functions.to_string();
    for part in functions.split("callee_name=\"").skip(1) {
        if let Some(end) = part.find('"') {
            named.push_str(&format!(" @{} ", &part[..end]));
        }
    }
    let functions = named.as_str();
    let name_char = |c: char| c.is_alphanumeric() || "._$-".contains(c);
    let mentions = |haystack: &str, sigil: char, name: &str| {
        let needle = format!("{sigil}{name}");
        haystack.match_indices(&needle).any(|(i, _)| {
            needle.ends_with('"') || !haystack[i + needle.len()..].starts_with(name_char)
        })
    };
    let lines: Vec<&str> = text.split_inclusive('\n').collect();
    // (sigil, name) each definition line defines; None for lines that are always kept.
    let defines: Vec<Option<(char, String)>> = lines
        .iter()
        .map(|line| {
            let (sigil, rest) = if let Some(rest) = line.strip_prefix("declare ") {
                ('@', &rest[rest.find('@')? + 1..])
            } else if let Some(rest) = line.strip_prefix("attributes #") {
                ('#', rest)
            } else if let Some(rest) = line.strip_prefix(['@', '$']) {
                (line.chars().next()?, rest)
            } else {
                return None;
            };
            let name: String = if let Some(quoted) = rest.strip_prefix('"') {
                format!("\"{}\"", &quoted[..quoted.find('"')?])
            } else {
                rest.chars().take_while(|&c| name_char(c)).collect()
            };
            (!name.is_empty()).then_some((sigil, name))
        })
        .collect();
    let mut keep: Vec<bool> = defines.iter().map(Option::is_none).collect();
    loop {
        let mut changed = false;
        for (i, define) in defines.iter().enumerate() {
            let Some((sigil, name)) = define else {
                continue;
            };
            if keep[i] {
                continue;
            }
            let used = mentions(functions, *sigil, name)
                // A trailing bare `comdat` names the comdat of the same name.
                || (*sigil == '$'
                    && lines.iter().enumerate().any(|(j, line)| {
                        keep[j]
                            && (line.trim_end().ends_with(" comdat") || line.contains(", comdat"))
                            && defines[j].as_ref().is_some_and(|d| d.0 == '@' && d.1 == *name)
                    }))
                || lines.iter().enumerate().any(|(j, line)| {
                    j != i && keep[j] && mentions(line, *sigil, name)
                });
            if used {
                keep[i] = true;
                changed = true;
            }
        }
        if !changed {
            break;
        }
    }
    lines
        .iter()
        .zip(&keep)
        .filter_map(|(line, &k)| k.then_some(*line))
        .collect()
}

/// The `@name`s in a piece of LLVM text.
fn symbols_in(text: &str) -> Vec<String> {
    let bytes = text.as_bytes();
    let mut names = Vec::new();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] != b'@' {
            i += 1;
            continue;
        }
        i += 1;
        if bytes.get(i) == Some(&b'"') {
            let start = i + 1;
            i = start;
            while i < bytes.len() && bytes[i] != b'"' {
                i += 1;
            }
            names.push(text[start..i.min(text.len())].to_string());
            i += 1;
        } else {
            let start = i;
            while i < bytes.len()
                && (bytes[i].is_ascii_alphanumeric() || b"_.$-".contains(&bytes[i]))
            {
                i += 1;
            }
            if i > start {
                names.push(text[start..i].to_string());
            }
        }
    }
    names
}

/// The globals of the module's data one function refers to: its own declaration, the globals
/// operations name, and the globals in constants and personalities. (The intrinsic a builtin
/// call calls is not a reference.)
pub fn function_roots(
    context: &crate::mir::Context,
    function: &MIFunction,
    data: &crate::llvm_ir::Module,
) -> Vec<crate::llvm_ir::ValueId> {
    function_references(context, function, data, true)
}

/// The globals of the module's data that one function refers to, with its own declaration
/// only where `own` asks for it or the function refers to itself (Python
/// `_function_references` without).
pub fn function_references(
    context: &crate::mir::Context,
    function: &MIFunction,
    data: &crate::llvm_ir::Module,
    own: bool,
) -> Vec<crate::llvm_ir::ValueId> {
    let mut roots = Vec::new();
    let mut seen = crate::hash::HashSet::default();
    let mut add = |name: &[u8], roots: &mut Vec<crate::llvm_ir::ValueId>| {
        let Some(value) = data.named_global(name) else {
            return;
        };
        if seen.insert(value) {
            roots.push(value);
        }
    };
    if own {
        add(&function.name, &mut roots);
    }
    if let Some(personality) = &function.personality {
        for name in symbols_in(personality) {
            add(name.as_bytes(), &mut roots);
        }
    }
    for info in function.type_infos.iter().flatten().flatten() {
        add(info, &mut roots);
    }
    for &block in function.blocks(context) {
        if let Some(actions) = &context.block(block).properties.landing_pad_actions {
            for name in symbols_in(actions) {
                add(name.as_bytes(), &mut roots);
            }
        }
        for &op in context.block(block).operations() {
            let Some(properties) = context.properties::<OperationProperties>(op) else {
                continue;
            };
            // A machine instruction names its symbols in its properties.
            for value in properties.fields() {
                use crate::x86::operands::{AddressTarget, PropValue};
                let constant = match value {
                    PropValue::Mem(address) => address.address.as_ref(),
                    PropValue::Address(constant) => Some(constant),
                    _ => None,
                };
                if let Some(constant) = constant
                    && let AddressTarget::Symbol(name) = &constant.target
                {
                    add(name, &mut roots);
                }
                // An inline assembly template names the symbols of its symbolic immediates.
                if let PropValue::Asm(asm) = value {
                    for entry in &asm.entries {
                        if let Some(a) = &entry.address
                            && let Some(c) = &a.address
                            && let AddressTarget::Symbol(name) = &c.target
                        {
                            add(name, &mut roots);
                        }
                        if let Some(symbol) = &entry.symbol {
                            add(symbol.as_bytes(), &mut roots);
                        }
                    }
                }
            }
            if let GenericProps::LlvmSource(source) = properties.generic() {
                if let DataValue::Symbol(name) | DataValue::TypedSymbol(_, name) = &source.payload {
                    add(name, &mut roots);
                }
                let x86 = crate::mir::x86_ops::X86Op::from_id(context.operation(op).name).is_some();
                for (key, value) in &source.attributes {
                    if let DataValue::String(text) = value {
                        // An x86 TLS operation names its variable.
                        if x86 && key == "symbol" {
                            add(text, &mut roots);
                        }
                        for name in symbols_in(&text.to_text()) {
                            add(name.as_bytes(), &mut roots);
                        }
                    }
                }
            }
        }
    }
    roots
}

/// The part of the module's data all its functions refer to.
fn data_text(module: &Module, data: &crate::llvm_ir::Module) -> String {
    let mut roots = Vec::new();
    let mut nodes = Vec::new();
    for (context, function) in module.contexts.iter().zip(&module.functions) {
        roots.extend(function_roots(context, function, data));
        nodes.extend(debug_nodes(function));
    }
    roots.extend(addrsig_roots(module, data));
    roots.extend(module_asm_roots(data));
    crate::llvm_print::DataPrinter::default()
        .print_with_debug(data, &roots, &nodes)
        .unwrap_or_default()
}

/// The symbols of the module's address-significance snapshot, which the first data block holds
/// (Python `data_block`).
fn addrsig_roots(module: &Module, data: &crate::llvm_ir::Module) -> Vec<crate::llvm_ir::ValueId> {
    module
        .addrsig
        .iter()
        .flatten()
        .filter_map(|name| data.named_global(name))
        .collect()
}

/// What the first data block holds beyond what the functions need: with module asm, all of the
/// module's globals, since the assembler text can name any of its symbols (Python `data_block`).
fn module_asm_roots(data: &crate::llvm_ir::Module) -> Vec<crate::llvm_ir::ValueId> {
    if data.module_asm().is_empty() {
        return Vec::new();
    }
    crate::asm_emit::data::global_values(data)
}

/// The metadata nodes of a function's debug entry: its subprogram, variables, inlined and
/// called subprograms.
fn debug_nodes(function: &MIFunction) -> Vec<crate::llvm_ir::MetadataId> {
    function
        .debug
        .iter()
        .flat_map(|debug| debug.nodes().filter_map(|node| node.id))
        .collect()
}

/// Writes a MIR file function by function, as the driver does as each function is done: the
/// first data block holds what the functions to come need, as far as that is known up front
/// (`extra`); a function that needs more gets it in a block of its own before it. A dialect is
/// imported where one first needs it.
pub struct FilePrinter {
    data: crate::llvm_print::DataPrinter,
    extra: Vec<crate::llvm_ir::ValueId>,
    started: bool,
    imported: bool,
    x86_imported: bool,
}

impl FilePrinter {
    /// The target lines, and the printer for the functions.
    pub fn new(module: &Module, extra: Vec<crate::llvm_ir::ValueId>) -> (Self, ByteString) {
        let mut header = bformat!(
            "target triple = {}\ntarget datalayout = {}\n",
            quote_string(&module.target.triple),
            quote_string(&module.target.data_layout)
        );
        header.push_bytes(&addrsig_line(module));
        (
            Self {
                data: Default::default(),
                extra,
                started: false,
                imported: false,
                x86_imported: false,
            },
            header,
        )
    }

    /// The text for one function of the module: its data block if it needs one, the import of
    /// the dialect, and the function.
    pub fn function(&mut self, module: &Module, index: usize) -> ByteString {
        self.function_with_notes(module, index, &[])
    }

    /// The same, with the notes of analyses as comment lines.
    pub fn function_with_notes(
        &mut self,
        module: &Module,
        index: usize,
        notes: &crate::mir::notes::NoteSet,
    ) -> ByteString {
        let function = &module.functions[index];
        let mut out = ByteString::new();
        if let Some(data) = &module.data {
            let mut roots = function_roots(&module.contexts[index], function, data);
            if !self.started {
                roots.extend(self.extra.iter().copied());
                roots.extend(addrsig_roots(module, data));
                roots.extend(module_asm_roots(data));
            }
            self.started = true;
            let text = self
                .data
                .print_with_debug(data, &roots, &debug_nodes(function))
                .unwrap_or_default();
            if !text.is_empty() {
                out.push_str("data {\n");
                out.push_str(&text);
                out.push_str("}\n");
            }
        }
        let (generic, x86) = function_dialects(&module.contexts[index], function);
        if generic && !self.imported {
            out.push_str("g = import generic\n");
            self.imported = true;
        }
        if !self.x86_imported && x86 {
            out.push_str("x = import x86\n");
            self.x86_imported = true;
        }
        out.push_bytes(&print_function_with_notes(
            &module.contexts[index],
            function,
            notes,
        ));
        out
    }
}

/// A constant pool line with its scalar floating literal in LLVM's canonical spelling, as the
/// reader prints a parsed constant.
fn canonical_pool_line(line: &str) -> String {
    use crate::llvm_text::floating::{format_floating_bits, parse_value_literal};
    for (keyword, ty) in [
        (" constant float ", crate::llvm_ir::Type::Float),
        (" constant double ", crate::llvm_ir::Type::Double),
    ] {
        if let Some(at) = line.find(keyword) {
            let start = at + keyword.len();
            let end = line[start..]
                .find([',', ' '])
                .map_or(line.len(), |n| start + n);
            let canonical = parse_value_literal(&ty, &line[start..end])
                .and_then(|bits| format_floating_bits(&ty, bits));
            if let Some(canonical) = canonical {
                return format!("{}{}{}", &line[..start], canonical, &line[end..]);
            }
        }
    }
    line.to_string()
}

/// `data` between quotes, with everything but plain characters escaped (Python's
/// `ir/print.format_string`).
/// A frame slot's name in the MIR slot grammar: bare where it is an identifier, quoted
/// otherwise, and with every byte outside ASCII escaped (Python's `format_stack_object_name`).
pub(crate) fn format_stack_object_name(name: &[u8]) -> ByteString {
    if name.is_ascii() {
        quote_name(name)
    } else {
        format_string(name).into()
    }
}

pub fn format_string(data: &[u8]) -> String {
    let mut out = String::from("\"");
    for &b in data {
        if b == b'"' || b == b'\\' || !(32..127).contains(&b) {
            out.push_str(&format!("\\{b:02X}"));
        } else {
            out.push(b as char);
        }
    }
    out.push('"');
    out
}

/// A global, local, comdat or metadata name, quoted if it has to be (Python's
/// `ir/print.format_name`).
pub fn format_name(name: impl AsRef<[u8]>) -> String {
    let name = name.as_ref();
    if simple_name(name) {
        // A simple name is ASCII.
        return name.iter().map(|&b| b as char).collect();
    }
    format_string(name)
}
