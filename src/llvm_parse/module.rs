//! Direct parser for the structured, module-owned LLVM value subset.
use super::lexical::{blank_block_comments, closing_delimiter, split_top_level, strip_comment};
use super::{
    ParseError, TypeError, error, parse_comdat_name, parse_decimal_integer, parse_integer_literal,
    parse_literal_constant, parse_metadata_name, parse_value_name,
};
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::{
    AllocaProperties, AsmDialect, AtomicAccess, AtomicOrdering, AtomicRmwOperation,
    AtomicRmwProperties, Attribute, AttributeKind, CallProperties, CallingConvention, CastFlags,
    CatchSwitchProperties, CmpXchgProperties, ComdatSelectionKind, ConstantPredicate,
    DebugRecordId, DebugRecordKind, DllStorage, FastMathFlags, FcmpPredicate, FcmpProperties,
    FenceProperties, FunctionDataKind, FunctionProperties, GepInRange, GepProperties,
    GlobalProperties, GlobalSanitizer, IcmpPredicate, IcmpProperties, IndirectSymbolKind,
    IndirectSymbolProperties, InlineAsmProperties, InstructionId, IntegerFlags,
    IntrinsicImmediateParameters, LandingPadClause, LandingPadProperties, Linkage,
    MemoryProperties, MetadataAsValueData, MetadataId, MetadataName, MetadataNodeData,
    MetadataValue, Module, Opcode, OperandBundle, OperandId, SummaryKind, SymbolModifierKind,
    TailCallKind, ThreadLocalMode, Type, UnnamedAddr, UseListOrderId, UseListTarget, ValueId,
    ValueKind, Visibility,
};
use crate::llvm_ir::{
    CaptureClause, CaptureComponent, CaptureLocation, InitializationRange, MemoryAccess,
    MemoryEffects, MemoryLocation,
};
use crate::llvm_ir::{ComdatName, TypeName, ValueName};
use crate::llvm_parse::{
    AddressSpaces, decode_llvm_bytes, decode_llvm_string,
    parse_type_with_address_spaces as parse_source_type_with_address_spaces, quoted_name_end,
};
use std::collections::VecDeque;

fn module_address_spaces(graph: &Module) -> AddressSpaces {
    let layout = graph.data_layout();
    AddressSpaces {
        globals: layout.globals_address_space(),
        alloca: layout.alloca_address_space(),
        program: layout.program_address_space(),
    }
}

fn address_space_number(text: &str, spaces: AddressSpaces, line: usize) -> Result<u32, ParseError> {
    match text {
        "\"G\"" => Ok(spaces.globals),
        "\"A\"" => Ok(spaces.alloca),
        "\"P\"" => Ok(spaces.program),
        _ => text
            .parse::<u32>()
            .map_err(|_| error(line, "invalid address space")),
    }
}

fn parse_type(text: &str) -> Result<(Type, usize), TypeError> {
    parse_graph_type(text, AddressSpaces::default())
}

fn parse_graph_type(text: &str, address_spaces: AddressSpaces) -> Result<(Type, usize), TypeError> {
    let (ty, consumed) = parse_source_type_with_address_spaces(text, address_spaces)?;
    Ok((ty.into_opaque_pointers(), consumed))
}

fn parse_context_type(
    text: &str,
    spaces: AddressSpaces,
    graph: &Module,
) -> Result<(Type, usize), TypeError> {
    let (ty, consumed) = parse_graph_type(text, spaces)?;
    let ty = graph.prepare_type(ty).map_err(|err| TypeError {
        offset: 0,
        message: format!("{err:?}"),
    })?;
    Ok((ty, consumed))
}

fn context_typed_value(
    text: &str,
    line: usize,
    spaces: AddressSpaces,
    graph: &Module,
) -> Result<TypedOperand, ParseError> {
    let (ty, consumed) =
        parse_context_type(text, spaces, graph).map_err(|err| error(line, err.to_string()))?;
    let value = text[consumed..].trim();
    if value.is_empty() {
        return Err(error(line, "expected one LLVM value"));
    }
    Ok((ty, value.to_string()))
}

fn split_name<'a>(
    text: &'a str,
    marker: &str,
    line: usize,
    kind: &str,
) -> Result<(ValueName, &'a str), ParseError> {
    let end = if text.starts_with('"') {
        quoted_name_end(text).ok_or_else(|| error(line, format!("unterminated {kind} name")))?
    } else {
        text.find(|ch: char| ch.is_whitespace() || marker.starts_with(ch))
            .ok_or_else(|| error(line, format!("expected {kind} name")))?
    };
    let rest = text
        .get(end..)
        .map(str::trim_start)
        .filter(|rest| rest.starts_with(marker))
        .ok_or_else(|| error(line, format!("expected {kind} name terminator")))?;
    Ok((
        parsed_definition_name(&text[..end], line, kind, false)?,
        rest,
    ))
}

fn parsed_definition_name(
    text: &str,
    line: usize,
    kind: &str,
    block_definition: bool,
) -> Result<ValueName, ParseError> {
    parse_value_name(text, block_definition)
        .ok_or_else(|| error(line, format!("invalid {kind} name")))
}

fn parsed_value_name(
    text: &str,
    line: usize,
    kind: &str,
    block_definition: bool,
) -> Result<ValueName, ParseError> {
    let name = parsed_definition_name(text, line, kind, block_definition)?;
    if matches!(&name, ValueName::Named(bytes) if bytes.is_empty()) {
        return Err(error(line, format!("empty {kind} reference")));
    }
    Ok(name)
}

fn source_value_name(
    name: Option<ValueName>,
    next_number: &mut u64,
    line: usize,
) -> Result<ValueName, ParseError> {
    // An explicitly empty name is semantically unnamed, just like an omitted
    // name. Its source slot is assigned here and discarded after linking.
    let name = name.filter(|name| !matches!(name, ValueName::Named(bytes) if bytes.is_empty()));
    match name {
        Some(name @ ValueName::Named(_)) => Ok(name),
        Some(name @ ValueName::Number(number)) => {
            if number < *next_number {
                return Err(error(
                    line,
                    "numeric value ID precedes the next available ID",
                ));
            }
            *next_number = number
                .checked_add(1)
                .ok_or_else(|| error(line, "numeric value ID overflow"))?;
            Ok(name)
        }
        None => {
            let name = ValueName::Number(*next_number);
            *next_number = next_number
                .checked_add(1)
                .ok_or_else(|| error(line, "numeric value ID overflow"))?;
            Ok(name)
        }
    }
}

type TypedOperand = (Type, String);

struct ParsedHeader {
    name: ValueName,
    return_type: Type,
    parameters: Vec<(Type, Option<ValueName>, Vec<Attribute>)>,
    variadic: bool,
    declaration: bool,
    calling_convention: CallingConvention,
    properties: FunctionProperties,
    comdat: Option<ComdatName>,
    data: Vec<(FunctionDataKind, Type, String)>,
    metadata: Vec<(MetadataName, String)>,
    attributes: Vec<Attribute>,
    return_attributes: Vec<Attribute>,
    attribute_groups: Vec<u64>,
}

struct ParsedInstruction {
    name: Option<ValueName>,
    opcode: Opcode,
    result_type: Option<Type>,
    operands: Vec<TypedOperand>,
    flags: IntegerFlags,
    fast_math_flags: FastMathFlags,
    cast_flags: CastFlags,
    icmp_properties: Option<IcmpProperties>,
    fcmp_properties: Option<FcmpProperties>,
    gep_properties: Option<GepProperties>,
    aggregate_indices: Option<Vec<u64>>,
    memory_properties: Option<MemoryProperties>,
    fence_properties: Option<FenceProperties>,
    cmpxchg_properties: Option<CmpXchgProperties>,
    atomic_rmw_properties: Option<AtomicRmwProperties>,
    sync_scope: Option<Vec<u8>>,
    landing_pad_properties: Option<LandingPadProperties>,
    catch_switch_properties: Option<CatchSwitchProperties>,
    alloca_properties: Option<AllocaProperties>,
    call_properties: Option<CallProperties>,
    call_attribute_groups: Vec<u64>,
    metadata: Vec<(MetadataName, String)>,
}

struct PendingInstruction {
    id: InstructionId,
    operands: Vec<TypedOperand>,
    line: usize,
}

struct PendingFunction {
    named: HashMap<ValueName, ValueId>,
    instructions: Vec<PendingInstruction>,
    debug_records: Vec<PendingDebugRecord>,
}

struct PendingDebugRecord {
    id: DebugRecordId,
    arguments: Vec<String>,
    line: usize,
}

enum ParsedUseListTarget {
    Value(Type, String),
    Block {
        function: ValueName,
        block: ValueName,
    },
}

struct PendingUseListOrder {
    id: UseListOrderId,
    target: ParsedUseListTarget,
    locals: Option<HashMap<ValueName, ValueId>>,
    line: usize,
}

fn use_list_directive(text: &str) -> bool {
    let (keyword, tail) = keyword_prefix(text);
    matches!(keyword, "uselistorder" | "uselistorder_bb") && !tail.starts_with(':')
}

fn parse_use_list_order(
    text: &str,
    line: usize,
    scope: Option<crate::llvm_ir::FunctionId>,
    graph: &mut Module,
) -> Result<PendingUseListOrder, ParseError> {
    let (body, block_order) = if let Some(body) = strip_keyword(text, "uselistorder_bb") {
        (body, true)
    } else {
        (
            strip_keyword(text, "uselistorder")
                .ok_or_else(|| error(line, "expected use-list directive"))?,
            false,
        )
    };
    let fields = split_top_level(body, ',');
    if fields.len() != if block_order { 3 } else { 2 } {
        return Err(error(line, "invalid use-list directive"));
    }
    let target = if block_order {
        if scope.is_some() {
            return Err(error(line, "block use-list directive must be module-level"));
        }
        let function = fields[0]
            .trim()
            .strip_prefix('@')
            .ok_or_else(|| error(line, "expected function name"))?;
        let block = fields[1]
            .trim()
            .strip_prefix('%')
            .ok_or_else(|| error(line, "expected block name"))?;
        ParsedUseListTarget::Block {
            function: parsed_value_name(function, line, "function", false)?,
            block: parsed_value_name(block, line, "block", false)?,
        }
    } else {
        let (ty, value) =
            typed_value_with_address_spaces(fields[0].trim(), line, module_address_spaces(graph))?;
        ParsedUseListTarget::Value(ty, value)
    };
    let order = fields
        .last()
        .unwrap()
        .trim()
        .strip_prefix('{')
        .and_then(|text| text.strip_suffix('}'))
        .ok_or_else(|| error(line, "expected use-list permutation"))?
        .trim();
    let indices = if order.is_empty() {
        Vec::new()
    } else {
        split_top_level(order, ',')
            .iter()
            .map(|text| {
                text.trim()
                    .parse::<u32>()
                    .map_err(|_| error(line, "invalid use-list index"))
            })
            .collect::<Result<_, _>>()?
    };
    let id = graph
        .reserve_use_list_order(scope, indices)
        .map_err(|err| error(line, format!("{err:?}")))?;
    Ok(PendingUseListOrder {
        id,
        target,
        locals: None,
        line,
    })
}

fn intrinsic_type_suffix(ty: &Type) -> String {
    match ty {
        Type::Integer(bits) | Type::Byte(bits) => format!("i{bits}"),
        Type::Pointer { address_space } | Type::TypedPointer { address_space, .. } => {
            format!("p{address_space}")
        }
        Type::Vector {
            count,
            scalable,
            element,
        } => format!(
            "{}{count}{}",
            if *scalable { "nxv" } else { "v" },
            intrinsic_type_suffix(element)
        ),
        Type::Array { count, element } => format!("a{count}{}", intrinsic_type_suffix(element)),
        Type::Half => "f16".into(),
        Type::BFloat => "bf16".into(),
        Type::Float => "f32".into(),
        Type::Double => "f64".into(),
        Type::X86Fp80 => "f80".into(),
        Type::Fp128 => "f128".into(),
        Type::PpcFp128 => "ppcf128".into(),
        Type::Void => "isVoid".into(),
        _ => "s".into(),
    }
}

fn infer_intrinsic_declarations(
    graph: &mut Module,
    functions: &[PendingFunction],
    globals: &mut HashMap<ValueName, ValueId>,
) -> Result<HashMap<InstructionId, ValueId>, ParseError> {
    struct Signature {
        prototype: Type,
        address_space: u32,
        calls: Vec<InstructionId>,
        line: usize,
    }
    let mut groups: Vec<(String, Vec<Signature>)> = Vec::new();
    for function in functions {
        for pending in &function.instructions {
            let instruction = graph.instruction(pending.id).unwrap();
            let Some(properties) = instruction.call_properties() else {
                continue;
            };
            let Some((_, spelling)) = pending.operands.first() else {
                continue;
            };
            let Some(name) = spelling.strip_prefix('@') else {
                continue;
            };
            let source_name = parsed_value_name(name, pending.line, "intrinsic", false)?;
            let Some(name) = source_name
                .as_str()
                .filter(|name| name.starts_with("llvm."))
            else {
                continue;
            };
            if globals.contains_key(&source_name) {
                continue;
            }
            let name = name.to_string();
            let group_index = groups
                .iter()
                .position(|(existing, _)| existing == &name)
                .unwrap_or_else(|| {
                    groups.push((name.clone(), Vec::new()));
                    groups.len() - 1
                });
            let prototype = properties
                .function_type
                .clone()
                .unwrap_or_else(|| Type::Function {
                    result: Box::new(properties.return_type.clone()),
                    parameters: properties.argument_types.clone(),
                    variadic: false,
                });
            let signatures = &mut groups[group_index].1;
            if let Some(signature) = signatures
                .iter_mut()
                .find(|entry| entry.prototype == prototype)
            {
                signature.calls.push(pending.id);
            } else {
                signatures.push(Signature {
                    prototype,
                    address_space: properties.address_space,
                    calls: vec![pending.id],
                    line: pending.line,
                });
            }
        }
    }
    let mut targets = HashMap::default();
    groups.sort_by(|left, right| left.0.cmp(&right.0));
    for (name, signatures) in groups {
        let overloaded = signatures.len() > 1;
        for signature in signatures {
            let Type::Function {
                result,
                parameters,
                variadic,
            } = signature.prototype
            else {
                return Err(error(
                    signature.line,
                    "invalid inferred intrinsic prototype",
                ));
            };
            let overloaded_type = if *result != Type::Void {
                result.as_ref()
            } else {
                parameters.first().unwrap_or(&Type::Void)
            };
            let name = if overloaded {
                // The suffix replaces one the name was written with.
                let base = crate::llvm_ir::IntrinsicAttributes::lookup(&name)
                    .map_or(name.as_str(), |known| known.name());
                format!("{base}.{}", intrinsic_type_suffix(overloaded_type))
            } else {
                name.clone()
            };
            let value = if let Some(&value) = globals.get(&ValueName::from(name.clone())) {
                let compatible = if let ValueKind::Function(id) = graph.value(value).unwrap().kind {
                    let target = graph.function(id).unwrap();
                    target.return_type == *result
                        && target.variadic == variadic
                        && target.arguments().len() == parameters.len()
                        && target
                            .arguments()
                            .iter()
                            .zip(&parameters)
                            .all(|(&argument, ty)| &graph.value(argument).unwrap().ty == ty)
                        && target.properties().address_space == signature.address_space
                } else {
                    false
                };
                if !compatible {
                    return Err(error(
                        signature.line,
                        format!("conflicting inferred intrinsic declaration @{name}"),
                    ));
                }
                value
            } else {
                let function = graph
                    .add_implicit_function_signature(name.clone().into(), *result, variadic)
                    .map_err(|err| error(signature.line, format!("{err:?}")))?;
                graph
                    .set_function_properties(
                        function,
                        FunctionProperties {
                            address_space: signature.address_space,
                            ..FunctionProperties::default()
                        },
                    )
                    .map_err(|err| error(signature.line, format!("{err:?}")))?;
                for ty in parameters {
                    graph
                        .add_argument(function, ty, None)
                        .map_err(|err| error(signature.line, format!("{err:?}")))?;
                }
                let value = graph.function(function).unwrap().value;
                globals.insert(name.into(), value);
                value
            };
            for call in signature.calls {
                targets.insert(call, value);
            }
        }
    }
    Ok(targets)
}

struct PendingGlobal {
    slot: crate::llvm_ir::OperandId,
    ty: Type,
    spelling: String,
    line: usize,
}

struct PendingIndirectSymbol {
    slot: OperandId,
    ty: Type,
    spelling: String,
    line: usize,
}

struct ParsedIndirectSymbol {
    name: ValueName,
    kind: IndirectSymbolKind,
    value_type: Type,
    target_type: Type,
    target: String,
    properties: IndirectSymbolProperties,
    metadata: Vec<(MetadataName, String)>,
}

struct ParsedGlobal {
    name: ValueName,
    ty: Type,
    constant: bool,
    initializer: Option<String>,
    alignment: Option<u64>,
    properties: GlobalProperties,
    comdat: Option<ComdatName>,
    metadata: Vec<(MetadataName, String)>,
    attribute_groups: Vec<u64>,
    attributes: Vec<Attribute>,
}

fn attribute_tokens(text: &str, line: usize) -> Result<Vec<&str>, ParseError> {
    let mut ranges = Vec::new();
    let mut start = None;
    let mut depth = 0_i32;
    let mut quoted = false;
    for (index, ch) in text.char_indices() {
        if ch.is_whitespace() && !quoted && depth == 0 {
            if let Some(begin) = start.take() {
                ranges.push(begin..index);
            }
            continue;
        }
        if start.is_none() {
            start = Some(index);
        }
        if quoted {
            if ch == '"' {
                quoted = false;
            }
        } else {
            match ch {
                '"' => quoted = true,
                '(' | '[' | '{' | '<' => depth += 1,
                ')' | ']' | '}' | '>' => depth -= 1,
                _ => {}
            }
            if depth < 0 {
                return Err(error(line, "unbalanced attribute argument"));
            }
        }
    }
    if quoted || depth != 0 {
        return Err(error(line, "unterminated attribute"));
    }
    if let Some(begin) = start {
        ranges.push(begin..text.len());
    }
    // Keep assignments and built-in parenthesized attributes together across
    // whitespace. Borrow source spans so leading-attribute readers can consume
    // the exact prefix without reconstructing text.
    let mut result = Vec::new();
    let mut index = 0;
    while index < ranges.len() {
        let begin = ranges[index].start;
        let mut end = ranges[index].end;
        while index + 1 < ranges.len()
            && (text[begin..end].ends_with('=')
                || text[ranges[index + 1].clone()].starts_with('=')
                || text[begin..end].parse::<AttributeKind>().is_ok()
                    && text[ranges[index + 1].clone()].starts_with('('))
        {
            index += 1;
            end = ranges[index].end;
        }
        result.push(&text[begin..end]);
        index += 1;
    }
    Ok(result)
}

fn parse_attribute_integer(text: &str) -> Option<u64> {
    if text.is_empty() || !text.bytes().all(|byte| byte.is_ascii_digit()) {
        return None;
    }
    text.parse().ok()
}

/// The attributes of LLVM 23 the scanner has no keyword for, and the function attributes its
/// parser still reads and turns into `memory(...)` (Python's `ATTRIBUTE_WORDS`). Their
/// arguments, if any, are kept as written.
pub const ATTRIBUTE_WORDS: [&str; 19] = [
    "argmemonly",
    "coro_elide_safe",
    "dead_on_return",
    "denormal_fpenv",
    "flatten",
    "hybrid_patchable",
    "inaccessiblemem_or_argmemonly",
    "inaccessiblememonly",
    "initializes",
    "nocreateundeforpoison",
    "nodivergencesource",
    "noext",
    "noipa",
    "nooutline",
    "sanitize_alloc_token",
    "sanitize_numerical_stability",
    "sanitize_realtime",
    "sanitize_realtime_blocking",
    "sanitize_type",
];

/// An argument as Python's parser keeps it: its tokens joined by single spaces, except after
/// `(` and before `,` and `)`.
fn written_argument(argument: &str) -> String {
    let spaced = argument.replace('|', " | ");
    let mut out = String::new();
    for word in spaced.split_whitespace() {
        if !out.is_empty() && !out.ends_with('(') && !word.starts_with([',', ')']) {
            out.push(' ');
        }
        out.push_str(word);
    }
    out
}

fn parse_attribute(
    token: &str,
    line: usize,
    spaces: AddressSpaces,
) -> Result<Attribute, ParseError> {
    match parse_known_attribute(token, line, spaces) {
        Err(failure) => {
            let (name, argument) = match token.split_once('(') {
                Some((name, argument)) => (name.trim_end(), argument.strip_suffix(')')),
                None => (token, None),
            };
            // Words the IR models have structure, and malformed arguments are errors.
            let modelled = name.parse::<crate::llvm_ir::AttributeKind>().is_ok();
            if !modelled
                && ATTRIBUTE_WORDS.contains(&name)
                && (argument.is_some() || !token.contains('('))
            {
                return Ok(Attribute::Written {
                    name: name.to_string(),
                    argument: argument.map(written_argument),
                });
            }
            Err(failure)
        }
        known => known,
    }
}

