//! x86's choices for vector legalization (Python's `x86/isel/vector.py` and the type actions of
//! `X86VectorLegalization` in `x86/isel/vector_legalize.py`).
//!
//! Vectors of 32, 64 or 128 bits (256 with YMM pieces, 512 with ZMM ones) of 8- to 64-bit lanes
//! are legal, wider
//! ones split into 128-bit pieces, and those of another width widen their last piece to the next
//! legal one, as LLVM widens every short x86 vector.
use super::features::{
    FeatureAVX512, FeatureBWI, FeatureDQI, FeatureVLX, Features, TuningPrefer256Bit,
};
use crate::ir::OperationId;
use crate::isel::rewrite::matchers;
use crate::mir::{Context, GenericOp, LlvmType};

/// Whether vector legalization may give a graph 512-bit pieces in ZMM registers: with AVX-512F,
/// BW, DQ and VL, which every AVX-512 CPU since Skylake has, on a CPU not tuned to prefer 256-bit
/// vectors, as LLVM's `useAVX512Regs()` decides without a `min-legal-vector-width` above 256 (Zen 4
/// and 5 use them, the Intel CPUs prefer YMM registers).
pub fn zmm_registers(features: &Features) -> bool {
    [FeatureAVX512, FeatureBWI, FeatureDQI, FeatureVLX]
        .iter()
        .all(|&feature| features.contains(feature))
        && !features.contains(TuningPrefer256Bit)
}

/// Whether `operation` puts a scalar into lane 0 of a vector of zeros (or undefined lanes): the
/// vector a VEX move of the scalar into an XMM register makes of the ZMM register around it.
pub fn zero_lane_insert(context: &Context, operation: OperationId) -> bool {
    if context.opcode(operation) != GenericOp::InsertElement.id() {
        return false;
    }
    let inputs = matchers::data_inputs(context, operation);
    let (vector, index) = (inputs[0], inputs[2]);
    if matchers::int_constant(context, index).is_none_or(|i| *i != 0.into()) {
        return false;
    }
    if matchers::is_undef_or_poison(context, vector)
        || matchers::is_zeroinitializer(context, vector)
    {
        return true;
    }
    let Some(op) = matchers::defining_op(context, vector) else {
        return false;
    };
    let LlvmType::Vector { count, element, .. } = matchers::value_type(context, vector) else {
        return false;
    };
    if context.opcode(op) != GenericOp::Constant.id() {
        return false;
    }
    (0..count as usize).all(|lane| {
        let Some((ty, text)) = matchers::vector_constant_lane(context, vector, lane) else {
            return false;
        };
        match text.as_str() {
            "undef" | "poison" => true,
            _ if matches!(*element, LlvmType::Integer(_)) => text
                .parse::<num_bigint::BigInt>()
                .is_ok_and(|v| v == 0.into()),
            _ if matches!(*element, LlvmType::Float | LlvmType::Double) => {
                let llvm = LlvmType::from_mir_text(&ty).to_llvm();
                llvm.and_then(|llvm| {
                    crate::llvm_text::floating::parse_floating_bits(&llvm, &text)
                        .or_else(|| crate::llvm_text::floating::parse_value_literal(&llvm, &text))
                }) == Some(0)
            }
            _ => false,
        }
    })
}

/// How a shuffle takes 512-bit vectors apart or puts them together (Python's `zmm_subvector()`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ZmmSubvector {
    /// Two 256-bit vectors put together into one of 512 bits (`vinserti64x4`), Python's
    /// `ZMM_JOIN`.
    Join,
    /// Lanes of a 512-bit vector from this one on: its lower or upper half (`vextracti64x4`), or
    /// lanes within one 128-bit part (`vextracti32x4` and a shift within it), as vector
    /// legalization takes the chunks of an operation apart.
    From(usize),
}

/// What a shuffle joins or takes apart of 512-bit vectors, None for any other operation.
pub fn zmm_subvector(context: &Context, operation: OperationId) -> Option<ZmmSubvector> {
    if context.opcode(operation) != GenericOp::ShuffleVector.id() {
        return None;
    }
    let a = matchers::data_inputs(context, operation)[0];
    let result = context.operation(operation).results()[0];
    let source = matchers::value_type(context, a);
    let mask = matchers::vector_mask(context, result)?;
    let LlvmType::Vector { count: lanes, .. } = &source else {
        return None;
    };
    let lanes = *lanes as usize;
    let width = element_bits(&source) as usize;
    let defined: Vec<(usize, usize)> = mask
        .iter()
        .enumerate()
        .filter_map(|(i, lane)| lane.map(|l| (i, l)))
        .collect();
    let &(index, lane) = defined.first()?;
    let bits = width * lanes;
    if bits == 256 && mask.len() == 2 * lanes {
        return defined
            .iter()
            .all(|&(i, l)| l == i)
            .then_some(ZmmSubvector::Join);
    }
    if bits != 512 || lane < index {
        return None;
    }
    let first = lane - index;
    if defined.iter().any(|&(i, l)| l != first + i) {
        return None;
    }
    let part = 128 / width;
    if width * mask.len() == 256 {
        return (first == 0 || first == lanes / 2).then_some(ZmmSubvector::From(first));
    }
    if width * mask.len() <= 128 && first % part + mask.len() <= part {
        return Some(ZmmSubvector::From(first));
    }
    None
}

/// What a vector type becomes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TypeAction {
    /// The value stays whole.
    Legal,
    /// The value becomes the pieces, which hold its lanes in order.
    Split,
    /// The value becomes pieces that hold more lanes than it has.
    Widen,
    /// The value becomes its lanes.
    Scalarize,
}

