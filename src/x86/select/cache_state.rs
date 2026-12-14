//! Select the cache, fence, wait and vector-state intrinsics (Python
//! `x86/isel/_isel_cache_state.py`).
//!
//! Each is one instruction in the state chain, with the call's state as its input and its own as
//! the call's result, so that it is neither dropped nor moved across another load, store or call.
//! None of them is a hardware fence beyond what the instruction itself is. For example
//! `call void @llvm.x86.sse2.pause()` between two loads is `%s1 = PAUSE %s0`, and the second load
//! reads `%s1`. The forms and feature checks are llc's:
//!
//! - `sse2.pause`, `sse2.mfence` and `wbinvd` need no feature in 64-bit mode; `sse2.lfence` needs
//!   SSE2, `sse.sfence` SSE, `serialize` and `wbnoinvd` their own.
//! - `sse2.clflush`, `clflushopt`, `clwb`, `cldemote` and `prefetchrs` (PREFETCHRST2, with MOVRS)
//!   take the pointer as a folded address; the last four need their features. `clzero` takes it
//!   in RAX, with CLZERO.
//! - `sse.ldmxcsr` and `sse.stmxcsr` are LDMXCSR and STMXCSR, the VEX forms with AVX, on the
//!   folded address. MXCSR is not modeled as a register: the two order by state, like the stores
//!   they are, as `llvm.set.rounding`'s do, and the ordinary floating-point instructions assume
//!   the default environment.
//! - `avx.vzeroupper` and `avx.vzeroall` need AVX. VZEROUPPER clobbers the register units above
//!   XMM0 to XMM15: a 128-bit value stays in its register across it, where LLVM, which defines
//!   YMM0 to YMM15, spills it, and a wider one does not. VZEROALL has YMM0 to YMM15 as results.
//!   The upper halves are clean after either one (`x86/vzeroupper.rs`).
//! - `sse3.monitor` and `sse3.mwait` (SSE3), `monitorx` and `mwaitx` (MWAITX) take their operands
//!   in RAX, ECX and EDX, and ECX, EAX and, for MWAITX, EBX.
//! - `xsetbv` writes EDX:EAX to the extended control register ECX names, as llc without asking for
//!   a feature; its counterpart XGETBV is with the counters (`counters.rs`).
//! - `umonitor`, `umwait` and `tpause` (WAITPKG): UMONITOR takes the address in a register;
//!   UMWAIT and TPAUSE take the control in a register, the deadline in EDX:EAX, and return CF,
//!   whether the wait ended by the operating system's time limit, as SETB.

use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::*;
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;
use crate::x86::registers::{CLS_VR128, CLS_VR256, CLS_VR512, RegisterUnits};

/// The feature each needs, None where 64-bit mode always has it, and its name in the message of
/// a function without it.
type NeededFeature = Option<(Feature, &'static str)>;

/// Instructions without operands.
fn plain(name: &str) -> Option<(Opcode, NeededFeature)> {
    Some(match name {
        "llvm.x86.sse2.pause" => (PAUSE, None),
        "llvm.x86.sse2.lfence" => (LFENCE, Some((FeatureSSE2, "sse2"))),
        "llvm.x86.sse2.mfence" => (MFENCE, None),
        "llvm.x86.sse.sfence" => (SFENCE, Some((FeatureSSE1, "sse"))),
        "llvm.x86.serialize" => (SERIALIZE, Some((FeatureSERIALIZE, "serialize"))),
        "llvm.x86.wbinvd" => (WBINVD, None),
        "llvm.x86.wbnoinvd" => (WBNOINVD, Some((FeatureWBNOINVD, "wbnoinvd"))),
        "llvm.x86.avx.vzeroupper" => (VZEROUPPER_INTRINSIC, Some((FeatureAVX, "avx"))),
        "llvm.x86.avx.vzeroall" => (VZEROALL, Some((FeatureAVX, "avx"))),
        _ => return None,
    })
}

/// Instructions on the address the call's pointer gives.
fn on_address(name: &str) -> Option<(Opcode, NeededFeature)> {
    Some(match name {
        "llvm.x86.sse2.clflush" => (CLFLUSH, None),
        "llvm.x86.clflushopt" => (CLFLUSHOPT, Some((FeatureCLFLUSHOPT, "clflushopt"))),
        "llvm.x86.clwb" => (CLWB, Some((FeatureCLWB, "clwb"))),
        "llvm.x86.cldemote" => (CLDEMOTE, Some((FeatureCLDEMOTE, "cldemote"))),
        "llvm.x86.prefetchrs" => (PREFETCHRST2, Some((FeatureMOVRS, "movrs"))),
        "llvm.x86.sse.ldmxcsr" => (LDMXCSR, None),
        "llvm.x86.sse.stmxcsr" => (STMXCSR, None),
        _ => return None,
    })
}

const SSE3: NeededFeature = Some((FeatureSSE3, "sse3"));
const MWAITX: NeededFeature = Some((FeatureMWAITX, "mwaitx"));
const WAITPKG: NeededFeature = Some((FeatureWAITPKG, "waitpkg"));

/// Instructions on fixed registers: their operands in order, each with the number of the call
/// argument it takes.
/// The fixed-register operands of an instruction, each with the call argument it takes.
type FixedOperands = &'static [(&'static str, usize)];

