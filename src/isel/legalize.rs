//! Scalar type and operation legalization driven by a target policy (Python's
//! `isel/legalize.py` with `x86/isel/legalize.py`).
//!
//! The carrier retains the logical integer/pointer type and target register width. Integer
//! consumers extend when high bits matter. Pointers retain their address space. Memory access
//! and comparison widths are separate choices.
use super::rewrite::{RewriteContext, RewriteRule, apply_rewrites, matchers, rewrites_of};
use crate::ir::{OperationId, ValueId};
use crate::mir::generic::{Fields, GenericProps, Predicate};
use crate::mir::{GenericOp, LlvmType, OperationProperties, Type};
use crate::x86::abi::{extend_before, known_extended};
use num_bigint::BigInt;
use num_traits::One;

const FLAG_DISJOINT: u32 = 8;
const SEGMENT_ADDRESS_SPACES: [u32; 3] = [256, 257, 258];

/// The carrier width of an integer of `source_bits` bits: x86 computes in 32 or 64.
fn carrier_bits(source_bits: u32) -> Option<u32> {
    match source_bits {
        1..=32 => Some(32),
        33..=64 => Some(64),
        _ => None,
    }
}

fn pointer_carrier_bits(cx: &RewriteContext<'_, ()>, address_space: u32) -> Option<u32> {
    if (address_space != 0 && !SEGMENT_ADDRESS_SPACES.contains(&address_space))
        || cx.layout.pointer_size_bits(address_space).ok()? != 64
    {
        return None;
    }
    Some(64)
}

fn comparison_bits(source_bits: u32) -> Option<u32> {
    if [8, 16, 32, 64].contains(&source_bits) {
        Some(source_bits)
    } else {
        carrier_bits(source_bits)
    }
}

fn memory_bits(source_bits: u32) -> Option<u32> {
    let access = source_bits.div_ceil(8) * 8;
    [8, 16, 32, 64].contains(&access).then_some(access)
}

/// Assign integer/pointer carriers while preserving each logical source type.
pub fn legalize_scalar_types(cx: &mut RewriteContext<'_, ()>) -> bool {
    let mut values: Vec<ValueId> = Vec::new();
    for block in cx.blocks() {
        values.extend(cx.context.block(block).arguments());
    }
    for block in cx.blocks() {
        for &operation in cx.context.block(block).operations() {
            values.extend(cx.context.operation(operation).results());
        }
    }
    let mut changed = false;
    for value in values {
        let Type::Llvm(text) = &cx.context.value(value).ty else {
            continue;
        };
        let source = LlvmType::from_mir_text(text);
        let width = match &source {
            LlvmType::Integer(bits) => carrier_bits(*bits),
            LlvmType::Pointer { address_space } => pointer_carrier_bits(cx, *address_space),
            _ => None,
        };
        let Some(width) = width else { continue };
        let own = matches!(source, LlvmType::Integer(bits) if bits == width);
        let ty = Type::Scalar {
            bits: width,
            source: (!own).then(|| source.mir_text()),
        };
        cx.context.set_value_type(value, ty);
        changed = true;
    }
    changed
}

/// The integer width a value is logically computed in.
fn logical_bits(cx: &RewriteContext<'_, ()>, value: ValueId) -> Option<u32> {
    match cx.context.value(value).ty.unconstrained() {
        Type::Scalar { bits, source: None } => Some(*bits),
        Type::Scalar {
            bits,
            source: Some(source),
        } => match LlvmType::from_mir_text(source) {
            LlvmType::Integer(width) => Some(width),
            _ => {
                let _ = bits;
                None
            }
        },
        Type::Llvm(text) => match LlvmType::from_mir_text(text) {
            LlvmType::Integer(width) => Some(width),
            _ => None,
        },
        _ => None,
    }
}