fn parse_known_attribute(
    token: &str,
    line: usize,
    spaces: AddressSpaces,
) -> Result<Attribute, ParseError> {
    if token == "uwtable" {
        return Ok(Attribute::UnwindTable(
            crate::llvm_ir::UnwindTableKind::Asynchronous,
        ));
    }
    if token.starts_with('"') {
        let end = quoted_name_end(token).ok_or_else(|| error(line, "invalid string attribute"))?;
        let name = decode_llvm_bytes(&token[..end])
            .ok_or_else(|| error(line, "invalid string attribute"))?;
        let value = if token.len() == end {
            None
        } else {
            let value = token[end..]
                .trim_start()
                .strip_prefix('=')
                .ok_or_else(|| error(line, "invalid string attribute"))?
                .trim_start();
            Some(
                decode_llvm_bytes(value)
                    .ok_or_else(|| error(line, "invalid string attribute value"))?,
            )
        };
        return Ok(Attribute::String { name, value });
    }
    if let Some((name, number)) = token.split_once('=') {
        let value = parse_attribute_integer(number.trim())
            .ok_or_else(|| error(line, "invalid unsigned integer attribute"))?;
        return Ok(Attribute::Integer {
            kind: name
                .trim()
                .parse()
                .map_err(|_| error(line, "unknown attribute kind"))?,
            value,
        });
    }
    if let Some((name, arg)) = token.split_once('(') {
        let name = name.trim_end();
        let arg = arg
            .strip_suffix(')')
            .ok_or_else(|| error(line, "invalid attribute argument"))?;
        let structured = match name {
            "nofpclass" => Some(Attribute::NoFpClass(
                super::parse_fp_class_mask(arg)
                    .ok_or_else(|| error(line, "invalid floating point class mask"))?,
            )),
            "uwtable" => Some(Attribute::UnwindTable(
                arg.trim()
                    .parse()
                    .map_err(|_| error(line, "invalid unwind table kind"))?,
            )),
            "allockind" => {
                let text = decode_llvm_string(arg)
                    .ok_or_else(|| error(line, "expected allocation kind string"))?;
                let kinds = text
                    .split(',')
                    .map(|kind| {
                        kind.parse()
                            .map_err(|_| error(line, "unknown allocation kind"))
                    })
                    .collect::<Result<Vec<_>, ParseError>>()?;
                Some(Attribute::AllocationKind(kinds))
            }
            "memory" => {
                let mut effects = MemoryEffects {
                    default: MemoryAccess::None,
                    locations: Vec::new(),
                };
                for (index, field) in split_top_level(arg, ',').iter().enumerate() {
                    if let Some((location, access)) = field.split_once(':') {
                        let access = access
                            .trim()
                            .parse()
                            .map_err(|_| error(line, "unknown memory access"))?;
                        // `target_mem` stands for every target-specific location.
                        let locations = if location.trim() == "target_mem" {
                            vec![MemoryLocation::Target0, MemoryLocation::Target1]
                        } else {
                            vec![
                                location
                                    .trim()
                                    .parse::<MemoryLocation>()
                                    .map_err(|_| error(line, "unknown memory location"))?,
                            ]
                        };
                        for location in locations {
                            effects.locations.push((location, access));
                        }
                    } else if index == 0 {
                        effects.default = field
                            .trim()
                            .parse()
                            .map_err(|_| error(line, "unknown default memory access"))?;
                    } else {
                        return Err(error(line, "default memory access must come first"));
                    }
                }
                Some(Attribute::Memory(effects))
            }
            "captures" => {
                let mut clauses = vec![CaptureClause {
                    location: CaptureLocation::Other,
                    components: Vec::new(),
                }];
                for field in split_top_level(arg, ',') {
                    let component = if let Some((location, component)) = field.split_once(':') {
                        if location.trim() != "ret"
                            || clauses
                                .iter()
                                .any(|clause| clause.location == CaptureLocation::Return)
                        {
                            return Err(error(line, "invalid capture location"));
                        }
                        if clauses[0].components.is_empty() {
                            clauses.clear();
                        }
                        clauses.push(CaptureClause {
                            location: CaptureLocation::Return,
                            components: Vec::new(),
                        });
                        component
                    } else {
                        field
                    };
                    clauses.last_mut().unwrap().components.push(
                        component
                            .trim()
                            .parse::<CaptureComponent>()
                            .map_err(|_| error(line, "unknown capture component"))?,
                    );
                }
                Some(Attribute::Captures(clauses))
            }
            "initializes" => {
                let ranges = split_top_level(arg, ',')
                    .iter()
                    .map(|field| {
                        let pair = field
                            .trim()
                            .strip_prefix('(')
                            .and_then(|text| text.strip_suffix(')'))
                            .ok_or_else(|| error(line, "expected initialization range"))?;
                        let (lower, upper) = pair
                            .split_once(',')
                            .ok_or_else(|| error(line, "expected initialization bounds"))?;
                        Ok(InitializationRange {
                            lower: lower
                                .trim()
                                .parse()
                                .map_err(|_| error(line, "invalid initialization bound"))?,
                            upper: upper
                                .trim()
                                .parse()
                                .map_err(|_| error(line, "invalid initialization bound"))?,
                        })
                    })
                    .collect::<Result<Vec<_>, ParseError>>()?;
                Some(Attribute::Initializes(ranges))
            }
            "range" => {
                let (ty, consumed) = parse_type(arg).map_err(|err| error(line, err.to_string()))?;
                let Type::Integer(bit_width) = ty else {
                    return Err(error(line, "range requires integer type"));
                };
                let (lower, upper) = arg[consumed..]
                    .split_once(',')
                    .ok_or_else(|| error(line, "expected range bounds"))?;
                let bound = |text: &str| {
                    parse_integer_literal(text.trim())
                        .filter(|value| value.fits_bits(bit_width))
                        .and_then(|value| value.normalized_to_bits(bit_width))
                        .ok_or_else(|| error(line, "invalid range bound"))
                };
                Some(Attribute::Range {
                    bit_width,
                    lower: bound(lower)?,
                    upper: bound(upper)?,
                })
            }
            _ => None,
        };
        if let Some(attribute) = structured {
            if !attribute.is_well_formed() {
                return Err(error(line, "invalid attribute range or components"));
            }
            return Ok(attribute);
        }
        if matches!(name, "allocsize" | "vscale_range") {
            let values = split_top_level(arg, ',')
                .iter()
                .map(|field| {
                    parse_attribute_integer(field.trim()).and_then(|n| u32::try_from(n).ok())
                })
                .collect::<Option<Vec<_>>>()
                .ok_or_else(|| error(line, "expected unsigned 32-bit attribute arguments"))?;
            if !(1..=2).contains(&values.len()) {
                return Err(error(line, "expected one or two attribute arguments"));
            }
            let attribute = if name == "allocsize" {
                Attribute::AllocationSize {
                    element_size_argument: values[0],
                    number_of_elements_argument: values.get(1).copied(),
                }
            } else {
                Attribute::VScaleRange {
                    minimum: values[0],
                    maximum: match values.get(1).copied().unwrap_or(values[0]) {
                        0 => None,
                        maximum => Some(maximum),
                    },
                }
            };
            if !attribute.is_well_formed() {
                return Err(error(line, "invalid attribute arguments"));
            }
            return Ok(attribute);
        }
        if let Some(value) = parse_attribute_integer(arg) {
            return Ok(Attribute::Integer {
                kind: name
                    .parse()
                    .map_err(|_| error(line, "unknown attribute kind"))?,
                value,
            });
        }
        if let Ok((ty, consumed)) = parse_graph_type(arg, spaces)
            && consumed == arg.len()
        {
            return Ok(Attribute::Type {
                kind: name
                    .parse()
                    .map_err(|_| error(line, "unknown attribute kind"))?,
                ty,
            });
        }
        return Err(error(line, "unsupported attribute argument"));
    }
    if token.is_empty()
        || !token
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'-' | b'.'))
    {
        return Err(error(line, "invalid attribute"));
    }
    let attribute = Attribute::Flag(
        token
            .parse()
            .map_err(|_| error(line, "unknown attribute kind"))?,
    );
    if !attribute.is_well_formed() {
        return Err(error(line, "InvalidAttribute: expected attribute argument"));
    }
    Ok(attribute)
}

fn parse_attribute_suffix(
    text: &str,
    line: usize,
    groups: &mut Vec<u64>,
    attributes: &mut Vec<Attribute>,
    spaces: AddressSpaces,
) -> Result<(), ParseError> {
    let tokens = attribute_tokens(text, line)?;
    let mut index = 0;
    while index < tokens.len() {
        let token = tokens[index];
        if let Some(number) = token.strip_prefix('#') {
            groups.push(
                number
                    .parse::<u64>()
                    .map_err(|_| error(line, "invalid attribute group reference"))?,
            );
            index += 1;
        } else {
            attributes.push(take_attribute(&tokens, &mut index, line, spaces)?);
        }
    }
    Ok(())
}

fn take_attribute(
    tokens: &[&str],
    index: &mut usize,
    line: usize,
    spaces: AddressSpaces,
) -> Result<Attribute, ParseError> {
    let token = tokens
        .get(*index)
        .ok_or_else(|| error(line, "missing attribute"))?;
    *index += 1;
    if matches!(*token, "align" | "alignstack")
        && let Some(value) = tokens
            .get(*index)
            .and_then(|text| parse_attribute_integer(text))
    {
        *index += 1;
        return Ok(Attribute::Integer {
            kind: token
                .parse()
                .map_err(|_| error(line, "unknown attribute kind"))?,
            value,
        });
    }
    parse_attribute(token, line, spaces)
}

fn take_leading_attribute(
    rest: &str,
    line: usize,
    spaces: AddressSpaces,
) -> Result<(Attribute, &str), ParseError> {
    let (keyword, tail) = keyword_prefix(rest);
    if matches!(keyword, "align" | "alignstack") {
        let digits = tail.bytes().take_while(u8::is_ascii_digit).count();
        if digits > 0 {
            let value = tail[..digits]
                .parse::<u64>()
                .map_err(|_| error(line, "integer attribute exceeds 64 bits"))?;
            return Ok((
                Attribute::Integer {
                    kind: keyword
                        .parse()
                        .map_err(|_| error(line, "unknown attribute kind"))?,
                    value,
                },
                tail[digits..].trim_start(),
            ));
        }
    }
    let tokens = attribute_tokens(rest, line)?;
    let mut count = 0;
    let attribute = take_attribute(&tokens, &mut count, line, spaces)?;
    let mut tail = rest;
    for token in &tokens[..count] {
        tail = tail.strip_prefix(token).unwrap().trim_start();
    }
    Ok((attribute, tail))
}

fn call_argument(
    text: &str,
    line: usize,
    spaces: AddressSpaces,
) -> Result<(TypedOperand, Vec<Attribute>), ParseError> {
    let (ty, consumed) =
        parse_graph_type(text, spaces).map_err(|err| error(line, err.to_string()))?;
    let mut rest = text[consumed..].trim();
    let mut attributes = Vec::new();
    if ty == Type::Metadata {
        if rest.is_empty() {
            return Err(error(line, "missing metadata call argument"));
        }
        return Ok(((ty, rest.to_string()), attributes));
    }
    loop {
        if rest.is_empty() {
            return Err(error(line, "missing call argument value"));
        }
        // Consume only attribute tokens. The ordinary value reader owns the
        // remaining syntax, including s0x/u0x literals and constant expressions.
        if !rest.starts_with('"') && keyword_prefix(rest).0.parse::<AttributeKind>().is_err() {
            break;
        }
        let (attribute, tail) = take_leading_attribute(rest, line, spaces)?;
        attributes.push(attribute);
        rest = tail;
    }
    Ok(((ty, rest.to_string()), attributes))
}

fn split_global_attribute_suffix(text: &str, allow_leading: bool) -> (&str, &str) {
    let starts_attribute = |text: &str| {
        text.starts_with(['#', '"']) || keyword_prefix(text).0.parse::<AttributeKind>().is_ok()
    };
    if allow_leading && starts_attribute(text) {
        return ("", text);
    }
    let mut quoted = false;
    let mut depth = 0_i32;
    for (index, ch) in text.char_indices() {
        if quoted {
            if ch == '"' {
                quoted = false;
            }
            continue;
        }
        match ch {
            '"' => quoted = true,
            '(' | '[' | '{' | '<' => depth += 1,
            ')' | ']' | '}' | '>' => depth -= 1,
            _ if ch.is_whitespace() && depth == 0 => {
                let tail = text[index..].trim_start();
                if starts_attribute(tail) {
                    return (text[..index].trim_end(), tail);
                }
            }
            _ => {}
        }
    }
    (text.trim_end(), "")
}

struct PendingMetadataValue {
    slot: OperandId,
    ty: Type,
    spelling: String,
    line: usize,
    locals: Option<HashMap<ValueName, ValueId>>,
}

fn attachment_field(text: &str) -> Option<(MetadataName, String)> {
    let rest = text.strip_prefix('!')?;
    let (kind, value) = rest.split_once(char::is_whitespace)?;
    let kind = parse_metadata_name(kind)?;
    let value = value.trim();
    if !value.starts_with('!') {
        return None;
    }
    Some((kind, value.to_string()))
}

fn parse_metadata_node(
    graph: &mut Module,
    text: &str,
    line: usize,
    pending: &mut Vec<PendingMetadataValue>,
) -> Result<MetadataId, ParseError> {
    let text = text.trim();
    if let Some(number) = text
        .strip_prefix('!')
        .and_then(|value| value.parse::<u64>().ok())
    {
        return Ok(graph.metadata_reference(number));
    }
    let (distinct, body) = if let Some(rest) = text.strip_prefix("distinct ") {
        (true, rest)
    } else {
        (false, text)
    };
    let id = graph.reserve_inline_metadata(distinct);
    let data = parse_metadata_data(graph, id, body, line, pending)?;
    graph
        .set_metadata_data(id, distinct, data)
        .map_err(|err| error(line, format!("{err:?}")))?;
    Ok(id)
}

fn parse_metadata_data(
    graph: &mut Module,
    owner: MetadataId,
    text: &str,
    line: usize,
    pending: &mut Vec<PendingMetadataValue>,
) -> Result<MetadataNodeData, ParseError> {
    let body = text
        .strip_prefix("!{")
        .or_else(|| text.strip_prefix('{'))
        .unwrap_or("");
    if let Some(body) = body.strip_suffix('}') {
        let mut operands = Vec::new();
        if !body.trim().is_empty() {
            for field in split_top_level(body, ',') {
                let index = operands.len();
                operands.push(parse_metadata_value(
                    graph,
                    owner,
                    index,
                    field.trim(),
                    line,
                    pending,
                )?);
            }
        }
        return Ok(MetadataNodeData::Tuple { operands });
    }
    let body = text
        .strip_prefix('!')
        .ok_or_else(|| error(line, "expected metadata node"))?;
    let (kind, fields) = body
        .split_once('(')
        .ok_or_else(|| error(line, "invalid specialized metadata"))?;
    let fields = fields
        .strip_suffix(')')
        .ok_or_else(|| error(line, "invalid specialized metadata"))?;
    let kind = crate::llvm_ir::DebugNodeKind::from_keyword(kind.trim())
        .ok_or_else(|| error(line, "unknown specialized metadata kind"))?;
    let mut parsed = Vec::new();
    if !fields.trim().is_empty() {
        for field in split_top_level(fields, ',') {
            let field = field.trim();
            let (name, value) = if let Some((name, value)) =
                field.split_once(':').filter(|(name, _)| {
                    !name.is_empty()
                        && name
                            .bytes()
                            .all(|byte| byte.is_ascii_alphanumeric() || byte == b'_')
                }) {
                (
                    Some(
                        crate::llvm_ir::DebugField::from_keyword(name.trim())
                            .ok_or_else(|| error(line, "unknown specialized metadata field"))?,
                    ),
                    value.trim_start(),
                )
            } else {
                (None, field)
            };
            let index = parsed.len();
            parsed.push((
                name,
                parse_metadata_value(graph, owner, index, value, line, pending)?,
            ));
        }
    }
    Ok(MetadataNodeData::Specialized {
        kind,
        fields: parsed,
    })
}

fn parse_metadata_value(
    graph: &mut Module,
    owner: MetadataId,
    index: usize,
    text: &str,
    line: usize,
    pending: &mut Vec<PendingMetadataValue>,
) -> Result<MetadataValue, ParseError> {
    let spaces = module_address_spaces(graph);
    let parse_type = |text: &str| parse_graph_type(text, spaces);
    if text == "null" {
        return Ok(MetadataValue::Null);
    }
    if text == "true" {
        return Ok(MetadataValue::Boolean(true));
    }
    if text == "false" {
        return Ok(MetadataValue::Boolean(false));
    }
    if let Some(value) = text.strip_prefix('!') {
        if value.starts_with('"') {
            return Ok(MetadataValue::String(
                decode_llvm_bytes(value).ok_or_else(|| error(line, "invalid metadata string"))?,
            ));
        }
        return Ok(MetadataValue::Node(parse_metadata_node(
            graph, text, line, pending,
        )?));
    }
    if text.starts_with('"') {
        return Ok(MetadataValue::FieldString(
            decode_llvm_bytes(text).ok_or_else(|| error(line, "invalid metadata string"))?,
        ));
    }
    if text.starts_with('{') || text.starts_with("distinct ") {
        return Ok(MetadataValue::Node(parse_metadata_node(
            graph, text, line, pending,
        )?));
    }
    if let Some(integer) = parse_decimal_integer(text) {
        return Ok(MetadataValue::Integer(integer));
    }
    if let Ok((ty, consumed)) = parse_type(text) {
        let spelling = text[consumed..].trim();
        if !spelling.is_empty() {
            let slot = graph
                .add_metadata_value_operand(owner, index)
                .map_err(|err| error(line, format!("{err:?}")))?;
            pending.push(PendingMetadataValue {
                slot,
                ty: ty.clone(),
                spelling: spelling.to_string(),
                line,
                locals: None,
            });
            return Ok(MetadataValue::TypedValue { ty, operand: slot });
        }
    }
    let words: Option<Vec<_>> = text
        .split('|')
        .map(str::trim)
        .map(|word| {
            crate::llvm_ir::DebugSymbol::from_keyword(word).or_else(|| {
                let value = word.parse::<u64>().ok()?;
                word.bytes()
                    .all(|byte| byte.is_ascii_digit())
                    .then_some(crate::llvm_ir::DebugSymbol::Integer(value))
            })
        })
        .collect();
    if let Some(words) = words {
        return Ok(MetadataValue::Symbols(words));
    }
    Err(error(line, "unsupported metadata value"))
}

fn resolve_metadata_operand(
    graph: &mut Module,
    globals: &HashMap<ValueName, ValueId>,
    named: &HashMap<ValueName, ValueId>,
    scope: crate::llvm_ir::FunctionId,
    spelling: &str,
    line: usize,
    pending: &mut Vec<PendingMetadataValue>,
) -> Result<ValueId, ParseError> {
    let spaces = module_address_spaces(graph);
    if let Ok((ty, consumed)) = parse_context_type(spelling, spaces, graph) {
        let value = spelling[consumed..].trim();
        if value.is_empty() {
            return Err(error(line, "missing value in metadata operand"));
        }
        let target = if let Some(name) = value.strip_prefix('%') {
            let name = parsed_value_name(name, line, "metadata value", false)?;
            *named
                .get(&name)
                .ok_or_else(|| error(line, format!("unknown metadata value %{name}")))?
        } else {
            resolve_constant(graph, globals, ty.clone(), value, line)?
        };
        if graph.value(target).unwrap().ty != ty {
            return Err(error(line, "metadata value type mismatch"));
        }
        let wrapper = graph
            .add_value_as_metadata(target)
            .map_err(|err| error(line, format!("{err:?}")))?;
        return Ok(graph.metadata_as_value(wrapper).unwrap().value);
    }
    let data = if spelling == "null" {
        MetadataAsValueData::Null
    } else if spelling.starts_with("!\"") {
        MetadataAsValueData::String(
            decode_llvm_bytes(&spelling[1..])
                .ok_or_else(|| error(line, "invalid metadata operand string"))?,
        )
    } else {
        let begin = pending.len();
        let node = parse_metadata_node(graph, spelling, line, pending)?;
        for value in &mut pending[begin..] {
            value.locals = Some(named.clone());
        }
        MetadataAsValueData::Node(node)
    };
    let wrapper = graph
        .add_metadata_as_value(Some(scope), data)
        .map_err(|err| error(line, format!("{err:?}")))?;
    Ok(graph.metadata_as_value(wrapper).unwrap().value)
}

fn typed_value_with_address_spaces(
    text: &str,
    line: usize,
    address_spaces: AddressSpaces,
) -> Result<TypedOperand, ParseError> {
    let (ty, consumed) =
        parse_graph_type(text, address_spaces).map_err(|err| error(line, err.to_string()))?;
    let value = text[consumed..].trim();
    if value.is_empty() {
        return Err(error(line, "expected one LLVM value"));
    }
    Ok((ty, value.to_string()))
}

fn floating_type(ty: &Type) -> bool {
    match ty {
        Type::Vector { element, .. } => floating_type(element),
        Type::Half
        | Type::BFloat
        | Type::Float
        | Type::Double
        | Type::X86Fp80
        | Type::Fp128
        | Type::PpcFp128 => true,
        _ => false,
    }
}

fn floating_comparison_type(ty: &Type) -> Option<Type> {
    match ty {
        Type::Vector {
            count,
            scalable,
            element,
        } if floating_type(element) => Some(Type::Vector {
            count: *count,
            scalable: *scalable,
            element: Box::new(Type::Integer(1)),
        }),
        ty if floating_type(ty) => Some(Type::Integer(1)),
        _ => None,
    }
}

fn gep_shape(ty: &Type, pointer: bool) -> Option<Option<(u64, bool)>> {
    let scalar = if pointer {
        matches!(ty, Type::Pointer { .. })
    } else {
        matches!(ty, Type::Integer(_))
    };
    if scalar {
        return Some(None);
    }
    match ty {
        Type::Vector {
            count,
            scalable,
            element,
        } if (pointer && matches!(element.as_ref(), Type::Pointer { .. }))
            || (!pointer && matches!(element.as_ref(), Type::Integer(_))) =>
        {
            Some(Some((*count, *scalable)))
        }
        _ => None,
    }
}

fn parse_calling_convention(
    rest: &str,
    line: usize,
) -> Result<(CallingConvention, &str), ParseError> {
    let (word, tail) = keyword_prefix(rest);
    if word == "cc"
        || word
            .strip_prefix("cc")
            .is_some_and(|number| number.starts_with(|ch: char| ch.is_ascii_digit()))
    {
        let tail = rest[2..].trim_start();
        let digits = tail.bytes().take_while(u8::is_ascii_digit).count();
        let convention = tail[..digits]
            .parse::<u16>()
            .ok()
            .and_then(CallingConvention::from_number)
            .ok_or_else(|| error(line, "invalid calling convention number"))?;
        return Ok((convention, tail[digits..].trim_start()));
    }
    if word == "riscv_vls_cc" {
        let (length, tail) = tail
            .strip_prefix('(')
            .and_then(|tail| tail.split_once(')'))
            .ok_or_else(|| error(line, "invalid RISC-V vector length calling convention"))?;
        let length = length.trim();
        if length.is_empty() || !length.bytes().all(|byte| byte.is_ascii_digit()) {
            return Err(error(
                line,
                "invalid RISC-V vector length calling convention",
            ));
        }
        let convention = length
            .parse::<u32>()
            .ok()
            .and_then(CallingConvention::from_riscv_vector_length)
            .ok_or_else(|| error(line, "invalid RISC-V vector length calling convention"))?;
        return Ok((convention, tail.trim_start()));
    }
    if let Some(convention) = super::parse_calling_convention(word) {
        return Ok((convention, tail));
    }
    Ok((CallingConvention::C, rest))
}

