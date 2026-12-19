//! Queries on generic MIR operations and values (Python's `isel/matchers.py`).
//!
//! Patterns operate on operations and values of a [`Context`] directly. These helpers share
//! opcode tests, logical types, and typed property queries. Constants are what their
//! definitions say: an integer is the `IConst` record, an opaque constant or global the
//! `LlvmSource` payload. Construction helpers are in [`super::builder`]. Value queries accept
//! SSA values only; pass a specific result to them. Void operations have no data result.
use crate::bytes::ByteString;
use crate::ir::{BlockId, OperandId, OperationId, ValueId, ValueProducer};
use crate::mir::generic::{BuiltinCall, Call, GenericProps, InlineAsmCall, LlvmSource};
use crate::mir::{Context, DataValue, GenericOp, LlvmType, OperationProperties, Type};
use num_bigint::BigInt;

pub fn properties(context: &Context, op: OperationId) -> &OperationProperties {
    context
        .operation(op)
        .properties::<OperationProperties>()
        .expect("MIR properties")
}

pub fn generic(context: &Context, op: OperationId) -> &GenericProps {
    properties(context, op).generic()
}

/// The operation that defines a value, `None` for a block argument.
pub fn defining_op(context: &Context, value: ValueId) -> Option<OperationId> {
    match context.value(value).owner {
        ValueProducer::Operation(op) => Some(op),
        ValueProducer::Block(_) => None,
    }
}

/// Whether the value's producer has one of these opcodes; a block argument has none.
pub fn matches(context: &Context, value: ValueId, ops: &[GenericOp]) -> bool {
    defining_op(context, value)
        .and_then(|op| context.try_opcode(op))
        .is_some_and(|opcode| ops.iter().any(|o| o.id() == opcode))
}

/// The `LlvmSource` of a constant or global definition.
pub fn source(context: &Context, value: ValueId) -> Option<&LlvmSource> {
    let op = defining_op(context, value)?;
    match generic(context, op) {
        GenericProps::LlvmSource(source) => Some(source),
        _ => None,
    }
}

/// The symbol a global definition names.
pub fn global_symbol(context: &Context, value: ValueId) -> Option<&ByteString> {
    if !matches(context, value, &[GenericOp::Global]) {
        return None;
    }
    match &source(context, value)?.payload {
        DataValue::Symbol(name) | DataValue::TypedSymbol(_, name) => Some(name),
        _ => None,
    }
}

/// Whether the symbol attributes a `Global` carries itself (as when the module's data does not
/// define the symbol) make it `dso_local`: stated, or implied by local linkage or a visibility
/// other than default (not for `extern_weak`).
pub fn global_declares_dso_local(context: &Context, value: ValueId) -> bool {
    let Some(source) = source(context, value) else {
        return false;
    };
    if matches!(
        source.attributes.get("dso_local"),
        Some(DataValue::Bool(true))
    ) {
        return true;
    }
    let name = |key: &str| match source.attributes.get(key) {
        Some(DataValue::Enum(text)) => Some(text.rsplit('.').next().unwrap_or(text).to_string()),
        Some(DataValue::String(text)) if let Some(text) = text.to_str() => {
            Some(text.rsplit('.').next().unwrap_or(text).to_string())
        }
        _ => None,
    };
    let linkage = name("linkage");
    matches!(linkage.as_deref(), Some("internal" | "private"))
        || (name("visibility").is_some_and(|v| v != "default")
            && linkage.as_deref() != Some("extern_weak"))
}

/// The symbol of the variable whose address a `ThreadLocal` definition is.
pub fn thread_local_variable(context: &Context, value: ValueId) -> Option<&ByteString> {
    if !matches(context, value, &[GenericOp::ThreadLocal]) {
        return None;
    }
    match &source(context, value)?.payload {
        DataValue::Symbol(name) | DataValue::TypedSymbol(_, name) => Some(name),
        _ => None,
    }
}

