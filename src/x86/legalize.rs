//! x86 scalar carriers, operation legality and float constant materialization (Python's
//! `x86/isel/legalize.py`).
use crate::isel::legalize::{
    ScalarLegalizationContext, ScalarLegalizationPolicy, rule_form_extending_load,
    scalar_legalization_rules,
};
use crate::isel::pool_entries::rule_pool_float_constants;
use crate::isel::rewrite::RewriteRule;
use crate::mir::generic::ExtensionKind;
use crate::mir::{GenericOp, LlvmType};
use crate::x86::instructions::{
    MOV32rm, MOVSX32rm8, MOVSX32rm16, MOVSX64rm8, MOVSX64rm16, MOVSX64rm32, MOVZX32rm8,
    MOVZX32rm16, Opcode,
};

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
    fn float_immediate(&self, _ty: &LlvmType, bits: u128) -> bool {
        // The zeroing idiom selects +0.0 only.
        bits == 0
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
    rules.push(rule_pool_float_constants());
    rules.push(rule_form_extending_load());
    rules
}
