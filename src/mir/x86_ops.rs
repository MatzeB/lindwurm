//! The x86 preparation operations of generic MIR (Python's `x86/generic_ops.py`): scalar
//! floating-point helpers that keep their types until selection. They have no properties and are
//! pure; their constants pass through ordinary legalization.
//!
//! `float_neg` and `float_abs` carry their bit mask as operand 1, as does `float_sign`, which
//! keeps only the sign bit; `float_or` joins the bits of its two operands, which a copysign puts
//! together, and `float_and` keeps the bits both have. `fptoui64` carries its 2**63 threshold in operand 1. `fp80_low_bits` and
//! `fp80_high_bits` expose the low 64 bits and zero-extended high 16 bits of the XMM carrier.
//! `fp80_from_bits` builds that carrier from two integer limbs.
//!
//! `cmpxchg_pair` is the compare-exchange of 128 bits as two i64 halves, low first: `(ptr,
//! expected low, expected high, new low, new high, state) -> ({old low, old high, success},
//! state)`, CMPXCHG16B, with the properties of `cmpxchg` (`x86/atomic_pairs.rs`).
use super::generic::{GENERIC_OP_COUNT, GenericTrait};
use crate::ir::{OpId, OperationName};

/// Namespace of the x86 dialect.
pub const NAMESPACE: &str = "x86";

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
#[repr(u8)]
pub enum X86Op {
    FloatNeg,
    FloatAbs,
    FloatSign,
    FloatOr,
    FloatAnd,
    FpToUi64,
    Fp80LowBits,
    Fp80HighBits,
    Fp80FromBits,
    CmpXchgPair,
    ThreadPointer,
    TlsOffset,
    TlsAddress,
    TlsModuleBase,
    TlsDescriptor,
    TlvAddress,
}

/// The number of x86 preparation ops, whose ids follow the generic opcodes.
pub const X86_OP_COUNT: usize = ALL.len();

const ALL: [X86Op; 16] = [
    X86Op::FloatNeg,
    X86Op::FloatAbs,
    X86Op::FloatSign,
    X86Op::FloatOr,
    X86Op::FloatAnd,
    X86Op::FpToUi64,
    X86Op::Fp80LowBits,
    X86Op::Fp80HighBits,
    X86Op::Fp80FromBits,
    X86Op::CmpXchgPair,
    X86Op::ThreadPointer,
    X86Op::TlsOffset,
    X86Op::TlsAddress,
    X86Op::TlsModuleBase,
    X86Op::TlsDescriptor,
    X86Op::TlvAddress,
];

impl X86Op {
    pub fn spelling(self) -> &'static str {
        match self {
            Self::FloatNeg => "float_neg",
            Self::FloatAbs => "float_abs",
            Self::FloatSign => "float_sign",
            Self::FloatOr => "float_or",
            Self::FloatAnd => "float_and",
            Self::FpToUi64 => "fptoui64",
            Self::Fp80LowBits => "fp80_low_bits",
            Self::Fp80HighBits => "fp80_high_bits",
            Self::Fp80FromBits => "fp80_from_bits",
            Self::CmpXchgPair => "cmpxchg_pair",
            Self::ThreadPointer => "thread_pointer",
            Self::TlsOffset => "tls_offset",
            Self::TlsAddress => "tls_address",
            Self::TlsModuleBase => "tls_module_base",
            Self::TlsDescriptor => "tls_descriptor",
            Self::TlvAddress => "tlv_address",
        }
    }
    /// The state the operation reads and writes, as a generic opcode's `state_slots`: (whether a
    /// result, index).
    pub fn state_slots(self) -> &'static [(bool, u8)] {
        match self {
            Self::CmpXchgPair => &[(false, 5), (true, 1)],
            _ => &[],
        }
    }
    /// The opcode's id in a MIR context: after the generic ones.
    pub fn id(self) -> OpId {
        OpId::from_index(GENERIC_OP_COUNT + self as usize)
    }
    pub fn from_id(id: OpId) -> Option<Self> {
        ALL.get(id.index().checked_sub(GENERIC_OP_COUNT)?).copied()
    }
    pub fn from_spelling(spelling: &str) -> Option<Self> {
        ALL.into_iter().find(|op| op.spelling() == spelling)
    }
}

/// Register the x86 opcodes, right after the generic ones.
pub fn register_x86_ops<T, B, O>(context: &mut crate::ir::Context<T, B, O>) {
    assert_eq!(
        context.registered_ops(),
        GENERIC_OP_COUNT,
        "x86 opcodes follow the generic ones"
    );
    for op in ALL {
        let name = OperationName::new(op.spelling())
            .in_namespace(NAMESPACE)
            .with_trait(GenericTrait::MiOperation.to_trait());
        let id = context.register(name);
        debug_assert_eq!(id, op.id());
    }
}