fn parse_comdat_membership(
    tail: &str,
    implicit: &ValueName,
    line: usize,
) -> Result<ComdatName, ParseError> {
    if tail.is_empty() {
        return implicit
            .as_bytes()
            .filter(|bytes| !bytes.is_empty())
            .map(|bytes| ComdatName::from(bytes.to_vec()))
            .ok_or_else(|| error(line, "unnamed global/function cannot use implicit comdat"));
    }
    let name = tail
        .strip_prefix('(')
        .and_then(|tail| tail.strip_suffix(')'))
        .map(str::trim)
        .and_then(|name| name.strip_prefix('$'))
        .filter(|name| !name.starts_with(char::is_whitespace))
        .and_then(parse_comdat_name)
        .ok_or_else(|| error(line, "invalid comdat reference"))?;
    Ok(name)
}

fn parse_header(text: &str, line: usize, graph: &Module) -> Result<ParsedHeader, ParseError> {
    let mut comdat = None;
    let spaces = module_address_spaces(graph);
    let parse_type = |text: &str| parse_context_type(text, spaces, graph);
    let (declaration, mut rest) = if let Some(rest) = strip_keyword(text, "declare") {
        (true, rest)
    } else if let Some(rest) = strip_keyword(text, "define") {
        (
            false,
            rest.strip_suffix('{')
                .ok_or_else(|| error(line, "expected function body"))?
                .trim_end(),
        )
    } else {
        return Err(error(line, "expected a function definition or declaration"));
    };
    let mut calling_convention = CallingConvention::C;
    let mut properties = FunctionProperties {
        address_space: graph.data_layout().program_address_space(),
        ..FunctionProperties::default()
    };
    let mut metadata = Vec::new();
    let mut return_attributes = Vec::new();
    loop {
        if parse_type(rest).is_ok() {
            break;
        }
        let tokens = attribute_tokens(rest, line)?;
        let word = *tokens
            .first()
            .ok_or_else(|| error(line, "missing function return type"))?;
        let (convention, tail) = parse_calling_convention(rest, line)?;
        if tail.len() != rest.len() {
            calling_convention = convention;
            rest = tail;
            continue;
        }
        match word {
            "dso_local" => properties.dso_local = true,
            "dso_preemptable" => properties.dso_local = false,
            "hidden" => properties.visibility = Visibility::Hidden,
            "protected" => properties.visibility = Visibility::Protected,
            "default" => properties.visibility = Visibility::Default,
            "dllimport" => properties.dll_storage = DllStorage::Import,
            "dllexport" => properties.dll_storage = DllStorage::Export,
            _ if word.starts_with('!') => {
                let node = tokens
                    .get(1)
                    .ok_or_else(|| error(line, "missing function metadata node"))?;
                metadata.push(
                    attachment_field(&format!("{word} {node}"))
                        .ok_or_else(|| error(line, "invalid function metadata"))?,
                );
                rest = rest[word.len()..].trim_start();
                rest = rest[node.len()..].trim_start();
                continue;
            }
            _ => {
                if let Ok(linkage) = word.parse::<Linkage>() {
                    properties.linkage = linkage;
                } else {
                    let mut count = 0;
                    return_attributes.push(take_attribute(&tokens, &mut count, line, spaces)?);
                    for token in &tokens[..count] {
                        rest = rest[token.len()..].trim_start();
                    }
                    continue;
                }
            }
        }
        rest = rest[word.len()..].trim_start();
    }
    let (return_type, consumed) = parse_type(rest).map_err(|err| error(line, err.to_string()))?;
    let after = rest[consumed..].trim_start();
    let after = after
        .strip_prefix('@')
        .ok_or_else(|| error(line, "expected function name"))?;
    let (name, remaining) = split_name(after, "(", line, "function")?;
    let open = after.len() - remaining.len();
    let close = closing_delimiter(after, open, b'(', b')')
        .ok_or_else(|| error(line, "unclosed parameter list"))?;
    let mut parameters = Vec::new();
    let mut variadic = false;
    let contents = after[open + 1..close].trim();
    if !contents.is_empty() {
        let fields = split_top_level(contents, ',');
        for (index, field) in fields.iter().enumerate() {
            let field = field.trim();
            if field == "..." {
                if index + 1 != fields.len() {
                    return Err(error(line, "variadic marker must be last"));
                }
                variadic = true;
                continue;
            }
            let (ty, consumed) = parse_type(field).map_err(|err| error(line, err.to_string()))?;
            let mut tokens = attribute_tokens(field[consumed..].trim(), line)?;
            let name = if tokens.last().is_some_and(|token| token.starts_with('%')) {
                let token = tokens.pop().unwrap();
                Some(parsed_definition_name(
                    &token[1..],
                    line,
                    "parameter",
                    false,
                )?)
            } else {
                None
            };
            let mut attributes = Vec::new();
            let mut groups = Vec::new();
            parse_attribute_suffix(
                &tokens.join(" "),
                line,
                &mut groups,
                &mut attributes,
                spaces,
            )?;
            if !groups.is_empty() {
                return Err(error(line, "parameter cannot reference attribute group"));
            }
            parameters.push((ty, name, attributes));
        }
    }
    let tokens = attribute_tokens(after[close + 1..].trim(), line)?;
    let mut index = 0;
    let mut data = Vec::new();
    let mut attributes = Vec::new();
    let mut attribute_groups = Vec::new();
    while index < tokens.len() {
        let token = tokens[index];
        index += 1;
        match token {
            "unnamed_addr" => properties.unnamed_addr = UnnamedAddr::Global,
            "local_unnamed_addr" => properties.unnamed_addr = UnnamedAddr::Local,
            "section" | "partition" | "gc" => {
                let quoted = tokens
                    .get(index)
                    .ok_or_else(|| error(line, "missing function string property"))?;
                let value = decode_llvm_bytes(quoted)
                    .ok_or_else(|| error(line, "invalid function string property"))?;
                index += 1;
                match token {
                    "section" => properties.section = Some(value),
                    "partition" => properties.partition = Some(value),
                    _ => properties.gc = Some(value),
                }
            }
            "align" => {
                let value = tokens
                    .get(index)
                    .ok_or_else(|| error(line, "missing function alignment"))?;
                properties.alignment = Some(
                    value
                        .parse::<u64>()
                        .map_err(|_| error(line, "invalid function alignment"))?,
                );
                index += 1;
            }
            "comdat" => {
                let tail = if tokens
                    .get(index)
                    .is_some_and(|token| token.starts_with('('))
                {
                    let tail = tokens[index];
                    index += 1;
                    tail
                } else {
                    ""
                };
                comdat = Some(parse_comdat_membership(tail, &name, line)?);
            }
            "prefix" | "prologue" | "personality" => {
                let joined = tokens[index..].join(" ");
                let (ty, consumed) =
                    parse_type(&joined).map_err(|err| error(line, err.to_string()))?;
                let type_tokens = attribute_tokens(&joined[..consumed], line)?.len();
                index += type_tokens;
                let first = *tokens
                    .get(index)
                    .ok_or_else(|| error(line, "missing function data value"))?;
                let begin = index;
                index += 1;
                if matches!(first, "dso_local_equivalent" | "no_cfi") {
                    index += 1;
                } else if matches!(
                    Opcode::from_keyword(first),
                    Some(
                        Opcode::GetElementPtr
                            | Opcode::BitCast
                            | Opcode::AddrSpaceCast
                            | Opcode::IntToPtr
                            | Opcode::PtrToInt
                            | Opcode::Trunc
                            | Opcode::Add
                            | Opcode::Sub
                            | Opcode::Xor
                            | Opcode::ExtractElement
                            | Opcode::InsertElement
                            | Opcode::ShuffleVector
                    )
                ) || first == "ptrauth"
                {
                    while index < tokens.len() && !tokens[index].starts_with('(') {
                        index += 1;
                    }
                    index += 1;
                }
                let source = tokens
                    .get(begin..index)
                    .ok_or_else(|| error(line, "missing function data operand"))?
                    .join(" ");
                let kind = match token {
                    "prefix" => FunctionDataKind::Prefix,
                    "prologue" => FunctionDataKind::Prologue,
                    _ => FunctionDataKind::Personality,
                };
                data.push((kind, ty, source));
            }
            _ if keyword_prefix(token).0 == "prefalign" => {
                // As LLParser's parseOptionalPrefAlignment(): a power of two in parentheses.
                let inner = keyword_prefix(token)
                    .1
                    .strip_prefix('(')
                    .and_then(|rest| rest.strip_suffix(')'))
                    .ok_or_else(|| error(line, "expected '(' after prefalign"))?;
                let value = inner
                    .trim()
                    .parse::<u64>()
                    .ok()
                    .filter(|value| value.is_power_of_two() && *value <= 1 << 32)
                    .ok_or_else(|| error(line, "alignment is not a power of two"))?;
                properties.preferred_alignment = Some(value);
            }
            _ if keyword_prefix(token).0 == "comdat" => {
                comdat = Some(parse_comdat_membership(
                    keyword_prefix(token).1,
                    &name,
                    line,
                )?);
            }
            _ if token.starts_with("addrspace(") && token.ends_with(')') => {
                properties.address_space =
                    address_space_number(&token[10..token.len() - 1], spaces, line)?;
            }
            _ if token.starts_with('#') => attribute_groups.push(
                token[1..]
                    .parse::<u64>()
                    .map_err(|_| error(line, "invalid attribute group"))?,
            ),
            _ if token.starts_with('!') => {
                let node = tokens
                    .get(index)
                    .ok_or_else(|| error(line, "missing function metadata node"))?;
                metadata.push(
                    attachment_field(&format!("{token} {node}"))
                        .ok_or_else(|| error(line, "invalid function metadata"))?,
                );
                index += 1;
            }
            _ => {
                index -= 1;
                attributes.push(take_attribute(&tokens, &mut index, line, spaces)?);
            }
        }
    }
    // LLVM supplies intrinsic parameter contracts even when the declaration
    // omits them. Keep the native graph explicit, so ordinary attribute queries,
    // verification and checked call editing all see the same facts.
    if declaration
        && !crate::llvm_ir::PYTHON_DECLARATIONS.with(std::cell::Cell::get)
        && let Some(facts) = name.as_str().and_then(IntrinsicImmediateParameters::lookup)
    {
        for (index, (_, _, attributes)) in parameters.iter_mut().enumerate() {
            if facts.requires_immediate(index) {
                *attributes = vec![Attribute::Flag(AttributeKind::ImmArg)];
            }
        }
    }
    Ok(ParsedHeader {
        name,
        return_type,
        parameters,
        variadic,
        declaration,
        calling_convention,
        properties,
        comdat,
        data,
        metadata,
        attributes,
        return_attributes,
        attribute_groups,
    })
}

/// Separate a keyword from the following token, which may begin with punctuation
/// rather than whitespace (for example `fneg fast<4 x float>`).
fn keyword_prefix(text: &str) -> (&str, &str) {
    let end = text
        .bytes()
        .take_while(|byte| {
            byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-')
        })
        .count();
    (&text[..end], text[end..].trim_start())
}

fn strip_keyword<'a>(text: &'a str, keyword: &str) -> Option<&'a str> {
    let (head, tail) = keyword_prefix(text);
    (head == keyword).then_some(tail)
}

fn parse_flags(mut rest: &str, line: usize) -> Result<(IntegerFlags, &str), ParseError> {
    let mut flags = IntegerFlags::default();
    loop {
        let (field, tail) = keyword_prefix(rest);
        let flag = match field {
            "nuw" => &mut flags.nuw,
            "nsw" => &mut flags.nsw,
            "exact" => &mut flags.exact,
            "disjoint" => &mut flags.disjoint,
            _ => return Ok((flags, rest)),
        };
        if *flag {
            return Err(error(line, format!("duplicate {field} flag")));
        }
        *flag = true;
        rest = tail;
    }
}

fn parse_cast_flags(
    mut rest: &str,
    line: usize,
) -> Result<(CastFlags, FastMathFlags, &str), ParseError> {
    let mut flags = CastFlags::default();
    let mut fast_math = FastMathFlags::default();
    loop {
        let (field, tail) = keyword_prefix(rest);
        if field == "fast" {
            if fast_math != FastMathFlags::default() {
                return Err(error(line, "duplicate cast flag"));
            }
            fast_math = FastMathFlags::fast();
            rest = tail.trim_start();
            continue;
        }
        let flag = match field {
            "nuw" => &mut flags.nuw,
            "nsw" => &mut flags.nsw,
            "nneg" => &mut flags.nneg,
            "nonnull" => &mut flags.nonnull,
            "reassoc" => &mut fast_math.reassoc,
            "nnan" => &mut fast_math.nnan,
            "ninf" => &mut fast_math.ninf,
            "nsz" => &mut fast_math.nsz,
            "arcp" => &mut fast_math.arcp,
            "contract" => &mut fast_math.contract,
            "afn" => &mut fast_math.afn,
            _ => return Ok((flags, fast_math, rest)),
        };
        if *flag {
            return Err(error(line, "duplicate cast flag"));
        }
        *flag = true;
        rest = tail.trim_start();
    }
}

fn parse_fast_math_flags(
    mut rest: &str,
    _line: usize,
) -> Result<(FastMathFlags, &str), ParseError> {
    let mut flags = FastMathFlags::default();
    loop {
        let (field, tail) = keyword_prefix(rest);
        if field == "fast" {
            flags = FastMathFlags::fast();
            rest = tail.trim_start();
            continue;
        }
        let flag = match field {
            "reassoc" => &mut flags.reassoc,
            "nnan" => &mut flags.nnan,
            "ninf" => &mut flags.ninf,
            "nsz" => &mut flags.nsz,
            "arcp" => &mut flags.arcp,
            "contract" => &mut flags.contract,
            "afn" => &mut flags.afn,
            _ => return Ok((flags, rest)),
        };
        *flag = true;
        rest = tail.trim_start();
    }
}

fn parse_gep_flags(mut rest: &str, line: usize) -> Result<(bool, bool, bool, &str), ParseError> {
    let (mut inbounds, mut nusw, mut nuw) = (false, false, false);
    loop {
        let (field, tail) = keyword_prefix(rest);
        let flag = match field {
            "inbounds" => &mut inbounds,
            "nusw" => &mut nusw,
            "nuw" => &mut nuw,
            _ => return Ok((inbounds, nusw, nuw, rest)),
        };
        if *flag {
            return Err(error(line, format!("duplicate {field} flag")));
        }
        *flag = true;
        rest = tail;
    }
}

fn parse_memory_alignment(field: Option<&&str>, line: usize) -> Result<Option<u64>, ParseError> {
    let Some(field) = field else { return Ok(None) };
    let number = field
        .trim()
        .strip_prefix("align ")
        .ok_or_else(|| error(line, "expected memory alignment"))?;
    let alignment = number
        .parse::<u64>()
        .map_err(|_| error(line, "invalid memory alignment"))?;
    if !crate::llvm_ir::valid_alignment(alignment) {
        return Err(error(line, "invalid memory alignment"));
    }
    Ok(Some(alignment))
}

fn parse_indirect_symbol(
    text: &str,
    line: usize,
    graph: &Module,
) -> Result<Option<ParsedIndirectSymbol>, ParseError> {
    let spaces = module_address_spaces(graph);
    let typed_value = |text: &str, line: usize| context_typed_value(text, line, spaces, graph);
    let Some(after) = text.strip_prefix('@') else {
        return Ok(None);
    };
    let (name, remainder) = split_name(after, "=", line, "global")?;
    let mut body = remainder[1..].trim_start();
    let mut properties = IndirectSymbolProperties::default();
    let kind;
    loop {
        let Some((word, tail)) = body.split_once(char::is_whitespace) else {
            return Ok(None);
        };
        match word {
            "alias" => {
                kind = IndirectSymbolKind::Alias;
                body = tail.trim_start();
                break;
            }
            "ifunc" => {
                kind = IndirectSymbolKind::IFunc;
                body = tail.trim_start();
                break;
            }
            "global" | "constant" => return Ok(None),
            "dso_local" => properties.dso_local = true,
            "dso_preemptable" => properties.dso_local = false,
            "hidden" => properties.visibility = Visibility::Hidden,
            "protected" => properties.visibility = Visibility::Protected,
            "default" => properties.visibility = Visibility::Default,
            "dllimport" => properties.dll_storage = DllStorage::Import,
            "dllexport" => properties.dll_storage = DllStorage::Export,
            "thread_local" => properties.thread_local = Some(ThreadLocalMode::GeneralDynamic),
            "thread_local(localdynamic)" => {
                properties.thread_local = Some(ThreadLocalMode::LocalDynamic)
            }
            "thread_local(initialexec)" => {
                properties.thread_local = Some(ThreadLocalMode::InitialExec)
            }
            "thread_local(localexec)" => properties.thread_local = Some(ThreadLocalMode::LocalExec),
            "unnamed_addr" => properties.unnamed_addr = UnnamedAddr::Global,
            "local_unnamed_addr" => properties.unnamed_addr = UnnamedAddr::Local,
            _ => {
                properties.linkage = match word.parse::<Linkage>() {
                    Ok(linkage) => linkage,
                    Err(_) => return Ok(None),
                }
            }
        }
        body = tail.trim_start();
    }
    let fields = split_top_level(body, ',');
    let first = fields[0].trim();
    // Read the source type before pointer upgrading: pre-3.8 aliases spell
    // the aliasee's type as the pointee of their single typed target operand.
    let (source_type, consumed) = parse_source_type_with_address_spaces(first, spaces)
        .map_err(|err| error(line, err.to_string()))?;
    let legacy_target = first[consumed..].trim();
    let (value_type, target, legacy_pointer, properties_start) = if !legacy_target.is_empty() {
        let Type::TypedPointer {
            pointee,
            address_space,
        } = source_type
        else {
            return Err(error(line, "legacy alias target requires a typed pointer"));
        };
        if kind != IndirectSymbolKind::Alias {
            return Err(error(line, "missing indirect symbol target"));
        }
        let value_type = graph
            .prepare_type(pointee.into_opaque_pointers())
            .map_err(|err| error(line, format!("{err:?}")))?;
        (
            value_type,
            legacy_target,
            Some(Type::Pointer { address_space }),
            1,
        )
    } else {
        if fields.len() < 2 {
            return Err(error(line, "missing indirect symbol target"));
        }
        let value_type = graph
            .prepare_type(source_type.into_opaque_pointers())
            .map_err(|err| error(line, format!("{err:?}")))?;
        (value_type, fields[1].trim(), None, 2)
    };
    let keyword_end = target
        .find(|ch: char| ch.is_whitespace() || ch == '(')
        .unwrap_or(target.len());
    let target_opcode = Opcode::from_keyword(&target[..keyword_end]);
    let (target_type, target) = if let Some(pointer) = legacy_pointer {
        (pointer, target.to_string())
    } else {
        match target_opcode {
            Some(Opcode::BitCast | Opcode::AddrSpaceCast | Opcode::IntToPtr) => {
                let (_, ty) =
                    parse_constant_cast_parts(target[keyword_end..].trim_start(), line, spaces)?;
                (ty, target.to_string())
            }
            Some(Opcode::GetElementPtr) => {
                let (_, operands) = parse_gep_constant_parts(target, line, spaces)?;
                let ty = operands[0].0.clone();
                if operands
                    .iter()
                    .any(|(ty, _)| matches!(ty, Type::Vector { .. }))
                {
                    return Err(error(
                        line,
                        "indirect symbol target must have scalar pointer type",
                    ));
                }
                (ty, target.to_string())
            }
            _ => typed_value(target, line)?,
        }
    };
    if !matches!(target_type, Type::Pointer { .. }) {
        return Err(error(line, "indirect symbol target must have pointer type"));
    }
    let mut metadata = Vec::new();
    for field in fields.into_iter().skip(properties_start) {
        let field = field.trim();
        if let Some(value) = field.strip_prefix("partition ") {
            properties.partition = Some(
                decode_llvm_bytes(value)
                    .ok_or_else(|| error(line, "invalid indirect symbol partition"))?,
            );
        } else if let Some(attachment) = attachment_field(field) {
            metadata.push(attachment);
        } else {
            return Err(error(line, "unsupported indirect symbol property"));
        }
    }
    Ok(Some(ParsedIndirectSymbol {
        name,
        kind,
        value_type,
        target_type,
        target,
        properties,
        metadata,
    }))
}

