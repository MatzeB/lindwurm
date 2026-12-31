//! Scalar type and operation legalization driven by a target policy (Python's
//! `isel/legalize.py`).
//!
//! The carrier retains the logical integer/pointer type and target register width. Integer
//! consumers extend when high bits matter. Pointers retain their address space, and the target
//! chooses their carrier using the module's data layout. Memory access and comparison widths are
//! separate choices. Local extension proofs avoid creating obvious redundant SExt/ZExt
//! operations.
//!
//! Form an extending load or truncating store only when the target supports the exact form
//! directly or its core instruction selector handles that form.
//!
//! The operation legalizers are rewrite rules; a policy runs the ones it is given,
//! [`scalar_legalization_rules`] by default.
use super::generic_build::{Construction, build_value};
use super::rewrite::{RewriteContext, RewriteRule, apply_rewrites, matchers, rewrites_of};
use crate::ir::BlockId;
use crate::ir::OperandOwner;
use crate::ir::{OperationId, ValueId, ValueProducer};
use crate::mir::generic::Cast;
use crate::mir::generic::{ExtensionKind, Fields, GenericProps, Predicate};
use crate::mir::{Context, GenericOp, LlvmType, OperationProperties, Type};
use num_bigint::BigInt;
use num_traits::One;

const FLAG_DISJOINT: u32 = 8;
const FLAG_NNEG: u32 = 16;

/// Target scalar carrier choices and the operation rules (Python's `ScalarLegalizationPolicy`).
/// Extending load forms opt in by extension kind, memory width and logical result width.
pub trait ScalarLegalizationPolicy: Sync {
    /// The rules, by default [`scalar_legalization_rules`].
    fn rules(&self) -> Vec<RewriteRule<ScalarLegalizationContext>> {
        scalar_legalization_rules()
    }
    /// A target that cannot materialize vector constants must keep their loads.
    fn fold_vector_loads(&self) -> bool {
        true
    }

    /// Whether the target can select the float constant directly.
    fn float_immediate(&self, _ty: &LlvmType, _bits: u128) -> bool {
        false
    }
    /// Whether the extending load of `memory_bits` to `bits` by `kind` is formed.
    fn extending_load_form(&self, _kind: ExtensionKind, _memory_bits: u32, _bits: u32) -> bool {
        false
    }
    fn carrier_bits(&self, source_bits: u32) -> Option<u32>;
    /// Leave unsupported pointer representations for a later phase.
    fn pointer_carrier_bits(
        &self,
        _address_space: u32,
        _layout: &crate::llvm_ir::DataLayout,
    ) -> Option<u32> {
        None
    }
    fn binary_bits(&self, op: GenericOp, source_bits: u32) -> Option<u32>;
    fn comparison_bits(&self, source_bits: u32) -> Option<u32>;
    fn memory_bits(&self, source_bits: u32) -> Option<u32>;
}

/// The rewrite context's part of scalar legalization (Python's `ScalarLegalizationContext`).
#[derive(Clone, Copy)]
pub struct ScalarLegalizationContext {
    pub policy: &'static dyn ScalarLegalizationPolicy,
}

type Scx<'a, 'b> = &'a mut RewriteContext<'b, ScalarLegalizationContext>;

pub(crate) fn required_carrier(
    source: &LlvmType,
    policy: &dyn ScalarLegalizationPolicy,
    layout: &crate::llvm_ir::DataLayout,
) -> Option<u32> {
    match source {
        LlvmType::Integer(bits) => policy.carrier_bits(*bits),
        LlvmType::Pointer { address_space } => policy.pointer_carrier_bits(*address_space, layout),
        _ => None,
    }
}

/// Assign integer/pointer carriers while preserving each logical source type.
pub fn legalize_scalar_types(cx: Scx<'_, '_>) -> Result<bool, String> {
    super::phases::GenericPhase::ScalarCarriers.enter(cx.function)?;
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
        let width = required_carrier(&source, cx.extra.policy, &cx.layout);
        let Some(width) = width else { continue };
        let own = matches!(source, LlvmType::Integer(bits) if bits == width);
        let ty = Type::Scalar {
            bits: width,
            source: (!own).then(|| source.mir_text()),
            extension: None,
        };
        cx.context.set_value_type(value, ty);
        changed = true;
    }
    Ok(changed)
}

