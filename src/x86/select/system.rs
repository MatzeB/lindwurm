//! Select the intrinsics that read and write processor state other than the caches, the fences
//! and the vector registers (Python `x86/isel/_isel_system.py`).
//!
//! Each is one instruction in the state chain, as those of `cache_state.rs`. For example
//! `call void @llvm.x86.xsave(ptr %area, i32 %high, i32 %low)` is
//!
//! ```text
//! %s1 = XSAVE %s0, %high:edx, %low:eax, (%area)
//! ```
//!
//! `form` names, for each intrinsic, its instruction, the target feature llc asks for (none for
//! protection keys and the shadow stack), the call argument each operand takes, and what the
//! call returns:
//!
//! - saved state: `fxsave`, `fxrstor`, and the `xsave`, `xsavec`, `xsaveopt`, `xsaves`, `xrstor`
//!   and `xrstors` families, whose mask is in EDX:EAX. A restore changes the x87, SSE and AVX
//!   registers without saying so, as with llc: code that keeps values there across one is the
//!   program's fault.
//! - segment bases (`rdfsbase`, ...), protection keys (`rdpkru`, `wrpkru`), PTWRITE, INVPCID,
//!   `int`, user-level model-specific registers and interrupts.
//! - RTM: `xbegin`, `xend`, `xabort`, `xtest`, and the load tracking of TSXLDTRK. `xbegin` is
//!   `mov $-1, %eax` and XBEGIN with the next instruction as its abort handler. An abort restores
//!   every register but EAX, and the memory, so both ways go on with the same code and the same
//!   values; LLVM splits the block instead.
//! - the shadow stack. Its pointer is not modeled as a register: these order by state, with the
//!   calls and returns that move it.
//! - `flags.read.u64` and `flags.write.u64`, PUSHF and POP, PUSH and POPF. The frame leaves the
//!   red zone unused, so they need no room. As with LLVM, which arithmetic flags a read finds is
//!   not specified.
//! - direct stores and enqueued commands (MOVDIRI, MOVDIR64B, ENQCMD), the loads of MOVRS, the
//!   atomic updates of RAO-INT, and CMPccXADD.

use super::{Result, Selected, Selector};
use crate::ir::{OperationId, ValueId};
use crate::isel::rewrite::matchers;
use crate::x86::builder::{Input, MachineBuilder};
use crate::x86::features::*;
use crate::x86::instructions::*;
use crate::x86::operands::CondCode;
use num_bigint::BigInt;

