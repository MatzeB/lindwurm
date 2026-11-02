use super::scan::{quote_block_name, quote_name, quote_string, quote_symbol};
use super::*;
use std::collections::HashMap;
use std::fmt::Write;

pub(super) fn format_data(value: &DataValue) -> String {
    match value {
        DataValue::Null => "null".into(),
        DataValue::Bool(b) => b.to_string(),
        DataValue::Number(s) => s.clone(),
        DataValue::String(s) => quote_string(s),
        DataValue::Symbol(s) => format!("@{}", quote_symbol(s)),
        DataValue::TypedSymbol(ty, s) => format!("{ty} @{}", quote_symbol(s)),
        DataValue::Enum(s) => format!("${s}"),
        DataValue::Type(t) => t.to_string(),
        DataValue::Bytes(bytes) => {
            let hex: String = bytes.iter().map(|b| format!("{b:02x}")).collect();
            format!("bytes({})", quote_string(&hex))
        }
        DataValue::Constructor(name, fields) => format!(
            "{name}({})",
            fields
                .iter()
                .map(|(k, v)| format!("{k}={}", format_data(v)))
                .collect::<Vec<_>>()
                .join(", ")
        ),
        DataValue::List(items) => format!(
            "[{}]",
            items.iter().map(format_data).collect::<Vec<_>>().join(", ")
        ),
        DataValue::Tuple(items) => format!(
            "({})",
            items.iter().map(format_data).collect::<Vec<_>>().join(", ")
        ),
        DataValue::Object(items) => format!(
            "{{{}}}",
            items
                .iter()
                .map(|(k, v)| format!("{}: {}", quote_name(k), format_data(v)))
                .collect::<Vec<_>>()
                .join(", ")
        ),
    }
}
/// Whether the function has an operation of the x86 dialect.
fn uses_x86(context: &Context, function: &MIFunction) -> bool {
    let fixed = |ty: &Type| matches!(ty, Type::Fixed(..) | Type::Register(_) | Type::Class(_));
    function.blocks(context).iter().any(|&b| {
        context.block(b).arguments().iter().any(|&a| fixed(&context.value(a).ty))
            || context.block(b).operations().iter().any(|&o| {
                let op = context.operation(o);
                super::x86_ops::X86Op::from_id(op.name).is_some()
                    || op.results().iter().any(|&r| fixed(&context.value(r).ty))
                    || op
                        .properties::<OperationProperties>()
                        .is_some_and(|p| p.operand_constraints.iter().flatten().any(fixed))
            })
    })
}
/// The `[...]` entries of an operation, as Python's generic printer writes them.
fn attribute_texts(context: &Context, o: OperationId, p: &OperationProperties) -> Vec<String> {
    use generic::{GenericProps, SPECIAL_CALLS};
    let op = context.operation(o);
    let Some(generic_op) = GenericOp::from_id(op.name) else {
        // x86 preparation operations: no attributes, or keyed ones in key order.
        return match &p.generic {
            GenericProps::LlvmSource(source) => source
                .attributes
                .iter()
                .map(|(k, v)| format!("{k}={}", format_data(v)))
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
    match &p.generic {
        GenericProps::IConst(c) => return vec![c.value.to_string()],
        GenericProps::FConst(c) => return vec![c.text.clone()],
        GenericProps::LlvmSource(source) => {
            if source.payload != DataValue::Null {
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
                    .map(|(k, v)| format!("{k}={}", format_data(v))),
            );
        }
        GenericProps::Arbitrary(arbitrary) if arbitrary.register_class.is_none() => {
            return vec!["state".into()];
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
                    .map(|(k, v)| format!("{k}={}", format_data(v))),
            );
            if let GenericProps::Select(select) = generic
                && let Some(probabilities) = &select.probabilities
            {
                attrs.retain(|a| !a.starts_with("probabilities="));
                attrs.push(format!(
                    "probabilities=({})",
                    probabilities
                        .iter()
                        .map(|p| format!("0x{p:08x}"))
                        .collect::<Vec<_>>()
                        .join(", ")
                ));
            }
        }
    }
    attrs
}
fn value_names(context: &Context, function: &MIFunction) -> HashMap<ValueId, String> {
    let mut names = HashMap::new();
    let mut number = 0;
    for &b in function.blocks(context) {
        let block = context.block(b);
        for &v in block.arguments().iter().chain(
            block
                .operations()
                .iter()
                .flat_map(|&o| context.operation(o).results()),
        ) {
            let value = context.value(v);
            let name = match (&value.name, value.numbered) {
                (Some(s), false) => format!("%{}", quote_symbol(s)),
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
pub fn print_function(context: &Context, function: &MIFunction) -> String {
    let names = value_names(context, function);
    let mut out = String::new();
    write!(out, "func @{}", quote_symbol(&function.name)).unwrap();
    for p in &function.properties {
        write!(out, " {}", p.keyword()).unwrap();
    }
    out.push_str(" {\n");
    if let Some(attributes) = &function.attributes {
        writeln!(out, "  attributes {attributes}").unwrap();
    }
    if let Some(personality) = &function.personality {
        writeln!(out, "  personality {personality}").unwrap();
    }
    if !function.block_addresses.is_empty() {
        let labels: Vec<_> = function
            .block_addresses
            .iter()
            .map(|label| quote_string(label))
            .collect();
        writeln!(out, "  block_addresses [{}]", labels.join(", ")).unwrap();
    }
    if let Some(pool) = &function.constant_pool {
        out.push_str("  constant_pool {\n");
        for line in pool.lines() {
            writeln!(out, "    {}", line.trim_start()).unwrap();
        }
        out.push_str("  }\n");
    }
    if !function.context_data.is_empty() {
        writeln!(
            out,
            "  context {}",
            format_data(&DataValue::Object(function.context_data.clone()))
        )
        .unwrap();
    }
    for &b in function.blocks(context) {
        let block = context.block(b);
        write!(out, "  ^{}", quote_block_name(&block.label)).unwrap();
        if !block.arguments().is_empty() {
            let args = block
                .arguments()
                .iter()
                .map(|&v| format!("{}:{}", names[&v], context.value(v).ty))
                .collect::<Vec<_>>()
                .join(", ");
            write!(out, "({args})").unwrap();
        }
        let p = &block.properties;
        if p.alignment != 1 {
            write!(out, " align={}", p.alignment).unwrap();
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
        if let Some(label) = &p.block_address {
            write!(out, " block_address={}", quote_string(label)).unwrap();
        }
        out.push_str(":\n");
        for &o in block.operations() {
            let op = context.operation(o);
            out.push_str("    ");
            if !op.results().is_empty() {
                let results = op
                    .results()
                    .iter()
                    .map(|&v| format!("{}:{}", names[&v], context.value(v).ty))
                    .collect::<Vec<_>>()
                    .join(", ");
                write!(out, "{results} = ").unwrap();
            }
            let name = context.op_name(op.name);
            let alias = if name.namespace.as_deref() == Some(super::x86_ops::NAMESPACE) { "x" } else { "g" };
            write!(out, "{alias}.{}", name.name).unwrap();
            let p = op
                .properties::<OperationProperties>()
                .expect("MIR operation properties");
            let mut attrs = attribute_texts(context, o, p);
            if let Some(probabilities) = &p.successor_probabilities {
                attrs.push(format!(
                    "probabilities=({})",
                    probabilities
                        .iter()
                        .map(|p| format!("0x{p:08x}"))
                        .collect::<Vec<_>>()
                        .join(", ")
                ));
            }
            if !attrs.is_empty() {
                write!(out, " [{}]", attrs.join(", ")).unwrap();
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
                    write!(out, ":{ty}").unwrap();
                }
            }
            out.push('\n');
        }
        for &e in block.outgoing() {
            let edge = context.edge(e);
            write!(
                out,
                "    > ^{}",
                quote_block_name(&context.block(edge.dest).label)
            )
            .unwrap();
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
            write!(
                out,
                "    {}: size={}, align={}",
                quote_name(&slot.name),
                slot.size_bytes,
                slot.alignment
            )
            .unwrap();
            if slot.does_not_escape {
                out.push_str(", does_not_escape=true");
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
        .filter_map(|&b| context.block(b).properties.jump_table.as_ref().map(|t| (b, t)))
        .collect();
    if !tables.is_empty() {
        out.push_str("  jump_tables {\n");
        for (index, (block, entries)) in tables.iter().enumerate() {
            write!(out, "    {index}: ^{}", quote_block_name(&context.block(*block).label)).unwrap();
            for slot in *entries {
                write!(out, ", {slot}").unwrap();
            }
            out.push('\n');
        }
        out.push_str("  }\n");
    }
    out.push_str("}\n");
    out
}
pub fn print_file(module: &Module) -> String {
    let mut out = format!(
        "target triple = {}\ntarget datalayout = {}\n",
        quote_string(&module.target.triple),
        quote_string(&module.target.data_layout)
    );
    if let Some(data) = &module.data {
        let text = data_text(module, data);
        if !text.is_empty() {
            out.push_str("data {\n");
            out.push_str(&text);
            out.push_str("}\n");
        }
    } else if !module.data_blocks.is_empty() {
        out.push_str("data {\n");
        let functions: String = module
            .functions
            .iter()
            .map(|f| print_function(&module.context, f))
            .collect();
        for block in &module.data_blocks {
            out.push_str(&prune_declarations(&block.text, &functions));
        }
        out.push_str("}\n");
    }
    if module.functions.iter().any(|f| {
        f.blocks(&module.context)
            .iter()
            .any(|&b| !module.context.block(b).operations().is_empty())
    }) {
        out.push_str("g = import generic\n");
    }
    if module.functions.iter().any(|f| uses_x86(&module.context, f)) {
        out.push_str("x = import x86\n");
    }
    for f in &module.functions {
        out.push_str(&print_function(&module.context, f));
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
    module: &Module,
    function: &MIFunction,
    data: &crate::llvm_ir::Module,
) -> Vec<crate::llvm_ir::ValueId> {
    let mut roots = Vec::new();
    let mut seen = std::collections::HashSet::new();
    let mut add = |name: &str, roots: &mut Vec<crate::llvm_ir::ValueId>| {
        let Some(value) = data.named_global(name.as_bytes()) else {
            return;
        };
        if seen.insert(value) {
            roots.push(value);
        }
    };
    add(&function.name, &mut roots);
    if let Some(personality) = &function.personality {
        for name in symbols_in(personality) {
            add(&name, &mut roots);
        }
    }
    for &block in function.blocks(&module.context) {
        for &op in module.context.block(block).operations() {
            let Some(properties) = module
                .context
                .operation(op)
                .properties::<OperationProperties>()
            else {
                continue;
            };
            match &properties.generic {
                GenericProps::LlvmSource(source) => {
                    if let DataValue::Symbol(name) | DataValue::TypedSymbol(_, name) =
                        &source.payload
                    {
                        add(name, &mut roots);
                    }
                    let x86 = super::x86_ops::X86Op::from_id(module.context.operation(op).name).is_some();
                    for (key, value) in &source.attributes {
                        if let DataValue::String(text) = value {
                            // An x86 TLS operation names its variable.
                            if x86 && key == "symbol" {
                                add(text, &mut roots);
                            }
                            for name in symbols_in(text) {
                                add(&name, &mut roots);
                            }
                        }
                    }
                }
                _ => {}
            }
        }
    }
    roots
}

/// The part of the module's data all its functions refer to.
fn data_text(module: &Module, data: &crate::llvm_ir::Module) -> String {
    let mut roots = Vec::new();
    for function in &module.functions {
        roots.extend(function_roots(module, function, data));
    }
    crate::llvm_print::print_data(data, &roots).unwrap_or_default()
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
    pub fn new(module: &Module, extra: Vec<crate::llvm_ir::ValueId>) -> (Self, String) {
        let header = format!(
            "target triple = {}\ntarget datalayout = {}\n",
            quote_string(&module.target.triple),
            quote_string(&module.target.data_layout)
        );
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
    pub fn function(&mut self, module: &Module, index: usize) -> String {
        let function = &module.functions[index];
        let mut out = String::new();
        if let Some(data) = &module.data {
            let mut roots = function_roots(module, function, data);
            if !self.started {
                roots.extend(self.extra.iter().copied());
            }
            self.started = true;
            let text = self.data.print(data, &roots).unwrap_or_default();
            if !text.is_empty() {
                out.push_str("data {\n");
                out.push_str(&text);
                out.push_str("}\n");
            }
        }
        let has_operations = function
            .blocks(&module.context)
            .iter()
            .any(|&b| !module.context.block(b).operations().is_empty());
        if has_operations && !self.imported {
            out.push_str("g = import generic\n");
            self.imported = true;
        }
        if !self.x86_imported && uses_x86(&module.context, function) {
            out.push_str("x = import x86\n");
            self.x86_imported = true;
        }
        out.push_str(&print_function(&module.context, function));
        out
    }
}