fn parse_global(text: &str, line: usize, graph: &Module) -> Result<ParsedGlobal, ParseError> {
    let mut comdat = None;
    let spaces = module_address_spaces(graph);
    let after = text
        .strip_prefix('@')
        .ok_or_else(|| error(line, "expected global name"))?;
    let (name, remainder) = split_name(after, "=", line, "global")?;
    let mut body = remainder[1..].trim_start();
    let mut properties = GlobalProperties::default();
    let mut explicit_linkage = false;
    let constant;
    loop {
        if let Some(tail) = strip_keyword(body, "global") {
            constant = false;
            body = tail;
            break;
        }
        if let Some(tail) = strip_keyword(body, "constant") {
            constant = true;
            body = tail;
            break;
        }
        let (word, tail) = body
            .split_once(char::is_whitespace)
            .ok_or_else(|| error(line, "expected global type"))?;
        match word {
            "dso_local" => properties.dso_local = true,
            "dso_preemptable" => properties.dso_local = false,
            "hidden" => properties.visibility = Visibility::Hidden,
            "protected" => properties.visibility = Visibility::Protected,
            "default" => properties.visibility = Visibility::Default,
            "dllimport" => properties.dll_storage = DllStorage::Import,
            "dllexport" => properties.dll_storage = DllStorage::Export,
            "thread_local" => properties.thread_local = Some(ThreadLocalMode::GeneralDynamic),
            "thread_local(localdynamic)" => {
                properties.thread_local = Some(ThreadLocalMode::LocalDynamic)
            }
            "thread_local(initialexec)" => {
                properties.thread_local = Some(ThreadLocalMode::InitialExec)
            }
            "thread_local(localexec)" => properties.thread_local = Some(ThreadLocalMode::LocalExec),
            "unnamed_addr" => properties.unnamed_addr = UnnamedAddr::Global,
            "local_unnamed_addr" => properties.unnamed_addr = UnnamedAddr::Local,
            "externally_initialized" => properties.externally_initialized = true,
            _ if word.starts_with("addrspace(") && word.ends_with(')') => {
                let value = &word[10..word.len() - 1];
                properties.address_space = match value {
                    "\"G\"" => graph.data_layout().globals_address_space(),
                    "\"A\"" => graph.data_layout().alloca_address_space(),
                    "\"P\"" => graph.data_layout().program_address_space(),
                    _ => value
                        .parse::<u32>()
                        .map_err(|_| error(line, "invalid global address space"))?,
                };
            }
            _ => {
                properties.linkage = word
                    .parse::<Linkage>()
                    .map_err(|_| error(line, "unsupported global kind"))?;
                if explicit_linkage {
                    return Err(error(line, "duplicate global linkage"));
                }
                explicit_linkage = true;
            }
        }
        body = tail.trim_start();
    }
    let fields = split_top_level(body, ',');
    let field = fields[0].trim();
    let (ty, consumed) =
        parse_graph_type(field, spaces).map_err(|err| error(line, err.to_string()))?;
    let (initializer, first_attributes) =
        split_global_attribute_suffix(field[consumed..].trim(), true);
    let mut attribute_groups = Vec::new();
    let mut attributes = Vec::new();
    parse_attribute_suffix(
        first_attributes,
        line,
        &mut attribute_groups,
        &mut attributes,
        spaces,
    )?;
    let declaration = initializer.is_empty();
    if declaration
        && (!explicit_linkage
            || !matches!(properties.linkage, Linkage::External | Linkage::ExternWeak))
        || !declaration
            && explicit_linkage
            && matches!(properties.linkage, Linkage::External | Linkage::ExternWeak)
    {
        return Err(error(line, "global initializer does not match declaration"));
    }
    let mut alignment = None;
    let mut metadata = Vec::new();
    for field in fields.into_iter().skip(1) {
        let field = field.trim();
        let quoted_property = ["section ", "partition ", "code_model "]
            .into_iter()
            .find(|prefix| field.starts_with(prefix));
        let (field, trailing_attributes) = if let Some(prefix) = quoted_property {
            let quoted = &field[prefix.len()..];
            let end = quoted_name_end(quoted)
                .ok_or_else(|| error(line, "invalid quoted global property"))?;
            (&field[..prefix.len() + end], quoted[end..].trim())
        } else {
            split_global_attribute_suffix(field, false)
        };
        parse_attribute_suffix(
            trailing_attributes,
            line,
            &mut attribute_groups,
            &mut attributes,
            spaces,
        )?;
        if let Some(attachment) = attachment_field(field) {
            metadata.push(attachment);
        } else if field.starts_with("align ") {
            alignment = parse_memory_alignment(Some(&field), line)?;
        } else if let Some(value) = field.strip_prefix("section ") {
            properties.section = Some(
                decode_llvm_bytes(value).ok_or_else(|| error(line, "invalid global section"))?,
            );
        } else if let Some(value) = field.strip_prefix("partition ") {
            properties.partition = Some(
                decode_llvm_bytes(value).ok_or_else(|| error(line, "invalid global partition"))?,
            );
        } else if let Some(value) = field.strip_prefix("code_model ") {
            let value = decode_llvm_string(value)
                .ok_or_else(|| error(line, "invalid global code model"))?;
            properties.code_model = Some(
                value
                    .parse()
                    .map_err(|_| error(line, "invalid global code model"))?,
            );
        } else if keyword_prefix(field).0 == "comdat" {
            comdat = Some(parse_comdat_membership(
                keyword_prefix(field).1,
                &name,
                line,
            )?);
        } else {
            let flag = match field {
                "no_sanitize_address" => GlobalSanitizer::NoAddress,
                "no_sanitize_hwaddress" => GlobalSanitizer::NoHardwareAddress,
                "sanitize_memtag" => GlobalSanitizer::MemoryTag,
                "sanitize_address_dyninit" => GlobalSanitizer::AddressDynamicInit,
                _ => return Err(error(line, "unsupported global suffix")),
            };
            if !properties.sanitizers.contains(&flag) {
                properties.sanitizers.push(flag);
            }
        }
    }
    Ok(ParsedGlobal {
        name,
        ty,
        constant,
        initializer: (!declaration).then(|| initializer.to_string()),
        alignment,
        properties,
        comdat,
        metadata,
        attribute_groups,
        attributes,
    })
}

fn resolve_constant(
    graph: &mut Module,
    symbols: &HashMap<ValueName, ValueId>,
    ty: Type,
    spelling: &str,
    line: usize,
) -> Result<ValueId, ParseError> {
    let original = resolve_constant_inner(graph, symbols, ty, spelling, line)?;
    if graph.value(original).unwrap().kind != crate::llvm_ir::ValueKind::Constant {
        return Ok(original);
    }
    let result = graph
        .materialize_scalar_constant(original)
        .map_err(|err| error(line, format!("{err:?}")))?;
    if result != original {
        graph
            .prune_parsed_constant_temporary(original, result)
            .map_err(|err| error(line, format!("{err:?}")))?;
    }
    Ok(result)
}