/// What an operand is, with the number of the call argument it takes.
#[derive(Clone, Copy)]
enum Operand {
    Register(&'static str, usize),
    /// A register that holds zero.
    Zero(&'static str),
    Immediate(&'static str, usize),
    Condition(&'static str, usize),
    Address(&'static str, usize),
}
use Operand::*;

/// What the call returns.
#[derive(Clone, Copy)]
enum Returned {
    Nothing,
    /// The result of that name.
    Result(&'static str),
    /// Whether the flags the instruction writes fulfill the condition.
    Flag(CondCode),
}
use Returned::{Flag, Nothing};

/// The feature an intrinsic needs and its name in the message of a function without it.
type Needed = Option<(Feature, &'static str)>;

type Form = (Opcode, Needed, &'static [Operand], Returned);

const FXSR: Needed = Some((FeatureFXSR, "fxsr"));
const XSAVE_: Needed = Some((FeatureXSAVE, "xsave"));
const XSAVEC_: Needed = Some((FeatureXSAVEC, "xsavec"));
const XSAVEOPT_: Needed = Some((FeatureXSAVEOPT, "xsaveopt"));
const XSAVES_: Needed = Some((FeatureXSAVES, "xsaves"));
const FSGSBASE: Needed = Some((FeatureFSGSBase, "fsgsbase"));
const PTWRITE: Needed = Some((FeaturePTWRITE, "ptwrite"));
const INVPCID: Needed = Some((FeatureINVPCID, "invpcid"));
const RTM: Needed = Some((FeatureRTM, "rtm"));
const TSXLDTRK: Needed = Some((FeatureTSXLDTRK, "tsxldtrk"));
const UINTR: Needed = Some((FeatureUINTR, "uintr"));
const USERMSR: Needed = Some((FeatureUSERMSR, "usermsr"));
const MOVDIRI: Needed = Some((FeatureMOVDIRI, "movdiri"));
const MOVDIR64B_: Needed = Some((FeatureMOVDIR64B, "movdir64b"));
const ENQCMD: Needed = Some((FeatureENQCMD, "enqcmd"));
const MOVRS: Needed = Some((FeatureMOVRS, "movrs"));
const RAOINT: Needed = Some((FeatureRAOINT, "raoint"));
const CMPCCXADD: Needed = Some((FeatureCMPCCXADD, "cmpccxadd"));

/// The calls `(ptr area, i32 high, i32 low)`.
const MASKED_AREA: &[Operand] = &[Register("edx", 1), Register("eax", 2), Address("dst", 0)];
const SOURCE: &[Operand] = &[Register("src", 0)];
const LOADED: &[Operand] = &[Address("src", 0)];
const STORED_SECOND: &[Operand] = &[Register("src", 0), Address("dst", 1)];
const STORED_FIRST: &[Operand] = &[Register("src", 1), Address("dst", 0)];
const COPIED: &[Operand] = &[Register("dst", 0), Address("src", 1)];
const UPDATED: &[Operand] = &[Register("src2", 1), Address("src1", 0)];
const COMPARED: &[Operand] = &[
    Register("dstsrc1", 1),
    Register("src3", 2),
    Condition("cond", 3),
    Address("dstsrc2", 0),
];
const DST: Returned = Returned::Result("dst");
const EAX: Returned = Returned::Result("eax");

fn form(name: &str) -> Option<Form> {
    // A debug trap is resumable and stays in the state chain.
    if name == "llvm.debugtrap" {
        return Some((INT3, None, &[], Nothing));
    }
    Some(match name.strip_prefix("llvm.x86.")? {
        "fxsave" => (FXSAVE, FXSR, &[Address("dst", 0)], Nothing),
        "fxsave64" => (FXSAVE64, FXSR, &[Address("dst", 0)], Nothing),
        "fxrstor" => (FXRSTOR, FXSR, LOADED, Nothing),
        "fxrstor64" => (FXRSTOR64, FXSR, LOADED, Nothing),
        "xsave" => (XSAVE, XSAVE_, MASKED_AREA, Nothing),
        "xsave64" => (XSAVE64, XSAVE_, MASKED_AREA, Nothing),
        "xsavec" => (XSAVEC, XSAVEC_, MASKED_AREA, Nothing),
        "xsavec64" => (XSAVEC64, XSAVEC_, MASKED_AREA, Nothing),
        "xsaveopt" => (XSAVEOPT, XSAVEOPT_, MASKED_AREA, Nothing),
        "xsaveopt64" => (XSAVEOPT64, XSAVEOPT_, MASKED_AREA, Nothing),
        "xsaves" => (XSAVES, XSAVES_, MASKED_AREA, Nothing),
        "xsaves64" => (XSAVES64, XSAVES_, MASKED_AREA, Nothing),
        "xrstor" => (XRSTOR, XSAVE_, MASKED_AREA, Nothing),
        "xrstor64" => (XRSTOR64, XSAVE_, MASKED_AREA, Nothing),
        "xrstors" => (XRSTORS, XSAVES_, MASKED_AREA, Nothing),
        "xrstors64" => (XRSTORS64, XSAVES_, MASKED_AREA, Nothing),
        "rdfsbase.32" => (RDFSBASE, FSGSBASE, &[], DST),
        "rdfsbase.64" => (RDFSBASE64, FSGSBASE, &[], DST),
        "rdgsbase.32" => (RDGSBASE, FSGSBASE, &[], DST),
        "rdgsbase.64" => (RDGSBASE64, FSGSBASE, &[], DST),
        "wrfsbase.32" => (WRFSBASE, FSGSBASE, SOURCE, Nothing),
        "wrfsbase.64" => (WRFSBASE64, FSGSBASE, SOURCE, Nothing),
        "wrgsbase.32" => (WRGSBASE, FSGSBASE, SOURCE, Nothing),
        "wrgsbase.64" => (WRGSBASE64, FSGSBASE, SOURCE, Nothing),
        "rdpkru" => (RDPKRUr, None, &[Zero("ecx")], EAX),
        "wrpkru" => (
            WRPKRUr,
            None,
            &[Register("eax", 0), Zero("ecx"), Zero("edx")],
            Nothing,
        ),
        "ptwrite32" => (PTWRITEr, PTWRITE, &[Register("dst", 0)], Nothing),
        "ptwrite64" => (PTWRITE64r, PTWRITE, &[Register("dst", 0)], Nothing),
        "invpcid" => (
            INVPCID64,
            INVPCID,
            &[Register("src1", 0), Address("src2", 1)],
            Nothing,
        ),
        "int" => (INT, None, &[Immediate("trap", 0)], Nothing),
        "urdmsr" => (URDMSRrr, USERMSR, SOURCE, DST),
        "uwrmsr" => (
            UWRMSRrr,
            USERMSR,
            &[Register("src1", 0), Register("src2", 1)],
            Nothing,
        ),
        "clui" => (CLUI, UINTR, &[], Nothing),
        "stui" => (STUI, UINTR, &[], Nothing),
        "testui" => (TESTUI, UINTR, &[], Flag(CondCode::BELOW)),
        "senduipi" => (SENDUIPI, UINTR, &[Register("arg", 0)], Nothing),
        "xbegin" => (XBEGIN, RTM, &[], EAX),
        "xend" => (XEND, RTM, &[], Nothing),
        "xabort" => (XABORT, RTM, &[Immediate("imm", 0)], Nothing),
        "xtest" => (XTEST, RTM, &[], Flag(CondCode::NOT_EQUAL)),
        "xsusldtrk" => (XSUSLDTRK, TSXLDTRK, &[], Nothing),
        "xresldtrk" => (XRESLDTRK, TSXLDTRK, &[], Nothing),
        "incsspd" => (INCSSPD, None, SOURCE, Nothing),
        "incsspq" => (INCSSPQ, None, SOURCE, Nothing),
        "rdsspd" => (RDSSPD, None, SOURCE, DST),
        "rdsspq" => (RDSSPQ, None, SOURCE, DST),
        "saveprevssp" => (SAVEPREVSSP, None, &[], Nothing),
        "rstorssp" => (RSTORSSP, None, LOADED, Nothing),
        "setssbsy" => (SETSSBSY, None, &[], Nothing),
        "clrssbsy" => (CLRSSBSY, None, LOADED, Nothing),
        "wrssd" => (WRSSD, None, STORED_SECOND, Nothing),
        "wrssq" => (WRSSQ, None, STORED_SECOND, Nothing),
        "wrussd" => (WRUSSD, None, STORED_SECOND, Nothing),
        "wrussq" => (WRUSSQ, None, STORED_SECOND, Nothing),
        "flags.read.u64" => (RDFLAGS64, None, &[], DST),
        "flags.write.u64" => (WRFLAGS64, None, SOURCE, Nothing),
        "directstore32" => (MOVDIRI32, MOVDIRI, STORED_FIRST, Nothing),
        "directstore64" => (MOVDIRI64, MOVDIRI, STORED_FIRST, Nothing),
        "movdir64b" => (MOVDIR64B64, MOVDIR64B_, COPIED, Nothing),
        "enqcmd" => (ENQCMD64, ENQCMD, COPIED, Flag(CondCode::EQUAL)),
        "enqcmds" => (ENQCMDS64, ENQCMD, COPIED, Flag(CondCode::EQUAL)),
        "movrsqi" => (MOVRS8rm, MOVRS, LOADED, DST),
        "movrshi" => (MOVRS16rm, MOVRS, LOADED, DST),
        "movrssi" => (MOVRS32rm, MOVRS, LOADED, DST),
        "movrsdi" => (MOVRS64rm, MOVRS, LOADED, DST),
        "aadd32" => (AADD32mr, RAOINT, UPDATED, Nothing),
        "aadd64" => (AADD64mr, RAOINT, UPDATED, Nothing),
        "aand32" => (AAND32mr, RAOINT, UPDATED, Nothing),
        "aand64" => (AAND64mr, RAOINT, UPDATED, Nothing),
        "aor32" => (AOR32mr, RAOINT, UPDATED, Nothing),
        "aor64" => (AOR64mr, RAOINT, UPDATED, Nothing),
        "axor32" => (AXOR32mr, RAOINT, UPDATED, Nothing),
        "axor64" => (AXOR64mr, RAOINT, UPDATED, Nothing),
        "cmpccxadd32" => (CMPCCXADDmr32, CMPCCXADD, COMPARED, DST),
        "cmpccxadd64" => (CMPCCXADDmr64, CMPCCXADD, COMPARED, DST),
        _ => return None,
    })
}

pub(super) fn is_system_intrinsic(name: &str) -> bool {
    form(name).is_some()
}

impl Selector<'_> {
    /// The state after the call `name`, and its value.
    pub(super) fn select_system(
        &mut self,
        call: OperationId,
        name: &str,
    ) -> Result<(Selected, Option<ValueId>)> {
        let (mut opcode, feature, mut operands, returned) =
            form(name).ok_or("a system intrinsic")?;
        if let Some((feature, text)) = feature
            && !self.policy.features.contains(feature)
        {
            return Err(format!("{name} requires the {text} target feature"));
        }
        let block = self.parent(call);
        let arguments = matchers::call_arguments(self.cx, call);
        // What constant arguments give.
        let constant = |this: &Self, number: usize| -> Result<i128> {
            matchers::int_constant(this.cx, arguments[number])
                .and_then(|value| i128::try_from(value).ok())
                .ok_or_else(|| format!("{name} needs a constant argument {number}"))
        };
        if opcode == INT && constant(self, 0)? == 3 {
            // The breakpoint has an encoding of its own.
            (opcode, operands) = (INT3, &[]);
        }
        let state = self.state_input(call);
        let mut builder = MachineBuilder::new(opcode, block).state(Input::Later(state));
        for &operand in operands {
            builder = match operand {
                Immediate(field, number) => builder.imm(field, constant(self, number)?),
                Condition(field, number) => {
                    let value = constant(self, number)?;
                    let code = u8::try_from(value)
                        .ok()
                        .filter(|&code| code < 16)
                        .ok_or_else(|| format!("{name} has no condition {value}"))?;
                    builder.cond(field, CondCode(code))
                }
                Address(field, number) => {
                    let found = self.match_address(arguments[number], 64, false, true)?;
                    self.with_address(builder, field, &found, false)?
                }
                Zero(field) => {
                    let zero = self.int_constant(&BigInt::ZERO, 32)?;
                    builder.reg(field, Input::Now(zero))
                }
                // The type is an i32 in a register read whole.
                Register(field, number) if opcode == INVPCID64 => {
                    let kind = self.register_move(block, MOV32rr, arguments[number])?;
                    builder.reg(field, Input::Now(kind))
                }
                Register(field, number) => builder.reg(field, self.input_of(arguments[number])),
            };
        }
        let built = self.build(builder)?;
        let state = Selected::Value(built.state().expect("an intrinsic's state"));
        self.map_state(call, state);
        let value = match returned {
            Nothing => return Ok((state, None)),
            Flag(condition) => self.setcc(block, built.result("eflags"), condition)?,
            Returned::Result(name) => built.result(name),
        };
        self.map_value(matchers::result_value(self.cx, call), value);
        Ok((state, Some(value)))
    }
}
