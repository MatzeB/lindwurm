//! Direct parser for the structured, module-owned LLVM value subset.
use super::lexical::split_top_level;
use super::{
    ParseError, TypeError, error, parse_decimal_integer, parse_integer_literal,
    parse_literal_constant, parse_value_name,
};
use crate::bytes::ByteStrExt;
use crate::hash::{HashMap, HashSet};
use crate::llvm_ir::metadata_kinds::MetadataKind;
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
use crate::llvm_ir::{ComdatName, TypeName, TypeRef, TypeTable, ValueName};
use crate::llvm_parse::text_order;
use crate::llvm_parse::{
    AddressSpaces, decode_llvm_bytes,
    parse_type_with_address_spaces as parse_source_type_with_address_spaces, quoted_name_end,
};
use smallvec::SmallVec;
use std::borrow::Cow;

mod front;
mod globals;
mod top;

fn module_address_spaces(graph: &Module) -> AddressSpaces {
    let layout = graph.data_layout();
    AddressSpaces {
        globals: layout.globals_address_space(),
        alloca: layout.alloca_address_space(),
        program: layout.program_address_space(),
    }
}

fn parse_type(types: &mut TypeTable, text: &[u8]) -> Result<(TypeRef, usize), TypeError> {
    parse_graph_type(types, text, AddressSpaces::default())
}

fn parse_graph_type(
    types: &mut TypeTable,
    text: &[u8],
    address_spaces: AddressSpaces,
) -> Result<(TypeRef, usize), TypeError> {
    let (ty, consumed) = parse_source_type_with_address_spaces(types, text, address_spaces)?;
    Ok((Type::into_opaque_pointers(types, ty), consumed))
}

fn parse_context_type(
    text: &[u8],
    spaces: AddressSpaces,
    graph: &mut Module,
) -> Result<(TypeRef, usize), TypeError> {
    let (ty, consumed) = parse_graph_type(graph.types_mut(), text, spaces)?;
    let ty = graph.prepare_parsed_type(ty).map_err(|err| TypeError {
        offset: 0,
        message: format!("{err:?}"),
    })?;
    Ok((ty, consumed))
}

fn context_typed_value<'a>(
    text: &'a [u8],
    line: usize,
    spaces: AddressSpaces,
    graph: &mut Module,
) -> Result<TypedOperand<'a>, ParseError> {
    let (ty, consumed) =
        parse_context_type(text, spaces, graph).map_err(|err| error(line, err.to_string()))?;
    let value = text[consumed..].trim_ascii();
    if value.is_empty() {
        return Err(error(line, "expected one LLVM value"));
    }
    Ok((ty, Cow::Borrowed(value)))
}

fn parsed_definition_name(
    text: &[u8],
    line: usize,
    kind: &str,
    block_definition: bool,
) -> Result<ValueName, ParseError> {
    parse_value_name(text, block_definition)
        .ok_or_else(|| error(line, format!("invalid {kind} name")))
}

fn parsed_value_name(
    text: &[u8],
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

/// A value as the text spells it: a piece of the text, or owned where the text breaks it with a
/// line end or a comment.
type Spelling<'a> = Cow<'a, [u8]>;
type TypedOperand<'a> = (TypeRef, Spelling<'a>);
/// The operands of one instruction; most have up to three.
type Operands<'a> = SmallVec<[TypedOperand<'a>; 3]>;

struct ParsedHeader {
    name: ValueName,
    return_type: TypeRef,
    parameters: Vec<(TypeRef, Option<ValueName>, Vec<Attribute>)>,
    variadic: bool,
    declaration: bool,
    calling_convention: CallingConvention,
    properties: FunctionProperties,
    comdat: Option<ComdatName>,
    data: Vec<(FunctionDataKind, TypeRef, Vec<u8>)>,
    metadata: Vec<(MetadataKind, Vec<u8>)>,
    attributes: Vec<Attribute>,
    return_attributes: Vec<Attribute>,
    attribute_groups: Vec<u64>,
}

struct ParsedInstruction<'a> {
    name: Option<ValueName>,
    opcode: Opcode,
    result_type: Option<TypeRef>,
    operands: Operands<'a>,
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
    metadata: SmallVec<[(MetadataKind, Spelling<'a>); 2]>,
}

struct PendingInstruction {
    id: InstructionId,
    /// Start in [`PendingFunction::operands`]. The instruction holds the count.
    first_operand: u32,
    line: usize,
}

/// The local names of a function, shared by what refers to them until the module is complete.
type Locals = std::rc::Rc<LocalTable>;

/// Numbered arguments, blocks and results usually form one dense prefix.
/// A gap costs one map entry, regardless of the source number.
#[derive(Default)]
struct LocalTable {
    numbered: Vec<ValueId>,
    other: HashMap<ValueName, ValueId>,
}

impl LocalTable {
    fn insert(&mut self, name: ValueName, value: ValueId) -> Option<ValueId> {
        if let ValueName::Number(n) = name {
            if n < self.numbered.len() as u64 {
                return Some(std::mem::replace(&mut self.numbered[n as usize], value));
            }
            if n == self.numbered.len() as u64 && !self.other.contains_key(&name) {
                self.numbered.push(value);
                return None;
            }
        }
        self.other.insert(name, value)
    }

    fn get(&self, name: &ValueName) -> Option<&ValueId> {
        if let ValueName::Number(n) = *name
            && n < self.numbered.len() as u64
        {
            return self.numbered.get(n as usize);
        }
        self.other.get(name)
    }
}

/// Decode the common local slot once. Keep the spelling for everything
/// else, including leading zeros needed in a wrong-type diagnostic. Errors
/// and all lookups still happen in operand order after type binding.
#[derive(Clone, Copy)]
enum OperandSource {
    Number(u32),
    Text(u32),
}

struct PendingFunction<'a> {
    named: Locals,
    instructions: Vec<PendingInstruction>,
    /// Indices into instructions in encounter order, for intrinsic inference.
    direct_calls: Vec<u32>,
    operands: Vec<(TypeRef, OperandSource)>,
    spellings: Vec<Spelling<'a>>,
    debug_records: Vec<PendingDebugRecord<'a>>,
    /// The named types defined when it was read (`text_order`).
    types: usize,
}

struct PendingDebugRecord<'a> {
    id: DebugRecordId,
    arguments: SmallVec<[Spelling<'a>; 4]>,
    line: usize,
}

enum ParsedUseListTarget {
    Value(TypeRef, Vec<u8>),
    Block {
        function: ValueName,
        block: ValueName,
    },
}

struct PendingUseListOrder {
    id: UseListOrderId,
    target: ParsedUseListTarget,
    locals: Option<Locals>,
    line: usize,
}

