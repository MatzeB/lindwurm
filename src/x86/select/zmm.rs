//! Selections of 512-bit vectors beyond the EVEX forms of the 128-bit ones (Python's
//! `_zmm_shuffle`, `_extract_zmm_half`, `_broadcast_zmm`, `_zero_lane_zmm` and `_truncate_zmm`
//! in `x86/isel/_isel_vectors.py`).
use super::fold::Fold;
use super::vectors::{element_bits, vector_shape};
use super::{Result, Selected, Selector};
use crate::ir::{BlockId, OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{ClassConstraint, GenericOp, LlvmType, OperationProperties, Type};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::instructions::*;
use crate::x86::registers::{CLS_VR256X, CLS_VR512};
use crate::x86::vector_policy::{ZmmHalves, zmm_halves};

impl Selector<'_> {
    /// The shuffles of 512-bit vectors that vector legalization lets through (`zmm_operation()`
    /// in `x86/vector_zmm.rs`): broadcasts of a scalar, two 256-bit vectors joined
    /// (`vinserti64x4 $1`, the lower one read as the ZMM register around it), and a 256-bit half
    /// taken out (`vextracti64x4`).
    pub(super) fn zmm_shuffle(
        &mut self,
        block: BlockId,
        instruction: OperationId,
        a: ValueId,
        b: ValueId,
        mask: &[Option<usize>],
    ) -> Result<Selected> {
        let ty = matchers::value_type(self.cx, a);
        if mask.iter().all(|lane| lane.is_none_or(|l| l == 0))
            && matchers::matches(self.cx, a, &[GenericOp::InsertElement])
            && matchers::int_constant(self.cx, matchers::input_value(self.cx, a, 2))
                .is_some_and(|c| *c == 0.into())
        {
            return Ok(Selected::Value(self.broadcast_zmm(block, a, &ty)?));
        }
        match zmm_halves(self.cx, instruction) {
            Some(ZmmHalves::Join) => {
                let (first, second) = (self.vector_input(a), self.vector_input(b));
                let built = self.build(
                    MachineBuilder::new(VINSERTI64X4Zrri, block)
                        .reg("src1", first)
                        .reg("src2", second)
                        .imm("src3", 1),
                )?;
                // The lower half is the YMM register inside the result's ZMM one.
                let properties = self
                    .cx
                    .properties_mut::<OperationProperties>(built.op)
                    .expect("MIR properties");
                let mut constraint = ClassConstraint::new(CLS_VR256X);
                constraint.outer = Some(CLS_VR512);
                properties.operand_constraints[0] = Some(Type::Class(constraint));
                Ok(Selected::Value(built.result("dst")))
            }
            Some(half) => Ok(Selected::Value(self.extract_zmm_half(
                block,
                a,
                half == ZmmHalves::High,
            )?)),
            None => Err("Unsupported shuffle of 512-bit vectors".into()),
        }
    }

    /// The lower or upper 256 bits of the 512-bit `value`, `vextracti64x4`.
    pub(super) fn extract_zmm_half(
        &mut self,
        block: BlockId,
        value: ValueId,
        upper: bool,
    ) -> Result<ValueId> {
        let input = self.vector_input(value);
        let built = self.build(
            MachineBuilder::new(VEXTRACTI64X4Zrri, block)
                .reg("src1", input)
                .imm("idx", i128::from(upper)),
        )?;
        Ok(built.result("dst"))
    }

    /// The scalar that `insert` puts into lane 0, in every lane of a ZMM register: from memory
    /// where it is loaded, from its XMM register for floating point, from its general register
    /// for integers, as LLVM's `vpbroadcastd %ebp, %zmm0`.
    fn broadcast_zmm(&mut self, block: BlockId, insert: ValueId, ty: &LlvmType) -> Result<ValueId> {
        let scalar = matchers::input_value(self.cx, insert, 1);
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let floating = matches!(element, LlvmType::Float | LlvmType::Double);
        if let Some((load, address)) = self.match_load_address_operand(scalar, &Fold::default())? {
            let opcode = match (width, floating) {
                (8, _) => VPBROADCASTBZrm,
                (16, _) => VPBROADCASTWZrm,
                (32, true) => VBROADCASTSSZrm,
                (32, false) => VPBROADCASTDZrm,
                (64, true) => VBROADCASTSDZrm,
                _ => VPBROADCASTQZrm,
            };
            let state = self.state_input(load);
            let builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
            let builder = self.with_address(builder, "src", &address, false)?;
            let built = self.build(builder)?;
            self.map_state(
                load,
                Selected::Value(built.state().expect("the memory form's state")),
            );
            return Ok(built.result("dst"));
        }
        if floating {
            let opcode = if width == 32 {
                VBROADCASTSSZrr
            } else {
                VBROADCASTSDZrr
            };
            return self.register_move(block, opcode, scalar);
        }
        let opcode = match width {
            8 => VPBROADCASTBrZrr,
            16 => VPBROADCASTWrZrr,
            32 => VPBROADCASTDrZrr,
            _ => VPBROADCASTQrZrr,
        };
        self.register_move(block, opcode, scalar)
    }

    /// `scalar` in lane 0 of a 512-bit vector of zeros: a VEX move into an XMM register, which
    /// zeroes the rest of the ZMM register, and that put into a zeroed ZMM register
    /// (`vinserti32x4 $0`), which x86_combine removes, as LLVM's SUBREG_TO_REG needs no
    /// instruction.
    pub(super) fn zero_lane_zmm(
        &mut self,
        block: BlockId,
        scalar: ValueId,
        ty: &LlvmType,
    ) -> Result<ValueId> {
        let (_, element) = vector_shape(ty).ok_or("not a vector")?;
        let width = element_bits(element)?;
        let low = if matches!(element, LlvmType::Float | LlvmType::Double) {
            // The scalar's lane 0 into a zeroed XMM register.
            let zero = self.constant_bits(0, 0, 128)?;
            let opcode = if width == 32 {
                VBLENDPSrri
            } else {
                VBLENDPDrri
            };
            let input = self.vector_input(scalar);
            self.build(
                MachineBuilder::new(opcode, block)
                    .reg("src1", Input::Now(zero))
                    .reg("src2", input)
                    .imm("src3", 1),
            )?
            .result("dst")
        } else if matches!(width, 32 | 64) {
            let opcode = if width == 64 {
                VMOV64toPQIrr
            } else {
                VMOVDI2PDIrr
            };
            self.register_move(block, opcode, scalar)?
        } else {
            return Err("Unsupported lane width for a 512-bit insert".into());
        };
        let zero = self.constant_bits(0, 0, 512)?;
        let built = self.build(
            MachineBuilder::new(VINSERTI32X4Zrri, block)
                .reg("src1", Input::Now(zero))
                .reg("src2", Input::Now(low))
                .imm("src3", 0),
        )?;
        Ok(built.result("dst"))
    }

    /// A truncation of a 512-bit vector: one AVX-512 `vpmov*`, which keeps the low bits of each
    /// lane; a clamp of dwords to the signed word range, `vpmovsdw`, which saturates instead, as
    /// LLVM's `detectSSatPattern()`.
    pub(super) fn truncate_zmm(
        &mut self,
        block: BlockId,
        instruction: OperationId,
        width: u32,
        target_width: u32,
    ) -> Result<ValueId> {
        let source = matchers::data_inputs(self.cx, instruction)[0];
        if let Some(clamped) = self.signed_pack_source(instruction)
            && clamped != source
        {
            return self.vector_unary(block, VPMOVSDWZrr, "src", clamped, None);
        }
        let opcode = match (width, target_width) {
            (16, 8) => VPMOVWBZrr,
            (32, 8) => VPMOVDBZrr,
            (32, 16) => VPMOVDWZrr,
            (64, 8) => VPMOVQBZrr,
            (64, 16) => VPMOVQWZrr,
            (64, 32) => VPMOVQDZrr,
            _ => return Err("Unsupported truncation of a 512-bit vector".into()),
        };
        self.vector_unary(block, opcode, "src", source, None)
    }
}