/// The integer width a value is logically computed in.
fn logical_bits(cx: &RewriteContext<'_, ScalarLegalizationContext>, value: ValueId) -> Option<u32> {
    match cx.context.value(value).ty.unconstrained() {
        Type::Scalar {
            bits, source: None, ..
        } => Some(*bits),
        Type::Scalar {
            bits,
            source: Some(source),
            ..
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

fn legalize_null_pointer(cx: Scx<'_, '_>, operation: OperationId) -> bool {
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
        GenericProps::from(crate::mir::generic::IConst {
            value: BigInt::from(0),
        }),
    );
    true
}

pub(crate) fn set_generic(cx: Scx<'_, '_>, operation: OperationId, generic: GenericProps) {
    cx.context
        .properties_mut::<OperationProperties>(operation)
        .expect("MIR properties")
        .set_generic(generic);
}

fn legalize_undefined(cx: Scx<'_, '_>, operation: OperationId) -> bool {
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

fn legalize_binary(cx: Scx<'_, '_>, operation: OperationId) -> bool {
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
    let op = GenericOp::from_id(cx.context.opcode(operation)).expect("a generic operation");
    let Some(width) = cx.extra.policy.binary_bits(op, bits) else {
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

fn legalize_compare(cx: Scx<'_, '_>, operation: OperationId) -> bool {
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
    let Some(width) = cx.extra.policy.comparison_bits(bits) else {
        return false;
    };
    if width != bits {
        let sign = matches!(
            predicate,
            Predicate::Slt | Predicate::Sle | Predicate::Sgt | Predicate::Sge
        );
        let kind = if sign {
            crate::mir::ExtensionKind::Sign
        } else {
            crate::mir::ExtensionKind::Zero
        };
        // Both or neither: the operands keep one type. Simplification reads a constant at its
        // source width, where the -64 of an i7 that has the carrier of a 32-bit comparison would be
        // 64.
        if ![a, b]
            .iter()
            .all(|&value| known_extended(cx.context, value, sign, width))
        {
            let block = cx.block_of(operation);
            for operand in operands {
                let value = matchers::operand_value(cx.context, operand);
                let (context, scope) = cx.construction();
                let value = extended(context, &scope, block, value, kind, width);
                cx.context.set_operand(operand, Some(value));
            }
        }
    }
    record.operation_bits = Some(i64::from(width));
    set_generic(cx, operation, GenericProps::Compare(record));
    true
}

fn legalize_load(cx: Scx<'_, '_>, operation: OperationId) -> bool {
    let GenericProps::Load(properties) = matchers::generic(cx.context, operation) else {
        return false;
    };
    if properties.memory_bits.is_some() {
        return false;
    }
    let LlvmType::Integer(bits) = cx.value_type(cx.result(operation)) else {
        return false;
    };
    let Some(width) = cx.extra.policy.memory_bits(bits) else {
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
fn masked_value(cx: Scx<'_, '_>, anchor: OperationId, value: ValueId) -> ValueId {
    let ty = cx.context.value(value).ty.clone();
    let Type::Scalar {
        bits: carrier,
        source,
        ..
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
    if let Some(constant) = matchers::int_constant(cx.context, value).cloned() {
        let masked = constant & ((BigInt::one() << source_bits) - 1);
        let folded = cx.context.add_operation(
            block,
            GenericOp::Iconst.id(),
            OperationProperties::new(GenericProps::from(crate::mir::generic::IConst {
                value: masked,
            })),
        );
        crate::isel::rewrite::builder::append_operation(cx.context, folded);
        return cx.context.add_result(folded, result_type);
    }
    // `and i32 %x, 8` for `%value = and i4 %x, -8`, whose constant takes the mask in.
    let mut value = value;
    let mut low_bits = (BigInt::one() << source_bits) - 1;
    if matchers::matches(cx.context, value, &[GenericOp::And]) {
        let first = matchers::input_value(cx.context, value, 0);
        let second = matchers::input_value(cx.context, value, 1);
        for (source, other) in [(first, second), (second, first)] {
            if let Some(constant) = matchers::int_constant(cx.context, other) {
                low_bits &= constant;
                value = source;
                break;
            }
        }
    }
    let mask = cx.context.add_operation(
        block,
        GenericOp::Iconst.id(),
        OperationProperties::new(GenericProps::from(crate::mir::generic::IConst {
            value: low_bits,
        })),
    );
    crate::isel::rewrite::builder::append_operation(cx.context, mask);
    let mask_value = cx.context.add_result(
        mask,
        Type::Scalar {
            bits: carrier,
            source: None,
            extension: None,
        },
    );
    // The mask clears the carrier above the source bits, which the result declares.
    let declared = crate::mir::Extension {
        kind: crate::mir::ExtensionKind::Zero,
        source_bits,
        extent_bits: carrier,
    };
    let extended = match result_type {
        Type::Fixed(inner, constraint) => Type::Fixed(
            inner,
            crate::mir::Constraint {
                extension: Some(declared),
                ..constraint
            },
        ),
        Type::Scalar { bits, source, .. } => Type::Scalar {
            bits,
            source,
            extension: Some(declared),
        },
        other => other,
    };
    let fields = Fields::new().operation_bits(i64::from(carrier));
    cx.build_value(
        block,
        GenericOp::And,
        extended,
        &[value, mask_value],
        GenericProps::from_attributes(GenericOp::And.info().props, fields.0).unwrap(),
    )
}

fn legalize_store(cx: Scx<'_, '_>, operation: OperationId) -> bool {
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
    let Some(width) = cx.extra.policy.memory_bits(bits) else {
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

/// A range whose every interval excludes a set source sign bit, as the bounds of the extended
/// value (Python's `_widen_nonnegative_range`).
fn widen_nonnegative_range(bounds: Option<&[i64]>, source_bits: u32) -> Option<Vec<i64>> {
    let bounds = bounds?;
    if bounds.is_empty() || bounds.len() % 2 != 0 || source_bits == 0 || source_bits > 63 {
        return None;
    }
    let sign_bit = 1i64 << (source_bits - 1);
    // LLVM normalizes endpoints to signed integers. The sign bit itself can occur as an exclusive
    // upper endpoint without belonging to the range.
    let wide: Vec<i64> = bounds
        .iter()
        .map(|&bound| if bound == -sign_bit { sign_bit } else { bound })
        .collect();
    wide.chunks(2)
        .all(|pair| 0 <= pair[0] && pair[0] < pair[1] && pair[1] <= sign_bit)
        .then_some(wide)
}

/// Share one native extending load across its narrow and wide users: the load takes the cast's
/// result type and extends, the casts of the same result read it, and the narrow users read its
/// truncation (Python's `_form_extending_load`).
fn form_extending_load(cx: Scx<'_, '_>, cast: OperationId) -> bool {
    let source = matchers::operand_value(cx.context, cx.context.operation(cast).operands()[0]);
    let Some(load) = matchers::defining_op(cx.context, source) else {
        return false;
    };
    if cx.context.opcode(load) != GenericOp::Load.id() {
        return false;
    }
    let result = cx.result(cast);
    let (LlvmType::Integer(narrow), LlvmType::Integer(wide)) =
        (cx.value_type(source), cx.value_type(result))
    else {
        return false;
    };
    let GenericProps::Load(access) = matchers::generic(cx.context, load).clone() else {
        return false;
    };
    let cast_name = cx.context.opcode(cast);
    let kind = if cast_name == GenericOp::Sext.id() {
        ExtensionKind::Sign
    } else {
        ExtensionKind::Zero
    };
    if !cx.extra.policy.extending_load_form(kind, narrow, wide)
        || access.extension.is_some()
        || access
            .memory_bits
            .is_some_and(|bits| bits != i64::from(narrow))
        || access.ordering.is_some()
        || access.volatile
        || access.elementwise
    {
        return false;
    }

    let wide_range = widen_nonnegative_range(access.range.as_deref(), narrow);
    let result_type = cx.context.value(result).ty.clone();
    let mut extensions = vec![cast];
    let mut narrow_users = Vec::new();
    for &use_ in cx.context.value(source).uses() {
        let other = match cx.context.operand(use_).owner {
            OperandOwner::Operation(other)
                if matches!(
                    GenericOp::from_id(cx.context.opcode(other)),
                    Some(GenericOp::Sext | GenericOp::Zext)
                ) =>
            {
                other
            }
            _ => {
                narrow_users.push(use_);
                continue;
            }
        };
        if other == cast {
            continue;
        }
        // A range can prove both cast kinds agree. A zext nneg also agrees with a sext on every
        // input for which the zext is defined.
        let nneg = matches!(matchers::generic(cx.context, other), GenericProps::Cast(c) if c.flags.0 & FLAG_NNEG != 0);
        if cx.context.value(cx.result(other)).ty != result_type
            || (cx.context.opcode(other) != cast_name
                && wide_range.is_none()
                && !(kind == ExtensionKind::Sign && nneg))
        {
            return false;
        }
        extensions.push(other);
    }

    let already_truncated = cx.context.value(result).uses().iter().any(|&use_| {
        matches!(cx.context.operand(use_).owner,
            OperandOwner::Operation(user)
                if cx.context.opcode(user) == GenericOp::Trunc.id()
                    && cx.value_type(cx.result(user)) == LlvmType::Integer(narrow))
    });
    if narrow_users.is_empty()
        && extensions.len() == 1
        && cx.block_of(load) == cx.block_of(cast)
        && !already_truncated
    {
        return false;
    }
    if extensions.iter().all(|&other| {
        crate::isel::generic_analysis::demanded_bits::demanded_low_bits(
            cx.context,
            cx.result(other),
            crate::isel::generic_analysis::demanded_bits::DEMAND_DEPTH,
        ) <= narrow
    }) {
        return false;
    }

    let narrow_type = cx.context.value(source).ty.clone();
    // Keep the original address, state edges and access metadata. A nonnegative range translates
    // to the same bounds at the wider width. The load always extends its bits. In particular, a zext nneg
    // may give poison for a negative input, but its narrow siblings still need that input
    // unchanged. Omitting nneg on the widened result is a refinement.
    let mut record = access;
    record.memory_bits = Some(i64::from(narrow));
    record.extension = Some(kind);
    record.range = wide_range;
    set_generic(cx, load, GenericProps::Load(record));
    cx.context.set_value_type(source, result_type);
    if !narrow_users.is_empty() {
        let block = cx.block_of(load);
        let build_type = if matches!(narrow_type.unconstrained(), Type::Scalar { .. }) {
            narrow_type.clone()
        } else {
            Type::Llvm(LlvmType::Integer(narrow).mir_text())
        };
        let properties =
            GenericProps::from_attributes(GenericOp::Trunc.info().props, Fields::new().0).unwrap();
        let truncated = cx.build_value(block, GenericOp::Trunc, build_type, &[source], properties);
        // The original narrow view's type, with any ABI information it has (also on a value the
        // simplifier answered with, as Python sets it).
        cx.context.set_value_type(truncated, narrow_type);
        for use_ in narrow_users {
            cx.context.set_operand(use_, Some(truncated));
        }
    }
    crate::isel::rewrite::builder::inherit_value_name(cx.context, result, source);
    for extension in extensions {
        let old = cx.result(extension);
        cx.context.replace_uses_with(old, Some(source));
        cx.context.invalidate_operation(extension);
    }
    true
}

/// What the carrier of `value` holds above its source bits: what its type declares, and for an
/// integer constant what its value makes it, which the constant need not repeat in its type
/// (Python's `value_extension`, with `constant_extension()`).
pub fn value_extension(context: &Context, value: ValueId) -> Option<crate::mir::Extension> {
    let ty = &context.value(value).ty;
    if let Type::Scalar {
        bits: carrier,
        source,
        ..
    } = ty.unconstrained()
        && let ValueProducer::Operation(owner) = context.value(value).owner
        && context.opcode(owner) == GenericOp::Iconst.id()
    {
        let source_bits = match source.as_deref().map(LlvmType::from_mir_text) {
            None => Some(*carrier),
            Some(LlvmType::Integer(bits)) => Some(bits),
            Some(_) => None,
        };
        if let Some(source_bits) = source_bits
            && let Some(constant) = matchers::int_constant(context, value)
        {
            return Some(crate::mir::constant_extension(
                constant,
                source_bits,
                *carrier,
            ));
        }
    }
    declared_extension(ty)
}

/// The extension that a carrier's type declares.
pub fn declared_extension(ty: &Type) -> Option<crate::mir::Extension> {
    match ty {
        Type::Fixed(_, constraint) => constraint.extension,
        Type::Scalar { extension, .. } => *extension,
        _ => None,
    }
}

/// Whether the carrier of `value` holds its value extended (by sign or with zeros) to `width`
/// bits: it has no bits below `width` above its type, or it declares so (`value_extension()`:
/// its type, or a constant's value) (Python's `known_extended`).
pub fn known_extended(context: &Context, value: ValueId, sign: bool, width: u32) -> bool {
    let Some(bits) = context.value(value).ty.logical_bits() else {
        return false;
    };
    if bits >= width {
        return true;
    }
    let kind = if sign {
        crate::mir::ExtensionKind::Sign
    } else {
        crate::mir::ExtensionKind::Zero
    };
    value_extension(context, value)
        .is_some_and(|extension| extension.source_bits == bits && extension.covers(kind, width))
}

/// `value` extended by `kind` to `width` bits in `block`, unless its bits above its type are
/// known to be so already (Python's `extend_before()`).
pub fn extend_before(
    context: &mut Context,
    scope: &Construction<'_>,
    block: BlockId,
    value: ValueId,
    kind: crate::mir::ExtensionKind,
    width: u32,
) -> ValueId {
    let sign = kind == crate::mir::ExtensionKind::Sign;
    if known_extended(context, value, sign, width) {
        return value;
    }
    extended(context, scope, block, value, kind, width)
}

/// `value` extended by `kind` to `width` bits in `block`, as a value of that width also where the
/// carrier has the bits already.
fn extended(
    context: &mut Context,
    scope: &Construction<'_>,
    block: BlockId,
    value: ValueId,
    kind: crate::mir::ExtensionKind,
    width: u32,
) -> ValueId {
    let op = if kind == crate::mir::ExtensionKind::Sign {
        GenericOp::Sext
    } else {
        GenericOp::Zext
    };
    // Legalization has run: the result is a carrier of its own width.
    build_value(
        context,
        scope,
        block,
        op,
        Type::Scalar {
            bits: width,
            source: None,
            extension: None,
        },
        &[value],
        Cast {
            operation_bits: Some(i64::from(width)),
            ..Cast::new()
        },
    )
}

fn rule<F: Fn(Scx<'_, '_>, OperationId) -> bool + 'static>(
    name: &'static str,
    f: F,
    ops: &[GenericOp],
) -> RewriteRule<ScalarLegalizationContext> {
    RewriteRule::new(name, f).on_operations(ops)
}

/// The operation legalizers a policy runs by default (Python's `SCALAR_LEGALIZATION_RULES`).
pub fn scalar_legalization_rules() -> Vec<RewriteRule<ScalarLegalizationContext>> {
    use GenericOp::*;
    vec![
        rule(
            "R_LEGALIZE_NULL_POINTER",
            legalize_null_pointer,
            &[Constant],
        ),
        rule("R_LEGALIZE_UNDEFINED", legalize_undefined, &[Undef, Poison]),
        rule(
            "R_LEGALIZE_BINARY",
            legalize_binary,
            &[Add, Sub, Mul, And, Or, Xor],
        ),
        rule("R_LEGALIZE_COMPARE", legalize_compare, &[Icmp]),
        rule("R_LEGALIZE_LOAD", legalize_load, &[Load]),
        rule("R_LEGALIZE_STORE", legalize_store, &[Store]),
    ]
}

/// Share one native extending load across its users (Python's `R_FORM_EXTENDING_LOAD`), for a
/// target whose policy lists it.
pub fn rule_form_extending_load() -> RewriteRule<ScalarLegalizationContext> {
    rule(
        "R_FORM_EXTENDING_LOAD",
        form_extending_load,
        &[GenericOp::Sext, GenericOp::Zext],
    )
}

/// Apply the policy's scalar operation, constant and memory rules, to the operations in their
/// definition order: what the rules make follows the order in which they are visited.
pub fn legalize_scalar_operations(cx: Scx<'_, '_>) -> Result<bool, String> {
    crate::mir::definition_order::sort_into_definition_order(cx.context, cx.function);
    let changed = declare_argument_extensions(cx.context, cx.function);
    Ok(apply_rewrites(&rewrites_of(cx.extra.policy.rules()), cx, false)? || changed)
}

/// What a block argument holds above its source bits, as far as the edges solved so far say:
/// anything (before any edge has said), an extension, or nothing known.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Held {
    Any,
    Extended(crate::mir::Extension),
    Unknown,
}

/// What two extensions of one source width both hold; `Any` holds whatever the other does
/// (Python's `_meet`).
fn meet(first: Held, second: Held) -> Held {
    use crate::mir::ExtensionKind::Both;
    let (Held::Extended(a), Held::Extended(b)) = (first, second) else {
        return match (first, second) {
            (Held::Unknown, _) | (_, Held::Unknown) => Held::Unknown,
            (Held::Any, other) | (other, Held::Any) => other,
            _ => unreachable!(),
        };
    };
    let kind = if a.kind == b.kind || b.kind == Both {
        a.kind
    } else if a.kind == Both {
        b.kind
    } else {
        return Held::Unknown;
    };
    Held::Extended(crate::mir::Extension {
        kind,
        source_bits: a.source_bits,
        extent_bits: a.extent_bits.min(b.extent_bits),
    })
}

/// The source bits of a block argument that could declare an extension: a narrow integer carrier
/// that its edges set, not the function's interface or what the unwinder sets (Python's
/// `_extends`).
fn extends(context: &Context, argument: ValueId) -> Option<u32> {
    let Type::Scalar {
        bits: carrier,
        source: Some(source),
        ..
    } = &context.value(argument).ty
    else {
        return None;
    };
    let LlvmType::Integer(bits) = LlvmType::from_mir_text(source) else {
        return None;
    };
    let ValueProducer::Block(block) = context.value(argument).owner else {
        return None;
    };
    (bits < *carrier
        && !context.block(block).incoming().is_empty()
        && !context.block(block).properties.landing_pad
        && !context.block(block).properties.abnormal_entry)
        .then_some(bits)
}

/// Give each narrow block argument the extension that every value its edges pass holds
/// (`value_extension()`), solved from the top, so that a loop's arguments may keep one: each
/// starts at anything and only goes down with what its edges pass. Return whether a
/// declaration changed (Python's `declare_argument_extensions`).
pub fn declare_argument_extensions(
    context: &mut Context,
    function: &crate::mir::MIFunction,
) -> bool {
    let mut arguments: Vec<(ValueId, u32)> = Vec::new();
    let exit = function.exit(context);
    for &block in function.blocks(context) {
        // The exit block's arguments are the function's results, which the ABI decides.
        if Some(block) == exit {
            continue;
        }
        for &argument in context.block(block).arguments() {
            if let Some(bits) = extends(context, argument) {
                arguments.push((argument, bits));
            }
        }
    }
    let widths: crate::hash::HashMap<ValueId, u32> = arguments.iter().copied().collect();
    let mut solved: crate::hash::HashMap<ValueId, Held> = arguments
        .iter()
        .map(|&(argument, _)| (argument, Held::Any))
        .collect();
    let mut pending: Vec<ValueId> = arguments
        .iter()
        .rev()
        .map(|&(argument, _)| argument)
        .collect();
    while let Some(argument) = pending.pop() {
        let bits = widths[&argument];
        let ValueProducer::Block(block) = context.value(argument).owner else {
            unreachable!()
        };
        let number = context
            .block(block)
            .arguments()
            .iter()
            .position(|&a| a == argument)
            .expect("an argument of its block");
        let mut held = Held::Any;
        for &edge in context.block(block).incoming() {
            let Some(value) = context
                .edge(edge)
                .operands()
                .get(number)
                .and_then(|&operand| context.operand(operand).value)
            else {
                held = Held::Unknown;
                continue;
            };
            let mut extension = match solved.get(&value) {
                Some(&known) => known,
                None => value_extension(context, value).map_or(Held::Unknown, Held::Extended),
            };
            if let Held::Extended(e) = extension
                && e.source_bits != bits
            {
                extension = Held::Unknown;
            }
            held = meet(held, extension);
        }
        if held != solved[&argument] {
            solved.insert(argument, held);
            for &use_ in context.value(argument).uses() {
                let operand = context.operand(use_);
                if let crate::ir::OperandOwner::Edge(edge) = operand.owner {
                    let dest = context.edge(edge).dest;
                    if let Some(&target) = context.block(dest).arguments().get(operand.number())
                        && solved.contains_key(&target)
                    {
                        pending.push(target);
                    }
                }
            }
        }
    }
    let mut changed = false;
    for (argument, bits) in arguments {
        let declared = match solved[&argument] {
            Held::Extended(e) => Some(crate::mir::Extension {
                source_bits: bits,
                ..e
            }),
            // Nothing reaches it, or nothing is known.
            Held::Any | Held::Unknown => None,
        };
        let Type::Scalar {
            bits: carrier,
            source,
            extension,
        } = context.value(argument).ty.clone()
        else {
            unreachable!()
        };
        if declared != extension {
            context.set_value_type(
                argument,
                Type::Scalar {
                    bits: carrier,
                    source,
                    extension: declared,
                },
            );
            changed = true;
        }
    }
    changed
}
