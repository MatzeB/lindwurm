//! Select ordered x86 reads of counters and of the extended control registers (XGETBV),
//! including their fixed-register results (Python `x86/isel/_isel_counters.py`).

use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::{FeatureRDPID, FeatureRDPRU};
use crate::x86::instructions::{
    OR64rr, Opcode, RDPID64, RDPMC, RDPRU, RDTSC, RDTSCP, SHL64ri, XGETBV,
};

impl Selector<'_> {
    /// The state and value of the counter intrinsic `name`, or None when it is not one (Python
    /// `COUNTER_INTRINSICS`).
    pub(super) fn counter_intrinsic(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<Option<(Selected, Option<ValueId>)>> {
        Ok(Some(match name {
            "llvm.x86.rdtsc" => self.read_counter(call, RDTSC)?,
            "llvm.x86.rdtscp" => self.read_counter(call, RDTSCP)?,
            "llvm.x86.rdpmc" => self.read_counter(call, RDPMC)?,
            "llvm.x86.rdpru" => {
                if !self.policy.features.contains(FeatureRDPRU) {
                    return Err("llvm.x86.rdpru requires the rdpru target feature".into());
                }
                self.read_counter(call, RDPRU)?
            }
            "llvm.x86.rdpid" => {
                if !self.policy.features.contains(FeatureRDPID) {
                    return Err("llvm.x86.rdpid requires the rdpid target feature".into());
                }
                let block = self.parent(call);
                let state = self.state_input(call);
                let built =
                    self.build(MachineBuilder::new(RDPID64, block).state(Input::Later(state)))?;
                let state = Selected::Value(built.state().expect("a counter read's state"));
                self.map_state(call, state);
                // RDPID names a 64-bit destination in 64-bit mode. The IR reads its low 32 bits
                // through the usual GR32 operand constraints.
                let value = built.result("dst");
                self.map_value(matchers::result_value(self.cx, call), value);
                (state, Some(value))
            }
            // As llc, without asking for the xsave target feature.
            "llvm.x86.xgetbv" => self.read_counter(call, XGETBV)?,
            _ => return Ok(None),
        }))
    }

    fn read_counter(
        &mut self,
        call: OperationId,
        opcode: Opcode,
    ) -> Result<(Selected, Option<ValueId>)> {
        let block = self.parent(call);
        let state = self.state_input(call);
        let mut builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
        if matches!(opcode, RDPMC | RDPRU | XGETBV) {
            let counter = matchers::call_arguments(self.cx, call)[0];
            builder = builder.reg("ecx", Input::Later(counter));
        }
        let read = self.build(builder)?;
        let state = Selected::Value(read.state().expect("a counter read's state"));
        self.map_state(call, state);

        // All these reads write EDX:EAX and therefore clear the high 32 bits of the corresponding
        // physical registers.
        let (low, high) = if matches!(opcode, RDPRU | XGETBV) {
            ("eax", "edx")
        } else {
            ("rax", "rdx")
        };
        let (low, high) = (read.result(low), read.result(high));
        let aux = (opcode == RDTSCP).then(|| read.result("rcx"));
        let shifted = self.build(
            MachineBuilder::new(SHL64ri, block)
                .imm("src2", 32)
                .reg("src1", Input::Now(high)),
        )?;
        let joined = self.build(
            MachineBuilder::new(OR64rr, block)
                .reg("src1", Input::Now(low))
                .reg("src2", Input::Now(shifted.result("dst"))),
        )?;
        let result = joined.result("dst");
        let call_result = matchers::result_value(self.cx, call);
        if let Some(aux) = aux {
            self.aggregate_parts.insert(call_result, vec![result, aux]);
            return Ok((state, None));
        }
        self.map_value(call_result, result);
        Ok((state, Some(result)))
    }
}