/// Selection may choose bits for either.
pub fn is_undef_or_poison(context: &Context, value: ValueId) -> bool {
    matches(
        context,
        value,
        &[GenericOp::Undef, GenericOp::Poison, GenericOp::Arbitrary],
    )
}

/// The value of an integer constant, an `iconst`.
pub fn int_constant(context: &Context, value: ValueId) -> Option<&BigInt> {
    let op = defining_op(context, value)?;
    match generic(context, op) {
        GenericProps::IConst(constant) => Some(&constant.value),
        _ => None,
    }
}

/// The spelling of a floating-point constant, an `fconst`.
pub fn float_constant(context: &Context, value: ValueId) -> Option<&str> {
    let op = defining_op(context, value)?;
    match generic(context, op) {
        GenericProps::FConst(constant) => Some(&constant.text),
        _ => None,
    }
}

/// The first data (non-state) result of an operation.
pub fn result_value(context: &Context, op: OperationId) -> ValueId {
    let result = context
        .operation(op)
        .results()
        .first()
        .copied()
        .expect("an operation with a result");
    assert!(
        context.value(result).ty != Type::State,
        "the first result is a state"
    );
    result
}

/// The logical LLVM type of a value.
pub fn value_type(context: &Context, value: ValueId) -> LlvmType {
    match context.value(value).ty.unconstrained() {
        Type::Llvm(text) => LlvmType::from_mir_text(text),
        // A legalized carrier: its logical type is its source's, else the integer of its width.
        Type::Scalar {
            source: None, bits, ..
        } => LlvmType::Integer(*bits),
        Type::Scalar {
            source: Some(source),
            ..
        } => LlvmType::from_mir_text(source),
        other => panic!("{other} is not an LLVM type"),
    }
}

pub fn operand_value(context: &Context, operand: OperandId) -> ValueId {
    context
        .operand(operand)
        .value
        .expect("an operand with a value")
}

/// The non-state operands of an operation.
pub fn data_inputs(context: &Context, op: OperationId) -> Vec<ValueId> {
    context
        .operation(op)
        .operands()
        .iter()
        .filter_map(|&o| context.operand(o).value)
        .filter(|&v| context.value(v).ty != Type::State)
        .collect()
}

/// Operand `index` of the operation that defines `value`.
pub fn input_value(context: &Context, value: ValueId, index: usize) -> ValueId {
    let op = defining_op(context, value).expect("a value defined by an operation");
    operand_value(context, context.operation(op).operands()[index])
}

/// The uses of a value.
pub fn data_uses(context: &Context, value: ValueId) -> &[OperandId] {
    context.value(value).uses()
}

/// The fields the three call records share.
pub struct CallView<'a> {
    pub function_type: &'a Type,
    pub num_arguments: i64,
    pub calling_convention: i64,
    pub flags: crate::mir::generic::Flags,
    pub attributes: &'a [DataValue],
    pub argument_attributes: &'a [Vec<DataValue>],
    pub return_attributes: &'a [DataValue],
    pub bundles: &'a [DataValue],
    pub forwards_variadic_arguments: bool,
    pub range: Option<&'a [i64]>,
    pub tail_kind: crate::mir::generic::TailCallKind,
}

macro_rules! view {
    ($call:expr) => {
        CallView {
            function_type: &$call.function_type,
            num_arguments: $call.num_arguments,
            calling_convention: $call.calling_convention,
            flags: $call.flags,
            attributes: &$call.attributes,
            argument_attributes: &$call.argument_attributes,
            return_attributes: &$call.return_attributes,
            bundles: &$call.bundles,
            forwards_variadic_arguments: $call.forwards_variadic_arguments,
            range: $call.range.as_deref(),
            tail_kind: $call.tail_kind,
        }
    };
}

/// The properties of a call, invoke or intrinsic or inline assembly call.
pub fn call_view(context: &Context, op: OperationId) -> Option<CallView<'_>> {
    Some(match generic(context, op) {
        GenericProps::Call(call) => view!(call),
        GenericProps::BuiltinCall(call) => view!(call),
        GenericProps::InlineAsmCall(call) => view!(call),
        _ => return None,
    })
}