/// Integer lanes of a width no x86 vector register holds, or wider than 64 bits: they go lane by
/// lane.
pub fn lane_only(ty: &LlvmType) -> bool {
    matches!(ty, LlvmType::Vector { element, .. }
        if matches!(**element, LlvmType::Integer(bits) if bits != 1 && ![8, 16, 32, 64].contains(&bits)))
}

/// The bits of a lane of an x86 vector.
pub fn element_bits(ty: &LlvmType) -> u32 {
    let LlvmType::Vector {
        element, scalable, ..
    } = ty
    else {
        panic!("a vector type")
    };
    assert!(!scalable, "X86 scalable vectors are not supported");
    match **element {
        LlvmType::Float => 32,
        LlvmType::Double => 64,
        LlvmType::Integer(bits) if [8, 16, 32, 64].contains(&bits) => bits,
        LlvmType::Pointer { address_space: 0 } => 64,
        ref other => panic!("Unsupported X86 vector element type: {other}"),
    }
}

pub fn legal_bits(bits: u32, ymm: bool, zmm: bool) -> bool {
    [32, 64, 128].contains(&bits) || (ymm && bits == 256) || (zmm && bits == 512)
}

/// The x86 vector legalization policy; `ymm` allows 256-bit pieces, `zmm` 512-bit ones (and
/// 256-bit vectors: `ymm` is set with it).
#[derive(Clone, Copy, Debug, Default)]
pub struct X86VectorPolicy {
    pub ymm: bool,
    pub zmm: bool,
}

impl X86VectorPolicy {
    /// YMM pieces.
    pub const YMM: Self = Self {
        ymm: true,
        zmm: false,
    };
    /// ZMM pieces, and YMM ones for vectors of 256 bits.
    pub const ZMM: Self = Self {
        ymm: true,
        zmm: true,
    };

    /// The legal pieces of a vector type, in lane order, or the type itself for a legal one.
    pub fn pieces(&self, ty: &LlvmType) -> Vec<LlvmType> {
        let LlvmType::Vector {
            count,
            scalable,
            element,
        } = ty
        else {
            panic!("a vector type")
        };
        if **element == LlvmType::Integer(1) {
            // A compare's mask, which only its extensions read.
            return vec![ty.clone()];
        }
        let bits = element_bits(ty);
        let total = bits as u64 * count;
        if legal_bits(total as u32, self.ymm, self.zmm) {
            return vec![ty.clone()];
        }
        let lanes = u64::from(
            if self.zmm {
                512
            } else if self.ymm {
                256
            } else {
                128
            } / bits,
        );
        let mut parts = Vec::new();
        let mut start = 0;
        while start < *count {
            let mut piece = lanes.min(count - start);
            // Padding up to the next legal width.
            while !legal_bits((piece * u64::from(bits)) as u32, self.ymm, self.zmm) {
                piece += 1;
            }
            parts.push(LlvmType::Vector {
                count: piece,
                scalable: *scalable,
                element: element.clone(),
            });
            start += lanes;
        }
        parts
    }

    /// The lanes a lane-wise operation on vectors of `types` handles at once when split: the most
    /// that never cross a piece of any of them.
    pub fn chunk_lanes(&self, types: &[LlvmType]) -> u64 {
        types
            .iter()
            .map(|t| match &self.pieces(t)[0] {
                LlvmType::Vector { count, .. } => *count,
                _ => unreachable!(),
            })
            .min()
            .expect("a type")
    }

    /// What vector type `ty` becomes, whatever the operations around.
    pub fn type_action(&self, ty: &LlvmType) -> TypeAction {
        let LlvmType::Vector { count, element, .. } = ty else {
            panic!("a vector type")
        };
        if **element == LlvmType::Integer(1) {
            return TypeAction::Legal;
        }
        if lane_only(ty) {
            return TypeAction::Scalarize;
        }
        let parts = self.pieces(ty);
        if parts.len() == 1 && parts[0] == *ty {
            return TypeAction::Legal;
        }
        let lanes: u64 = parts
            .iter()
            .filter_map(|p| {
                if let LlvmType::Vector { count, .. } = p {
                    Some(*count)
                } else {
                    None
                }
            })
            .sum();
        if lanes == *count {
            TypeAction::Split
        } else {
            TypeAction::Widen
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vector(count: u64, element: LlvmType) -> LlvmType {
        LlvmType::Vector {
            count,
            scalable: false,
            element: Box::new(element),
        }
    }

    #[test]
    fn actions() {
        let policy = X86VectorPolicy::default();
        assert_eq!(
            policy.type_action(&vector(4, LlvmType::Float)),
            TypeAction::Legal
        );
        assert_eq!(
            policy.type_action(&vector(8, LlvmType::Float)),
            TypeAction::Split
        );
        assert_eq!(
            policy.type_action(&vector(3, LlvmType::Float)),
            TypeAction::Widen
        );
        assert_eq!(
            policy.type_action(&vector(2, LlvmType::Integer(24))),
            TypeAction::Scalarize
        );
        assert_eq!(
            policy.pieces(&vector(6, LlvmType::Integer(32))),
            vec![
                vector(4, LlvmType::Integer(32)),
                vector(2, LlvmType::Integer(32))
            ]
        );
        assert_eq!(
            policy.pieces(&vector(3, LlvmType::Integer(8))),
            vec![vector(4, LlvmType::Integer(8))]
        );
        assert_eq!(
            X86VectorPolicy::YMM.type_action(&vector(8, LlvmType::Float)),
            TypeAction::Legal
        );
    }
}