fn fixed(name: &str) -> Option<(Opcode, NeededFeature, FixedOperands)> {
    Some(match name {
        "llvm.x86.clzero" => (CLZERO64r, Some((FeatureCLZERO, "clzero")), &[("rax", 0)]),
        "llvm.x86.sse3.monitor" => (MONITOR64rrr, SSE3, &[("rax", 0), ("ecx", 1), ("edx", 2)]),
        "llvm.x86.sse3.mwait" => (MWAITrr, SSE3, &[("ecx", 0), ("eax", 1)]),
        "llvm.x86.monitorx" => (MONITORX64rrr, MWAITX, &[("rax", 0), ("ecx", 1), ("edx", 2)]),
        "llvm.x86.mwaitx" => (MWAITXrrr, MWAITX, &[("ecx", 0), ("eax", 1), ("ebx", 2)]),
        // The arguments are the register's number, then the value's high and low halves.
        "llvm.x86.xsetbv" => (XSETBV, None, &[("edx", 1), ("eax", 2), ("ecx", 0)]),
        "llvm.x86.umonitor" => (UMONITOR64, WAITPKG, &[("src", 0)]),
        // The arguments are the control, then the deadline's high and low halves.
        "llvm.x86.umwait" => (UMWAIT, WAITPKG, &[("eax", 2), ("edx", 1), ("src", 0)]),
        "llvm.x86.tpause" => (TPAUSE, WAITPKG, &[("eax", 2), ("edx", 1), ("src", 0)]),
        _ => return None,
    })
}

/// What VZEROUPPER zeroes: the bits of YMM0 to YMM15, and of ZMM0 to ZMM15, above their XMM
/// registers.
fn upper_halves() -> RegisterUnits {
    let mut units = RegisterUnits::default();
    for ((xmm, wide), full) in CLS_VR128
        .members()
        .zip(CLS_VR256.members())
        .zip(CLS_VR512.members())
        .take(16)
    {
        units.insert(&wide.units().union(&full.units()).without(&xmm.units()));
    }
    units
}

pub(super) fn is_cache_state_intrinsic(name: &str) -> bool {
    plain(name).is_some() || on_address(name).is_some() || fixed(name).is_some()
}

impl Selector<'_> {
    fn check_feature(&self, name: &str, feature: NeededFeature) -> Result<()> {
        if let Some((feature, text)) = feature
            && !self.policy.features.contains(feature)
        {
            return Err(format!("{name} requires the {text} target feature"));
        }
        Ok(())
    }

    /// The state after the call `name`, and its value, the SETB of UMWAIT and TPAUSE.
    pub(super) fn select_cache_state(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, Option<ValueId>)> {
        let block = self.parent(call);
        let arguments = matchers::call_arguments(self.cx, call);
        let opcode;
        let builder;
        if let Some((op, feature)) = plain(name) {
            self.check_feature(name, feature)?;
            opcode = op;
            let mut plain = MachineBuilder::new(op, block);
            if op == VZEROUPPER_INTRINSIC {
                plain = plain.clobbers(upper_halves());
            }
            let state = self.state_input(call);
            builder = plain.state(Input::Later(state));
        } else if let Some((op, feature)) = on_address(name) {
            self.check_feature(name, feature)?;
            opcode = if self.policy.features.contains(FeatureAVX) {
                match op {
                    LDMXCSR => VLDMXCSR,
                    STMXCSR => VSTMXCSR,
                    other => other,
                }
            } else {
                op
            };
            let state = self.state_input(call);
            let found = self.match_address(arguments[0], 64, false, true)?;
            let operand = if matches!(opcode, STMXCSR | VSTMXCSR) {
                "dst"
            } else {
                "src"
            };
            builder = self.with_address(
                MachineBuilder::new(opcode, block).state(Input::Later(state)),
                operand,
                &found,
                false,
            )?;
        } else {
            let (op, feature, operands) = fixed(name).ok_or("a cache state intrinsic")?;
            self.check_feature(name, feature)?;
            opcode = op;
            let state = self.state_input(call);
            let mut registers = MachineBuilder::new(op, block).state(Input::Later(state));
            for &(operand, number) in operands {
                registers = registers.reg(operand, self.input_of(arguments[number]));
            }
            builder = registers;
        }
        let built = self.build(builder)?;
        let state = Selected::Value(built.state().expect("an intrinsic's state"));
        self.map_state(call, state);
        if !matches!(opcode, UMWAIT | TPAUSE) {
            return Ok((state, None));
        }
        let flags = built.result("eflags");
        let value = self.setcc(block, flags, CondCode::BELOW)?;
        let result = matchers::result_value(self.cx, call);
        self.map_value(result, value);
        Ok((state, Some(value)))
    }
}