pub fn call_record(context: &Context, op: OperationId) -> Option<&Call> {
    match generic(context, op) {
        GenericProps::Call(call) => Some(call),
        _ => None,
    }
}

pub fn builtin_record(context: &Context, op: OperationId) -> Option<&BuiltinCall> {
    match generic(context, op) {
        GenericProps::BuiltinCall(call) => Some(call),
        _ => None,
    }
}

pub fn asm_record(context: &Context, op: OperationId) -> Option<&InlineAsmCall> {
    match generic(context, op) {
        GenericProps::InlineAsmCall(call) => Some(call),
        _ => None,
    }
}

/// Whether the call's callee is not an operand: intrinsics and inline assembly.
pub fn is_special_call(opcode: crate::ir::OpId) -> bool {
    [
        GenericOp::BuiltinCall,
        GenericOp::InlineAsmCall,
        GenericOp::BuiltinCallBr,
        GenericOp::InlineAsmCallBr,
    ]
    .iter()
    .any(|o| o.id() == opcode)
}

/// The arguments of a call.
pub fn call_arguments(context: &Context, op: OperationId) -> Vec<ValueId> {
    let offset = usize::from(!is_special_call(context.opcode(op)));
    let count = call_view(context, op).map_or(0, |v| v.num_arguments.max(0) as usize);
    context.operation(op).operands()[offset..offset + count]
        .iter()
        .map(|&o| operand_value(context, o))
        .collect()
}

/// The name of the intrinsic a builtin call calls, or of the function a direct call calls.
/// The name as text for matching against known names: a name that is no UTF-8 is spelled as
/// messages show it, which matches none (Python compares its `str` with surrogates).
pub fn callee_name(context: &Context, op: OperationId) -> Option<String> {
    let opcode = context.try_opcode(op)?;
    let name = if opcode == GenericOp::BuiltinCall.id() || opcode == GenericOp::BuiltinCallBr.id() {
        &builtin_record(context, op)?.callee_name
    } else {
        direct_callee(context, op)?
    };
    Some(name.to_text())
}

/// The function an ordinary direct call calls; `None` for any other operation, an indirect call
/// among them.
pub fn direct_callee(context: &Context, op: OperationId) -> Option<&ByteString> {
    if context.try_opcode(op)? != GenericOp::Call.id() {
        return None;
    }
    let callee = operand_value(context, *context.operation(op).operands().first()?);
    global_symbol(context, callee)
}

/// The function a call or invoke names, whose declared attributes belong to the call's ABI (the
/// `payload` of the target in Python's `call_argument_attributes`).
pub fn called_function(context: &Context, op: OperationId) -> Option<&ByteString> {
    let opcode = context.try_opcode(op)?;
    if opcode != GenericOp::Call.id() && opcode != GenericOp::Invoke.id() {
        return None;
    }
    let callee = operand_value(context, *context.operation(op).operands().first()?);
    global_symbol(context, callee)
}

/// The argument's explicit alignment, or one byte without a promise.
pub fn argument_alignment(context: &Context, op: OperationId, index: usize) -> i64 {
    let Some(view) = call_view(context, op) else {
        return 1;
    };
    let Some(attributes) = view.argument_attributes.get(index) else {
        return 1;
    };
    for attribute in attributes {
        if let DataValue::Constructor(_, fields) = attribute {
            let field = |name: &str| fields.iter().find(|(k, _)| k == name).map(|(_, v)| v);
            if field("name") == Some(&DataValue::String("align".into()))
                && let Some(DataValue::Number(n)) = field("argument")
                && let Ok(n) = n.parse()
            {
                return n;
            }
        }
    }
    1
}

