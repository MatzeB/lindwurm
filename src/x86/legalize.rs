//! x86 scalar carriers, operation legality and float constant materialization (Python's
//! `x86/isel/legalize.py`).
use crate::ir::OperationId;
use crate::isel::legalize::{
    ScalarLegalizationContext, ScalarLegalizationPolicy, rule_form_extending_load,
    scalar_legalization_rules, set_generic,
};
use crate::isel::rewrite::{RewriteContext, RewriteRule, matchers};
use crate::mir::generic::{ExtensionKind, Fields, GenericProps};
use crate::mir::{GenericOp, LlvmType, OperationProperties, Type};
use crate::x86::instructions::{
    MOV32rm, MOVSX32rm8, MOVSX32rm16, MOVSX64rm8, MOVSX64rm16, MOVSX64rm32, MOVZX32rm8,
    MOVZX32rm16, Opcode,
};

type Scx<'a, 'b> = &'a mut RewriteContext<'b, ScalarLegalizationContext>;

/// The native scalar extending loads of x86, by extension kind, memory width and logical result
/// width, with the instruction that selects each (Python's `EXTENDING_LOAD_FORMS` of
/// `x86/isel/legalize.py`).
pub const EXTENDING_LOAD_FORMS: [((ExtensionKind, u32, u32), Opcode); 10] = [
    ((ExtensionKind::Sign, 8, 32), MOVSX32rm8),
    ((ExtensionKind::Sign, 8, 64), MOVSX64rm8),
    ((ExtensionKind::Sign, 16, 32), MOVSX32rm16),
    ((ExtensionKind::Sign, 16, 64), MOVSX64rm16),
    ((ExtensionKind::Sign, 32, 64), MOVSX64rm32),
    ((ExtensionKind::Zero, 8, 32), MOVZX32rm8),
    ((ExtensionKind::Zero, 8, 64), MOVZX32rm8),
    ((ExtensionKind::Zero, 16, 32), MOVZX32rm16),
    ((ExtensionKind::Zero, 16, 64), MOVZX32rm16),
    ((ExtensionKind::Zero, 32, 64), MOV32rm),
];

/// The instruction of a native extending load.
pub fn extending_load_form(kind: ExtensionKind, memory_bits: u32, bits: u32) -> Option<Opcode> {
    EXTENDING_LOAD_FORMS
        .iter()
        .find(|(key, _)| *key == (kind, memory_bits, bits))
        .map(|&(_, opcode)| opcode)
}

const SEGMENT_ADDRESS_SPACES: [u32; 3] = [256, 257, 258];