fn legalize_null_pointer(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    if !matchers::is_null_pointer(cx.context, result)
        || !matches!(
            cx.context.value(result).ty.unconstrained(),
            Type::Scalar { .. }
        )
    {
        return false;
    }
    cx.context
        .set_operation_name(operation, GenericOp::Iconst.id());
    set_generic(
        cx,
        operation,
        GenericProps::IConst(crate::mir::generic::IConst {
            value: BigInt::from(0),
        }),
    );
    true
}

fn set_generic(cx: &mut RewriteContext<'_, ()>, operation: OperationId, generic: GenericProps) {
    cx.context
        .properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .generic = generic;
}

fn legalize_undefined(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    if !matches!(
        cx.context.value(result).ty.unconstrained(),
        Type::Scalar { .. }
    ) {
        return false;
    }
    cx.context
        .set_operation_name(operation, GenericOp::Arbitrary.id());
    set_generic(
        cx,
        operation,
        GenericProps::Arbitrary(crate::mir::generic::Arbitrary {
            register_class: None,
        }),
    );
    true
}

fn legalize_binary(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    let Some(bits) = logical_bits(cx, result) else {
        return false;
    };
    let GenericProps::BinOp(properties) = matchers::generic(cx.context, operation) else {
        return false;
    };
    if properties.operation_bits.is_some() {
        return false;
    }
    let Some(width) = carrier_bits(bits) else {
        return false;
    };
    // Wrapping arithmetic and bitwise operations depend only on low bits. Dropping poison-producing
    // nsw/nuw flags is a valid refinement; `disjoint` still holds where it counts.
    let mut record = properties.clone();
    record.flags = crate::mir::generic::Flags(record.flags.0 & FLAG_DISJOINT);
    record.operation_bits = Some(i64::from(width));
    set_generic(cx, operation, GenericProps::BinOp(record));
    true
}

fn legalize_compare(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let GenericProps::Compare(properties) = matchers::generic(cx.context, operation) else {
        return false;
    };
    if properties.operation_bits.is_some() {
        return false;
    }
    let predicate = properties.pred;
    let mut record = properties.clone();
    let operands = cx.context.operation(operation).operands().to_vec();
    let (a, b) = (
        matchers::operand_value(cx.context, operands[0]),
        matchers::operand_value(cx.context, operands[1]),
    );
    let Some(bits) = logical_bits(cx, a) else {
        return false;
    };
    if logical_bits(cx, b) != Some(bits) {
        return false;
    }
    let Some(width) = comparison_bits(bits) else {
        return false;
    };
    if width != bits {
        let sign = matches!(
            predicate,
            Predicate::Slt | Predicate::Sle | Predicate::Sgt | Predicate::Sge
        );
        for operand in operands {
            let value = matchers::operand_value(cx.context, operand);
            let extended = extend_before(cx.context, operation, value, sign, width);
            cx.context.set_operand(operand, Some(extended));
        }
    }
    record.operation_bits = Some(i64::from(width));
    set_generic(cx, operation, GenericProps::Compare(record));
    true
}

fn legalize_load(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let GenericProps::Load(properties) = matchers::generic(cx.context, operation) else {
        return false;
    };
    if properties.memory_bits.is_some() {
        return false;
    }
    let LlvmType::Integer(bits) = cx.value_type(cx.result(operation)) else {
        return false;
    };
    let Some(width) = memory_bits(bits) else {
        return false;
    };
    if properties.ordering.is_some() && width != bits {
        panic!("Atomic i{bits} memory access is not legalized");
    }
    let mut record = properties.clone();
    record.memory_bits = Some(i64::from(width));
    set_generic(cx, operation, GenericProps::Load(record));
    true
}