/// The value `argument` of a block takes on its edges from `predecessor`, which agree.
pub fn incoming_value(context: &Context, argument: ValueId, predecessor: BlockId) -> ValueId {
    let ValueProducer::Block(block) = context.value(argument).owner else {
        panic!("a block argument");
    };
    let number = context.value(argument).number();
    let mut found = None;
    for &edge in context.block(block).incoming() {
        let edge = context.edge(edge);
        if edge.source == predecessor {
            let value = operand_value(context, edge.operands()[number]);
            assert!(
                found.is_none_or(|f| f == value),
                "edges from one block disagree"
            );
            found = Some(value);
        }
    }
    found.expect("an edge from the predecessor")
}

/// The width of an integer value.
pub fn integer_bits(context: &Context, value: ValueId) -> u32 {
    value_type(context, value)
        .integer_bits()
        .expect("an integer value")
}

/// The logical pointer address space, or `None` for a non-pointer value.
pub fn pointer_address_space(context: &Context, value: ValueId) -> Option<u32> {
    value_type(context, value).address_space()
}

/// Optional range-metadata bounds on the record families carrying value facts.
pub fn range_bounds(context: &Context, op: OperationId) -> Option<&[i64]> {
    match generic(context, op) {
        GenericProps::BinOp(r) => r.range.as_deref(),
        GenericProps::Cast(r) => r.range.as_deref(),
        GenericProps::Compare(r) => r.range.as_deref(),
        GenericProps::Load(r) => r.range.as_deref(),
        GenericProps::Call(r) => r.range.as_deref(),
        GenericProps::BuiltinCall(r) => r.range.as_deref(),
        GenericProps::InlineAsmCall(r) => r.range.as_deref(),
        _ => None,
    }
}

/// Probabilities of a future branch on this select's condition.
pub fn select_probabilities(context: &Context, op: OperationId) -> Option<&[i64]> {
    match generic(context, op) {
        GenericProps::Select(select) => select.probabilities.as_deref(),
        _ => None,
    }
}

/// The constant global and byte offset a copy reads from, if known: the global itself or
/// byte offsets added to it. (A constant expression addressing a global is not looked into.)
pub fn constant_source(
    context: &Context,
    data: Option<&crate::llvm_ir::Module>,
    layout: &crate::llvm_ir::DataLayout,
    value: ValueId,
    depth: usize,
) -> Option<(crate::llvm_ir::GlobalId, i128)> {
    let data = data?;
    if let Some(name) = global_symbol(context, value) {
        return global_variable(data, name);
    }
    // A constant expression, as Python's `constant_global_address`.
    if let Some(op) = defining_op(context, value)
        && context.opcode(op) == GenericOp::Constant.id()
        && let GenericProps::LlvmSource(source) = generic(context, op)
        && let Some(DataValue::String(text)) = source.attributes.get("constant")
        && let Some(text) = text.to_str()
    {
        return constant_text_address(data, layout, text, 0);
    }
    if depth < 8 && matches(context, value, &[GenericOp::PtrAdd]) {
        let operation = defining_op(context, value)?;
        let operands = context.operation(operation).operands();
        let base = operand_value(context, operands[0]);
        let amount = operand_value(context, operands[1]);
        let offset = i128::try_from(int_constant(context, amount)?).ok()?;
        let (global, base) = constant_source(context, Some(data), layout, base, depth + 1)?;
        return Some((global, base + offset));
    }
    None
}

fn global_variable(
    data: &crate::llvm_ir::Module,
    name: &[u8],
) -> Option<(crate::llvm_ir::GlobalId, i128)> {
    let global = data.named_global(name)?;
    match data.value(global).ok()?.kind {
        crate::llvm_ir::ValueKind::Global(id) => Some((id, 0)),
        _ => None,
    }
}