/// The carrier width of an integer of `source_bits` bits: x86 computes in 32 or 64.
fn carrier_bits(source_bits: u32) -> Option<u32> {
    match source_bits {
        1..=32 => Some(32),
        33..=64 => Some(64),
        _ => None,
    }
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

/// The name of a constant-pool entry of `function` (Python `pool_name_prefix` and the
/// pool entries): `const.FUNCTION.KIND`, with a suffix that steps around the symbols `taken`
/// of the source module. The name keeps the bytes of the function's.
pub(crate) fn pool_entry_name(
    function: &[u8],
    kind: &str,
    taken: impl Fn(&[u8]) -> bool,
) -> crate::bytes::ByteString {
    let base = pool_name_prefix(function);
    let mut name = base.clone();
    name.push_str(kind);
    let mut suffix = 0;
    while taken(&name) {
        suffix += 1;
        name = base.clone();
        name.push_str(&format!("{kind}.{suffix}"));
    }
    name
}

/// The definition of a pool entry of `width` (32 or 64) floating-point `bits`.
pub(crate) fn float_pool_line(spelled: &str, width: u32, bits: u128) -> String {
    let (ty, text) = if width == 32 {
        (LlvmType::Float, "float")
    } else {
        (LlvmType::Double, "double")
    };
    let llvm = ty.to_llvm().expect("a float type");
    let literal = crate::llvm_text::floating::format_floating_bits(llvm.get(), bits)
        .expect("a float literal");
    format!(
        "@{spelled} = private unnamed_addr constant {text} {literal}, align {}",
        width / 8
    )
}

/// The definition of a pool entry of the 64-bit `words`, low first, aligned to its size.
pub(crate) fn vector_pool_line(spelled: &str, words: &[u64]) -> String {
    let lanes: Vec<String> = words.iter().map(|&w| format!("i64 {}", w as i64)).collect();
    format!(
        "@{spelled} = private unnamed_addr constant <{} x i64> <{}>, align {}",
        words.len(),
        lanes.join(", "),
        8 * words.len()
    )
}

/// The start of every constant-pool name of `function` (Python `pool_name_prefix`).
pub(crate) fn pool_name_prefix(function: &[u8]) -> crate::bytes::ByteString {
    let mut prefix = crate::bytes::ByteString::from("const.");
    prefix.push_bytes(function);
    prefix.push('.');
    prefix
}

/// Nonzero float and double constants come from the constant pool: a load of a pooled global.
fn legalize_float_constant(cx: Scx<'_, '_>, operation: OperationId) -> bool {
    let result = cx.result(operation);
    let ty = cx.value_type(result);
    if !matches!(ty, LlvmType::Float | LlvmType::Double) {
        return false;
    }
    let Some(text) = matchers::float_constant(cx.context, result).map(str::to_string) else {
        return false;
    };
    let llvm = ty.to_llvm().expect("a float type");
    let bits = crate::llvm_text::floating::parse_value_literal(llvm.get(), &text)
        .unwrap_or_else(|| panic!("a float literal: {text}"));
    if bits == 0 {
        // +0.0 is directly selectable as a zeroing idiom. -0.0 is not.
        return false;
    }
    let width = if ty == LlvmType::Float { 32 } else { 64 };
    let name = pool_entry_name(
        &cx.function.name,
        &format!("f{width}.{bits:0w$x}", w = width / 4),
        |name| {
            cx.data
                .as_ref()
                .is_some_and(|d| d.named_global(name).is_some())
        },
    );
    // The pool is LLVM IR, which spells the name as the printer does.
    let spelled = crate::mir_print::format_name(&name);
    let prefix = format!("@{spelled} =");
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
    let line = float_pool_line(&spelled, width as u32, bits);
    cx.new_pool_entries.push(line);
    pooled_load(cx, operation, &name, width)
}

/// The constant `operation` stands for becomes a load of the pooled global `name`.
fn pooled_load(cx: Scx<'_, '_>, operation: OperationId, name: &[u8], width: usize) -> bool {
    let block = cx.block_of(operation);
    let address = cx.context.add_operation(
        block,
        GenericOp::Global.id(),
        OperationProperties::new(GenericProps::LlvmSource(crate::mir::generic::LlvmSource {
            payload: crate::mir::DataValue::Symbol(name.into()),
            attributes: Default::default(),
        })),
    );
    crate::isel::rewrite::builder::append_operation(cx.context, address);
    let pointer = cx.context.add_result(
        address,
        Type::Scalar {
            bits: 64,
            source: Some("ptr".into()),
            extension: None,
        },
    );
    let arbitrary = cx.context.add_operation(
        block,
        GenericOp::ArbitraryState.id(),
        OperationProperties::new(GenericProps::Plain(crate::mir::generic::Plain)),
    );
    crate::isel::rewrite::builder::append_operation(cx.context, arbitrary);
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

/// x86's scalar legalization (Python's `X86ScalarLegalization`).
pub struct X86ScalarLegalization;

/// The operations whose carrier is wider than their type.
const WIDENED_BINARY: [GenericOp; 6] = [
    GenericOp::Add,
    GenericOp::Sub,
    GenericOp::Mul,
    GenericOp::And,
    GenericOp::Or,
    GenericOp::Xor,
];

impl ScalarLegalizationPolicy for X86ScalarLegalization {
    fn rules(&self) -> Vec<RewriteRule<ScalarLegalizationContext>> {
        x86_scalar_rules()
    }
    /// The x86 forms but a zero extension from 32 bits: a plain 32-bit load already zeroes the
    /// upper half.
    fn extending_load_form(&self, kind: ExtensionKind, memory_bits: u32, bits: u32) -> bool {
        (kind, memory_bits, bits) != (ExtensionKind::Zero, 32, 64)
            && extending_load_form(kind, memory_bits, bits).is_some()
    }
    fn carrier_bits(&self, source_bits: u32) -> Option<u32> {
        carrier_bits(source_bits)
    }
    fn pointer_carrier_bits(
        &self,
        address_space: u32,
        layout: &crate::llvm_ir::DataLayout,
    ) -> Option<u32> {
        if (address_space != 0 && !SEGMENT_ADDRESS_SPACES.contains(&address_space))
            || layout.pointer_size_bits(address_space).ok()? != 64
        {
            return None;
        }
        Some(64)
    }
    fn binary_bits(&self, op: GenericOp, source_bits: u32) -> Option<u32> {
        if !WIDENED_BINARY.contains(&op) {
            return None;
        }
        carrier_bits(source_bits)
    }
    fn comparison_bits(&self, source_bits: u32) -> Option<u32> {
        comparison_bits(source_bits)
    }
    fn memory_bits(&self, source_bits: u32) -> Option<u32> {
        memory_bits(source_bits)
    }
}

/// The policy instance (Python's `X86_SCALAR_LEGALIZATION`).
pub static X86_SCALAR_LEGALIZATION: X86ScalarLegalization = X86ScalarLegalization;

/// A rewrite context's part for x86 scalar legalization.
pub fn x86_scalar_legalization() -> ScalarLegalizationContext {
    ScalarLegalizationContext {
        policy: &X86_SCALAR_LEGALIZATION,
    }
}

/// The scalar operation, constant and memory rules of x86 (Python's `X86_SCALAR_RULES`).
pub fn x86_scalar_rules() -> Vec<RewriteRule<ScalarLegalizationContext>> {
    let mut rules = scalar_legalization_rules();
    rules.push(
        RewriteRule::new("R_POOL_FLOAT_CONSTANTS", legalize_float_constant)
            .on_operations(&[GenericOp::Fconst]),
    );
    rules.push(rule_form_extending_load());
    rules
}
