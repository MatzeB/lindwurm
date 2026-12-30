//! VEX moves after allocation (Python `x86/vex.py:use_vex_moves`). Selecting the VEX forms
//! before allocation (`select_vex`) is not part of the allocator.

use crate::mir::{Context, MIFunction};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::features::FeatureAVX;
use crate::x86::instructions::*;
use crate::x86::policy::X86Policy;

use crate::regalloc::support::retarget_opcode;

/// The VEX forms of copies and stack accesses, also the ones register allocation adds
/// (Python's `VEX_MOVES`).
pub fn vex_move(opcode: Opcode) -> Option<Opcode> {
    Some(match opcode {
        MOVAPSrr => VMOVAPSrr,
        MOVSSrr => VMOVSSrr,
        MOVSDrr => VMOVSDrr,
        MOVSSrm => VMOVSSrm,
        MOVSDrm => VMOVSDrm,
        MOVUPSrm => VMOVUPSrm,
        MOVSSmr => VMOVSSmr,
        MOVSDmr => VMOVSDmr,
        MOVUPSmr => VMOVUPSmr,
        MOVHPSmr => VMOVHPSmr,
        MOVLPSmr => VMOVLPSmr,
        MOVPDI2DImr => VMOVPDI2DImr,
        MOV64toPQIrr => VMOV64toPQIrr,
        MOVPQIto64rr => VMOVPQIto64rr,
        MOVDI2PDIrr => VMOVDI2PDIrr,
        MOVPDI2DIrr => VMOVPDI2DIrr,
        _ => return None,
    })
}

/// Convert allocation's XMM copies and stack accesses in AVX functions. The VEX result is
/// untied: the description of the VEX opcode has no tie, so the legacy operand tie goes with the
/// opcode.
pub fn use_vex_moves(cx: &mut Context, function: &MIFunction, policy: &X86Policy) {
    if !policy.features.contains(FeatureAVX) {
        return;
    }
    for &block in function.blocks(cx).to_vec().iter() {
        for operation in cx.block(block).operations().to_vec() {
            if let Some(vex) = opcode_of(cx, operation).and_then(vex_move) {
                retarget_opcode(cx, operation, vex);
            }
        }
    }
}