/// The global and byte offset a pointer constant written as text addresses: a global, a
/// `getelementptr` of constant indices of one (also Python's constant `ptradd`, which it writes
/// as one), or a `bitcast` of one (Python's `constant_global_address`).
fn constant_text_address(
    data: &crate::llvm_ir::Module,
    layout: &crate::llvm_ir::DataLayout,
    text: &str,
    depth: usize,
) -> Option<(crate::llvm_ir::GlobalId, i128)> {
    use crate::isel::constant_expr::{parse_constant_expr, split_type};
    use crate::isel::generic_rewrite::{GepIndex, decompose_indices};
    if depth >= 8 {
        return None;
    }
    let (ty, value) = split_type(text)?;
    if let Some(name) = value.strip_prefix('@') {
        return global_variable(data, name.trim_matches('"').as_bytes());
    }
    let LlvmType::Pointer { address_space } = LlvmType::parse(ty)? else {
        return None;
    };
    let expr = parse_constant_expr(text)?;
    if expr.opcode == "bitcast" {
        let (operand_type, operand) = expr.operands.first()?;
        return constant_text_address(
            data,
            layout,
            &format!("{} {operand}", operand_type.mir_text()),
            depth + 1,
        );
    }
    if expr.opcode != "getelementptr" {
        return None;
    }
    let source = expr.source_type.as_ref()?;
    let ((base_type, base), indices) = expr.operands.split_first()?;
    let indices: Vec<GepIndex> = indices
        .iter()
        .map(|(t, v)| GepIndex {
            bits: match t {
                LlvmType::Integer(bits) => *bits,
                _ => 0,
            },
            constant: v.parse().ok(),
        })
        .collect();
    let (_, terms, offset) = decompose_indices(layout, address_space, source, &indices)?;
    if !terms.is_empty() {
        return None;
    }
    let (global, start) = constant_text_address(
        data,
        layout,
        &format!("{} {base}", base_type.mir_text()),
        depth + 1,
    )?;
    Some((global, start + offset))
}

/// Whether the value is a `ptr null` constant (of any address space).
pub fn is_null_pointer(context: &Context, value: ValueId) -> bool {
    let Some(op) = defining_op(context, value) else {
        return false;
    };
    let GenericProps::LlvmSource(source) = generic(context, op) else {
        return false;
    };
    context.opcode(op) == GenericOp::Constant.id()
        && matches!(
            source.attributes.get("constant"),
            Some(DataValue::String(text))
                if text.strip_suffix(b" null").is_some_and(|ty| ty == b"ptr" || ty.starts_with(b"ptr addrspace("))
        )
}

/// One lane of a constant integer vector, or the one of a scalar.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IntLane {
    /// The value modulo 2^bits.
    Value(u128),
    Undef,
    Poison,
}

/// The lanes of an integer or fixed integer vector constant (a scalar is one lane); none for
/// other values, and for undef and poison as a whole.
pub fn int_lanes(context: &Context, value: ValueId) -> Option<Vec<IntLane>> {
    let ty = value_type(context, value);
    let (count, element) = match &ty {
        LlvmType::Vector {
            count,
            scalable: false,
            element,
        } => (*count as usize, &**element),
        other => (1, other),
    };
    let LlvmType::Integer(bits) = element else {
        return None;
    };
    if *bits > 128 {
        return None;
    }
    let mask = if *bits == 128 {
        u128::MAX
    } else {
        (1u128 << bits) - 1
    };
    if let Some(constant) = int_constant(context, value) {
        let reduced =
            num_traits::ToPrimitive::to_u128(&(constant.clone() & num_bigint::BigInt::from(mask)))?;
        return Some(vec![IntLane::Value(reduced)]);
    }
    let op = defining_op(context, value)?;
    if context.opcode(op) != GenericOp::Constant.id() {
        return None;
    }
    let GenericProps::LlvmSource(source) = generic(context, op) else {
        return None;
    };
    let DataValue::String(text) = source.attributes.get("constant")? else {
        return None;
    };
    let rest = text.to_str()?.strip_prefix('<')?;
    let (_, rest) = rest.split_once('>')?;
    let rest = rest.trim();
    if rest == "zeroinitializer" {
        return Some(vec![IntLane::Value(0); count]);
    }
    let inner = rest.strip_prefix('<')?.strip_suffix('>')?;
    let mut lanes = Vec::new();
    for lane in crate::isel::constant_expr::split_top_level(inner) {
        let (lane_type, lane_value) = lane.trim().split_once(' ')?;
        if lane_type != format!("i{bits}") {
            return None;
        }
        lanes.push(match lane_value.trim() {
            "poison" => IntLane::Poison,
            "undef" => IntLane::Undef,
            "true" => IntLane::Value(1),
            "false" => IntLane::Value(0),
            number => {
                let parsed: num_bigint::BigInt = number.parse().ok()?;
                let reduced =
                    num_traits::ToPrimitive::to_u128(&(parsed & num_bigint::BigInt::from(mask)))?;
                IntLane::Value(reduced)
            }
        });
    }
    (lanes.len() == count).then_some(lanes)
}