fn resolve_constant_inner(
    graph: &mut Module,
    symbols: &HashMap<ValueName, ValueId>,
    ty: Type,
    spelling: &str,
    line: usize,
) -> Result<ValueId, ParseError> {
    let ty = graph
        .prepare_type(ty)
        .map_err(|err| error(line, format!("{err:?}")))?;
    let spaces = module_address_spaces(graph);
    let spelling = spelling.trim();
    let opcode_end = spelling
        .find(|ch: char| ch.is_whitespace() || ch == '(')
        .unwrap_or(spelling.len());
    let keyword = &spelling[..opcode_end];
    let arguments = spelling[opcode_end..].trim_start();
    let opcode = Opcode::from_keyword(keyword);
    if let Some(name) = spelling.strip_prefix('@') {
        let name = parsed_value_name(name, line, "global", false)?;
        let value = *symbols
            .get(&name)
            .ok_or_else(|| error(line, format!("unknown global @{name}")))?;
        if graph.value(value).unwrap().ty != ty {
            return Err(error(line, "symbol type mismatch"));
        }
        return Ok(value);
    }
    if keyword == "blockaddress" {
        let contents = arguments
            .strip_prefix('(')
            .and_then(|text| text.strip_suffix(')'))
            .ok_or_else(|| error(line, "expected blockaddress argument list"))?;
        let fields = split_top_level(contents, ',');
        let [function_name, block_name] = fields.as_slice() else {
            return Err(error(line, "expected function and block in blockaddress"));
        };
        let function_name = function_name
            .trim()
            .strip_prefix('@')
            .ok_or_else(|| error(line, "expected function in blockaddress"))?;
        let function_name = parsed_value_name(function_name, line, "function", false)?;
        let block_name = block_name
            .trim()
            .strip_prefix('%')
            .ok_or_else(|| error(line, "expected block in blockaddress"))?;
        let block_name = parsed_value_name(block_name, line, "block", false)?;
        let function_value = *symbols
            .get(&function_name)
            .ok_or_else(|| error(line, "unknown blockaddress function"))?;
        let crate::llvm_ir::ValueKind::Function(function) =
            graph.value(function_value).unwrap().kind
        else {
            return Err(error(line, "blockaddress target is not a function"));
        };
        if graph.value(function_value).unwrap().ty != ty {
            return Err(error(line, "blockaddress address space mismatch"));
        }
        let found = graph
            .function(function)
            .unwrap()
            .blocks()
            .iter()
            .copied()
            .find(|&block| {
                graph
                    .value_name(graph.block(block).unwrap().value)
                    .ok()
                    .flatten()
                    == Some(&block_name)
            });
        let block = match found {
            Some(block) => block,
            None if DETACHED_BLOCK_LABELS.with(std::cell::Cell::get)
                && graph.function(function).unwrap().declaration =>
            {
                graph
                    .add_detached_block_label(function, block_name)
                    .map_err(|err| error(line, format!("{err:?}")))?
            }
            None => return Err(error(line, "unknown blockaddress block")),
        };
        return graph
            .add_block_address_constant(function, block)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    if opcode == Some(Opcode::GetElementPtr) {
        return resolve_gep_constant(graph, symbols, ty, spelling, line);
    }
    for (prefix, kind) in [
        (
            "dso_local_equivalent ",
            SymbolModifierKind::DsoLocalEquivalent,
        ),
        ("no_cfi ", SymbolModifierKind::NoCfi),
    ] {
        if let Some(target) = spelling.strip_prefix(prefix) {
            if !matches!(ty, Type::Pointer { .. } | Type::TypedPointer { .. }) {
                return Err(error(line, "symbol modifier requires ptr type"));
            }
            let value = resolve_constant(graph, symbols, ty, target, line)?;
            return graph
                .add_symbol_modifier_constant(kind, value)
                .map_err(|err| error(line, format!("{err:?}")));
        }
    }
    if let Some(contents) = spelling
        .strip_prefix("ptrauth (")
        .and_then(|text| text.strip_suffix(')'))
    {
        if ty != (Type::Pointer { address_space: 0 }) {
            return Err(error(line, "ptrauth requires ptr type"));
        }
        let mut values = Vec::new();
        for field in split_top_level(contents, ',') {
            let (operand_type, source) = context_typed_value(field.trim(), line, spaces, graph)?;
            values.push(resolve_constant(
                graph,
                symbols,
                operand_type,
                &source,
                line,
            )?);
        }
        return graph
            .add_ptrauth_constant(values)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    if let Some(opcode @ (Opcode::ExtractElement | Opcode::InsertElement | Opcode::ShuffleVector)) =
        opcode
    {
        let contents = arguments
            .trim()
            .strip_prefix('(')
            .and_then(|text| text.strip_suffix(')'))
            .ok_or_else(|| error(line, "expected parenthesized vector constant operands"))?;
        let mut operands = Vec::new();
        for field in split_top_level(contents, ',') {
            let (operand_type, spelling) = context_typed_value(field.trim(), line, spaces, graph)?;
            operands.push(resolve_constant(
                graph,
                symbols,
                operand_type,
                &spelling,
                line,
            )?);
        }
        return graph
            .add_vector_operation_constant(ty, opcode, operands)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    if let Some(opcode @ (Opcode::Add | Opcode::Sub | Opcode::Mul | Opcode::Shl | Opcode::Xor)) =
        opcode
    {
        return resolve_binary_constant(graph, symbols, ty, opcode, arguments, line);
    }
    if let Some(opcode @ (Opcode::ICmp | Opcode::FCmp)) = opcode {
        let open = arguments
            .find('(')
            .ok_or_else(|| error(line, "expected comparison constant operands"))?;
        let predicate_text = arguments[..open].trim();
        let predicate = if opcode == Opcode::ICmp {
            ConstantPredicate::Integer(
                predicate_text
                    .parse()
                    .map_err(|_| error(line, "invalid integer comparison predicate"))?,
            )
        } else {
            ConstantPredicate::Floating(
                predicate_text
                    .parse()
                    .map_err(|_| error(line, "invalid floating comparison predicate"))?,
            )
        };
        let contents = arguments[open + 1..]
            .strip_suffix(')')
            .ok_or_else(|| error(line, "unclosed comparison constant"))?;
        let fields = split_top_level(contents, ',');
        let [left, right] = fields.as_slice() else {
            return Err(error(line, "expected two comparison constant operands"));
        };
        let mut operands = Vec::new();
        for field in [left, right] {
            let (operand_type, spelling) = context_typed_value(field.trim(), line, spaces, graph)?;
            if predicate.result_type(&operand_type).as_ref() != Some(&ty) {
                return Err(error(line, "comparison constant result type mismatch"));
            }
            operands.push(resolve_constant(
                graph,
                symbols,
                operand_type,
                &spelling,
                line,
            )?);
        }
        return graph
            .add_compare_constant(predicate, [operands[0], operands[1]])
            .map_err(|err| error(line, format!("{err:?}")));
    }
    if let Some(
        opcode @ (Opcode::Trunc
        | Opcode::BitCast
        | Opcode::AddrSpaceCast
        | Opcode::IntToPtr
        | Opcode::PtrToInt
        | Opcode::PtrToAddr),
    ) = opcode
    {
        let ((source_type, source), destination_type) =
            parse_constant_cast_parts(arguments, line, spaces)?;
        let destination_type = graph
            .prepare_type(destination_type)
            .map_err(|err| error(line, format!("{err:?}")))?;
        if destination_type != ty {
            return Err(error(line, "cast destination type mismatch"));
        }
        let value = resolve_constant(graph, symbols, source_type, &source, line)?;
        return graph
            .add_cast_constant(ty, opcode, value)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    if let Some(constant) = parse_literal_constant(&ty, spelling) {
        return graph
            .add_constant_value(ty, constant)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    let resolved = graph
        .resolve_type(&ty)
        .map_err(|err| error(line, format!("{err:?}")))?
        .clone();
    if let Some(constant) = parse_literal_constant(&resolved, spelling) {
        return graph
            .add_constant_value(ty, constant)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    if let Type::Vector { element, .. } = &resolved
        && let Some(contents) = spelling
            .strip_prefix("splat (")
            .and_then(|text| text.strip_suffix(')'))
    {
        let (actual, source) = context_typed_value(contents, line, spaces, graph)?;
        if actual != **element {
            return Err(error(line, "splat element type mismatch"));
        }
        let value = resolve_constant(graph, symbols, actual, &source, line)?;
        return graph
            .add_splat_constant(ty, value)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    let (contents, field_types): (&str, Vec<Type>) = match &resolved {
        Type::Array { count, element } => {
            let contents = spelling
                .strip_prefix('[')
                .and_then(|text| text.strip_suffix(']'))
                .ok_or_else(|| error(line, "expected array constant"))?;
            let count =
                usize::try_from(*count).map_err(|_| error(line, "array constant too large"))?;
            (contents, vec![*element.clone(); count])
        }
        Type::Vector {
            count,
            scalable: false,
            element,
        } => {
            let contents = spelling
                .strip_prefix('<')
                .and_then(|text| text.strip_suffix('>'))
                .ok_or_else(|| error(line, "expected vector constant"))?;
            let count =
                usize::try_from(*count).map_err(|_| error(line, "vector constant too large"))?;
            (contents, vec![*element.clone(); count])
        }
        Type::Struct {
            fields,
            packed: false,
        } => {
            let contents = spelling
                .strip_prefix('{')
                .and_then(|text| text.strip_suffix('}'))
                .ok_or_else(|| error(line, "expected struct constant"))?;
            (contents, fields.clone())
        }
        Type::Struct {
            fields,
            packed: true,
        } => {
            let contents = spelling
                .strip_prefix("<{")
                .and_then(|text| text.strip_suffix("}>"))
                .ok_or_else(|| error(line, "expected packed struct constant"))?;
            (contents, fields.clone())
        }
        _ => return Err(error(line, "unsupported constant")),
    };
    let fields = if contents.trim().is_empty() {
        Vec::new()
    } else {
        split_top_level(contents, ',')
    };
    if fields.len() != field_types.len() {
        return Err(error(line, "aggregate element count mismatch"));
    }
    let mut elements = Vec::new();
    for (field, expected) in fields.into_iter().zip(field_types) {
        let field = field.trim();
        let (actual, consumed) =
            parse_context_type(field, spaces, graph).map_err(|err| error(line, err.to_string()))?;
        if actual != expected {
            return Err(error(line, "aggregate element type mismatch"));
        }
        let child = field[consumed..].trim();
        if child.is_empty() {
            return Err(error(line, "missing aggregate element"));
        }
        elements.push(resolve_constant(graph, symbols, expected, child, line)?);
    }
    graph
        .add_aggregate_constant(ty, elements)
        .map_err(|err| error(line, format!("{err:?}")))
}

fn parse_constant_cast_parts(
    arguments: &str,
    line: usize,
    spaces: AddressSpaces,
) -> Result<(TypedOperand, Type), ParseError> {
    let contents = arguments
        .strip_prefix('(')
        .and_then(|text| text.strip_suffix(')'))
        .ok_or_else(|| error(line, "expected parenthesized cast operand"))?;
    let (source, destination) = split_top_level_keyword(contents, "to")
        .ok_or_else(|| error(line, "expected cast destination"))?;
    let destination = destination.trim_start();
    let source = typed_value_with_address_spaces(source.trim(), line, spaces)?;
    let (destination_type, consumed) =
        parse_graph_type(destination, spaces).map_err(|err| error(line, err.to_string()))?;
    if !destination[consumed..].trim().is_empty() {
        return Err(error(line, "unexpected cast destination suffix"));
    }
    Ok((source, destination_type))
}

fn parse_gep_constant_parts(
    spelling: &str,
    line: usize,
    spaces: AddressSpaces,
) -> Result<(GepProperties, Vec<TypedOperand>), ParseError> {
    let parse_type = |text: &str| parse_graph_type(text, spaces);
    let rest = spelling
        .strip_prefix("getelementptr")
        .ok_or_else(|| error(line, "expected getelementptr constant"))?
        .trim_start();
    let (inbounds, nusw, nuw, mut rest) = parse_gep_flags(rest, line)?;
    let mut inrange = None;
    if let Some(tail) = rest
        .strip_prefix("inrange")
        .map(str::trim_start)
        .and_then(|tail| tail.strip_prefix('('))
    {
        let close = tail
            .find(')')
            .ok_or_else(|| error(line, "unclosed GEP inrange"))?;
        let fields = split_top_level(&tail[..close], ',');
        let [start, end] = fields.as_slice() else {
            return Err(error(line, "expected GEP inrange bounds"));
        };
        let start = parse_decimal_integer(start.trim())
            .ok_or_else(|| error(line, "invalid GEP inrange start"))?;
        let end = parse_decimal_integer(end.trim())
            .ok_or_else(|| error(line, "invalid GEP inrange end"))?;
        if start >= end {
            return Err(error(line, "GEP inrange end must exceed start"));
        }
        inrange = Some(GepInRange::Range { start, end });
        rest = tail[close + 1..].trim_start();
    }
    let contents = rest
        .strip_prefix('(')
        .and_then(|rest| rest.strip_suffix(')'))
        .ok_or_else(|| error(line, "expected parenthesized GEP operands"))?;
    let fields = split_top_level(contents, ',');
    if fields.len() < 2 {
        return Err(error(line, "expected GEP source type and base"));
    }
    let source = fields[0].trim();
    let (source_element_type, consumed) =
        parse_type(source).map_err(|err| error(line, err.to_string()))?;
    if !source[consumed..].trim().is_empty() {
        return Err(error(line, "unexpected text after GEP source type"));
    }
    let mut operands = Vec::new();
    for (index, field) in fields.iter().skip(1).enumerate() {
        let field = field.trim();
        let field = match field.split_once(char::is_whitespace) {
            Some(("inrange", tail)) => {
                if index == 0 {
                    return Err(error(line, "GEP inrange cannot mark the base pointer"));
                }
                if inrange.replace(GepInRange::Index(index - 1)).is_some() {
                    return Err(error(line, "duplicate GEP inrange constraint"));
                }
                tail.trim_start()
            }
            _ => field,
        };
        let (operand_type, consumed) =
            parse_type(field).map_err(|err| error(line, err.to_string()))?;
        let value_text = field[consumed..].trim();
        if value_text.is_empty() {
            return Err(error(line, "missing GEP operand"));
        }
        operands.push((operand_type, value_text.to_string()));
    }
    Ok((
        GepProperties {
            source_element_type,
            inbounds,
            nusw,
            nuw,
            inrange,
            ptr_add: false,
        },
        operands,
    ))
}

fn resolve_gep_constant(
    graph: &mut Module,
    symbols: &HashMap<ValueName, ValueId>,
    ty: Type,
    spelling: &str,
    line: usize,
) -> Result<ValueId, ParseError> {
    let (properties, sources) =
        parse_gep_constant_parts(spelling, line, module_address_spaces(graph))?;
    let operands = sources
        .into_iter()
        .map(|(ty, source)| resolve_constant(graph, symbols, ty, &source, line))
        .collect::<Result<Vec<_>, _>>()?;
    graph
        .add_gep_constant(ty, properties, operands)
        .map_err(|err| error(line, format!("{err:?}")))
}

fn resolve_binary_constant(
    graph: &mut Module,
    symbols: &HashMap<ValueName, ValueId>,
    ty: Type,
    opcode: Opcode,
    mut rest: &str,
    line: usize,
) -> Result<ValueId, ParseError> {
    let spaces = module_address_spaces(graph);
    let mut flags = IntegerFlags::default();
    loop {
        if let Some(tail) = rest.strip_prefix("nuw ") {
            if flags.nuw {
                return Err(error(line, "duplicate nuw flag"));
            }
            flags.nuw = true;
            rest = tail;
        } else if let Some(tail) = rest.strip_prefix("nsw ") {
            if flags.nsw {
                return Err(error(line, "duplicate nsw flag"));
            }
            flags.nsw = true;
            rest = tail;
        } else {
            break;
        }
    }
    let contents = rest
        .strip_prefix('(')
        .and_then(|rest| rest.strip_suffix(')'))
        .ok_or_else(|| error(line, "expected parenthesized binary operands"))?;
    let fields = split_top_level(contents, ',');
    let [left, right] = fields.as_slice() else {
        return Err(error(line, "expected two binary operands"));
    };
    let mut values = Vec::new();
    for field in [left, right] {
        let field = field.trim();
        let (source_type, consumed) =
            parse_context_type(field, spaces, graph).map_err(|err| error(line, err.to_string()))?;
        if source_type != ty {
            return Err(error(line, "binary operand type mismatch"));
        }
        let spelling = field[consumed..].trim();
        if spelling.is_empty() {
            return Err(error(line, "missing binary operand"));
        }
        values.push(resolve_constant(
            graph,
            symbols,
            source_type,
            spelling,
            line,
        )?);
    }
    graph
        .add_binary_constant(ty, opcode, flags, [values[0], values[1]])
        .map_err(|err| error(line, format!("{err:?}")))
}

// Find a separator outside nested types/expressions and quoted names.
fn split_once_top_level(text: &str, separator: char) -> Option<(&str, &str)> {
    let mut depth = 0_i32;
    let mut quoted = false;
    for (position, ch) in text.char_indices() {
        if ch == '"' {
            quoted = !quoted;
        } else if !quoted {
            if depth == 0 && ch == separator {
                return Some((&text[..position], &text[position + ch.len_utf8()..]));
            }
            match ch {
                '(' | '[' | '{' | '<' => depth += 1,
                ')' | ']' | '}' | '>' => depth -= 1,
                _ => {}
            }
        }
    }
    None
}

// A cast separator is a token, independent of whitespace and of any quoted
// identifiers or nested constant expressions in its source/destination types.
fn split_top_level_keyword<'a>(text: &'a str, keyword: &str) -> Option<(&'a str, &'a str)> {
    let word = |byte: u8| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-');
    let mut depth = 0_i32;
    let mut quoted = false;
    for (position, ch) in text.char_indices() {
        if ch == '"' {
            quoted = !quoted;
        } else if !quoted {
            if depth == 0
                && text[position..].starts_with(keyword)
                && (position == 0
                    || (!word(text.as_bytes()[position - 1])
                        && !matches!(text.as_bytes()[position - 1], b'@' | b'%' | b'!' | b'#')))
                && text
                    .as_bytes()
                    .get(position + keyword.len())
                    .is_none_or(|&byte| !word(byte))
            {
                return Some((&text[..position], &text[position + keyword.len()..]));
            }
            match ch {
                '(' | '[' | '{' | '<' => depth += 1,
                ')' | ']' | '}' | '>' => depth -= 1,
                _ => {}
            }
        }
    }
    None
}

fn parse_switch_cases(mut rest: &str, line: usize) -> Result<Vec<TypedOperand>, ParseError> {
    let mut operands = Vec::new();
    loop {
        rest = rest.trim_start();
        if rest.is_empty() {
            return Ok(operands);
        }
        let (case_type, consumed) = parse_type(rest).map_err(|err| error(line, err.to_string()))?;
        if !matches!(case_type, Type::Integer(_)) {
            return Err(error(line, "switch case requires an integer type"));
        }
        rest = rest[consumed..].trim_start();
        let (case_value, tail) = split_once_top_level(rest, ',')
            .ok_or_else(|| error(line, "expected switch case destination"))?;
        let case_value = case_value.trim();
        if case_value.is_empty() {
            return Err(error(line, "missing switch case value"));
        }
        operands.push((case_type, case_value.to_string()));
        rest = tail.trim_start();
        let (target_type, consumed) =
            parse_type(rest).map_err(|err| error(line, err.to_string()))?;
        if target_type != Type::Label {
            return Err(error(line, "switch case destination must be a label"));
        }
        rest = rest[consumed..].trim_start();
        let end = if let Some(quoted) = rest.strip_prefix('%').filter(|s| s.starts_with('"')) {
            1 + quoted_name_end(quoted)
                .ok_or_else(|| error(line, "unterminated switch destination name"))?
        } else {
            rest.find(char::is_whitespace).unwrap_or(rest.len())
        };
        let target = &rest[..end];
        if !target.starts_with('%') {
            return Err(error(line, "expected named switch destination"));
        }
        operands.push((Type::Label, target.to_string()));
        rest = &rest[end..];
    }
}

struct ParsedAtomicSuffix {
    operand: String,
    scope: Option<Vec<u8>>,
    orderings: Vec<AtomicOrdering>,
}

fn parse_atomic_suffix(
    text: &str,
    count: usize,
    line: usize,
) -> Result<ParsedAtomicSuffix, ParseError> {
    let mut tokens = attribute_tokens(text, line)?;
    let mut orderings = Vec::new();
    for _ in 0..count {
        let text = tokens
            .pop()
            .ok_or_else(|| error(line, "missing atomic ordering"))?;
        orderings.push(
            text.parse::<AtomicOrdering>()
                .map_err(|_| error(line, "invalid atomic ordering"))?,
        );
    }
    orderings.reverse();
    let scope = if tokens
        .last()
        .is_some_and(|text| text.starts_with("syncscope("))
    {
        let token = tokens.pop().unwrap();
        let quoted = token
            .strip_prefix("syncscope(")
            .and_then(|text| text.strip_suffix(')'))
            .ok_or_else(|| error(line, "invalid synchronization scope"))?;
        Some(
            decode_llvm_bytes(quoted)
                .ok_or_else(|| error(line, "invalid synchronization scope name"))?,
        )
    } else {
        None
    };
    Ok(ParsedAtomicSuffix {
        operand: tokens.join(" "),
        scope,
        orderings,
    })
}

fn call_argument_start(text: &str) -> Option<usize> {
    let mut quoted = false;
    let mut first = None;
    for (index, ch) in text.char_indices() {
        if ch == '"' {
            quoted = !quoted;
        } else if ch == '(' && !quoted {
            first = Some(index);
            break;
        }
    }
    let mut open = first?;
    loop {
        let close = closing_delimiter(text, open, b'(', b')')?;
        let tail = text[close + 1..].trim_start();
        if tail.starts_with('(') {
            open = text.len() - tail.len();
        } else {
            return Some(open);
        }
    }
}

fn parse_inline_asm(text: &str, line: usize) -> Result<InlineAsmProperties, ParseError> {
    let body = text
        .strip_prefix("asm ")
        .ok_or_else(|| error(line, "expected inline assembly"))?;
    let fields = split_top_level(body, ',');
    let [assembly, constraints] = fields.as_slice() else {
        return Err(error(line, "expected assembly string and constraints"));
    };
    let quote = assembly
        .find('"')
        .ok_or_else(|| error(line, "missing assembly string"))?;
    let mut properties = InlineAsmProperties::default();
    for flag in assembly[..quote].split_whitespace() {
        match flag {
            "sideeffect" if !properties.side_effects => properties.side_effects = true,
            "alignstack" if !properties.align_stack => properties.align_stack = true,
            "inteldialect" if properties.dialect == AsmDialect::Att => {
                properties.dialect = AsmDialect::Intel
            }
            "unwind" if !properties.can_unwind => properties.can_unwind = true,
            _ => return Err(error(line, "invalid or duplicate inline assembly flag")),
        }
    }
    properties.assembly = decode_llvm_bytes(assembly[quote..].trim())
        .ok_or_else(|| error(line, "invalid assembly string"))?;
    properties.constraints = decode_llvm_bytes(constraints.trim())
        .ok_or_else(|| error(line, "invalid assembly constraints"))?;
    Ok(properties)
}

fn parse_instruction(
    text: &str,
    line: usize,
    graph: &Module,
) -> Result<ParsedInstruction, ParseError> {
    let spaces = module_address_spaces(graph);
    let parse_type = |text: &str| parse_context_type(text, spaces, graph);
    let typed_value = |text: &str, line: usize| context_typed_value(text, line, spaces, graph);
    let mut metadata = Vec::new();
    let mut body_len = text.len();
    for field in split_top_level(text, ',').into_iter().rev() {
        let Some(attachment) = attachment_field(field.trim()) else {
            break;
        };
        if body_len <= field.len() {
            break;
        }
        body_len -= field.len() + 1;
        metadata.push(attachment);
    }
    metadata.reverse();
    let text = text[..body_len].trim_end();
    let (name, body) = if let Some(after) = text.strip_prefix('%') {
        let (name, rest) = split_name(after, "=", line, "result")?;
        (Some(name), rest[1..].trim_start())
    } else {
        (None, text)
    };
    let (tail_kind, body) = if let Some(rest) = strip_keyword(body, "tail") {
        (TailCallKind::Tail, rest)
    } else if let Some(rest) = strip_keyword(body, "musttail") {
        (TailCallKind::MustTail, rest)
    } else if let Some(rest) = strip_keyword(body, "notail") {
        (TailCallKind::NoTail, rest)
    } else {
        (TailCallKind::None, body)
    };
    let (spelling, rest) = keyword_prefix(body);
    if spelling.is_empty() {
        return Err(error(line, "empty instruction"));
    }
    let opcode = Opcode::from_keyword(spelling).ok_or_else(|| {
        error(
            line,
            format!("unknown LLVM instruction opcode {spelling:?}"),
        )
    })?;
    if tail_kind != TailCallKind::None && opcode != Opcode::Call {
        return Err(error(line, "tail marker requires call"));
    }
    let mut flags = IntegerFlags::default();
    let mut fast_math_flags = FastMathFlags::default();
    let mut cast_flags = CastFlags::default();
    let mut icmp_properties = None;
    let mut fcmp_properties = None;
    let mut gep_properties = None;
    let mut aggregate_indices = None;
    let mut memory_properties = None;
    let mut landing_pad_properties = None;
    let mut catch_switch_properties = None;
    let mut fence_properties = None;
    let mut cmpxchg_properties = None;
    let mut atomic_rmw_properties = None;
    let mut sync_scope = None;
    let mut alloca_properties = None;
    let mut call_properties = None;
    let mut call_attribute_groups = Vec::new();
    let (result_type, operands) = match opcode {
        Opcode::Unreachable if rest.is_empty() => (None, Vec::new()),
        Opcode::Ret if rest == "void" => (None, Vec::new()),
        Opcode::Ret => (None, vec![typed_value(rest, line)?]),
        Opcode::Br => {
            let fields = split_top_level(rest, ',');
            match fields.as_slice() {
                [target] => {
                    let target = typed_value(target.trim(), line)?;
                    if target.0 != Type::Label {
                        return Err(error(line, "branch destination must be a label"));
                    }
                    (None, vec![target])
                }
                [condition, yes, no] => {
                    let condition = typed_value(condition.trim(), line)?;
                    let yes = typed_value(yes.trim(), line)?;
                    let no = typed_value(no.trim(), line)?;
                    if condition.0 != Type::Integer(1)
                        || yes.0 != Type::Label
                        || no.0 != Type::Label
                    {
                        return Err(error(line, "branch operand types are invalid"));
                    }
                    (None, vec![condition, yes, no])
                }
                _ => return Err(error(line, "expected branch operands")),
            }
        }
        Opcode::Switch => {
            let (header, cases) = split_once_top_level(rest, '[')
                .ok_or_else(|| error(line, "expected switch case list"))?;
            let cases = cases
                .trim()
                .strip_suffix(']')
                .ok_or_else(|| error(line, "unclosed switch case list"))?;
            let fields = split_top_level(header.trim(), ',');
            let [condition, default] = fields.as_slice() else {
                return Err(error(
                    line,
                    "expected switch condition and default destination",
                ));
            };
            let condition = typed_value(condition.trim(), line)?;
            let default = typed_value(default.trim(), line)?;
            if !matches!(condition.0, Type::Integer(_)) || default.0 != Type::Label {
                return Err(error(
                    line,
                    "invalid switch condition or default destination",
                ));
            }
            let mut operands = vec![condition.clone(), default];
            let cases = parse_switch_cases(cases, line)?;
            if cases.iter().step_by(2).any(|(ty, _)| *ty != condition.0) {
                return Err(error(line, "switch case type mismatch"));
            }
            operands.extend(cases);
            (None, operands)
        }
        Opcode::IndirectBr => {
            let fields = split_top_level(rest, ',');
            let [address, targets] = fields.as_slice() else {
                return Err(error(line, "expected indirectbr address and destinations"));
            };
            let address = typed_value(address.trim(), line)?;
            if !matches!(address.0, Type::Pointer { .. } | Type::TypedPointer { .. }) {
                return Err(error(line, "indirectbr address must be a pointer"));
            }
            let contents = targets
                .trim()
                .strip_prefix('[')
                .and_then(|text| text.strip_suffix(']'))
                .ok_or_else(|| error(line, "expected bracketed indirectbr destinations"))?;
            let mut operands = vec![address];
            if !contents.trim().is_empty() {
                for target in split_top_level(contents, ',') {
                    let target = typed_value(target.trim(), line)?;
                    if target.0 != Type::Label {
                        return Err(error(line, "indirectbr destination must be a label"));
                    }
                    operands.push(target);
                }
            }
            (None, operands)
        }
        Opcode::Phi => {
            let (parsed, rest) = parse_fast_math_flags(rest, line)?;
            fast_math_flags = parsed;
            let (ty, consumed) = parse_type(rest).map_err(|err| error(line, err.to_string()))?;
            let mut operands = Vec::new();
            let incoming = rest[consumed..].trim();
            let fields = if incoming.is_empty() {
                Vec::new()
            } else {
                split_top_level(incoming, ',')
            };
            for field in fields {
                let contents = field
                    .trim()
                    .strip_prefix('[')
                    .and_then(|text| text.strip_suffix(']'))
                    .ok_or_else(|| error(line, "expected phi incoming pair"))?;
                let fields = split_top_level(contents, ',');
                let [value, block] = fields.as_slice() else {
                    return Err(error(line, "expected phi value and block"));
                };
                operands.push((ty.clone(), value.trim().to_string()));
                operands.push((Type::Label, block.trim().to_string()));
            }
            (Some(ty), operands)
        }
        Opcode::ICmp => {
            let (samesign, rest) = if let Some(tail) = rest.strip_prefix("samesign ") {
                (true, tail)
            } else {
                (false, rest)
            };
            let (spelling, tail) = rest
                .split_once(char::is_whitespace)
                .ok_or_else(|| error(line, "expected comparison predicate and operands"))?;
            let predicate = spelling
                .parse::<IcmpPredicate>()
                .map_err(|_| error(line, "unknown icmp predicate"))?;
            icmp_properties = Some(IcmpProperties {
                predicate,
                samesign,
            });
            let tail = tail.trim_start();
            let (ty, consumed) = parse_type(tail).map_err(|err| error(line, err.to_string()))?;
            let result = match &ty {
                Type::Integer(_) | Type::Pointer { .. } | Type::TypedPointer { .. } => {
                    Type::Integer(1)
                }
                Type::Vector {
                    count,
                    scalable,
                    element,
                } if matches!(
                    element.as_ref(),
                    Type::Integer(_) | Type::Pointer { .. } | Type::TypedPointer { .. }
                ) =>
                {
                    Type::Vector {
                        count: *count,
                        scalable: *scalable,
                        element: Box::new(Type::Integer(1)),
                    }
                }
                _ => return Err(error(line, "icmp requires integer or pointer operands")),
            };
            let fields = split_top_level(tail[consumed..].trim(), ',');
            let [left, right] = fields.as_slice() else {
                return Err(error(line, "expected two comparison operands"));
            };
            (
                Some(result),
                vec![(ty.clone(), left.trim().into()), (ty, right.trim().into())],
            )
        }
        Opcode::FCmp => {
            let (math_flags, rest) = parse_fast_math_flags(rest, line)?;
            let (spelling, tail) = rest.split_once(char::is_whitespace).ok_or_else(|| {
                error(line, "expected floating comparison predicate and operands")
            })?;
            let predicate = spelling
                .parse::<FcmpPredicate>()
                .map_err(|_| error(line, "unknown fcmp predicate"))?;
            fcmp_properties = Some(FcmpProperties {
                predicate,
                flags: math_flags,
            });
            let tail = tail.trim_start();
            let (ty, consumed) = parse_type(tail).map_err(|err| error(line, err.to_string()))?;
            let result = floating_comparison_type(&ty)
                .ok_or_else(|| error(line, "fcmp requires floating operands"))?;
            let fields = split_top_level(tail[consumed..].trim(), ',');
            let [left, right] = fields.as_slice() else {
                return Err(error(line, "expected two comparison operands"));
            };
            (
                Some(result),
                vec![(ty.clone(), left.trim().into()), (ty, right.trim().into())],
            )
        }
        Opcode::FNeg => {
            let (parsed, rest) = parse_fast_math_flags(rest, line)?;
            fast_math_flags = parsed;
            let operand = typed_value(rest, line)?;
            if !floating_type(&operand.0) {
                return Err(error(line, "fneg requires floating operand"));
            }
            (Some(operand.0.clone()), vec![operand])
        }
        Opcode::FAdd | Opcode::FSub | Opcode::FMul | Opcode::FDiv | Opcode::FRem => {
            let (parsed, rest) = parse_fast_math_flags(rest, line)?;
            fast_math_flags = parsed;
            let (ty, consumed) = parse_type(rest).map_err(|err| error(line, err.to_string()))?;
            if !floating_type(&ty) {
                return Err(error(
                    line,
                    "floating arithmetic requires floating operands",
                ));
            }
            let fields = split_top_level(rest[consumed..].trim(), ',');
            let [left, right] = fields.as_slice() else {
                return Err(error(line, "expected two arithmetic operands"));
            };
            (
                Some(ty.clone()),
                vec![(ty.clone(), left.trim().into()), (ty, right.trim().into())],
            )
        }
        Opcode::Select => {
            let (parsed, rest) = parse_fast_math_flags(rest, line)?;
            fast_math_flags = parsed;
            let fields = split_top_level(rest, ',');
            let [condition, yes, no] = fields.as_slice() else {
                return Err(error(line, "expected select condition and two values"));
            };
            let condition = typed_value(condition.trim(), line)?;
            let yes = typed_value(yes.trim(), line)?;
            let no = typed_value(no.trim(), line)?;
            let vector_condition = matches!((&condition.0, &yes.0),
                (Type::Vector { count: a, scalable: sa, element }, Type::Vector { count: b, scalable: sb, .. })
                    if a == b && sa == sb && **element == Type::Integer(1));
            if !(condition.0 == Type::Integer(1) || vector_condition) || yes.0 != no.0 {
                return Err(error(line, "select operand types are invalid"));
            }
            (Some(yes.0.clone()), vec![condition, yes, no])
        }
        Opcode::Freeze => {
            let value = typed_value(rest, line)?;
            (Some(value.0.clone()), vec![value])
        }
        Opcode::ExtractValue | Opcode::InsertValue => {
            let fields = split_top_level(rest, ',');
            let aggregate = typed_value(
                fields
                    .first()
                    .ok_or_else(|| error(line, "missing aggregate operand"))?
                    .trim(),
                line,
            )?;
            let mut index_start = 1;
            let mut operands = vec![aggregate.clone()];
            if opcode == Opcode::InsertValue {
                let member = typed_value(
                    fields
                        .get(1)
                        .ok_or_else(|| error(line, "missing inserted value"))?
                        .trim(),
                    line,
                )?;
                operands.push(member);
                index_start = 2;
            }
            let indices = fields
                .iter()
                .skip(index_start)
                .map(|field| {
                    field
                        .trim()
                        .parse::<u64>()
                        .map_err(|_| error(line, "invalid aggregate index"))
                })
                .collect::<Result<Vec<_>, _>>()?;
            let member_type = graph
                .aggregate_member_type(&aggregate.0, &indices)
                .map_err(|err| error(line, format!("{err:?}")))?;
            let result = if opcode == Opcode::InsertValue {
                if operands[1].0 != member_type {
                    return Err(error(line, "inserted value type mismatch"));
                }
                aggregate.0
            } else {
                member_type
            };
            aggregate_indices = Some(indices);
            (Some(result), operands)
        }
        Opcode::ExtractElement | Opcode::InsertElement | Opcode::ShuffleVector => {
            let fields = split_top_level(rest, ',');
            let expected_count = if opcode == Opcode::ExtractElement {
                2
            } else {
                3
            };
            if fields.len() != expected_count {
                return Err(error(line, "wrong number of vector operands"));
            }
            let operands = fields
                .iter()
                .map(|field| typed_value(field.trim(), line))
                .collect::<Result<Vec<_>, _>>()?;
            let Type::Vector {
                count: _,
                scalable,
                element,
            } = &operands[0].0
            else {
                return Err(error(line, "expected vector operand"));
            };
            let result = match opcode {
                Opcode::ExtractElement => {
                    if !matches!(operands[1].0, Type::Integer(_)) {
                        return Err(error(line, "vector index must be an integer"));
                    }
                    *element.clone()
                }
                Opcode::InsertElement => {
                    if operands[1].0 != **element || !matches!(operands[2].0, Type::Integer(_)) {
                        return Err(error(line, "invalid inserted element or index type"));
                    }
                    operands[0].0.clone()
                }
                Opcode::ShuffleVector => {
                    if operands[1].0 != operands[0].0 {
                        return Err(error(line, "shuffle vectors must have the same type"));
                    }
                    let Type::Vector {
                        count: mask_count,
                        scalable: mask_scalable,
                        element: mask_element,
                    } = &operands[2].0
                    else {
                        return Err(error(line, "shuffle mask must be a vector"));
                    };
                    if *mask_scalable != *scalable || **mask_element != Type::Integer(32) {
                        return Err(error(line, "invalid shuffle mask type"));
                    }
                    Type::Vector {
                        count: *mask_count,
                        scalable: *scalable,
                        element: element.clone(),
                    }
                }
                _ => unreachable!(),
            };
            (Some(result), operands)
        }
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
        | Opcode::AddrSpaceCast => {
            let (parsed, parsed_fast, rest) = parse_cast_flags(rest, line)?;
            fast_math_flags = parsed_fast;
            cast_flags = parsed;
            let (source, destination) = split_top_level_keyword(rest, "to")
                .ok_or_else(|| error(line, "expected cast destination"))?;
            let source = typed_value(source.trim(), line)?;
            let destination = destination.trim();
            let (ty, consumed) =
                parse_type(destination).map_err(|err| error(line, err.to_string()))?;
            if !destination[consumed..].trim().is_empty() {
                return Err(error(line, "unexpected text after cast destination"));
            }
            (Some(ty), vec![source])
        }
        Opcode::GetElementPtr => {
            let (inbounds, nusw, nuw, tail) = parse_gep_flags(rest, line)?;
            let fields = split_top_level(tail, ',');
            let [source, base, indices @ ..] = fields.as_slice() else {
                return Err(error(line, "expected GEP source type and base pointer"));
            };
            let source = source.trim();
            let (source_element_type, consumed) =
                parse_type(source).map_err(|err| error(line, err.to_string()))?;
            if !source[consumed..].trim().is_empty() {
                return Err(error(line, "unexpected text after GEP source type"));
            }
            let base = typed_value(base.trim(), line)?;
            let mut shape = gep_shape(&base.0, true)
                .ok_or_else(|| error(line, "GEP base must be a pointer or vector of pointers"))?;
            let address_space = match &base.0 {
                Type::Pointer { address_space } => *address_space,
                Type::Vector { element, .. } => match element.as_ref() {
                    Type::Pointer { address_space } => *address_space,
                    _ => unreachable!(),
                },
                _ => unreachable!(),
            };
            let mut operands = vec![base];
            for field in indices.iter() {
                let field = field.trim();
                let operand = typed_value(field, line)?;
                let index_shape = gep_shape(&operand.0, false).ok_or_else(|| {
                    error(line, "GEP index must be an integer or vector of integers")
                })?;
                if let Some(index_shape) = index_shape {
                    if shape.is_some_and(|shape| shape != index_shape) {
                        return Err(error(line, "GEP vector lane mismatch"));
                    }
                    shape = Some(index_shape);
                }
                operands.push(operand);
            }
            let result_type = match shape {
                Some((count, scalable)) => Type::Vector {
                    count,
                    scalable,
                    element: Box::new(Type::Pointer { address_space }),
                },
                None => Type::Pointer { address_space },
            };
            gep_properties = Some(GepProperties {
                source_element_type,
                inbounds,
                nusw,
                nuw,
                inrange: None,
                ptr_add: false,
            });
            (Some(result_type), operands)
        }
        Opcode::Load | Opcode::Store => {
            let mut tail = rest;
            let mut volatile = false;
            let mut atomic = false;
            let mut elementwise = false;
            loop {
                if let Some(next) = strip_keyword(tail, "atomic") {
                    if atomic {
                        return Err(error(line, "duplicate atomic marker"));
                    }
                    atomic = true;
                    tail = next;
                } else if let Some(next) = strip_keyword(tail, "volatile") {
                    if volatile {
                        return Err(error(line, "duplicate volatile marker"));
                    }
                    volatile = true;
                    tail = next;
                } else if let Some(next) = strip_keyword(tail, "elementwise") {
                    if elementwise {
                        return Err(error(line, "duplicate elementwise marker"));
                    }
                    elementwise = true;
                    tail = next;
                } else {
                    break;
                }
            }
            if elementwise && !atomic {
                return Err(error(line, "elementwise access requires atomic"));
            }
            let fields = split_top_level(tail, ',');
            if !(2..=3).contains(&fields.len()) {
                return Err(error(line, "expected memory value and pointer"));
            }
            let alignment = parse_memory_alignment(fields.get(2), line)?;
            let suffix = if atomic {
                parse_atomic_suffix(fields[1].trim(), 1, line)?
            } else {
                ParsedAtomicSuffix {
                    operand: fields[1].trim().to_string(),
                    scope: None,
                    orderings: Vec::new(),
                }
            };
            sync_scope = suffix.scope;
            let pointer = typed_value(&suffix.operand, line)?;
            if !matches!(pointer.0, Type::Pointer { .. } | Type::TypedPointer { .. }) {
                return Err(error(line, "memory access requires pointer"));
            }
            memory_properties = Some(MemoryProperties {
                volatile,
                alignment,
                atomic: atomic.then(|| AtomicAccess {
                    ordering: suffix.orderings[0],
                    sync_scope: None,
                    elementwise,
                }),
            });
            if opcode == Opcode::Load {
                let source = fields[0].trim();
                let (ty, consumed) =
                    parse_type(source).map_err(|err| error(line, err.to_string()))?;
                if !source[consumed..].trim().is_empty() {
                    return Err(error(line, "unexpected value after load type"));
                }
                (Some(ty), vec![pointer])
            } else {
                let value = typed_value(fields[0].trim(), line)?;
                (None, vec![value, pointer])
            }
        }
        Opcode::CatchSwitch | Opcode::CatchPad | Opcode::CleanupPad => {
            let tokens = attribute_tokens(rest, line)?;
            if tokens.len() < 3 || tokens[0] != "within" {
                return Err(error(line, "expected funclet parent and arguments"));
            }
            let mut operands = vec![(Type::Token, tokens[1].to_string())];
            let inputs = tokens[2]
                .strip_prefix('[')
                .and_then(|text| text.strip_suffix(']'))
                .ok_or_else(|| error(line, "expected funclet operand list"))?
                .trim();
            if !inputs.is_empty() {
                for input in split_top_level(inputs, ',') {
                    let operand = typed_value(input.trim(), line)?;
                    if opcode == Opcode::CatchSwitch && operand.0 != Type::Label {
                        return Err(error(line, "catchswitch handler must be a label"));
                    }
                    operands.push(operand);
                }
            }
            if opcode == Opcode::CatchSwitch {
                let unwind_to_caller = match &tokens[3..] {
                    ["unwind", "to", "caller"] => true,
                    ["unwind", "label", destination] => {
                        operands.push((Type::Label, destination.to_string()));
                        false
                    }
                    _ => return Err(error(line, "expected catchswitch unwind destination")),
                };
                catch_switch_properties = Some(CatchSwitchProperties { unwind_to_caller });
            } else if tokens.len() != 3 {
                return Err(error(line, "unexpected funclet pad suffix"));
            }
            (Some(Type::Token), operands)
        }
        Opcode::CatchRet => {
            let tokens = attribute_tokens(rest, line)?;
            let ["from", pad, "to", "label", destination] = tokens.as_slice() else {
                return Err(error(line, "expected catchret pad and destination"));
            };
            (
                None,
                vec![
                    (Type::Token, pad.to_string()),
                    (Type::Label, destination.to_string()),
                ],
            )
        }
        Opcode::CleanupRet => {
            let tokens = attribute_tokens(rest, line)?;
            let operands = match tokens.as_slice() {
                ["from", pad, "unwind", "to", "caller"] => vec![(Type::Token, pad.to_string())],
                ["from", pad, "unwind", "label", destination] => vec![
                    (Type::Token, pad.to_string()),
                    (Type::Label, destination.to_string()),
                ],
                _ => {
                    return Err(error(
                        line,
                        "expected cleanupret pad and unwind destination",
                    ));
                }
            };
            (None, operands)
        }
        Opcode::Resume => (None, vec![typed_value(rest, line)?]),
        Opcode::LandingPad => {
            let (ty, consumed) = parse_type(rest).map_err(|err| error(line, err.to_string()))?;
            let tokens = attribute_tokens(rest[consumed..].trim(), line)?;
            let mut cleanup = false;
            let mut clauses = Vec::new();
            let mut operands = Vec::new();
            let mut index = 0;
            while index < tokens.len() {
                let kind = match tokens[index] {
                    "cleanup" => {
                        if cleanup {
                            return Err(error(line, "duplicate landingpad cleanup"));
                        }
                        cleanup = true;
                        index += 1;
                        continue;
                    }
                    "catch" => LandingPadClause::Catch,
                    "filter" => LandingPadClause::Filter,
                    _ => return Err(error(line, "expected landingpad cleanup or clause")),
                };
                index += 1;
                let begin = index;
                while index < tokens.len()
                    && !matches!(tokens[index], "cleanup" | "catch" | "filter")
                {
                    index += 1;
                }
                operands.push(typed_value(&tokens[begin..index].join(" "), line)?);
                clauses.push(kind);
            }
            landing_pad_properties = Some(LandingPadProperties { cleanup, clauses });
            (Some(ty), operands)
        }
        Opcode::VAArg => {
            let fields = split_top_level(rest, ',');
            let [pointer, result] = fields.as_slice() else {
                return Err(error(line, "expected va_arg pointer and result type"));
            };
            let pointer = typed_value(pointer.trim(), line)?;
            let result = result.trim();
            let (ty, consumed) = parse_type(result).map_err(|err| error(line, err.to_string()))?;
            if !result[consumed..].trim().is_empty() {
                return Err(error(line, "unexpected va_arg result suffix"));
            }
            (Some(ty), vec![pointer])
        }
        Opcode::Fence => {
            let suffix = parse_atomic_suffix(rest, 1, line)?;
            if !suffix.operand.is_empty() {
                return Err(error(line, "unexpected fence operands"));
            }
            sync_scope = suffix.scope;
            fence_properties = Some(FenceProperties {
                ordering: suffix.orderings[0],
                sync_scope: None,
            });
            (None, Vec::new())
        }
        Opcode::CmpXchg => {
            let mut tail = rest;
            let mut weak = false;
            let mut volatile = false;
            loop {
                if let Some(next) = strip_keyword(tail, "weak") {
                    if weak {
                        return Err(error(line, "duplicate weak marker"));
                    }
                    weak = true;
                    tail = next;
                } else if let Some(next) = strip_keyword(tail, "volatile") {
                    if volatile {
                        return Err(error(line, "duplicate volatile marker"));
                    }
                    volatile = true;
                    tail = next;
                } else {
                    break;
                }
            }
            let fields = split_top_level(tail, ',');
            if !(3..=4).contains(&fields.len()) {
                return Err(error(
                    line,
                    "expected cmpxchg pointer, comparison, and replacement",
                ));
            }
            let pointer = typed_value(fields[0].trim(), line)?;
            let old = typed_value(fields[1].trim(), line)?;
            let suffix = parse_atomic_suffix(fields[2].trim(), 2, line)?;
            let new = typed_value(&suffix.operand, line)?;
            if old.0 != new.0 {
                return Err(error(line, "cmpxchg value types differ"));
            }
            let result = Type::Struct {
                fields: vec![old.0.clone(), Type::Integer(1)],
                packed: false,
            };
            sync_scope = suffix.scope;
            cmpxchg_properties = Some(CmpXchgProperties {
                weak,
                volatile,
                success: suffix.orderings[0],
                failure: suffix.orderings[1],
                sync_scope: None,
                alignment: parse_memory_alignment(fields.get(3), line)?,
            });
            (Some(result), vec![pointer, old, new])
        }
        Opcode::AtomicRmw => {
            let mut tail = rest;
            let mut volatile = false;
            let mut elementwise = false;
            loop {
                if let Some(next) = strip_keyword(tail, "volatile") {
                    if volatile {
                        return Err(error(line, "duplicate volatile marker"));
                    }
                    volatile = true;
                    tail = next;
                } else if let Some(next) = strip_keyword(tail, "elementwise") {
                    if elementwise {
                        return Err(error(line, "duplicate elementwise marker"));
                    }
                    elementwise = true;
                    tail = next;
                } else {
                    break;
                }
            }
            let (operation, tail) = keyword_prefix(tail);
            let operation = operation
                .parse::<AtomicRmwOperation>()
                .map_err(|_| error(line, "invalid atomicrmw operation"))?;
            let fields = split_top_level(tail, ',');
            if !(2..=3).contains(&fields.len()) {
                return Err(error(line, "expected atomicrmw pointer and value"));
            }
            let pointer = typed_value(fields[0].trim(), line)?;
            let suffix = parse_atomic_suffix(fields[1].trim(), 1, line)?;
            let value = typed_value(&suffix.operand, line)?;
            sync_scope = suffix.scope;
            atomic_rmw_properties = Some(AtomicRmwProperties {
                operation,
                volatile,
                atomic: AtomicAccess {
                    ordering: suffix.orderings[0],
                    sync_scope: None,
                    elementwise,
                },
                alignment: parse_memory_alignment(fields.get(2), line)?,
            });
            (Some(value.0.clone()), vec![pointer, value])
        }
        Opcode::Alloca => {
            let fields = split_top_level(rest, ',');
            let mut head = fields
                .first()
                .ok_or_else(|| error(line, "missing allocated type"))?
                .trim();
            let mut inalloca = false;
            let mut swifterror = false;
            loop {
                if let Some(tail) = strip_keyword(head, "inalloca") {
                    if inalloca {
                        return Err(error(line, "duplicate inalloca flag"));
                    }
                    inalloca = true;
                    head = tail;
                } else if let Some(tail) = strip_keyword(head, "swifterror") {
                    if swifterror {
                        return Err(error(line, "duplicate swifterror flag"));
                    }
                    swifterror = true;
                    head = tail;
                } else {
                    break;
                }
            }
            let (allocated_type, consumed) =
                parse_type(head).map_err(|err| error(line, err.to_string()))?;
            if !head[consumed..].trim().is_empty() {
                return Err(error(line, "unexpected text after allocated type"));
            }
            let mut count = None;
            let mut alignment = None;
            let mut address_space = None;
            for field in fields.iter().skip(1) {
                let field = field.trim();
                if field.starts_with("align ") {
                    if alignment.is_some() {
                        return Err(error(line, "duplicate alloca alignment"));
                    }
                    alignment = parse_memory_alignment(Some(&field), line)?;
                } else if let Some(number) = field
                    .strip_prefix("addrspace(")
                    .and_then(|field| field.strip_suffix(')'))
                {
                    if address_space.is_some() {
                        return Err(error(line, "duplicate alloca address space"));
                    }
                    address_space = Some(address_space_number(number, spaces, line)?);
                } else if count.is_none() {
                    let operand = typed_value(field, line)?;
                    if !matches!(operand.0, Type::Integer(_)) {
                        return Err(error(line, "alloca count must be integer"));
                    }
                    count = Some(operand);
                } else {
                    return Err(error(line, "unexpected alloca field"));
                }
            }
            let address_space = address_space.unwrap_or(0);
            alloca_properties = Some(AllocaProperties {
                allocated_type,
                inalloca,
                swifterror,
                alignment,
                address_space,
            });
            (
                Some(Type::Pointer { address_space }),
                count.into_iter().collect(),
            )
        }
        Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
            let (parsed_fast, rest) = parse_fast_math_flags(rest, line)?;
            let (calling_convention, mut rest) = parse_calling_convention(rest, line)?;
            let mut return_attributes = Vec::new();
            while !rest.starts_with("addrspace(") && parse_graph_type(rest, spaces).is_err() {
                let (attribute, tail) = take_leading_attribute(rest, line, spaces)?;
                return_attributes.push(attribute);
                rest = tail;
            }
            let (address_space, rest) = if let Some(tail) = rest.strip_prefix("addrspace(") {
                let (number, rest) = tail
                    .split_once(')')
                    .ok_or_else(|| error(line, "unclosed call address space"))?;
                (
                    address_space_number(number, spaces, line)?,
                    rest.trim_start(),
                )
            } else {
                (spaces.program, rest)
            };
            fast_math_flags = parsed_fast;
            let (parsed_type, consumed) =
                parse_type(rest).map_err(|err| error(line, err.to_string()))?;
            let (return_type, function_type) = if let Type::Function { result, .. } = &parsed_type {
                ((**result).clone(), Some(parsed_type))
            } else {
                (parsed_type, None)
            };
            let tail = rest[consumed..].trim_start();
            let open = call_argument_start(tail)
                .ok_or_else(|| error(line, "expected call argument list"))?;
            let callee = tail[..open].trim();
            if callee.is_empty() {
                return Err(error(line, "expected call target"));
            }
            let close = closing_delimiter(tail, open, b'(', b')')
                .ok_or_else(|| error(line, "unclosed call argument list"))?;
            let suffix_tokens = attribute_tokens(tail[close + 1..].trim(), line)?;
            let control_start = if opcode == Opcode::Call {
                suffix_tokens.len()
            } else {
                suffix_tokens
                    .iter()
                    .position(|&token| token == "to")
                    .ok_or_else(|| error(line, "missing call continuation"))?
            };
            let suffix = &suffix_tokens[..control_start];
            let control = &suffix_tokens[control_start..];
            let mut destinations = Vec::new();
            if opcode == Opcode::Invoke {
                let ["to", "label", normal, "unwind", "label", unwind] = control else {
                    return Err(error(line, "expected normal and unwind destinations"));
                };
                destinations.push((Type::Label, normal.to_string()));
                destinations.push((Type::Label, unwind.to_string()));
            } else if opcode == Opcode::CallBr {
                let ["to", "label", fallthrough, indirect] = control else {
                    return Err(error(
                        line,
                        "expected callbr fallthrough and indirect destinations",
                    ));
                };
                destinations.push((Type::Label, fallthrough.to_string()));
                let indirect = indirect
                    .strip_prefix('[')
                    .and_then(|text| text.strip_suffix(']'))
                    .ok_or_else(|| error(line, "expected indirect destination list"))?
                    .trim();
                if !indirect.is_empty() {
                    for target in split_top_level(indirect, ',') {
                        let target = typed_value(target.trim(), line)?;
                        if target.0 != Type::Label {
                            return Err(error(line, "callbr destination must be a label"));
                        }
                        destinations.push(target);
                    }
                }
            }
            let bundle_start = suffix
                .iter()
                .position(|token| token.starts_with('['))
                .unwrap_or(suffix.len());
            if bundle_start < suffix.len() && bundle_start + 1 != suffix.len() {
                return Err(error(line, "unexpected text after operand bundles"));
            }
            let mut attributes = Vec::new();
            parse_attribute_suffix(
                &suffix[..bundle_start].join(" "),
                line,
                &mut call_attribute_groups,
                &mut attributes,
                spaces,
            )?;
            let mut operands = vec![(Type::Pointer { address_space }, callee.to_string())];
            let mut argument_attributes = Vec::new();
            let contents = tail[open + 1..close].trim();
            let mut forward_varargs = false;
            if !contents.is_empty() {
                let fields = split_top_level(contents, ',');
                for (index, field) in fields.iter().enumerate() {
                    if field.trim() == "..." {
                        if index + 1 != fields.len() {
                            return Err(error(line, "variadic forwarding must be last"));
                        }
                        forward_varargs = true;
                        continue;
                    }
                    let (operand, attributes) = call_argument(field.trim(), line, spaces)?;
                    operands.push(operand);
                    argument_attributes.push(attributes);
                }
            }
            let argument_types = operands.iter().skip(1).map(|(ty, _)| ty.clone()).collect();
            let mut operand_bundles = Vec::new();
            if let Some(bundle_list) = suffix.get(bundle_start) {
                let contents = bundle_list
                    .strip_prefix('[')
                    .and_then(|text| text.strip_suffix(']'))
                    .ok_or_else(|| error(line, "invalid operand bundle list"))?
                    .trim();
                if !contents.is_empty() {
                    for bundle in split_top_level(contents, ',') {
                        let bundle = bundle.trim();
                        let end = quoted_name_end(bundle)
                            .ok_or_else(|| error(line, "expected operand bundle tag"))?;
                        let tag = decode_llvm_bytes(&bundle[..end])
                            .ok_or_else(|| error(line, "invalid operand bundle tag"))?;
                        let inputs = bundle[end..]
                            .trim()
                            .strip_prefix('(')
                            .and_then(|text| text.strip_suffix(')'))
                            .ok_or_else(|| error(line, "expected operand bundle inputs"))?
                            .trim();
                        let mut input_types = Vec::new();
                        if !inputs.is_empty() {
                            for input in split_top_level(inputs, ',') {
                                let operand = typed_value(input.trim(), line)?;
                                input_types.push(operand.0.clone());
                                operands.push(operand);
                            }
                        }
                        operand_bundles.push(OperandBundle { tag, input_types });
                    }
                }
            }
            call_properties = Some(CallProperties {
                return_type: return_type.clone(),
                argument_types,
                return_attributes,
                argument_attributes,
                fast_math: parsed_fast,
                tail_kind,
                calling_convention,
                address_space,
                function_type,
                forward_varargs,
                operand_bundles,
                attributes,
                attribute_groups: Vec::new(),
            });
            operands.extend(destinations);
            (
                if return_type == Type::Void {
                    None
                } else {
                    Some(return_type)
                },
                operands,
            )
        }
        Opcode::Add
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
        | Opcode::Xor => {
            let (parsed, rest) = parse_flags(rest, line)?;
            flags = parsed;
            let (ty, consumed) = parse_type(rest).map_err(|err| error(line, err.to_string()))?;
            if !(matches!(ty, Type::Integer(_))
                || matches!(&ty, Type::Vector { element, .. } if matches!(element.as_ref(), Type::Integer(_))))
            {
                return Err(error(line, "integer arithmetic requires an integer type"));
            }
            let fields = split_top_level(rest[consumed..].trim(), ',');
            let [left, right] = fields.as_slice() else {
                return Err(error(line, "expected two arithmetic operands"));
            };
            (
                Some(ty.clone()),
                vec![
                    (ty.clone(), left.trim().to_string()),
                    (ty, right.trim().to_string()),
                ],
            )
        }
        _ => return Err(error(line, format!("unsupported value opcode: {spelling}"))),
    };
    if name.is_some() && result_type.is_none() {
        return Err(error(line, "instruction result does not match its opcode"));
    }
    if operands.iter().any(|(_, value)| value.is_empty()) {
        return Err(error(line, "missing operand"));
    }
    Ok(ParsedInstruction {
        name,
        opcode,
        result_type,
        operands,
        flags,
        fast_math_flags,
        cast_flags,
        icmp_properties,
        fcmp_properties,
        gep_properties,
        aggregate_indices,
        memory_properties,
        fence_properties,
        cmpxchg_properties,
        atomic_rmw_properties,
        sync_scope,
        landing_pad_properties,
        catch_switch_properties,
        alloca_properties,
        call_properties,
        call_attribute_groups,
        metadata,
    })
}

/// Parse the supported subset directly into a use-def graph. The parser does
/// not build or retain the older syntax module or instruction text.
/// Legacy typed pointers are upgraded to opaque pointers throughout the module.
pub fn parse_module(input: &str) -> Result<Module, ParseError> {
    parse_module_impl(input, true, ParseOptions::default())
}

/// Reader switches. They change what the module says, not what is accepted.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ParseOptions {
    /// Replace the attributes of every known intrinsic declaration with
    /// LLVM's (function, return and parameter attributes), as LLVM's reader
    /// does and Python's `parse(llvm_intrinsic_attributes=True)` does for the
    /// function attributes. Off, a declaration keeps the attributes it was
    /// written with, as Python's default does. (The conversion of legacy
    /// intrinsic spellings installs LLVM's attributes on the new declaration
    /// either way, and so are the `immarg` markers of immediate parameters,
    /// which call checking relies on.)
    pub llvm_intrinsic_attributes: bool,
    /// Keep intrinsic declarations exactly as written, as Python does: no `immarg` markers or
    /// default attributes added to a declaration (also not to the ones made for a call without
    /// declaration), no refresh of the attributes of the memory intrinsics, and no requirement
    /// that declarations mark immediate parameters.
    pub python_declarations: bool,
    /// A `blockaddress` in a declared function names a label of its own, as MIR's `data` blocks
    /// do (Python `detached_block_labels`).
    pub detached_block_labels: bool,
    /// Constants are shared as in Python's constant pool
    /// ([`Module::set_python_constant_pooling`]).
    pub python_constant_pooling: bool,
}

thread_local! {
    static DETACHED_BLOCK_LABELS: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}
impl Default for ParseOptions {
    fn default() -> Self {
        Self {
            llvm_intrinsic_attributes: true,
            python_declarations: false,
            detached_block_labels: false,
            python_constant_pooling: false,
        }
    }
}

/// [`parse_module`] with explicit reader switches.
pub fn parse_module_with_options(input: &str, options: ParseOptions) -> Result<Module, ParseError> {
    parse_module_impl(input, true, options)
}

/// Construct a linked graph without running the final semantic verifier.
/// Operand resolution and mutation contracts still apply during construction.
/// Known instruction-result metadata contracts are deferred until completion;
/// invalid contracts remain inspectable here, with checked native edits restored.
pub fn parse_module_unverified(input: &str) -> Result<Module, ParseError> {
    parse_module_impl(input, false, ParseOptions::default())
}

/// [`parse_module_unverified`] with explicit reader switches.
pub fn parse_module_unverified_with_options(
    input: &str,
    options: ParseOptions,
) -> Result<Module, ParseError> {
    parse_module_impl(input, false, options)
}

/// Find the end of one metadata definition without consuming an adjacent
/// definition. Node contents may contain nested delimiters and quoted text.
fn metadata_definition_end(text: &str) -> Option<usize> {
    text.strip_prefix('!')?;
    let (_, body) = text.split_once('=')?;
    let body = body.trim_start();
    let body = body.strip_prefix("distinct ").unwrap_or(body).trim_start();
    let offset = text.len() - body.len();
    let (open, left, right) = if body.starts_with("!{") {
        (1, b'{', b'}')
    } else if body.starts_with('{') {
        (0, b'{', b'}')
    } else {
        let node = body.strip_prefix('!')?;
        let (kind, tail) = keyword_prefix(node);
        if kind.is_empty() || !tail.starts_with('(') {
            return None;
        }
        (body.len() - tail.len(), b'(', b')')
    };
    closing_delimiter(body, open, left, right).map(|end| offset + end + 1)
}

/// End of one top-level token or balanced operand group. Names and strings
/// remain indivisible, including names that spell instruction keywords.
fn source_token_end(text: &str, start: usize) -> usize {
    let tail = &text[start..];
    let first = tail.as_bytes()[0];
    if first == b'"' {
        return start + quoted_name_end(tail).unwrap_or(tail.len());
    }
    // An inline metadata tuple is one token. Its opening brace must not be
    // mistaken for a function body after a header attachment's bare '!'.
    if tail.starts_with("!{") {
        return closing_delimiter(text, start + 1, b'{', b'}').map_or(text.len(), |end| end + 1);
    }
    let close = match first {
        b'(' => Some(b')'),
        b'[' => Some(b']'),
        b'{' => Some(b'}'),
        b'<' => Some(b'>'),
        _ => None,
    };
    if let Some(close) = close {
        return closing_delimiter(text, start, first, close).map_or(text.len(), |end| end + 1);
    }
    if matches!(first, b'%' | b'@' | b'!' | b'#' | b'$' | b'^') {
        return start + 1 + source_token_name_len(&tail[1..]);
    }
    let length = source_token_name_len(tail);
    start
        + if length > 0 {
            length
        } else {
            tail.chars().next().unwrap().len_utf8()
        }
}

fn source_token_name_len(text: &str) -> usize {
    if text.starts_with('"') {
        quoted_name_end(text).unwrap_or(text.len())
    } else {
        keyword_prefix(text).0.len()
    }
}

fn function_body_start(text: &str, graph: &Module, line: usize) -> Option<usize> {
    let mut position = 0;
    while position < text.len() {
        let byte = text.as_bytes()[position];
        if byte == b'{' && parse_header(&text[..position + 1], line, graph).is_ok() {
            return Some(position);
        }
        position = source_token_end(text, position);
    }
    None
}

/// Split compact bodies using lexical boundaries checked against the existing
/// instruction grammar. Constant-expression opcodes are not instruction starts
/// while the preceding instruction still needs that operand.
fn body_statement_end(text: &str, graph: &Module, line: usize) -> usize {
    if text.starts_with("#dbg_")
        && let Some(open) = text.find('(')
        && let Some(close) = closing_delimiter(text, open, b'(', b')')
    {
        return close + 1;
    }
    let mut position = 0;
    while position < text.len() {
        let end = source_token_end(text, position);
        let token = &text[position..end];
        if token == "}" {
            return if position == 0 { end } else { position };
        }
        let tail = text[end..].trim_start();
        let label = !token.starts_with(['%', '@', '!', '#', '$', '^'])
            && (token.starts_with('"') || !keyword_prefix(token).0.is_empty())
            && tail.starts_with(':');
        if label && position == 0 {
            return text.len() - tail.len() + 1;
        }
        let candidate = label
            || token.starts_with('%') && tail.starts_with('=')
            || Opcode::from_keyword(token).is_some()
            || matches!(
                token,
                "tail" | "musttail" | "notail" | "uselistorder" | "uselistorder_bb"
            );
        if position > 0
            && candidate
            && let Ok(instruction) = parse_instruction(text[..position].trim_end(), line, graph)
            && instruction
                .operands
                .iter()
                .all(|(_, value)| !value.trim().is_empty())
        {
            return position;
        }
        position = end;
        while position < text.len() && text[position..].starts_with(char::is_whitespace) {
            position += text[position..].chars().next().unwrap().len_utf8();
        }
    }
    text.len()
}

/// A new body item can start after a complete instruction. Constant-expression
/// opcodes can also start operands, so callers must check the preceding grammar.
fn body_item_start(text: &str) -> bool {
    let end = source_token_end(text, 0);
    let token = &text[..end];
    let tail = text[end..].trim_start();
    text == "}"
        || text.starts_with("#dbg_")
        || use_list_directive(text)
        || token.starts_with('%') && tail.starts_with('=')
        || tail.starts_with(':')
        || Opcode::from_keyword(token).is_some()
        || matches!(
            token,
            "tail" | "musttail" | "notail" | "uselistorder" | "uselistorder_bb"
        )
}

fn parsed_instruction_complete(instruction: &ParsedInstruction) -> bool {
    instruction.operands.iter().all(|(_, spelling)| {
        let (head, tail) = keyword_prefix(spelling.trim());
        if Opcode::from_keyword(head).is_some()
            || matches!(head, "blockaddress" | "ptrauth" | "splat")
        {
            spelling.contains('(')
        } else if matches!(head, "no_cfi" | "dso_local_equivalent") {
            !tail.is_empty()
        } else {
            !spelling.trim().is_empty()
        }
    })
}

fn instruction_suffix_start(instruction: &ParsedInstruction, text: &str) -> bool {
    match instruction.opcode {
        Opcode::Call | Opcode::Invoke | Opcode::CallBr => {
            text.starts_with(['[', '#', '"'])
                || keyword_prefix(text).0.parse::<AttributeKind>().is_ok()
        }
        Opcode::LandingPad => matches!(keyword_prefix(text).0, "cleanup" | "catch" | "filter"),
        _ => false,
    }
}

struct SourceFragment {
    index: usize,
    text: String,
    global_definition: bool,
}

fn global_definition_prefix(text: &str) -> bool {
    let Some(name) = text.strip_prefix('@') else {
        return false;
    };
    let end = if name.starts_with('"') {
        let Some(end) = quoted_name_end(name) else {
            return false;
        };
        end
    } else {
        let end = keyword_prefix(name).0.len();
        if end == 0 {
            return false;
        }
        end
    };
    let mut tail = &name[end..];
    loop {
        tail = tail.trim_start();
        if let Some(comment) = tail.strip_prefix(';') {
            let Some(end) = comment.find('\n') else {
                return false;
            };
            tail = &comment[end + 1..];
        } else {
            return tail.starts_with('=');
        }
    }
}

// Physical newlines remain useful continuation boundaries, but a top-level
// global definition can also start immediately after another module item.
// Look ahead through whitespace/comments between its name and '=' so a global
// reference on a continuation line is not mistaken for a new definition.
fn module_source_fragments(input: &str) -> Vec<SourceFragment> {
    let mut result = Vec::new();
    let mut start = 0;
    let mut line = 0;
    let mut depth = 0_i32;
    let mut quoted = false;
    let mut comment = false;
    let mut global_definition = false;
    for (position, ch) in input.char_indices() {
        if ch == '\n' {
            result.push(SourceFragment {
                index: line,
                text: input[start..position]
                    .strip_suffix('\r')
                    .unwrap_or(&input[start..position])
                    .to_string(),
                global_definition,
            });
            start = position + 1;
            line += 1;
            global_definition = false;
            comment = false;
        } else if !comment {
            if ch == '"' {
                quoted = !quoted;
            } else if !quoted {
                if ch == ';' {
                    comment = true;
                    continue;
                }
                if depth == 0 && ch == '@' && global_definition_prefix(&input[position..]) {
                    if !input[start..position].trim().is_empty() {
                        result.push(SourceFragment {
                            index: line,
                            text: input[start..position].to_string(),
                            global_definition,
                        });
                        start = position;
                    }
                    global_definition = true;
                }
                match ch {
                    '(' | '[' | '{' | '<' => depth += 1,
                    ')' | ']' | '}' | '>' => depth -= 1,
                    _ => {}
                }
            }
        }
    }
    if start < input.len() {
        result.push(SourceFragment {
            index: line,
            text: input[start..].to_string(),
            global_definition,
        });
    }
    result
}

/// Assemble lexical continuations while keeping physical source locations.
/// The resulting strings are parser input only; the value graph stores no
/// statement text. Function bodies continue to expose individual instructions.
fn value_source_statements(input: &str) -> Result<Vec<(usize, String)>, ParseError> {
    fn global_has_kind(text: &str) -> bool {
        let mut rest = text.trim_start();
        while !rest.is_empty() {
            let end = source_token_end(rest, 0);
            if matches!(&rest[..end], "global" | "constant" | "alias" | "ifunc") {
                return true;
            }
            rest = rest[end..].trim_start();
        }
        false
    }
    fn module_item_start(text: &str) -> bool {
        matches!(
            text.as_bytes().first(),
            Some(b'@' | b'%' | b'!' | b'$' | b'^')
        ) && split_top_level(text, '=').len() > 1
            || matches!(
                keyword_prefix(text).0,
                "declare"
                    | "define"
                    | "attributes"
                    | "source_filename"
                    | "target"
                    | "module"
                    | "uselistorder"
                    | "uselistorder_bb"
                    | "global"
                    | "constant"
            )
    }
    let mut lines = module_source_fragments(input).into_iter().peekable();
    let mut statements = Vec::new();
    while let Some(SourceFragment {
        index,
        text: source,
        global_definition,
    }) = lines.next()
    {
        let mut text = strip_comment(&source).trim().to_string();
        if text.is_empty() {
            continue;
        }
        let label = text.ends_with(':')
            && !super::lexical::quote_open(&text)
            && super::lexical::delimiter_depth(&text) == 0;
        let definition = !label && strip_keyword(&text, "define").is_some();
        let declaration = !label && strip_keyword(&text, "declare").is_some();
        let attribute_group = !label && strip_keyword(&text, "attributes").is_some();
        let global = global_definition
            || text.starts_with('@') && split_top_level(&text, '=').len() > 1
            || !label && matches!(keyword_prefix(&text).0, "global" | "constant");
        loop {
            let quoted = super::lexical::quote_open(&text);
            let incomplete = if definition {
                !super::lexical::header_has_body_start(&text)
                    && super::lexical::split_inline_function(&text).is_none()
            } else {
                text != "}"
                    && (super::lexical::delimiter_depth(&text) > 0
                        || quoted
                        || text.ends_with(',')
                        || text.ends_with('=')
                        || attribute_group && !text.contains('{'))
            };
            // A global/constant token can start an anonymous definition or
            // finish a named definition's wrapped prefix. Quoted names and
            // nested tokens must not decide whether the kind was already seen.
            let awaiting_global_kind = global && !global_has_kind(&text);
            let continued_module_item = (declaration || global)
                && lines.peek().is_some_and(|next| {
                    let text = strip_comment(&next.text).trim();
                    text.is_empty()
                        || !next.global_definition
                            && (!module_item_start(text)
                                || awaiting_global_kind
                                    && matches!(keyword_prefix(text).0, "global" | "constant"))
                });
            if !incomplete && !continued_module_item {
                break;
            }
            let Some(SourceFragment {
                text: continuation, ..
            }) = lines.next()
            else {
                return Err(error(index + 1, "unterminated LLVM statement"));
            };
            if quoted {
                text.push('\n');
                text.push_str(&continuation);
            } else {
                let continuation = strip_comment(&continuation).trim();
                if !continuation.is_empty() {
                    text.push(' ');
                    text.push_str(continuation);
                }
            }
        }
        let mut remainder = text.as_str();
        while let Some(end) = metadata_definition_end(remainder) {
            statements.push((index, remainder[..end].to_string()));
            remainder = remainder[end..].trim_start();
        }
        if !remainder.is_empty() {
            statements.push((index, remainder.to_string()));
        }
    }
    Ok(statements)
}

fn parse_module_impl(
    input: &str,
    verify: bool,
    options: ParseOptions,
) -> Result<Module, ParseError> {
    crate::llvm_ir::PYTHON_DECLARATIONS.with(|flag| flag.set(options.python_declarations));
    DETACHED_BLOCK_LABELS.with(|flag| flag.set(options.detached_block_labels));
    let mut graph = Module::new();
    graph.set_python_constant_pooling(options.python_constant_pooling);
    graph.defer_type_names();
    graph.defer_instruction_metadata_contracts(true);
    let input = blank_block_comments(input);
    let mut lines: VecDeque<_> = value_source_statements(&input)?.into();
    let mut function_names = HashSet::default();
    let mut global_names = HashMap::default();
    let mut pending_functions = Vec::new();
    let mut pending_globals = Vec::new();
    let mut pending_indirect_symbols = Vec::new();
    let mut pending_metadata_values = Vec::new();
    let mut pending_use_list_orders = Vec::new();
    let mut next_unnamed_global = 0_u64;
    while let Some((index, source)) = lines.pop_front() {
        let line = index + 1;
        let text = strip_comment(&source).trim();
        if text.is_empty() {
            continue;
        }
        if let Some(after) = text.strip_prefix('^') {
            let (number, body) = after
                .split_once('=')
                .ok_or_else(|| error(line, "invalid summary definition"))?;
            let number = number
                .trim()
                .parse::<u64>()
                .map_err(|_| error(line, "invalid summary number"))?;
            let (kind, value) = body
                .trim()
                .split_once(':')
                .ok_or_else(|| error(line, "missing summary kind"))?;
            let kind = kind
                .parse::<SummaryKind>()
                .map_err(|_| error(line, "unknown summary kind"))?;
            let mut value = value.trim().to_string();
            while value.starts_with('(') && closing_delimiter(&value, 0, b'(', b')').is_none() {
                let (_, continuation) = lines
                    .pop_front()
                    .ok_or_else(|| error(line, "unterminated summary tuple"))?;
                value.push(' ');
                value.push_str(strip_comment(&continuation).trim());
            }
            let definition =
                super::summary::parse_summary_definition(&mut graph, kind, &value, line)?;
            graph
                .define_summary(number, definition)
                .map_err(|err| error(line, format!("{err:?}")))?;
            continue;
        }
        if use_list_directive(text) {
            pending_use_list_orders.push(parse_use_list_order(text, line, None, &mut graph)?);
            continue;
        }
        let unnamed_definition;
        let text = if matches!(keyword_prefix(text).0, "global" | "constant") {
            unnamed_definition = format!("@\"\" = {text}");
            unnamed_definition.as_str()
        } else {
            text
        };
        if let Some(tail) = strip_keyword(text, "source_filename") {
            let value = tail
                .strip_prefix('=')
                .ok_or_else(|| error(line, "expected source filename assignment"))?
                .trim_start();
            graph.set_source_filename(
                decode_llvm_bytes(value).ok_or_else(|| error(line, "invalid source filename"))?,
            );
            continue;
        }
        if let Some(tail) = strip_keyword(text, "target") {
            let (kind, tail) = keyword_prefix(tail);
            let value = tail
                .strip_prefix('=')
                .ok_or_else(|| error(line, "expected target assignment"))?
                .trim_start();
            match kind {
                "datalayout" => {
                    let specification = decode_llvm_string(value)
                        .ok_or_else(|| error(line, "invalid target datalayout"))?;
                    let layout = super::parse_data_layout(&specification)
                        .map_err(|err| error(line, err.to_string()))?;
                    graph.set_target_data_layout_with_text(layout, specification);
                }
                "triple" => graph.set_target_triple(
                    decode_llvm_bytes(value).ok_or_else(|| error(line, "invalid target triple"))?,
                ),
                _ => return Err(error(line, "unknown target directive")),
            }
            continue;
        }
        if let Some(value) =
            strip_keyword(text, "module").and_then(|tail| strip_keyword(tail, "asm"))
        {
            let (options, value) = module_asm_options(value, line)?;
            // The string may follow the options on the next line.
            let continuation = match lines.pop_front() {
                Some((_, next)) if value.is_empty() && !options.is_empty() => next,
                Some(front) => {
                    lines.push_front(front);
                    String::new()
                }
                None => String::new(),
            };
            let value = if value.is_empty() {
                strip_comment(&continuation).trim()
            } else {
                value
            };
            graph.add_module_asm_with_options(
                decode_llvm_bytes(value).ok_or_else(|| error(line, "invalid module asm"))?,
                options,
            );
            continue;
        }
        if let Some(after) = text.strip_prefix('$') {
            let (name, rest) = split_name(after, "=", line, "comdat")?;
            let kind = rest[1..]
                .trim_start()
                .strip_prefix("comdat ")
                .ok_or_else(|| error(line, "expected comdat definition"))?
                .trim()
                .parse::<ComdatSelectionKind>()
                .map_err(|_| error(line, "invalid comdat selection kind"))?;
            graph
                .add_comdat(
                    ComdatName::from_value_name(name)
                        .ok_or_else(|| error(line, "invalid comdat name"))?,
                    kind,
                )
                .map_err(|err| error(line, format!("{err:?}")))?;
            continue;
        }
        if let Some(after) = text.strip_prefix('%') {
            let (name, rest) = split_name(after, "=", line, "type")?;
            let body = rest[1..]
                .trim_start()
                .strip_prefix("type ")
                .ok_or_else(|| error(line, "expected type definition"))?
                .trim();
            let body = if body.trim() == "opaque" {
                None
            } else {
                let body = body.trim();
                let (ty, consumed) = parse_graph_type(body, module_address_spaces(&graph))
                    .map_err(|err| error(line, err.to_string()))?;
                if !body[consumed..].trim().is_empty() {
                    return Err(error(line, "unexpected text after type definition"));
                }
                Some(ty)
            };
            graph
                .add_type_definition(
                    TypeName::from_value_name(name)
                        .ok_or_else(|| error(line, "invalid type name"))?,
                    body,
                )
                .map_err(|err| error(line, format!("{err:?}")))?;
            continue;
        }
        if let Some(after) = text.strip_prefix('!') {
            let (name, body) = after
                .split_once('=')
                .ok_or_else(|| error(line, "invalid metadata definition"))?;
            let (name, body) = (name.trim(), body.trim());
            if let Ok(number) = name.parse::<u64>() {
                let owner = graph.metadata_reference(number);
                let (distinct, body) = if let Some(body) = body.strip_prefix("distinct ") {
                    (true, body)
                } else {
                    (false, body)
                };
                let data = parse_metadata_data(
                    &mut graph,
                    owner,
                    body,
                    line,
                    &mut pending_metadata_values,
                )?;
                graph
                    .define_metadata(number, distinct, data)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            } else {
                let body = body
                    .strip_prefix("!{")
                    .and_then(|body| body.strip_suffix('}'))
                    .ok_or_else(|| error(line, "invalid named metadata"))?;
                let mut operands = Vec::new();
                if !body.trim().is_empty() {
                    for entry in split_top_level(body, ',') {
                        operands.push(parse_metadata_node(
                            &mut graph,
                            entry.trim(),
                            line,
                            &mut pending_metadata_values,
                        )?);
                    }
                }
                let name = parse_metadata_name(name)
                    .ok_or_else(|| error(line, "invalid named metadata name"))?;
                if let Some(id) = graph.named_metadata_id(name.clone()) {
                    let mut combined = graph
                        .named_metadata(id)
                        .map_err(|err| error(line, format!("{err:?}")))?
                        .operands
                        .clone();
                    combined.extend(operands);
                    graph
                        .set_named_metadata_operands(id, combined)
                        .map_err(|err| error(line, format!("{err:?}")))?;
                } else {
                    graph
                        .add_named_metadata(name, operands)
                        .map_err(|err| error(line, format!("{err:?}")))?;
                }
            }
            continue;
        }
        if let Some(after) = strip_keyword(text, "attributes") {
            let after = after
                .strip_prefix('#')
                .ok_or_else(|| error(line, "invalid attribute group"))?;
            let (number, body) = after
                .split_once('=')
                .ok_or_else(|| error(line, "invalid attribute group"))?;
            let number = number.trim_end();
            if !number.bytes().all(|byte| byte.is_ascii_digit()) {
                return Err(error(line, "invalid attribute group number"));
            }
            let number = number
                .parse::<u64>()
                .map_err(|_| error(line, "invalid attribute group number"))?;
            let body = body
                .trim()
                .strip_prefix('{')
                .and_then(|body| body.strip_suffix('}'))
                .ok_or_else(|| error(line, "invalid attribute group"))?;
            let mut groups = Vec::new();
            let mut attributes = Vec::new();
            parse_attribute_suffix(
                body,
                line,
                &mut groups,
                &mut attributes,
                module_address_spaces(&graph),
            )?;
            if !groups.is_empty() {
                return Err(error(line, "attribute group cannot reference a group"));
            }
            graph
                .define_attribute_group(number, attributes)
                .map_err(|err| error(line, format!("{err:?}")))?;
            continue;
        }
        if let Some(ParsedIndirectSymbol {
            name,
            kind,
            value_type,
            target_type,
            target,
            properties,
            metadata,
        }) = parse_indirect_symbol(text, line, &graph)?
        {
            let name = source_value_name(Some(name), &mut next_unnamed_global, line)?;
            if global_names.contains_key(&name) {
                return Err(error(line, format!("duplicate global @{name}")));
            }
            let id = graph
                .add_indirect_symbol(
                    name.clone(),
                    kind,
                    value_type,
                    target_type.clone(),
                    properties,
                )
                .map_err(|err| error(line, format!("{err:?}")))?;
            for (kind, spelling) in metadata {
                let node =
                    parse_metadata_node(&mut graph, &spelling, line, &mut pending_metadata_values)?;
                graph
                    .attach_indirect_symbol_metadata(id, kind, node)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            let symbol = graph.indirect_symbol(id).unwrap();
            pending_indirect_symbols.push(PendingIndirectSymbol {
                slot: symbol.target,
                ty: target_type,
                spelling: target,
                line,
            });
            global_names.insert(name, symbol.value);
            continue;
        }
        if text.starts_with('@') {
            let ParsedGlobal {
                name,
                ty,
                constant,
                initializer,
                alignment,
                mut properties,
                comdat,
                metadata,
                attribute_groups,
                attributes,
            } = parse_global(text, line, &graph)?;
            properties.comdat = comdat
                .map(|name| {
                    graph
                        .comdat_reference(name)
                        .map_err(|err| error(line, format!("{err:?}")))
                })
                .transpose()?;
            let name = source_value_name(Some(name), &mut next_unnamed_global, line)?;
            if global_names.contains_key(&name) {
                return Err(error(line, format!("duplicate global @{name}")));
            }
            let id = graph
                .add_global_with_properties(
                    name.clone(),
                    ty.clone(),
                    constant,
                    initializer.is_some(),
                    properties,
                )
                .map_err(|err| error(line, format!("{err:?}")))?;
            graph
                .set_global_alignment(id, alignment)
                .map_err(|err| error(line, format!("{err:?}")))?;
            for (kind, spelling) in metadata {
                let node =
                    parse_metadata_node(&mut graph, &spelling, line, &mut pending_metadata_values)?;
                graph
                    .attach_global_metadata(id, kind, node)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            for number in attribute_groups {
                let group = graph.attribute_group_reference(number);
                graph
                    .add_global_attribute_group(id, group)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            for attribute in attributes {
                graph
                    .add_global_attribute(id, attribute)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            global_names.insert(name, graph.global(id).unwrap().value);
            if let Some(spelling) = initializer {
                pending_globals.push(PendingGlobal {
                    slot: graph.global(id).unwrap().initializer.unwrap(),
                    ty,
                    spelling,
                    line,
                });
            }
            continue;
        }
        let header;
        let text = if strip_keyword(text, "define").is_some()
            && let Some(open) = function_body_start(text, &graph, line)
        {
            let body = text[open + 1..].trim();
            if !body.is_empty() {
                lines.push_front((index, body.to_string()));
            }
            header = text[..open + 1].to_string();
            header.as_str()
        } else {
            text
        };
        let ParsedHeader {
            name,
            return_type,
            parameters,
            variadic,
            declaration,
            calling_convention,
            mut properties,
            comdat,
            data,
            metadata,
            attributes,
            return_attributes,
            attribute_groups,
        } = parse_header(text, line, &graph)?;
        properties.comdat = comdat
            .map(|name| {
                graph
                    .comdat_reference(name)
                    .map_err(|err| error(line, format!("{err:?}")))
            })
            .transpose()?;
        let name = source_value_name(Some(name), &mut next_unnamed_global, line)?;
        if !function_names.insert(name.clone()) || global_names.contains_key(&name) {
            return Err(error(line, format!("duplicate function @{name}")));
        }
        let function = graph
            .add_function_signature(name, return_type, variadic, declaration)
            .map_err(|err| error(line, format!("{err:?}")))?;
        graph
            .set_function_calling_convention(function, calling_convention)
            .map_err(|err| error(line, format!("{err:?}")))?;
        graph
            .set_function_properties(function, properties)
            .map_err(|err| error(line, format!("{err:?}")))?;
        graph
            .set_function_attributes(function, attributes)
            .map_err(|err| error(line, format!("{err:?}")))?;
        graph
            .set_return_attributes(function, return_attributes)
            .map_err(|err| error(line, format!("{err:?}")))?;
        for number in attribute_groups {
            let group = graph.attribute_group_reference(number);
            graph
                .add_function_attribute_group(function, group)
                .map_err(|err| error(line, format!("{err:?}")))?;
        }
        for (kind, ty, spelling) in data {
            let slot = graph
                .add_function_data(function, kind, ty.clone())
                .map_err(|err| error(line, format!("{err:?}")))?;
            pending_globals.push(PendingGlobal {
                slot,
                ty,
                spelling,
                line,
            });
        }
        for (kind, spelling) in metadata {
            let node =
                parse_metadata_node(&mut graph, &spelling, line, &mut pending_metadata_values)?;
            graph
                .attach_function_metadata(function, kind, node)
                .map_err(|err| error(line, format!("{err:?}")))?;
        }
        let function_value = graph.function(function).unwrap().value;
        let symbol_name = graph.value_name(function_value).unwrap().unwrap().clone();
        global_names.insert(symbol_name, function_value);
        let mut named: HashMap<ValueName, ValueId> = HashMap::default();
        let mut next_number = 0_u64;
        for (index, (ty, name, attributes)) in parameters.into_iter().enumerate() {
            let name = if declaration {
                name
            } else {
                Some(source_value_name(name, &mut next_number, line)?)
            };
            let value = graph
                .add_argument(function, ty, name.clone())
                .map_err(|err| error(line, format!("{err:?}")))?;
            graph
                .set_argument_attributes(function, index, attributes)
                .map_err(|err| error(line, format!("{err:?}")))?;
            if let Some(name) = name
                && named.insert(name.clone(), value).is_some()
            {
                return Err(error(line, format!("duplicate local %{name}")));
            }
        }
        if declaration {
            continue;
        }
        let mut pending = Vec::new();
        let mut pending_debug_records = Vec::new();
        let metadata_start = pending_metadata_values.len();
        let use_order_start = pending_use_list_orders.len();
        let mut current_block = None;
        let mut closed = false;
        while let Some((index, source)) = lines.pop_front() {
            let line = index + 1;
            let text = strip_comment(&source).trim();
            if text.is_empty() {
                continue;
            }
            let end = body_statement_end(text, &graph, line);
            if end < text.len() {
                lines.push_front((index, text[end..].trim_start().to_string()));
            }
            let text = text[..end].trim_end();
            if text == "}" {
                closed = true;
                break;
            }
            if use_list_directive(text) {
                pending_use_list_orders.push(parse_use_list_order(
                    text,
                    line,
                    Some(function),
                    &mut graph,
                )?);
                continue;
            }
            if let Some(label) = text.strip_suffix(':') {
                let label = parsed_definition_name(label, line, "block", true)?;
                let source_name = source_value_name(Some(label.clone()), &mut next_number, line)?;
                let block = graph
                    .append_block(function, Some(source_name.clone()))
                    .map_err(|err| error(line, format!("{err:?}")))?;
                let value = graph.block(block).unwrap().value;
                if named.insert(source_name, value).is_some() {
                    return Err(error(line, format!("duplicate local %{label}")));
                }
                current_block = Some(block);
                continue;
            }
            let block = if let Some(block) = current_block {
                block
            } else {
                let name = source_value_name(None, &mut next_number, line)?;
                let block = graph
                    .append_block(function, Some(name.clone()))
                    .map_err(|err| error(line, format!("{err:?}")))?;
                let value = graph.block(block).unwrap().value;
                if named.insert(name.clone(), value).is_some() {
                    return Err(error(line, format!("duplicate local %{name}")));
                }
                current_block = Some(block);
                block
            };
            if text.starts_with("#dbg_") {
                let open = text
                    .find('(')
                    .ok_or_else(|| error(line, "missing debug record arguments"))?;
                let kind = text[1..open]
                    .parse::<DebugRecordKind>()
                    .map_err(|_| error(line, "unknown debug record kind"))?;
                let close = closing_delimiter(text, open, b'(', b')')
                    .ok_or_else(|| error(line, "unclosed debug record"))?;
                if !text[close + 1..].trim().is_empty() {
                    return Err(error(line, "unexpected debug record suffix"));
                }
                let arguments: Vec<_> = split_top_level(&text[open + 1..close], ',')
                    .into_iter()
                    .map(|text| text.trim().to_string())
                    .collect();
                if arguments.len() != kind.argument_count() {
                    return Err(error(line, "wrong debug record argument count"));
                }
                let id = graph
                    .append_debug_record(block, kind)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                pending_debug_records.push(PendingDebugRecord {
                    id,
                    arguments,
                    line,
                });
                continue;
            }
            let mut instruction_text = text.to_string();
            // Newlines are whitespace in LLVM assembly. Continue incomplete
            // instructions and complete instructions whose next line extends
            // their grammar (attributes, operand bundles, or EH clauses).
            while let Some((_, next)) = lines.front() {
                let next = strip_comment(next).trim();
                if next == "}" {
                    break;
                }
                let parsed = parse_instruction(&instruction_text, line, &graph);
                let complete = parsed.as_ref().is_ok_and(parsed_instruction_complete);
                if complete {
                    let instruction = parsed.as_ref().unwrap();
                    if body_item_start(next) || !instruction_suffix_start(instruction, next) {
                        break;
                    }
                }
                let combined = format!("{instruction_text} {next}");
                lines.pop_front();
                instruction_text = combined;
            }
            let end = body_statement_end(&instruction_text, &graph, line);
            if end < instruction_text.len() {
                lines.push_front((index, instruction_text[end..].trim_start().to_string()));
                instruction_text.truncate(end);
            }
            let parsed = parse_instruction(instruction_text.trim_end(), line, &graph)?;
            let result_source_name = parsed
                .result_type
                .as_ref()
                .map(|_| source_value_name(parsed.name.clone(), &mut next_number, line))
                .transpose()?;
            let result = parsed
                .result_type
                .clone()
                .zip(result_source_name.as_ref().cloned())
                .map(|(ty, name)| (ty, Some(name)));
            let id = graph
                .append_instruction(block, parsed.opcode, result, parsed.operands.len())
                .map_err(|err| error(line, format!("{err:?}")))?;
            for (kind, spelling) in &parsed.metadata {
                let node =
                    parse_metadata_node(&mut graph, spelling, line, &mut pending_metadata_values)?;
                graph
                    .attach_instruction_metadata(id, kind.clone(), node)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if parsed.flags != IntegerFlags::default() {
                graph
                    .set_integer_flags(id, parsed.flags)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if parsed.fast_math_flags != FastMathFlags::default()
                && parsed.call_properties.is_none()
            {
                graph
                    .set_fast_math_flags(id, parsed.fast_math_flags)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if parsed.cast_flags != CastFlags::default() {
                graph
                    .set_cast_flags(id, parsed.cast_flags)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(properties) = parsed.icmp_properties {
                graph
                    .set_icmp_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(properties) = parsed.fcmp_properties {
                graph
                    .set_fcmp_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(properties) = parsed.gep_properties {
                graph
                    .set_gep_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(indices) = parsed.aggregate_indices {
                graph
                    .set_aggregate_indices(id, indices)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            let sync_scope = parsed.sync_scope.map(|name| graph.intern_sync_scope(name));
            if let Some(properties) = parsed.landing_pad_properties {
                graph
                    .set_landing_pad_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(properties) = parsed.catch_switch_properties {
                graph
                    .set_catch_switch_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(mut properties) = parsed.memory_properties {
                if let Some(atomic) = &mut properties.atomic {
                    atomic.sync_scope = sync_scope;
                }
                graph
                    .set_memory_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(mut properties) = parsed.fence_properties {
                properties.sync_scope = sync_scope;
                graph
                    .set_fence_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(mut properties) = parsed.cmpxchg_properties {
                properties.sync_scope = sync_scope;
                graph
                    .set_cmpxchg_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(mut properties) = parsed.atomic_rmw_properties {
                properties.atomic.sync_scope = sync_scope;
                graph
                    .set_atomic_rmw_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(properties) = parsed.alloca_properties {
                graph
                    .set_alloca_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(mut properties) = parsed.call_properties {
                for number in parsed.call_attribute_groups {
                    properties
                        .attribute_groups
                        .push(graph.attribute_group_reference(number));
                }
                graph
                    .set_call_properties(id, properties)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            if let Some(name) = result_source_name {
                let value = graph.instruction(id).unwrap().result.unwrap();
                if named.insert(name.clone(), value).is_some() {
                    return Err(error(line, format!("duplicate local %{name}")));
                }
            }
            pending.push(PendingInstruction {
                id,
                operands: parsed.operands,
                line,
            });
            if graph.instruction(id).unwrap().opcode.is_terminator() {
                current_block = None;
            }
        }
        if !closed {
            return Err(error(line, "unterminated function body"));
        }
        for value in &mut pending_metadata_values[metadata_start..] {
            value.locals = Some(named.clone());
        }
        for order in &mut pending_use_list_orders[use_order_start..] {
            order.locals = Some(named.clone());
        }
        pending_functions.push(PendingFunction {
            named,
            instructions: pending,
            debug_records: pending_debug_records,
        });
    }
    graph.resolve_missing_attribute_groups();
    // All declarations are available before constants and operand types are
    // linked. Normalize stored types and pending expected types in this phase.
    if verify {
        graph.bind_type_names()
    } else {
        graph.bind_known_type_names()
    }
    .map_err(|err| error(1, format!("{err:?}")))?;
    let inferred_targets =
        infer_intrinsic_declarations(&mut graph, &pending_functions, &mut global_names)?;
    for PendingGlobal {
        slot,
        ty,
        spelling,
        line,
    } in pending_globals
    {
        let value = resolve_constant(&mut graph, &global_names, ty, &spelling, line)?;
        graph
            .set_operand(slot, value)
            .map_err(|err| error(line, format!("{err:?}")))?;
    }
    for PendingIndirectSymbol {
        slot,
        ty,
        spelling,
        line,
    } in pending_indirect_symbols
    {
        let value = resolve_constant(&mut graph, &global_names, ty, &spelling, line)?;
        graph
            .set_operand(slot, value)
            .map_err(|err| error(line, format!("{err:?}")))?;
    }
    for PendingFunction {
        named,
        instructions,
        debug_records,
    } in pending_functions
    {
        // Python's parser makes the use of a value when it reads the operand, and the use of
        // a value not defined by then (a forward reference: an instruction further down or
        // the reading one itself, a block whose label comes later) when the function ends.
        // Those come last in the use list, in the order they were read.
        let mut defined = HashSet::default();
        let mut begun = HashSet::default();
        let mut forward = Vec::new();
        for PendingInstruction { id, operands, line } in instructions {
            begun.insert(graph.instruction(id).unwrap().parent);
            let slots = graph.instruction(id).unwrap().operands().to_vec();
            for (slot, (expected, spelling)) in slots.into_iter().zip(operands) {
                let expected = graph
                    .prepare_type(expected)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                let value = if graph.operand(slot).unwrap().index == 0
                    && let Some(&value) = inferred_targets.get(&id)
                {
                    value
                } else if graph.operand(slot).unwrap().index == 0
                    && spelling.starts_with("asm ")
                    && matches!(
                        graph.instruction(id).unwrap().opcode,
                        Opcode::Call | Opcode::Invoke | Opcode::CallBr
                    )
                {
                    let properties = graph
                        .instruction(id)
                        .unwrap()
                        .call_properties()
                        .unwrap()
                        .clone();
                    let function_type =
                        properties.function_type.unwrap_or_else(|| Type::Function {
                            result: Box::new(properties.return_type),
                            parameters: properties.argument_types,
                            variadic: false,
                        });
                    let assembly = parse_inline_asm(&spelling, line)?;
                    let asm = graph
                        .add_inline_asm(function_type, properties.address_space, assembly)
                        .map_err(|err| error(line, format!("{err:?}")))?;
                    graph.inline_asm(asm).unwrap().value
                } else if expected == Type::Metadata {
                    let scope = graph
                        .block(graph.instruction(id).unwrap().parent)
                        .unwrap()
                        .parent;
                    resolve_metadata_operand(
                        &mut graph,
                        &global_names,
                        &named,
                        scope,
                        &spelling,
                        line,
                        &mut pending_metadata_values,
                    )?
                } else if let Some(name) = spelling.strip_prefix('%') {
                    let name = parsed_value_name(name, line, "local", false)?;
                    *named
                        .get(&name)
                        .ok_or_else(|| error(line, format!("unknown value %{name}")))?
                } else if expected == Type::Label {
                    return Err(error(line, "block operand must name a block"));
                } else {
                    resolve_constant(&mut graph, &global_names, expected.clone(), &spelling, line)?
                };
                if graph.value(value).unwrap().ty != expected {
                    return Err(error(
                        line,
                        format!("operand {spelling} has the wrong type"),
                    ));
                }
                let ahead = match graph.value(value).unwrap().kind {
                    ValueKind::Instruction(definition) => !defined.contains(&definition),
                    ValueKind::Block(block) => !begun.contains(&block),
                    _ => false,
                };
                if ahead {
                    forward.push((slot, value, line));
                    continue;
                }
                graph
                    .set_operand(slot, value)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
            defined.insert(id);
        }
        for (slot, value, line) in forward {
            graph
                .set_operand(slot, value)
                .map_err(|err| error(line, format!("{err:?}")))?;
        }
        for PendingDebugRecord {
            id,
            arguments,
            line,
        } in debug_records
        {
            let record = graph.debug_record(id).unwrap();
            let slots = record.operands().to_vec();
            let scope = graph.block(record.parent).unwrap().parent;
            for (slot, spelling) in slots.into_iter().zip(arguments) {
                let value = resolve_metadata_operand(
                    &mut graph,
                    &global_names,
                    &named,
                    scope,
                    &spelling,
                    line,
                    &mut pending_metadata_values,
                )?;
                graph
                    .set_operand(slot, value)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
        }
    }
    for PendingMetadataValue {
        slot,
        ty,
        spelling,
        line,
        locals,
    } in pending_metadata_values
    {
        let value = if let Some(local) = spelling.strip_prefix('%') {
            let name = parsed_value_name(local, line, "local", false)?;
            *locals
                .as_ref()
                .and_then(|names| names.get(&name))
                .ok_or_else(|| error(line, format!("unknown metadata value %{name}")))?
        } else {
            resolve_constant(&mut graph, &global_names, ty.clone(), &spelling, line)?
        };
        let ty = graph
            .prepare_type(ty)
            .map_err(|err| error(line, format!("{err:?}")))?;
        if graph.value(value).unwrap().ty != ty {
            return Err(error(line, "metadata value has the wrong type"));
        }
        graph
            .set_operand(slot, value)
            .map_err(|err| error(line, format!("{err:?}")))?;
    }
    // Resolve every constructor target before applying permutations. Building
    // a later target must not invalidate an earlier source directive's hint.
    let mut resolved_use_list_orders = Vec::new();
    for PendingUseListOrder {
        id,
        target,
        locals,
        line,
    } in pending_use_list_orders
    {
        let target = match target {
            ParsedUseListTarget::Value(ty, spelling) => {
                let ty = graph
                    .prepare_type(ty)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                let value = if let Some(name) = spelling.strip_prefix('%') {
                    let name = parsed_value_name(name, line, "use-list value", false)?;
                    *locals
                        .as_ref()
                        .and_then(|names| names.get(&name))
                        .ok_or_else(|| error(line, "unknown use-list value"))?
                } else {
                    resolve_constant(&mut graph, &global_names, ty.clone(), &spelling, line)?
                };
                if graph.value(value).unwrap().ty != ty {
                    return Err(error(line, "use-list value type mismatch"));
                }
                UseListTarget::Value(value)
            }
            ParsedUseListTarget::Block { function, block } => {
                let value = *global_names
                    .get(&function)
                    .ok_or_else(|| error(line, "unknown use-list function"))?;
                let crate::llvm_ir::ValueKind::Function(function) =
                    graph.value(value).unwrap().kind
                else {
                    return Err(error(line, "use-list target is not a function"));
                };
                let block = graph
                    .function(function)
                    .unwrap()
                    .blocks()
                    .iter()
                    .copied()
                    .find(|&id| {
                        graph
                            .value_name(graph.block(id).unwrap().value)
                            .ok()
                            .flatten()
                            == Some(&block)
                    })
                    .ok_or_else(|| error(line, "unknown use-list block"))?;
                UseListTarget::Block(block)
            }
        };
        resolved_use_list_orders.push((id, target, line));
    }
    for (id, target, line) in resolved_use_list_orders {
        graph
            .set_use_list_target(id, target)
            .map_err(|err| error(line, format!("{err:?}")))?;
    }
    graph
        .upgrade_legacy_memory_intrinsics()
        .map_err(|err| error(1, format!("{err:?}")))?;
    graph
        .upgrade_legacy_amdgpu_atomics()
        .map_err(|err| error(1, format!("{err:?}")))?;
    graph
        .upgrade_legacy_trailing_intrinsics()
        .map_err(|err| error(1, format!("{err:?}")))?;
    if options.llvm_intrinsic_attributes {
        graph
            .normalize_intrinsic_attributes()
            .map_err(|err| error(1, format!("{err:?}")))?;
    }
    if verify {
        graph
            .bind_type_names()
            .map_err(|err| error(1, format!("{err:?}")))?;
        graph.defer_instruction_metadata_contracts(false);
        graph.verify().map_err(|err| error(1, format!("{err:?}")))?;
    } else {
        graph
            .bind_known_type_names()
            .map_err(|err| error(1, format!("{err:?}")))?;
        graph
            .verify_links()
            .map_err(|err| error(1, format!("{err:?}")))?;
        graph.defer_instruction_metadata_contracts(false);
    }
    graph.discard_source_numbers();
    Ok(graph)
}

/// `(target_features: "+avx", target_cpu: "znver4")` after `module asm`, if
/// present, and the text behind it.
// The parsed pieces and the rest of the line.
#[allow(clippy::type_complexity)]
fn module_asm_options(
    text: &str,
    line: usize,
) -> Result<(Vec<(String, Vec<u8>)>, &str), ParseError> {
    let Some(mut rest) = text.trim_start().strip_prefix('(') else {
        return Ok((Vec::new(), text));
    };
    let mut options = Vec::new();
    loop {
        rest = rest.trim_start();
        if let Some(tail) = rest.strip_prefix(')') {
            return Ok((options, tail.trim_start()));
        }
        let (key, tail) = rest
            .split_once(':')
            .ok_or_else(|| error(line, "expected 'name:' in module asm options"))?;
        let tail = tail.trim_start();
        let end = quoted_name_end(tail)
            .ok_or_else(|| error(line, "expected string in module asm options"))?;
        let value = decode_llvm_bytes(&tail[..end])
            .ok_or_else(|| error(line, "invalid string in module asm options"))?;
        options.push((key.trim().to_string(), value));
        rest = tail[end..].trim_start();
        rest = rest.strip_prefix(',').unwrap_or(rest);
    }
}
