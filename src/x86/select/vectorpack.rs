//! Packs that truncate clamped lanes (Python's `_saturating_truncate`, `_signed_pack_source`,
//! `_unsigned_pack_source` and `isel/integer_minmax.py`'s clamps).
use super::vectors::{element_bits, vector_bits, vector_shape};
use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::mir::{GenericOp, LlvmType};
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::FeatureSSE41;
use crate::x86::instructions::*;

impl Selector<'_> {
    /// The nonconstant input and splat bound of an integer min/max `kind` call.
    fn clamp_operand(&self, value: ValueId, kind: &str) -> Option<(ValueId, i128)> {
        let call = matchers::defining_op(self.cx, value)?;
        if GenericOp::from_id(self.cx.opcode(call)) != Some(GenericOp::BuiltinCall) {
            return None;
        }
        let ty = matchers::value_type(self.cx, value);
        let (count, LlvmType::Integer(bits)) = vector_shape(&ty)? else {
            return None;
        };
        if matchers::callee_name(self.cx, call)? != format!("llvm.{kind}.v{count}i{bits}") {
            return None;
        }
        let arguments = matchers::call_arguments(self.cx, call);
        if arguments.len() != 2
            || arguments
                .iter()
                .any(|&a| matchers::value_type(self.cx, a) != ty)
        {
            return None;
        }
        for (constant, other) in [(arguments[0], arguments[1]), (arguments[1], arguments[0])] {
            if !matchers::matches(self.cx, constant, &[GenericOp::Constant])
                || matchers::is_zeroinitializer(self.cx, constant)
            {
                continue;
            }
            let Some(lanes) = self.signed_lanes_public(constant) else {
                continue;
            };
            let mut distinct = lanes;
            distinct.sort_unstable();
            distinct.dedup();
            if let [bound] = distinct.as_slice() {
                return Some((other, *bound));
            }
        }
        None
    }

    /// The bound of `umin(x, c)`, a splat constant `c`: no lane exceeds it.
    fn unsigned_bound(&self, value: ValueId) -> Option<i128> {
        let (_, bound) = self.clamp_operand(value, "umin")?;
        let ty = matchers::value_type(self.cx, value);
        let (_, element) = vector_shape(&ty)?;
        let LlvmType::Integer(bits) = element else {
            return None;
        };
        Some(bound & ((1i128 << *bits) - 1))
    }

    /// The source and bounds of a two-sided signed min/max clamp.
    fn clamp_bounds(&self, value: ValueId) -> Option<(ValueId, i128, i128)> {
        for (outer, inner) in [("smin", "smax"), ("smax", "smin")] {
            let Some(clamped) = self.clamp_operand(value, outer) else {
                continue;
            };
            if let Some(nested) = self.clamp_operand(clamped.0, inner) {
                let (low, high) = if outer == "smin" {
                    (nested.1, clamped.1)
                } else {
                    (clamped.1, nested.1)
                };
                return Some((nested.0, low, high));
            }
        }
        None
    }

    /// The signed dwords that can replace this clamp/truncate with PACKSSDW.
    pub(super) fn signed_pack_source(&self, instruction: OperationId) -> Option<ValueId> {
        if GenericOp::from_id(self.cx.opcode(instruction)) != Some(GenericOp::Trunc) {
            return None;
        }
        let source = matchers::data_inputs(self.cx, instruction)[0];
        let (src, dst) = (
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, matchers::result_value(self.cx, instruction)),
        );
        let (Some((src_count, LlvmType::Integer(32))), Some((dst_count, LlvmType::Integer(16)))) =
            (vector_shape(&src), vector_shape(&dst))
        else {
            return None;
        };
        if src_count != dst_count {
            return None;
        }
        let (raw, low, high) = self.clamp_bounds(source)?;
        if !(-32768 <= low && low <= high && high <= 32767) {
            return None;
        }
        // Tighter bounds remain observable, but prove that packing needs no truncate/sign-
        // extension shifts.
        Some(if (low, high) == (-32768, 32767) {
            raw
        } else {
            source
        })
    }

    /// The dwords that an unsigned pack truncates to words exactly: a `umin` with a bound that
    /// fits a word. PACKUSDW needs SSE4.1.
    fn unsigned_pack_source(&self, instruction: OperationId) -> Option<ValueId> {
        if GenericOp::from_id(self.cx.opcode(instruction)) != Some(GenericOp::Trunc)
            || !self.policy.features.contains(FeatureSSE41)
        {
            return None;
        }
        let source = matchers::data_inputs(self.cx, instruction)[0];
        let (src, dst) = (
            matchers::value_type(self.cx, source),
            matchers::value_type(self.cx, matchers::result_value(self.cx, instruction)),
        );
        let (Some((src_count, LlvmType::Integer(32))), Some((dst_count, LlvmType::Integer(16)))) =
            (vector_shape(&src), vector_shape(&dst))
        else {
            return None;
        };
        if src_count != dst_count {
            return None;
        }
        self.unsigned_bound(source)
            .filter(|&bound| bound <= 0xFFFF)
            .map(|_| source)
    }

    /// Use a pack for an i16 clamp and truncation: a signed one for an exact or tighter signed
    /// clamp, an unsigned one below a `umin` to a word.
    pub(super) fn saturating_truncate(
        &mut self,
        instruction: OperationId,
    ) -> Result<Option<Selected>> {
        let mut pack = PACKSSDWrr;
        let mut packed_source = self.signed_pack_source(instruction);
        if packed_source.is_none() {
            pack = PACKUSDWrr;
            packed_source = self.unsigned_pack_source(instruction);
        }
        let Some(packed_source) = packed_source else {
            return Ok(None);
        };
        let source = matchers::data_inputs(self.cx, instruction)[0];
        let src = matchers::value_type(self.cx, source);
        let block = self.parent(instruction);
        let packed = self.vector_binary(block, pack, packed_source, packed_source)?;
        if vector_bits(&src)? != 256 {
            return Ok(Some(Selected::Value(packed)));
        }
        // PACK works separately in each 128-bit half: move the meaningful qwords 0 and 2 together,
        // then read the XMM low half without an extract.
        let input = self.vector_input(packed);
        let ordered = self.build(
            MachineBuilder::new(VPERMQYri, block)
                .reg("src1", input)
                .imm("src2", 0xD8),
        )?;
        let copy = self.build(
            MachineBuilder::new(VMOVAPSrr, block).reg("src", Input::Now(ordered.result("dst"))),
        )?;
        self.low_half(copy.op, 0);
        Ok(Some(Selected::Value(copy.result("dst"))))
    }
}

#[allow(dead_code)]
fn unused(_: LlvmType) {
    let _ = element_bits;
}
