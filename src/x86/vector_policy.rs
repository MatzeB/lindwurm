//! x86's choices for vector legalization (Python's `x86/isel/vector.py` and the type actions of
//! `X86VectorLegalization` in `x86/isel/vector_legalize.py`).
//!
//! Vectors of 32, 64 or 128 bits (256 with YMM pieces) of 8- to 64-bit lanes are legal, wider
//! ones split into 128-bit pieces, and those of another width widen their last piece to the next
//! legal one, as LLVM widens every short x86 vector.
use crate::mir::LlvmType;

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

fn legal_bits(bits: u32, ymm: bool) -> bool {
    [32, 64, 128].contains(&bits) || (ymm && bits == 256)
}

/// The x86 vector legalization policy; `ymm` allows 256-bit pieces.
#[derive(Clone, Copy, Debug, Default)]
pub struct X86VectorPolicy {
    pub ymm: bool,
}

impl X86VectorPolicy {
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
        if [32, 64, 128].contains(&total) || (self.ymm && total == 256) {
            return vec![ty.clone()];
        }
        let lanes = u64::from(if self.ymm { 256 } else { 128 } / bits);
        let mut parts = Vec::new();
        let mut start = 0;
        while start < *count {
            let mut piece = lanes.min(count - start);
            // Padding up to the next legal width.
            while !legal_bits((piece * u64::from(bits)) as u32, self.ymm) {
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
            X86VectorPolicy { ymm: true }.type_action(&vector(8, LlvmType::Float)),
            TypeAction::Legal
        );
    }
}