/// Whether the value is a constant `zeroinitializer` (of any type).
pub fn is_zeroinitializer(context: &Context, value: ValueId) -> bool {
    let Some(op) = defining_op(context, value) else {
        return false;
    };
    let GenericProps::LlvmSource(source) = generic(context, op) else {
        return false;
    };
    context.opcode(op) == GenericOp::Constant.id()
        && matches!(
            source.attributes.get("constant"),
            Some(DataValue::String(text)) if text.ends_with(b" zeroinitializer")
        )
}

/// The lane `number` of a constant vector as the text of its element type and value
/// (`("i32", "5")`, `("ptr", "null")`), none for what is not a written-out vector constant.
pub fn vector_constant_lane(
    context: &Context,
    value: ValueId,
    number: usize,
) -> Option<(String, String)> {
    let op = defining_op(context, value)?;
    let GenericProps::LlvmSource(source) = generic(context, op) else {
        return None;
    };
    let DataValue::String(text) = source.attributes.get("constant")? else {
        return None;
    };
    let inner = text
        .to_str()?
        .split_once('>')?
        .1
        .trim()
        .strip_prefix('<')?
        .strip_suffix('>')?;
    // A lane may be a constant expression with commas of its own.
    let lane = *crate::isel::constant_expr::split_top_level(inner).get(number)?;
    let (ty, value) = lane.trim().split_once(' ')?;
    Some((ty.to_string(), value.trim().to_string()))
}

/// The indices of a constant shuffle mask (none for a poison lane), of the shuffle that makes
/// `value`.
pub fn vector_mask(context: &Context, value: ValueId) -> Option<Vec<Option<usize>>> {
    let op = defining_op(context, value)?;
    let mask = operand_value(context, *context.operation(op).operands().get(2)?);
    let count = match value_type(context, value) {
        LlvmType::Vector { count, .. } => count as usize,
        _ => return None,
    };
    if matches(context, mask, &[GenericOp::Poison]) {
        return Some(vec![None; count]);
    }
    let lanes = int_lanes(context, mask)?;
    Some(
        lanes
            .into_iter()
            .map(|lane| match lane {
                IntLane::Value(v) => Some(v as usize),
                _ => None,
            })
            .collect(),
    )
}

/// An integer constant, or the one integer in every lane of an explicit constant vector.
pub fn splat_int(context: &Context, value: ValueId) -> Option<BigInt> {
    if let Some(constant) = int_constant(context, value) {
        return Some(constant.clone());
    }
    if !matches(context, value, &[GenericOp::Constant]) || is_zeroinitializer(context, value) {
        return None;
    }
    let LlvmType::Vector { count, element, .. } = value_type(context, value) else {
        return None;
    };
    let LlvmType::Integer(_) = *element else {
        return None;
    };
    let mut first: Option<BigInt> = None;
    for lane in 0..count as usize {
        let (_, text) = vector_constant_lane(context, value, lane)?;
        let number: BigInt = match text.as_str() {
            "true" => 1.into(),
            "false" => 0.into(),
            other => other.parse().ok()?,
        };
        match &first {
            None => first = Some(number),
            Some(f) if *f == number => {}
            _ => return None,
        }
    }
    first
}