/// The value masked to its logical width, in front of `anchor`.
fn masked_value(cx: &mut RewriteContext<'_, ()>, anchor: OperationId, value: ValueId) -> ValueId {
    let ty = cx.context.value(value).ty.clone();
    let Type::Scalar {
        bits: carrier,
        source,
    } = ty.unconstrained().clone()
    else {
        unreachable!()
    };
    let source_bits = match &source {
        None => carrier,
        Some(s) => match LlvmType::from_mir_text(s) {
            LlvmType::Integer(width) => width,
            _ => carrier,
        },
    };
    let result_type = ty.clone();
    let block = cx.block_of(anchor);
    let index = cx
        .context
        .block(block)
        .operations()
        .iter()
        .position(|&o| o == anchor)
        .unwrap();
    if let Some(constant) = matchers::int_constant(cx.context, value).cloned() {
        let masked = constant & ((BigInt::one() << source_bits) - 1);
        let folded = cx.context.add_operation(
            block,
            GenericOp::Iconst.id(),
            OperationProperties::new(GenericProps::IConst(crate::mir::generic::IConst {
                value: masked,
            })),
        );
        cx.context.move_operation(folded, block, index);
        return cx.context.add_result(folded, result_type);
    }
    let mask = cx.context.add_operation(
        block,
        GenericOp::Iconst.id(),
        OperationProperties::new(GenericProps::IConst(crate::mir::generic::IConst {
            value: (BigInt::one() << source_bits) - 1,
        })),
    );
    cx.context.move_operation(mask, block, index);
    let mask_value = cx.context.add_result(
        mask,
        Type::Scalar {
            bits: carrier,
            source: None,
        },
    );
    let fields = Fields::new().operation_bits(i64::from(carrier));
    let and = cx.context.add_operation(
        block,
        GenericOp::And.id(),
        OperationProperties::new(
            GenericProps::from_attributes(GenericOp::And.info().props, fields.0).unwrap(),
        ),
    );
    cx.context.move_operation(and, block, index + 1);
    crate::mir::add_mi_operand(cx.context, and, Some(value), None);
    crate::mir::add_mi_operand(cx.context, and, Some(mask_value), None);
    cx.context.add_result(and, result_type)
}

fn legalize_store(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let GenericProps::Store(properties) = matchers::generic(cx.context, operation) else {
        return false;
    };
    if properties.memory_bits.is_some() {
        return false;
    }
    let slot = cx.context.operation(operation).operands()[0];
    let value = matchers::operand_value(cx.context, slot);
    let LlvmType::Integer(bits) = cx.value_type(value) else {
        return false;
    };
    let Some(width) = memory_bits(bits) else {
        return false;
    };
    if properties.ordering.is_some() && width != bits {
        panic!("Atomic i{bits} memory access is not legalized");
    }
    let mut record = properties.clone();
    if width != bits
        && matches!(
            cx.context.value(value).ty.unconstrained(),
            Type::Scalar { .. }
        )
        && !known_extended(cx.context, value, false, width)
    {
        let masked = masked_value(cx, operation, value);
        cx.context.set_operand(slot, Some(masked));
    }
    record.memory_bits = Some(i64::from(width));
    set_generic(cx, operation, GenericProps::Store(record));
    true
}

const POOL_PREFIX: &str = "const.";

/// Nonzero float and double constants come from the constant pool: a load of a pooled global.
fn legalize_float_constant(cx: &mut RewriteContext<'_, ()>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    if !matches!(ty, LlvmType::Float | LlvmType::Double) {
        return false;
    }
    let Some(text) = matchers::float_constant(cx.context, result).map(str::to_string) else {
        return false;
    };
    let llvm = ty.to_llvm().expect("a float type");
    let bits = crate::llvm_text::floating::parse_value_literal(&llvm, &text)
        .unwrap_or_else(|| panic!("a float literal: {text}"));
    if bits == 0 {
        // +0.0 is directly selectable as a zeroing idiom. -0.0 is not.
        return false;
    }
    let width = if ty == LlvmType::Float { 32 } else { 64 };
    let base = format!(
        "{POOL_PREFIX}{}.f{width}.{bits:0w$x}",
        cx.function.name,
        w = width / 4
    );
    let (mut name, mut suffix) = (base.clone(), 0);
    loop {
        let taken = cx
            .data
            .as_ref()
            .is_some_and(|d| d.named_global(name.as_bytes()).is_some());
        if !taken {
            break;
        }
        suffix += 1;
        name = format!("{base}.{suffix}");
    }
    let prefix = format!("@{name} =");
    let existing = cx
        .new_pool_entries
        .iter()
        .any(|l| l.trim_start().starts_with(&prefix))
        || cx
            .function
            .constant_pool
            .as_deref()
            .is_some_and(|pool| pool.lines().any(|l| l.trim_start().starts_with(&prefix)));
    if existing {
        return pooled_load(cx, operation, &name, width);
    }
    let literal =
        crate::llvm_text::floating::format_floating_bits(&llvm, bits).expect("a float literal");
    let type_text = if width == 32 { "float" } else { "double" };
    let line = format!(
        "@{name} = private unnamed_addr constant {type_text} {literal}, align {}",
        width / 8
    );
    cx.new_pool_entries.push(line);
    pooled_load(cx, operation, &name, width)
}