fn parse_use_list_order(
    text: &[u8],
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
    let fields = split_top_level(body, b',');
    if fields.len() != if block_order { 3 } else { 2 } {
        return Err(error(line, "invalid use-list directive"));
    }
    let target = if block_order {
        if scope.is_some() {
            return Err(error(line, "block use-list directive must be module-level"));
        }
        let function = fields[0]
            .trim_ascii()
            .strip_prefix(b"@")
            .ok_or_else(|| error(line, "expected function name"))?;
        let block = fields[1]
            .trim_ascii()
            .strip_prefix(b"%")
            .ok_or_else(|| error(line, "expected block name"))?;
        ParsedUseListTarget::Block {
            function: parsed_value_name(function, line, "function", false)?,
            block: parsed_value_name(block, line, "block", false)?,
        }
    } else {
        let spaces = module_address_spaces(graph);
        let (ty, value) = typed_value_with_address_spaces(
            graph.types_mut(),
            fields[0].trim_ascii(),
            line,
            spaces,
        )?;
        ParsedUseListTarget::Value(ty, value.into_owned())
    };
    let order = fields
        .last()
        .unwrap()
        .trim_ascii()
        .strip_prefix(b"{")
        .and_then(|text| text.strip_suffix(b"}"))
        .ok_or_else(|| error(line, "expected use-list permutation"))?
        .trim_ascii();
    let indices = if order.is_empty() {
        Vec::new()
    } else {
        split_top_level(order, b',')
            .iter()
            .map(|text| {
                text.trim_ascii()
                    .parse_ascii::<u32>()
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

fn intrinsic_type_suffix(types: &TypeTable, ty: &Type) -> String {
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
            intrinsic_type_suffix(types, &types[*element])
        ),
        Type::Array { count, element } => {
            format!("a{count}{}", intrinsic_type_suffix(types, &types[*element]))
        }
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

/// Check each function after forward group definitions have been resolved.
/// Native edits also check these indices, but report only InvalidAttribute.
fn check_allocsize(graph: &Module) -> Result<(), ParseError> {
    for (_, function) in graph.functions() {
        let grouped = function.attribute_groups().iter().flat_map(|&group| {
            graph
                .attribute_group(group)
                .unwrap()
                .attributes
                .as_deref()
                .unwrap_or_default()
        });
        for attr in function.attributes().iter().chain(grouped) {
            let Attribute::AllocationSize {
                element_size_argument,
                number_of_elements_argument,
            } = attr
            else {
                continue;
            };
            for (role, index) in [
                ("element size", Some(*element_size_argument)),
                ("number of elements", *number_of_elements_argument),
            ] {
                let Some(index) = index else { continue };
                let reason = match function.arguments().get(index as usize) {
                    None => "is out of bounds",
                    Some(&arg)
                        if matches!(
                            graph.ty(graph.value(arg).unwrap().ty),
                            Type::Integer(_) | Type::Byte(_)
                        ) =>
                    {
                        continue;
                    }
                    Some(_) => "must refer to an integer parameter",
                };
                let name = graph
                    .value_name(function.value)
                    .unwrap()
                    .map(ToString::to_string)
                    .unwrap_or_default();
                return Err(error(
                    0,
                    format!("@{name}: 'allocsize' {role} argument {reason}"),
                ));
            }
        }
    }
    Ok(())
}

fn infer_intrinsic_declarations(
    graph: &mut Module,
    functions: &[PendingFunction<'_>],
    globals: &mut HashMap<ValueName, ValueId>,
) -> Result<HashMap<InstructionId, ValueId>, ParseError> {
    struct Signature {
        prototype: Type,
        address_space: u32,
        calls: Vec<InstructionId>,
        line: usize,
    }
    let mut groups: Vec<(Vec<u8>, Vec<Signature>)> = Vec::new();
    for function in functions {
        for &index in &function.direct_calls {
            let pending = &function.instructions[index as usize];
            let properties = graph
                .instruction(pending.id)
                .unwrap()
                .call_properties()
                .unwrap();
            let OperandSource::Text(text) = function.operands[pending.first_operand as usize].1
            else {
                unreachable!("a direct callee has a global name")
            };
            let name = &function.spellings[text as usize][1..];
            let source_name = parsed_value_name(name, pending.line, "intrinsic", false)?;
            let Some(name) = source_name
                .as_bytes()
                .filter(|name| name.starts_with(b"llvm."))
            else {
                continue;
            };
            if globals.contains_key(&source_name) {
                continue;
            }
            let name = name.to_vec();
            let group_index = groups
                .iter()
                .position(|(existing, _)| existing == &name)
                .unwrap_or_else(|| {
                    groups.push((name.clone(), Vec::new()));
                    groups.len() - 1
                });
            let prototype = properties.function_type.map_or_else(
                || Type::Function {
                    result: properties.return_type,
                    parameters: properties.argument_types.clone(),
                    variadic: false,
                },
                |ty| graph.ty(ty).clone(),
            );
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
            let overloaded_type = if result != TypeRef::VOID {
                result
            } else {
                parameters.first().copied().unwrap_or(TypeRef::VOID)
            };
            let base = name
                .to_str()
                .and_then(crate::llvm_ir::IntrinsicAttributes::lookup)
                .map_or(name.as_slice(), |known| known.name().as_bytes());
            // Resolve each spelling independently: two pending calls can
            // have each other's canonical name.
            let unary = matches!(base, b"llvm.fabs" | b"llvm.bswap");
            if unary {
                let (valid, expected) = if base == b"llvm.fabs" {
                    (
                        floating_type(graph.types(), graph.ty(result)),
                        "floating-point elements",
                    )
                } else {
                    let element = match graph.ty(result) {
                        Type::Vector { element, .. } => graph.ty(*element),
                        ty => ty,
                    };
                    (
                        matches!(element,Type::Integer(bits) if bits % 16 == 0),
                        "integer width divisible by 16",
                    )
                };
                if !valid || variadic || parameters.as_slice() != [result] {
                    return Err(error(
                        0,
                        format!(
                            "Invalid signature for @{}, expected T (T) with {expected}",
                            name.escaped()
                        ),
                    ));
                }
            }
            let name = if unary || overloaded {
                // The suffix replaces one the name was written with.
                [
                    base,
                    b".",
                    intrinsic_type_suffix(graph.types(), graph.ty(overloaded_type)).as_bytes(),
                ]
                .concat()
            } else {
                name.clone()
            };
            let value = if let Some(&value) = globals.get(&ValueName::from(name.clone())) {
                let compatible = if let ValueKind::Function(id) = graph.value(value).unwrap().kind {
                    let target = graph.function(id).unwrap();
                    target.return_type == result
                        && target.variadic == variadic
                        && target.arguments().len() == parameters.len()
                        && target
                            .arguments()
                            .iter()
                            .zip(&parameters)
                            .all(|(&argument, ty)| graph.value(argument).unwrap().ty == *ty)
                        && target.properties().address_space == signature.address_space
                } else {
                    false
                };
                if !compatible {
                    return Err(error(
                        signature.line,
                        format!(
                            "conflicting inferred intrinsic declaration @{}",
                            name.escaped()
                        ),
                    ));
                }
                value
            } else {
                let function = graph
                    .add_implicit_function_signature(name.clone().into(), result, variadic)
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
    ty: TypeRef,
    spelling: Vec<u8>,
    line: usize,
    /// The named types defined when it was read (`text_order`).
    types: usize,
    /// A global variable's initializer, rather than a function's prefix or prologue data.
    definition: bool,
}

struct PendingIndirectSymbol {
    slot: OperandId,
    ty: TypeRef,
    spelling: Vec<u8>,
    line: usize,
    /// The named types defined when it was read (`text_order`).
    types: usize,
}

struct ParsedIndirectSymbol {
    name: ValueName,
    kind: IndirectSymbolKind,
    value_type: TypeRef,
    target_type: TypeRef,
    target: Vec<u8>,
    properties: IndirectSymbolProperties,
    metadata: Vec<(MetadataKind, Vec<u8>)>,
}

struct ParsedGlobal {
    name: ValueName,
    ty: TypeRef,
    constant: bool,
    initializer: Option<Vec<u8>>,
    alignment: Option<u64>,
    properties: GlobalProperties,
    comdat: Option<ComdatName>,
    metadata: Vec<(MetadataKind, Vec<u8>)>,
    attribute_groups: Vec<u64>,
    attributes: Vec<Attribute>,
}

fn attribute_tokens(text: &[u8], line: usize) -> Result<Vec<&[u8]>, ParseError> {
    let mut ranges = Vec::new();
    let mut start = None;
    let mut depth = 0_i32;
    let mut quoted = false;
    for (index, &ch) in text.iter().enumerate() {
        if ch.is_ascii_whitespace() && !quoted && depth == 0 {
            if let Some(begin) = start.take() {
                ranges.push(begin..index);
            }
            continue;
        }
        if start.is_none() {
            start = Some(index);
        }
        if quoted {
            if ch == b'"' {
                quoted = false;
            }
        } else {
            match ch {
                b'"' => quoted = true,
                b'(' | b'[' | b'{' | b'<' => depth += 1,
                b')' | b']' | b'}' | b'>' => depth -= 1,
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
            && (text[begin..end].ends_with(b"=")
                || text[ranges[index + 1].clone()].starts_with(b"=")
                || text[begin..end].parse_ascii::<AttributeKind>().is_ok()
                    && text[ranges[index + 1].clone()].starts_with(b"("))
        {
            index += 1;
            end = ranges[index].end;
        }
        result.push(&text[begin..end]);
        index += 1;
    }
    Ok(result)
}

fn parse_attribute_integer(text: &[u8]) -> Option<u64> {
    if text.is_empty() || !text.iter().all(|byte| byte.is_ascii_digit()) {
        return None;
    }
    text.parse_ascii().ok()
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
fn written_argument(argument: &[u8]) -> Vec<u8> {
    let mut spaced = Vec::with_capacity(argument.len());
    for &byte in argument {
        if byte == b'|' {
            spaced.extend_from_slice(b" | ");
        } else {
            spaced.push(byte);
        }
    }
    let mut out = Vec::new();
    for word in spaced.split_ascii_words() {
        if !out.is_empty() && !out.ends_with(b"(") && !matches!(word[0], b',' | b')') {
            out.push(b' ');
        }
        out.extend_from_slice(word);
    }
    out
}

fn parse_attribute(
    types: &mut TypeTable,
    token: &[u8],
    line: usize,
    spaces: AddressSpaces,
) -> Result<Attribute, ParseError> {
    match parse_known_attribute(types, token, line, spaces) {
        Err(failure) => {
            let (name, argument) = match token.split_once_at(b'(') {
                Some((name, argument)) => (name.trim_ascii_end(), argument.strip_suffix(b")")),
                None => (token, None),
            };
            // Words the IR models have structure, and malformed arguments are errors.
            let modelled = name.parse_ascii::<crate::llvm_ir::AttributeKind>().is_ok();
            if !modelled
                && let Some(&name) = ATTRIBUTE_WORDS.iter().find(|word| word.as_bytes() == name)
                && (argument.is_some() || !token.contains(&b'('))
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
    types: &mut TypeTable,
    token: &[u8],
    line: usize,
    spaces: AddressSpaces,
) -> Result<Attribute, ParseError> {
    if token == b"uwtable" {
        return Ok(Attribute::UnwindTable(
            crate::llvm_ir::UnwindTableKind::Asynchronous,
        ));
    }
    if token.starts_with(b"\"") {
        let end = quoted_name_end(token).ok_or_else(|| error(line, "invalid string attribute"))?;
        let name = decode_llvm_bytes(&token[..end])
            .ok_or_else(|| error(line, "invalid string attribute"))?;
        let value = if token.len() == end {
            None
        } else {
            let value = token[end..]
                .trim_ascii_start()
                .strip_prefix(b"=")
                .ok_or_else(|| error(line, "invalid string attribute"))?
                .trim_ascii_start();
            Some(
                decode_llvm_bytes(value)
                    .ok_or_else(|| error(line, "invalid string attribute value"))?,
            )
        };
        return Ok(Attribute::String { name, value });
    }
    if let Some((name, number)) = token.split_once_at(b'=') {
        let value = parse_attribute_integer(number.trim_ascii())
            .ok_or_else(|| error(line, "invalid unsigned integer attribute"))?;
        return Ok(Attribute::Integer {
            kind: name
                .trim_ascii()
                .parse_ascii()
                .map_err(|_| error(line, "unknown attribute kind"))?,
            value,
        });
    }
    if let Some((name, arg)) = token.split_once_at(b'(') {
        let name = name.trim_ascii_end();
        let arg = arg
            .strip_suffix(b")")
            .ok_or_else(|| error(line, "invalid attribute argument"))?;
        let structured = match name.to_str().unwrap_or("") {
            "nofpclass" => Some(Attribute::NoFpClass(
                super::parse_fp_class_mask(arg)
                    .ok_or_else(|| error(line, "invalid floating point class mask"))?,
            )),
            "uwtable" => Some(Attribute::UnwindTable(
                arg.trim_ascii()
                    .parse_ascii()
                    .map_err(|_| error(line, "invalid unwind table kind"))?,
            )),
            "allockind" => {
                let text = decode_llvm_bytes(arg)
                    .ok_or_else(|| error(line, "expected allocation kind string"))?;
                let kinds = text
                    .split_at_byte(b',')
                    .map(|kind| {
                        kind.parse_ascii()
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
                for (index, field) in split_top_level(arg, b',').iter().enumerate() {
                    if let Some((location, access)) = field.split_once_at(b':') {
                        let access = access
                            .trim_ascii()
                            .parse_ascii()
                            .map_err(|_| error(line, "unknown memory access"))?;
                        // `target_mem` stands for every target-specific location.
                        let locations = if location.trim_ascii() == b"target_mem" {
                            vec![MemoryLocation::Target0, MemoryLocation::Target1]
                        } else {
                            vec![
                                location
                                    .trim_ascii()
                                    .parse_ascii::<MemoryLocation>()
                                    .map_err(|_| error(line, "unknown memory location"))?,
                            ]
                        };
                        for location in locations {
                            effects.locations.push((location, access));
                        }
                    } else if index == 0 {
                        effects.default = field
                            .trim_ascii()
                            .parse_ascii()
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
                for field in split_top_level(arg, b',') {
                    let component = if let Some((location, component)) = field.split_once_at(b':') {
                        if location.trim_ascii() != b"ret"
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
                            .trim_ascii()
                            .parse_ascii::<CaptureComponent>()
                            .map_err(|_| error(line, "unknown capture component"))?,
                    );
                }
                Some(Attribute::Captures(clauses))
            }
            "initializes" => {
                let ranges = split_top_level(arg, b',')
                    .iter()
                    .map(|field| {
                        let pair = field
                            .trim_ascii()
                            .strip_prefix(b"(")
                            .and_then(|text| text.strip_suffix(b")"))
                            .ok_or_else(|| error(line, "expected initialization range"))?;
                        let (lower, upper) = pair
                            .split_once_at(b',')
                            .ok_or_else(|| error(line, "expected initialization bounds"))?;
                        Ok(InitializationRange {
                            lower: lower
                                .trim_ascii()
                                .parse_ascii()
                                .map_err(|_| error(line, "invalid initialization bound"))?,
                            upper: upper
                                .trim_ascii()
                                .parse_ascii()
                                .map_err(|_| error(line, "invalid initialization bound"))?,
                        })
                    })
                    .collect::<Result<Vec<_>, ParseError>>()?;
                Some(Attribute::Initializes(ranges))
            }
            "range" => {
                let (ty, consumed) =
                    parse_type(types, arg).map_err(|err| error(line, err.to_string()))?;
                let Type::Integer(bit_width) = types[ty] else {
                    return Err(error(line, "range requires integer type"));
                };
                let (lower, upper) = arg[consumed..]
                    .split_once_at(b',')
                    .ok_or_else(|| error(line, "expected range bounds"))?;
                let bound = |text: &[u8]| {
                    parse_integer_literal(text.trim_ascii())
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
        if matches!(name, b"allocsize" | b"vscale_range") {
            let values = split_top_level(arg, b',')
                .iter()
                .map(|field| {
                    parse_attribute_integer(field.trim_ascii()).and_then(|n| u32::try_from(n).ok())
                })
                .collect::<Option<Vec<_>>>()
                .ok_or_else(|| error(line, "expected unsigned 32-bit attribute arguments"))?;
            if !(1..=2).contains(&values.len()) {
                return Err(error(line, "expected one or two attribute arguments"));
            }
            let attribute = if name == b"allocsize" {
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
                    .parse_ascii()
                    .map_err(|_| error(line, "unknown attribute kind"))?,
                value,
            });
        }
        if let Ok((ty, consumed)) = parse_graph_type(types, arg, spaces)
            && consumed == arg.len()
        {
            return Ok(Attribute::Type {
                kind: name
                    .parse_ascii()
                    .map_err(|_| error(line, "unknown attribute kind"))?,
                ty,
            });
        }
        return Err(error(line, "unsupported attribute argument"));
    }
    if token.is_empty()
        || !token
            .iter()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'-' | b'.'))
    {
        return Err(error(line, "invalid attribute"));
    }
    let attribute = Attribute::Flag(
        token
            .parse_ascii()
            .map_err(|_| error(line, "unknown attribute kind"))?,
    );
    if !attribute.is_well_formed() {
        return Err(error(line, "InvalidAttribute: expected attribute argument"));
    }
    Ok(attribute)
}

fn parse_attribute_suffix(
    types: &mut TypeTable,
    text: &[u8],
    line: usize,
    groups: &mut Vec<u64>,
    attributes: &mut Vec<Attribute>,
    spaces: AddressSpaces,
) -> Result<(), ParseError> {
    let tokens = attribute_tokens(text, line)?;
    let mut index = 0;
    while index < tokens.len() {
        let token = tokens[index];
        if let Some(number) = token.strip_prefix(b"#") {
            groups.push(
                number
                    .parse_ascii::<u64>()
                    .map_err(|_| error(line, "invalid attribute group reference"))?,
            );
            index += 1;
        } else {
            attributes.push(take_attribute(types, &tokens, &mut index, line, spaces)?);
        }
    }
    Ok(())
}

fn take_attribute(
    types: &mut TypeTable,
    tokens: &[&[u8]],
    index: &mut usize,
    line: usize,
    spaces: AddressSpaces,
) -> Result<Attribute, ParseError> {
    let token = tokens
        .get(*index)
        .ok_or_else(|| error(line, "missing attribute"))?;
    *index += 1;
    if matches!(*token, b"align" | b"alignstack")
        && let Some(value) = tokens
            .get(*index)
            .and_then(|text| parse_attribute_integer(text))
    {
        *index += 1;
        return Ok(Attribute::Integer {
            kind: token
                .parse_ascii()
                .map_err(|_| error(line, "unknown attribute kind"))?,
            value,
        });
    }
    parse_attribute(types, token, line, spaces)
}

struct PendingMetadataValue {
    slot: OperandId,
    ty: TypeRef,
    spelling: Vec<u8>,
    line: usize,
    locals: Option<Locals>,
    /// The named types defined when it was read (`text_order`).
    types: usize,
}

fn parse_metadata_node(
    graph: &mut Module,
    text: &[u8],
    line: usize,
    pending: &mut Vec<PendingMetadataValue>,
) -> Result<MetadataId, ParseError> {
    let text = text.trim_ascii();
    if let Some(number) = text
        .strip_prefix(b"!")
        .and_then(|value| value.parse_ascii::<u64>().ok())
    {
        return Ok(graph.metadata_reference(number));
    }
    let (distinct, body) = if let Some(rest) = text.strip_prefix(b"distinct ") {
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
    text: &[u8],
    line: usize,
    pending: &mut Vec<PendingMetadataValue>,
) -> Result<MetadataNodeData, ParseError> {
    let body = text
        .strip_prefix(b"!{")
        .or_else(|| text.strip_prefix(b"{"))
        .unwrap_or(b"");
    if let Some(body) = body.strip_suffix(b"}") {
        let mut operands = Vec::new();
        if !body.trim_ascii().is_empty() {
            let values = split_top_level(body, b',');
            operands.reserve_exact(values.len());
            for field in values {
                let index = operands.len();
                operands.push(parse_metadata_value(
                    graph,
                    owner,
                    index,
                    field.trim_ascii(),
                    line,
                    pending,
                    true,
                )?);
            }
        }
        return Ok(MetadataNodeData::Tuple { operands });
    }
    let body = text
        .strip_prefix(b"!")
        .ok_or_else(|| error(line, "expected metadata node"))?;
    let (kind, fields) = body
        .split_once_at(b'(')
        .ok_or_else(|| error(line, "invalid specialized metadata"))?;
    let fields = fields
        .strip_suffix(b")")
        .ok_or_else(|| error(line, "invalid specialized metadata"))?;
    let kind = crate::llvm_ir::DebugNodeKind::from_keyword(ascii_or_empty(kind.trim_ascii()))
        .ok_or_else(|| error(line, "unknown specialized metadata kind"))?;
    let mut parsed = Vec::new();
    if !fields.trim_ascii().is_empty() {
        let fields = split_top_level(fields, b',');
        parsed.reserve_exact(fields.len());
        for field in fields {
            let field = field.trim_ascii();
            let (name, value) = if let Some((name, value)) =
                field.split_once_at(b':').filter(|(name, _)| {
                    !name.is_empty()
                        && name
                            .iter()
                            .all(|byte| byte.is_ascii_alphanumeric() || *byte == b'_')
                }) {
                (
                    Some(
                        crate::llvm_ir::DebugField::from_keyword(ascii(name.trim_ascii()))
                            .ok_or_else(|| error(line, "unknown specialized metadata field"))?,
                    ),
                    value.trim_ascii_start(),
                )
            } else {
                (None, field)
            };
            let index = parsed.len();
            // Only `operands: {!0, !1}` of a GenericDINode is a bare operand
            // list; elsewhere `{` starts a struct-typed value.
            let bare_tuple = kind == crate::llvm_ir::DebugNodeKind::Generic
                && name == Some(crate::llvm_ir::DebugField::Operands);
            parsed.push((
                name,
                parse_metadata_value(graph, owner, index, value, line, pending, bare_tuple)?,
            ));
        }
    }
    Ok(MetadataNodeData::Specialized {
        kind,
        fields: parsed,
    })
}

/// Whether the metadata value `text` may begin with a type: no type begins with `!` or a capital
/// letter (`!DIExpression()`, `DW_TAG_member`), and trying one would spell out an error.
fn may_start_type(text: &[u8]) -> bool {
    !text
        .first()
        .is_some_and(|&first| first == b'!' || first.is_ascii_uppercase())
}

fn parse_metadata_value(
    graph: &mut Module,
    owner: MetadataId,
    index: usize,
    text: &[u8],
    line: usize,
    pending: &mut Vec<PendingMetadataValue>,
    bare_tuple: bool,
) -> Result<MetadataValue, ParseError> {
    let spaces = module_address_spaces(graph);
    if text == b"null" {
        return Ok(MetadataValue::Null);
    }
    if text == b"true" {
        return Ok(MetadataValue::Boolean(true));
    }
    if text == b"false" {
        return Ok(MetadataValue::Boolean(false));
    }
    if let Some(value) = text.strip_prefix(b"!") {
        if value.starts_with(b"\"") {
            return Ok(MetadataValue::String(
                decode_llvm_bytes(value)
                    .ok_or_else(|| error(line, "invalid metadata string"))?
                    .into(),
            ));
        }
        return Ok(MetadataValue::Node(parse_metadata_node(
            graph, text, line, pending,
        )?));
    }
    if text.starts_with(b"\"") {
        return Ok(MetadataValue::FieldString(
            decode_llvm_bytes(text)
                .ok_or_else(|| error(line, "invalid metadata string"))?
                .into(),
        ));
    }
    if (bare_tuple && text.starts_with(b"{")) || text.starts_with(b"distinct ") {
        return Ok(MetadataValue::Node(parse_metadata_node(
            graph, text, line, pending,
        )?));
    }
    if let Some(integer) = parse_decimal_integer(text) {
        return Ok(MetadataValue::Integer(integer));
    }
    if may_start_type(text)
        && let Ok((ty, consumed)) = parse_graph_type(graph.types_mut(), text, spaces)
    {
        let spelling = text[consumed..].trim_ascii();
        if !spelling.is_empty() {
            let slot = graph
                .add_metadata_value_operand(owner, index)
                .map_err(|err| error(line, format!("{err:?}")))?;
            pending.push(PendingMetadataValue {
                slot,
                ty,
                spelling: spelling.to_vec(),
                line,
                locals: None,
                types: graph.named_types().len(),
            });
            return Ok(MetadataValue::TypedValue { ty, operand: slot });
        }
    }
    let words: Option<SmallVec<[_; 4]>> = text
        .split_at_byte(b'|')
        .map(<[u8]>::trim_ascii)
        .map(|word| {
            crate::llvm_ir::DebugSymbol::from_keyword(word.to_str()?).or_else(|| {
                let value = word.parse_ascii::<u64>().ok()?;
                word.iter()
                    .all(|byte| byte.is_ascii_digit())
                    .then_some(crate::llvm_ir::DebugSymbol::Integer(value))
            })
        })
        .collect();
    if let Some(words) = words {
        return Ok(MetadataValue::Symbols(words.as_slice().into()));
    }
    Err(error(line, "unsupported metadata value"))
}

/// The wrappers of the metadata nodes one function's operands name, so that each node has one
/// there, as in LLVM: every debug record names a variable, an expression and a location.
#[derive(Default)]
struct MetadataWrappers {
    by_node: HashMap<MetadataId, ValueId>,
    /// The nodes of the expressions written out in an operand, by their text.
    expressions: HashMap<Vec<u8>, MetadataId>,
}

#[expect(clippy::too_many_arguments, reason = "the reader's state")]
fn resolve_metadata_operand(
    graph: &mut Module,
    globals: &HashMap<ValueName, ValueId>,
    named: &Locals,
    scope: crate::llvm_ir::FunctionId,
    spelling: &[u8],
    line: usize,
    pending: &mut Vec<PendingMetadataValue>,
    wrappers: &mut MetadataWrappers,
) -> Result<ValueId, ParseError> {
    let spaces = module_address_spaces(graph);
    if may_start_type(spelling)
        && let Ok((ty, consumed)) = parse_context_type(spelling, spaces, graph)
    {
        let value = spelling[consumed..].trim_ascii();
        if value.is_empty() {
            return Err(error(line, "missing value in metadata operand"));
        }
        let target = if let Some(name) = value.strip_prefix(b"%") {
            let name = parsed_value_name(name, line, "metadata value", false)?;
            *named
                .get(&name)
                .ok_or_else(|| error(line, format!("unknown metadata value %{name}")))?
        } else {
            resolve_constant(graph, globals, ty, value, line)?
        };
        if graph.value(target).unwrap().ty != ty {
            return Err(error(line, "metadata value type mismatch"));
        }
        let wrapper = graph
            .add_value_as_metadata(target)
            .map_err(|err| error(line, format!("{err:?}")))?;
        return Ok(graph.metadata_as_value(wrapper).unwrap().value);
    }
    let data = if spelling == b"null" {
        MetadataAsValueData::Null
    } else if spelling.starts_with(b"!\"") {
        MetadataAsValueData::String(
            decode_llvm_bytes(&spelling[1..])
                .ok_or_else(|| error(line, "invalid metadata operand string"))?,
        )
    } else {
        // Expressions are uniqued and have no operands of their own, so that the same text is
        // the same node.
        let expression = spelling.starts_with(b"!DIExpression(");
        let known = expression
            .then(|| wrappers.expressions.get(spelling).copied())
            .flatten();
        let node = match known {
            Some(node) => node,
            None => {
                let begin = pending.len();
                let node = parse_metadata_node(graph, spelling, line, pending)?;
                for value in &mut pending[begin..] {
                    value.locals = Some(named.clone());
                }
                if expression && pending.len() == begin {
                    wrappers.expressions.insert(spelling.to_vec(), node);
                }
                node
            }
        };
        if let Some(&value) = wrappers.by_node.get(&node) {
            return Ok(value);
        }
        MetadataAsValueData::Node(node)
    };
    let node = match data {
        MetadataAsValueData::Node(node) => Some(node),
        _ => None,
    };
    let wrapper = graph
        .add_metadata_as_value(Some(scope), data)
        .map_err(|err| error(line, format!("{err:?}")))?;
    let value = graph.metadata_as_value(wrapper).unwrap().value;
    if let Some(node) = node {
        wrappers.by_node.insert(node, value);
    }
    Ok(value)
}

fn typed_value_with_address_spaces<'a>(
    types: &mut TypeTable,
    text: &'a [u8],
    line: usize,
    address_spaces: AddressSpaces,
) -> Result<TypedOperand<'a>, ParseError> {
    let (ty, consumed) = parse_graph_type(types, text, address_spaces)
        .map_err(|err| error(line, err.to_string()))?;
    let value = text[consumed..].trim_ascii();
    if value.is_empty() {
        return Err(error(line, "expected one LLVM value"));
    }
    Ok((ty, Cow::Borrowed(value)))
}

fn floating_type(types: &TypeTable, ty: &Type) -> bool {
    match ty {
        Type::Vector { element, .. } => floating_type(types, &types[*element]),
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

fn floating_comparison_type(types: &TypeTable, ty: &Type) -> Option<Type> {
    match ty {
        Type::Vector {
            count,
            scalable,
            element,
        } if floating_type(types, &types[*element]) => Some(Type::Vector {
            count: *count,
            scalable: *scalable,
            element: TypeRef::I1,
        }),
        ty if floating_type(types, ty) => Some(Type::Integer(1)),
        _ => None,
    }
}

fn gep_shape(types: &TypeTable, ty: &Type, pointer: bool) -> Option<Option<(u64, bool)>> {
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
        } if (pointer && matches!(types[*element], Type::Pointer { .. }))
            || (!pointer && matches!(types[*element], Type::Integer(_))) =>
        {
            Some(Some((*count, *scalable)))
        }
        _ => None,
    }
}

/// Separate a keyword from the following token, which may begin with punctuation
/// rather than whitespace (for example `fneg fast<4 x float>`).
fn keyword_prefix(text: &[u8]) -> (&str, &[u8]) {
    let end = text
        .iter()
        .take_while(|byte| {
            byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-')
        })
        .count();
    (ascii(&text[..end]), text[end..].trim_ascii_start())
}

/// Bytes read as ASCII, as text.
fn ascii(bytes: &[u8]) -> &str {
    std::str::from_utf8(bytes).expect("ASCII")
}

/// A keyword as text; bytes that are no UTF-8 are no keyword, so they read as none.
fn ascii_or_empty(bytes: &[u8]) -> &str {
    std::str::from_utf8(bytes).unwrap_or("")
}

fn strip_keyword<'a>(text: &'a [u8], keyword: &str) -> Option<&'a [u8]> {
    let (head, tail) = keyword_prefix(text);
    (head == keyword).then_some(tail)
}

fn parse_gep_flags(mut rest: &[u8], line: usize) -> Result<(bool, bool, bool, &[u8]), ParseError> {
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

fn resolve_constant(
    graph: &mut Module,
    symbols: &HashMap<ValueName, ValueId>,
    ty: TypeRef,
    spelling: &[u8],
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
    ty: TypeRef,
    spelling: &[u8],
    line: usize,
) -> Result<ValueId, ParseError> {
    let ty = graph
        .prepare_parsed_type(ty)
        .map_err(|err| error(line, format!("{err:?}")))?;
    let spaces = module_address_spaces(graph);
    let spelling = spelling.trim_ascii();
    if text_order::is_opaque_struct(graph, graph.ty(ty)) {
        check_opaque_struct_constant(graph, symbols, spelling, line)?;
    }
    let opcode_end = spelling
        .iter()
        .position(|&ch| ch.is_ascii_whitespace() || ch == b'(')
        .unwrap_or(spelling.len());
    let keyword = ascii_or_empty(&spelling[..opcode_end]);
    let arguments = spelling[opcode_end..].trim_ascii_start();
    let opcode = Opcode::from_keyword(keyword);
    if let Some(name) = spelling.strip_prefix(b"@") {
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
            .strip_prefix(b"(")
            .and_then(|text| text.strip_suffix(b")"))
            .ok_or_else(|| error(line, "expected blockaddress argument list"))?;
        let fields = split_top_level(contents, b',');
        let [function_name, block_name] = fields.as_slice() else {
            return Err(error(line, "expected function and block in blockaddress"));
        };
        let function_name = function_name
            .trim_ascii()
            .strip_prefix(b"@")
            .ok_or_else(|| error(line, "expected function in blockaddress"))?;
        let function_name = parsed_value_name(function_name, line, "function", false)?;
        let block_name = block_name
            .trim_ascii()
            .strip_prefix(b"%")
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
        if let Some(target) = spelling.strip_prefix(prefix.as_bytes()) {
            if !matches!(
                graph.ty(ty),
                Type::Pointer { .. } | Type::TypedPointer { .. }
            ) {
                return Err(error(line, "symbol modifier requires ptr type"));
            }
            let value = resolve_constant(graph, symbols, ty, target, line)?;
            return graph
                .add_symbol_modifier_constant(kind, value)
                .map_err(|err| error(line, format!("{err:?}")));
        }
    }
    if let Some(contents) = spelling
        .strip_prefix(b"ptrauth (")
        .and_then(|text| text.strip_suffix(b")"))
    {
        if *graph.ty(ty) != (Type::Pointer { address_space: 0 }) {
            return Err(error(line, "ptrauth requires ptr type"));
        }
        let mut values = Vec::new();
        for field in split_top_level(contents, b',') {
            let (operand_type, source) =
                context_typed_value(field.trim_ascii(), line, spaces, graph)?;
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
            .trim_ascii()
            .strip_prefix(b"(")
            .and_then(|text| text.strip_suffix(b")"))
            .ok_or_else(|| error(line, "expected parenthesized vector constant operands"))?;
        let mut operands = Vec::new();
        for field in split_top_level(contents, b',') {
            let (operand_type, spelling) =
                context_typed_value(field.trim_ascii(), line, spaces, graph)?;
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
            .iter()
            .position(|&byte| byte == b'(')
            .ok_or_else(|| error(line, "expected comparison constant operands"))?;
        let predicate_text = arguments[..open].trim_ascii();
        let predicate = if opcode == Opcode::ICmp {
            ConstantPredicate::Integer(
                predicate_text
                    .parse_ascii()
                    .map_err(|_| error(line, "invalid integer comparison predicate"))?,
            )
        } else {
            ConstantPredicate::Floating(
                predicate_text
                    .parse_ascii()
                    .map_err(|_| error(line, "invalid floating comparison predicate"))?,
            )
        };
        let contents = arguments[open + 1..]
            .strip_suffix(b")")
            .ok_or_else(|| error(line, "unclosed comparison constant"))?;
        let fields = split_top_level(contents, b',');
        let [left, right] = fields.as_slice() else {
            return Err(error(line, "expected two comparison constant operands"));
        };
        let mut operands = Vec::new();
        for field in [left, right] {
            let (operand_type, spelling) =
                context_typed_value(field.trim_ascii(), line, spaces, graph)?;
            if predicate
                .result_type(graph.types(), graph.ty(operand_type))
                .as_ref()
                != Some(graph.ty(ty))
            {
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
            parse_constant_cast_parts(graph.types_mut(), arguments, line, spaces)?;
        let destination_type = graph
            .prepare_parsed_type(destination_type)
            .map_err(|err| error(line, format!("{err:?}")))?;
        if destination_type != ty {
            return Err(error(line, "cast destination type mismatch"));
        }
        let value = resolve_constant(graph, symbols, source_type, &source, line)?;
        return graph
            .add_cast_constant(ty, opcode, value)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    if let Some(constant) = parse_literal_constant(graph.types(), graph.ty(ty), spelling) {
        return graph
            .add_constant_value(ty, constant)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    let resolved = graph
        .resolve_type(graph.ty(ty))
        .map_err(|err| error(line, format!("{err:?}")))?
        .clone();
    if let Some(constant) = parse_literal_constant(graph.types(), &resolved, spelling) {
        return graph
            .add_constant_value(ty, constant)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    if let Type::Vector { element, .. } = &resolved
        && let Some(contents) = spelling
            .strip_prefix(b"splat (")
            .and_then(|text| text.strip_suffix(b")"))
    {
        let (actual, source) = context_typed_value(contents, line, spaces, graph)?;
        if actual != *element {
            return Err(error(line, "splat element type mismatch"));
        }
        let value = resolve_constant(graph, symbols, actual, &source, line)?;
        return graph
            .add_splat_constant(ty, value)
            .map_err(|err| error(line, format!("{err:?}")));
    }
    let (contents, field_types): (&[u8], Vec<TypeRef>) = match &resolved {
        Type::Array { count, element } => {
            let contents = spelling
                .strip_prefix(b"[")
                .and_then(|text| text.strip_suffix(b"]"))
                .ok_or_else(|| error(line, "expected array constant"))?;
            let count =
                usize::try_from(*count).map_err(|_| error(line, "array constant too large"))?;
            (contents, vec![*element; count])
        }
        Type::Vector {
            count,
            scalable: false,
            element,
        } => {
            let contents = spelling
                .strip_prefix(b"<")
                .and_then(|text| text.strip_suffix(b">"))
                .ok_or_else(|| error(line, "expected vector constant"))?;
            let count =
                usize::try_from(*count).map_err(|_| error(line, "vector constant too large"))?;
            (contents, vec![*element; count])
        }
        Type::Struct { fields, packed } => {
            let Some((elements, spelled_packed)) = struct_constant_elements(spelling) else {
                let what = if *packed { "packed struct" } else { "struct" };
                return Err(error(line, format!("expected {what} constant")));
            };
            if spelled_packed != *packed {
                return Err(struct_constant_mismatch(
                    graph,
                    symbols,
                    &elements,
                    text_order::PACKEDNESS,
                    line,
                ));
            }
            if elements.len() != fields.len() {
                return Err(struct_constant_mismatch(
                    graph,
                    symbols,
                    &elements,
                    text_order::WRONG_ELEMENT_COUNT,
                    line,
                ));
            }
            let contents = if spelled_packed {
                &spelling[2..spelling.len() - 2]
            } else {
                &spelling[1..spelling.len() - 1]
            };
            (contents, fields.clone())
        }
        _ => return Err(error(line, "unsupported constant")),
    };
    let fields = if contents.trim_ascii().is_empty() {
        SmallVec::new()
    } else {
        split_top_level(contents, b',')
    };
    if fields.len() != field_types.len() {
        return Err(error(line, "aggregate element count mismatch"));
    }
    let mut elements = Vec::new();
    for (field, expected) in fields.into_iter().zip(field_types) {
        let field = field.trim_ascii();
        let (actual, consumed) =
            parse_context_type(field, spaces, graph).map_err(|err| error(line, err.to_string()))?;
        if actual != expected {
            return Err(error(line, "aggregate element type mismatch"));
        }
        let child = field[consumed..].trim_ascii();
        if child.is_empty() {
            return Err(error(line, "missing aggregate element"));
        }
        elements.push(resolve_constant(graph, symbols, expected, child, line)?);
    }
    graph
        .add_aggregate_constant(ty, elements)
        .map_err(|err| error(line, format!("{err:?}")))
}

/// The elements of a struct constant, `{ ... }` or `<{ ... }>`, and whether it is the packed
/// spelling.
fn struct_constant_elements(spelling: &[u8]) -> Option<(SmallVec<[&[u8]; 16]>, bool)> {
    let (contents, packed) = if let Some(contents) = spelling
        .strip_prefix(b"<{")
        .and_then(|text| text.strip_suffix(b"}>"))
    {
        (contents, true)
    } else {
        let contents = spelling
            .strip_prefix(b"{")
            .and_then(|text| text.strip_suffix(b"}"))?;
        (contents, false)
    };
    let elements = if contents.trim_ascii().is_empty() {
        SmallVec::new()
    } else {
        split_top_level(contents, b',')
            .into_iter()
            .map(<[u8]>::trim_ascii)
            .collect()
    };
    Some((elements, packed))
}

/// Python's `_parse_struct_constant` with elements that do not fit the struct: it reads the
/// elements first, each with the type it spells, and then reports `message`.
fn struct_constant_mismatch(
    graph: &mut Module,
    symbols: &HashMap<ValueName, ValueId>,
    elements: &[&[u8]],
    message: &str,
    line: usize,
) -> ParseError {
    let spaces = module_address_spaces(graph);
    for element in elements {
        let (ty, consumed) = match parse_context_type(element, spaces, graph) {
            Ok(parsed) => parsed,
            Err(err) => return error(line, err.to_string()),
        };
        if let Err(err) =
            resolve_constant(graph, symbols, ty, element[consumed..].trim_ascii(), line)
        {
            return err;
        }
    }
    error(line, message)
}

/// Python's checks of a constant whose type was an opaque struct where the text used it
/// ([`text_order::is_opaque_struct`]): it has no null or undefined value, and a struct
/// constant of it must have no elements (and not be packed).
fn check_opaque_struct_constant(
    graph: &mut Module,
    symbols: &HashMap<ValueName, ValueId>,
    spelling: &[u8],
    line: usize,
) -> Result<(), ParseError> {
    match spelling {
        b"zeroinitializer" => return Err(error(line, text_order::INVALID_NULL)),
        b"undef" | b"poison" => {
            return Err(error(
                line,
                format!("Invalid type for {} constant", spelling.escaped()),
            ));
        }
        _ => {}
    }
    let Some((elements, packed)) = struct_constant_elements(spelling) else {
        return Ok(());
    };
    if packed {
        return Err(struct_constant_mismatch(
            graph,
            symbols,
            &elements,
            text_order::PACKEDNESS,
            line,
        ));
    }
    if !elements.is_empty() {
        return Err(struct_constant_mismatch(
            graph,
            symbols,
            &elements,
            text_order::WRONG_ELEMENT_COUNT,
            line,
        ));
    }
    Ok(())
}

fn parse_constant_cast_parts<'a>(
    types: &mut TypeTable,
    arguments: &'a [u8],
    line: usize,
    spaces: AddressSpaces,
) -> Result<(TypedOperand<'a>, TypeRef), ParseError> {
    let contents = arguments
        .strip_prefix(b"(")
        .and_then(|text| text.strip_suffix(b")"))
        .ok_or_else(|| error(line, "expected parenthesized cast operand"))?;
    let (source, destination) = split_top_level_keyword(contents, "to")
        .ok_or_else(|| error(line, "expected cast destination"))?;
    let destination = destination.trim_ascii_start();
    let source = typed_value_with_address_spaces(types, source.trim_ascii(), line, spaces)?;
    let (destination_type, consumed) =
        parse_graph_type(types, destination, spaces).map_err(|err| error(line, err.to_string()))?;
    if !destination[consumed..].trim_ascii().is_empty() {
        return Err(error(line, "unexpected cast destination suffix"));
    }
    Ok((source, destination_type))
}

fn parse_gep_constant_parts<'a>(
    types: &mut TypeTable,
    spelling: &'a [u8],
    line: usize,
    spaces: AddressSpaces,
) -> Result<(GepProperties, Vec<TypedOperand<'a>>), ParseError> {
    let mut parse_type = |text: &[u8]| parse_graph_type(types, text, spaces);
    let rest = spelling
        .strip_prefix(b"getelementptr")
        .ok_or_else(|| error(line, "expected getelementptr constant"))?
        .trim_ascii_start();
    let (inbounds, nusw, nuw, mut rest) = parse_gep_flags(rest, line)?;
    let mut inrange = None;
    if let Some(tail) = rest
        .strip_prefix(b"inrange")
        .map(<[u8]>::trim_ascii_start)
        .and_then(|tail| tail.strip_prefix(b"("))
    {
        let close = tail
            .iter()
            .position(|&byte| byte == b')')
            .ok_or_else(|| error(line, "unclosed GEP inrange"))?;
        let fields = split_top_level(&tail[..close], b',');
        let [start, end] = fields.as_slice() else {
            return Err(error(line, "expected GEP inrange bounds"));
        };
        let start = parse_decimal_integer(start.trim_ascii())
            .ok_or_else(|| error(line, "invalid GEP inrange start"))?;
        let end = parse_decimal_integer(end.trim_ascii())
            .ok_or_else(|| error(line, "invalid GEP inrange end"))?;
        if start >= end {
            return Err(error(line, "GEP inrange end must exceed start"));
        }
        inrange = Some(GepInRange::Range { start, end });
        rest = tail[close + 1..].trim_ascii_start();
    }
    let contents = rest
        .strip_prefix(b"(")
        .and_then(|rest| rest.strip_suffix(b")"))
        .ok_or_else(|| error(line, "expected parenthesized GEP operands"))?;
    let fields = split_top_level(contents, b',');
    if fields.len() < 2 {
        return Err(error(line, "expected GEP source type and base"));
    }
    let source = fields[0].trim_ascii();
    let (source_element_type, consumed) =
        parse_type(source).map_err(|err| error(line, err.to_string()))?;
    if !source[consumed..].trim_ascii().is_empty() {
        return Err(error(line, "unexpected text after GEP source type"));
    }
    let mut operands = Vec::new();
    for (index, field) in fields.iter().skip(1).enumerate() {
        let field = field.trim_ascii();
        let split = field
            .iter()
            .position(u8::is_ascii_whitespace)
            .map(|at| (&field[..at], &field[at + 1..]));
        let field = match split {
            Some((b"inrange", tail)) => {
                if index == 0 {
                    return Err(error(line, "GEP inrange cannot mark the base pointer"));
                }
                if inrange.replace(GepInRange::Index(index - 1)).is_some() {
                    return Err(error(line, "duplicate GEP inrange constraint"));
                }
                tail.trim_ascii_start()
            }
            _ => field,
        };
        let (operand_type, consumed) =
            parse_type(field).map_err(|err| error(line, err.to_string()))?;
        let value_text = field[consumed..].trim_ascii();
        if value_text.is_empty() {
            return Err(error(line, "missing GEP operand"));
        }
        operands.push((operand_type, Cow::Borrowed(value_text)));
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
    ty: TypeRef,
    spelling: &[u8],
    line: usize,
) -> Result<ValueId, ParseError> {
    let spaces = module_address_spaces(graph);
    let (properties, sources) =
        parse_gep_constant_parts(graph.types_mut(), spelling, line, spaces)?;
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
    ty: TypeRef,
    opcode: Opcode,
    mut rest: &[u8],
    line: usize,
) -> Result<ValueId, ParseError> {
    let spaces = module_address_spaces(graph);
    let mut flags = IntegerFlags::default();
    loop {
        if let Some(tail) = rest.strip_prefix(b"nuw ") {
            if flags.nuw {
                return Err(error(line, "duplicate nuw flag"));
            }
            flags.nuw = true;
            rest = tail;
        } else if let Some(tail) = rest.strip_prefix(b"nsw ") {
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
        .strip_prefix(b"(")
        .and_then(|rest| rest.strip_suffix(b")"))
        .ok_or_else(|| error(line, "expected parenthesized binary operands"))?;
    let fields = split_top_level(contents, b',');
    let [left, right] = fields.as_slice() else {
        return Err(error(line, "expected two binary operands"));
    };
    let mut values = Vec::new();
    for field in [left, right] {
        let field = field.trim_ascii();
        let (source_type, consumed) =
            parse_context_type(field, spaces, graph).map_err(|err| error(line, err.to_string()))?;
        if source_type != ty {
            return Err(error(line, "binary operand type mismatch"));
        }
        let spelling = field[consumed..].trim_ascii();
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

// A cast separator is a token, independent of whitespace and of any quoted
// identifiers or nested constant expressions in its source/destination types.
fn split_top_level_keyword<'a>(text: &'a [u8], keyword: &str) -> Option<(&'a [u8], &'a [u8])> {
    let word = |byte: u8| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'$' | b'-');
    let mut depth = 0_i32;
    let mut quoted = false;
    for (position, &ch) in text.iter().enumerate() {
        if ch == b'"' {
            quoted = !quoted;
        } else if !quoted {
            if depth == 0
                && text[position..].starts_with(keyword.as_bytes())
                && (position == 0
                    || (!word(text[position - 1])
                        && !matches!(text[position - 1], b'@' | b'%' | b'!' | b'#')))
                && text
                    .get(position + keyword.len())
                    .is_none_or(|&byte| !word(byte))
            {
                return Some((&text[..position], &text[position + keyword.len()..]));
            }
            match ch {
                b'(' | b'[' | b'{' | b'<' => depth += 1,
                b')' | b']' | b'}' | b'>' => depth -= 1,
                _ => {}
            }
        }
    }
    None
}

fn parse_inline_asm(text: &[u8], line: usize) -> Result<InlineAsmProperties, ParseError> {
    let body = text
        .strip_prefix(b"asm ")
        .ok_or_else(|| error(line, "expected inline assembly"))?;
    let fields = split_top_level(body, b',');
    let [assembly, constraints] = fields.as_slice() else {
        return Err(error(line, "expected assembly string and constraints"));
    };
    let quote = assembly
        .iter()
        .position(|&byte| byte == b'"')
        .ok_or_else(|| error(line, "missing assembly string"))?;
    let mut properties = InlineAsmProperties::default();
    for flag in assembly[..quote].split_ascii_words() {
        match flag {
            b"sideeffect" if !properties.side_effects => properties.side_effects = true,
            b"alignstack" if !properties.align_stack => properties.align_stack = true,
            b"inteldialect" if properties.dialect == AsmDialect::Att => {
                properties.dialect = AsmDialect::Intel
            }
            b"unwind" if !properties.can_unwind => properties.can_unwind = true,
            _ => return Err(error(line, "invalid or duplicate inline assembly flag")),
        }
    }
    properties.assembly = decode_llvm_bytes(assembly[quote..].trim_ascii())
        .ok_or_else(|| error(line, "invalid assembly string"))?;
    properties.constraints = decode_llvm_bytes(constraints.trim_ascii())
        .ok_or_else(|| error(line, "invalid assembly constraints"))?;
    Ok(properties)
}

/// Parse the supported subset directly into a use-def graph. The parser does
/// not build or retain the older syntax module or instruction text.
/// Legacy typed pointers are upgraded to opaque pointers throughout the module.
pub fn parse_module(input: impl AsRef<[u8]>) -> Result<Module, ParseError> {
    let input = input.as_ref();
    parse_module_impl(input, true, ParseOptions::default())
}

/// Reader switches. They change what the module says, not what is accepted.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ParseOptions {
    /// Release argument and instruction names after linking and verification.
    pub discard_value_names: bool,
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
            discard_value_names: false,
            llvm_intrinsic_attributes: true,
            python_declarations: false,
            detached_block_labels: false,
            python_constant_pooling: false,
        }
    }
}

/// [`parse_module`] with explicit reader switches.
pub fn parse_module_with_options(
    input: impl AsRef<[u8]>,
    options: ParseOptions,
) -> Result<Module, ParseError> {
    let input = input.as_ref();
    parse_module_impl(input, true, options)
}

/// Construct a linked graph without running the final semantic verifier.
/// Operand resolution and mutation contracts still apply during construction.
/// Known instruction-result metadata contracts are deferred until completion;
/// invalid contracts remain inspectable here, with checked native edits restored.
pub fn parse_module_unverified(input: impl AsRef<[u8]>) -> Result<Module, ParseError> {
    parse_module_impl(input.as_ref(), false, ParseOptions::default())
}

/// [`parse_module_unverified`] with explicit reader switches.
pub fn parse_module_unverified_with_options(
    input: impl AsRef<[u8]>,
    options: ParseOptions,
) -> Result<Module, ParseError> {
    parse_module_impl(input.as_ref(), false, options)
}

fn parse_module_impl(
    input: &[u8],
    verify: bool,
    options: ParseOptions,
) -> Result<Module, ParseError> {
    top::parse_module_tokens(input, verify, options, None)
}

type TargetResolver = fn(&[u8]) -> Result<(), String>;

/// Only the code generation drivers select a backend while reading LLVM IR.
pub(crate) fn parse_module_with_resolver(
    input: &[u8],
    options: ParseOptions,
    resolve: TargetResolver,
) -> Result<Module, ParseError> {
    top::parse_module_tokens(input, true, options, Some(resolve))
}

/// The operands, initializers and metadata values of the module, resolved in the order Python
/// makes the uses, each constant against the named types as far as the text had defined them.
fn resolve_operands(
    graph: &mut Module,
    global_names: &mut HashMap<ValueName, ValueId>,
    pending_functions: Vec<PendingFunction<'_>>,
    pending_globals: Vec<PendingGlobal>,
    pending_indirect_symbols: Vec<PendingIndirectSymbol>,
    mut pending_metadata_values: Vec<PendingMetadataValue>,
) -> Result<(), ParseError> {
    let inferred_targets = infer_intrinsic_declarations(graph, &pending_functions, global_names)?;
    for PendingGlobal {
        slot,
        ty,
        spelling,
        line,
        types,
        definition,
    } in pending_globals
    {
        text_order::set_visible_types(types);
        text_order::set_line(line);
        let value = resolve_constant(graph, global_names, ty, &spelling, line)?;
        // Python's `_parse_global` asks for a sized type once it has read the initializer.
        if definition {
            let ty = graph
                .prepare_parsed_type(ty)
                .map_err(|err| error(line, format!("{err:?}")))?;
            if text_order::is_sized_global_type(graph, graph.ty(ty)) == Some(false) {
                return Err(error(line, text_order::UNSIZED_GLOBAL));
            }
        }
        graph
            .set_operand(slot, value)
            .map_err(|err| error(line, format!("{err:?}")))?;
    }
    for PendingIndirectSymbol {
        slot,
        ty,
        spelling,
        line,
        types,
    } in pending_indirect_symbols
    {
        text_order::set_visible_types(types);
        text_order::set_line(line);
        let value = resolve_constant(graph, global_names, ty, &spelling, line)?;
        graph.set_operand(slot, value).map_err(|err| {
            if err == crate::llvm_ir::IrError::InterposableAlias
                && let crate::llvm_ir::OperandOwner::IndirectSymbol(id) =
                    graph.operand(slot).unwrap().owner
                && let Ok(Some(name)) = graph.value_name(graph.indirect_symbol(id).unwrap().value)
            {
                return error(
                    0,
                    format!("Alias cannot point to an interposable alias: @{name}"),
                );
            }
            error(line, format!("{err:?}"))
        })?;
    }
    for PendingFunction {
        named,
        instructions,
        operands,
        spellings,
        direct_calls: _,
        debug_records,
        types,
    } in pending_functions
    {
        text_order::set_visible_types(types);
        // Python's parser makes the use of a value when it reads the operand, and the use of
        // a value not defined by then (a forward reference: an instruction further down or
        // the reading one itself, a block whose label comes later) when the function ends.
        // Those come last in the use list, in the order they were read.
        let mut forward = Vec::new();
        let mut wrappers = MetadataWrappers::default();
        for pending in instructions {
            let PendingInstruction { id, line, .. } = pending;
            text_order::set_line(line);
            let mut checks = crate::llvm_ir::InstructionChecks::default();
            let start = pending.first_operand as usize;
            let count = graph.instruction(id).unwrap().operands().len();
            for (index, &(expected, source)) in operands[start..start + count].iter().enumerate() {
                let slot = graph.instruction(id).unwrap().operands()[index];
                let expected = graph
                    .prepare_parsed_type(expected)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                let value = match source {
                    OperandSource::Number(number) => {
                        let value = *named
                            .get(&ValueName::Number(u64::from(number)))
                            .ok_or_else(|| error(line, format!("unknown value %{number}")))?;
                        if graph.value(value).unwrap().ty != expected {
                            return Err(error(
                                line,
                                format!("operand %{number} has the wrong type"),
                            ));
                        }
                        value
                    }
                    OperandSource::Text(text) => {
                        let spelling = &spellings[text as usize];
                        let value = if index == 0
                            && let Some(&value) = inferred_targets.get(&id)
                        {
                            value
                        } else if index == 0
                            && spelling.starts_with(b"asm ")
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
                            let function_type = properties.function_type.unwrap_or_else(|| {
                                graph.intern(Type::Function {
                                    result: properties.return_type,
                                    parameters: properties.argument_types,
                                    variadic: false,
                                })
                            });
                            let assembly = parse_inline_asm(spelling, line)?;
                            let asm = graph
                                .add_inline_asm(function_type, properties.address_space, assembly)
                                .map_err(|err| error(line, format!("{err:?}")))?;
                            graph.inline_asm(asm).unwrap().value
                        } else if expected == TypeRef::METADATA {
                            let scope = graph
                                .block(graph.instruction(id).unwrap().parent)
                                .unwrap()
                                .parent;
                            resolve_metadata_operand(
                                graph,
                                global_names,
                                &named,
                                scope,
                                spelling,
                                line,
                                &mut pending_metadata_values,
                                &mut wrappers,
                            )?
                        } else if let Some(name) = spelling.strip_prefix(b"%") {
                            let name = parsed_value_name(name, line, "local", false)?;
                            *named
                                .get(&name)
                                .ok_or_else(|| error(line, format!("unknown value %{name}")))?
                        } else if expected == TypeRef::LABEL {
                            return Err(error(line, "block operand must name a block"));
                        } else {
                            resolve_constant(graph, global_names, expected, spelling, line)?
                        };
                        if graph.value(value).unwrap().ty != expected {
                            return Err(error(
                                line,
                                format!("operand {} has the wrong type", spelling.escaped()),
                            ));
                        }
                        value
                    }
                };
                // Before upgrades the parser has appended instruction slots in text
                // order. The current block has begun, but this result is not defined
                // yet. An empty block never entered the instruction walk.
                let ahead = match graph.value(value).unwrap().kind {
                    ValueKind::Instruction(definition) => definition.slot() >= id.slot(),
                    ValueKind::Block(block) => graph
                        .block(block)
                        .unwrap()
                        .instructions()
                        .first()
                        .is_none_or(|first| first.slot() > id.slot()),
                    _ => false,
                };
                if ahead {
                    forward.push((slot, value, line));
                    continue;
                }
                graph
                    .set_initial_operand(slot, value, &mut checks)
                    .map_err(|err| error(line, format!("{err:?}")))?;
            }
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
            text_order::set_line(line);
            let record = graph.debug_record(id).unwrap();
            let slots: SmallVec<[_; 4]> = record.operands().into();
            let scope = graph.block(record.parent).unwrap().parent;
            for (slot, spelling) in slots.into_iter().zip(arguments) {
                let value = resolve_metadata_operand(
                    graph,
                    global_names,
                    &named,
                    scope,
                    &spelling,
                    line,
                    &mut pending_metadata_values,
                    &mut wrappers,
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
        types,
    } in pending_metadata_values
    {
        text_order::set_visible_types(types);
        text_order::set_line(line);
        let value = if let Some(local) = spelling.strip_prefix(b"%") {
            let name = parsed_value_name(local, line, "local", false)?;
            *locals
                .as_ref()
                .and_then(|names| names.get(&name))
                .ok_or_else(|| error(line, format!("unknown metadata value %{name}")))?
        } else {
            resolve_constant(graph, global_names, ty, &spelling, line)?
        };
        let ty = graph
            .prepare_parsed_type(ty)
            .map_err(|err| error(line, format!("{err:?}")))?;
        if graph.value(value).unwrap().ty != ty {
            return Err(error(line, "metadata value has the wrong type"));
        }
        graph
            .set_operand(slot, value)
            .map_err(|err| error(line, format!("{err:?}")))?;
    }
    text_order::set_visible_types(usize::MAX);
    Ok(())
}

/// The second half of reading a module, once every global exists: the pending operands,
/// initializers, metadata values and use-list orders are resolved, in the order Python makes
/// the uses, the legacy forms upgraded and the module verified.
#[allow(clippy::too_many_arguments)] // the reader's state, handed over as one
fn finish_module(
    mut graph: Module,
    mut global_names: HashMap<ValueName, ValueId>,
    pending_functions: Vec<PendingFunction<'_>>,
    pending_globals: Vec<PendingGlobal>,
    pending_indirect_symbols: Vec<PendingIndirectSymbol>,
    pending_metadata_values: Vec<PendingMetadataValue>,
    pending_use_list_orders: Vec<PendingUseListOrder>,
    verify: bool,
    options: &ParseOptions,
) -> Result<Module, ParseError> {
    graph.resolve_missing_attribute_groups();
    // All declarations are available before constants and operand types are
    // linked. Normalize stored types and pending expected types in this phase.
    // A name the text never defines stays unbound until the constants have been checked as
    // Python checks them while reading, which it reports first.
    let unbound = if verify {
        graph.bind_type_names().err()
    } else {
        None
    }
    .map(|err| error(1, format!("{err:?}")));
    if unbound.is_some() || !verify {
        graph
            .bind_known_type_names()
            .map_err(|err| error(1, format!("{err:?}")))?;
    }
    let resolved = resolve_operands(
        &mut graph,
        &mut global_names,
        pending_functions,
        pending_globals,
        pending_indirect_symbols,
        pending_metadata_values,
    );
    // Python reports the types the text never defined after all it found while reading it.
    let undefined = text_order::first_undefined_type(&graph);
    match resolved {
        Err(err) if text_order::is_text_order_error(&err) => return Err(err),
        Err(err) => return Err(undefined.unwrap_or(err)),
        Ok(()) => {
            if let Some(err) = undefined.or(unbound) {
                return Err(err);
            }
        }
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
                    .prepare_parsed_type(ty)
                    .map_err(|err| error(line, format!("{err:?}")))?;
                let value = if let Some(name) = spelling.strip_prefix(b"%") {
                    let name = parsed_value_name(name, line, "use-list value", false)?;
                    *locals
                        .as_ref()
                        .and_then(|names| names.get(&name))
                        .ok_or_else(|| error(line, "unknown use-list value"))?
                } else {
                    resolve_constant(&mut graph, &global_names, ty, &spelling, line)?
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
    graph
        .upgrade_deposit_extract_intrinsics()
        .map_err(|err| error(1, format!("{err:?}")))?;
    if options.llvm_intrinsic_attributes {
        graph
            .normalize_intrinsic_attributes()
            .map_err(|err| error(1, format!("{err:?}")))?;
    }
    if let Some(key) = graph.duplicate_module_flag() {
        // The module as a whole, without a line, as LLVM's verifier says it with the key.
        return Err(error(
            0,
            format!(
                "Duplicate module flag \"{}\": module flag identifiers must be unique (or of \
                 'require' type)",
                String::from_utf8_lossy(&key)
            ),
        ));
    }
    check_allocsize(&graph)?;
    graph.defer_metadata_scopes(false);
    graph
        .check_metadata_scopes()
        .and_then(|()| graph.check_argument_list_users())
        .map_err(|err| error(1, format!("{err:?}")))?;
    let verification_error = |graph: &Module, err| {
        if err == crate::llvm_ir::IrError::InterposableAlias
            && let Some((id, _)) = graph.alias_failure(!verify)
            && let Ok(Some(name)) = graph.value_name(id)
        {
            return error(
                0,
                format!("Alias cannot point to an interposable alias: @{name}"),
            );
        }
        error(1, format!("{err:?}"))
    };
    if verify {
        graph
            .bind_type_names()
            .map_err(|err| error(1, format!("{err:?}")))?;
        graph.defer_instruction_metadata_contracts(false);
        graph
            .verify()
            .map_err(|err| verification_error(&graph, err))?;
    } else {
        graph
            .bind_known_type_names()
            .map_err(|err| error(1, format!("{err:?}")))?;
        graph
            .verify_links()
            .map_err(|err| error(1, format!("{err:?}")))?;
        // MIR data can refer to definitions supplied by the MIR functions.
        // Recheck interposition now that the flags are complete, allowing declarations.
        graph
            .check_aliases(true)
            .map_err(|err| verification_error(&graph, err))?;
        graph.defer_instruction_metadata_contracts(false);
    }
    graph.share_call_attributes();
    graph.finish_value_names(options.discard_value_names, options.detached_block_labels);
    Ok(graph)
}