/// The constant `operation` stands for becomes a load of the pooled global `name`.
fn pooled_load(
    cx: &mut RewriteContext<'_, ()>,
    operation: OperationId,
    name: &str,
    width: usize,
) -> bool {
    let block = cx.block_of(operation);
    let index = cx
        .context
        .block(block)
        .operations()
        .iter()
        .position(|&o| o == operation)
        .unwrap();
    let address = cx.context.add_operation(
        block,
        GenericOp::Global.id(),
        OperationProperties::new(GenericProps::LlvmSource(crate::mir::generic::LlvmSource {
            payload: crate::mir::DataValue::Symbol(name.to_string()),
            attributes: Default::default(),
        })),
    );
    cx.context.move_operation(address, block, index);
    let pointer = cx.context.add_result(
        address,
        Type::Scalar {
            bits: 64,
            source: Some("ptr".into()),
        },
    );
    let arbitrary = cx.context.add_operation(
        block,
        GenericOp::ArbitraryState.id(),
        OperationProperties::new(GenericProps::Plain(crate::mir::generic::Plain)),
    );
    cx.context.move_operation(arbitrary, block, index + 1);
    let state = cx.context.add_result(arbitrary, Type::State);
    // Keep the data result identity, including its current type and uses.
    cx.context
        .set_operation_name(operation, GenericOp::Load.id());
    let load = GenericProps::from_attributes(
        GenericOp::Load.info().props,
        Fields::new().align((width / 8) as i64).0,
    )
    .unwrap();
    set_generic(cx, operation, load);
    crate::mir::add_mi_operand(cx.context, operation, Some(pointer), None);
    crate::mir::add_mi_operand(cx.context, operation, Some(state), None);
    // Unused: nothing can modify the pool.
    cx.context.add_result(operation, Type::State);
    true
}

fn rule<F: Fn(&mut RewriteContext<'_, ()>, OperationId) -> bool + 'static>(
    f: F,
    ops: &[GenericOp],
) -> RewriteRule<()> {
    RewriteRule::new(f).on_operations(ops)
}

/// The scalar operation, constant and memory rules of x86.
pub fn x86_scalar_rules() -> Vec<RewriteRule<()>> {
    use GenericOp::*;
    vec![
        rule(legalize_null_pointer, &[Constant]),
        rule(legalize_undefined, &[Undef, Poison]),
        rule(legalize_binary, &[Add, Sub, Mul, And, Or, Xor]),
        rule(legalize_compare, &[Icmp]),
        rule(legalize_load, &[Load]),
        rule(legalize_store, &[Store]),
        rule(legalize_float_constant, &[Fconst]),
    ]
}

/// Apply the target's scalar operation, constant and memory rules, to the operations in their
/// definition order: what the rules make follows the order in which they are visited.
pub fn legalize_scalar_operations(cx: &mut RewriteContext<'_, ()>) -> Result<bool, String> {
    crate::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
    apply_rewrites(&rewrites_of(x86_scalar_rules()), cx, false)
}
