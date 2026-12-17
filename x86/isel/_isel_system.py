"""Select the intrinsics that read and write processor state other than the
caches, the fences and the vector registers, for
x86/isel/_isel_intrinsics.py.

Each is one instruction in the state chain, as those of
x86/isel/_isel_cache_state.py. For example
`call void @llvm.x86.xsave(ptr %area, i32 %high, i32 %low)` is

    %s1 = XSAVE %s0, %high:edx, %low:eax, (%area)

`_FORMS` names, for each intrinsic, its instruction, the target feature llc
asks for (none for protection keys and the shadow stack), the call argument
each operand takes, and what the call returns:

- saved state: `fxsave`, `fxrstor`, and the `xsave`, `xsavec`, `xsaveopt`,
  `xsaves`, `xrstor` and `xrstors` families, whose mask is in EDX:EAX. A
  restore changes the x87, SSE and AVX registers without saying so, as with
  llc: code that keeps values there across one is the program's fault.
- `llvm.debugtrap`, which is target-independent: `int3`. Unlike `llvm.trap` it
  returns, so it stands anywhere in a block.
- segment bases (`rdfsbase`, ...), protection keys (`rdpkru`, `wrpkru`),
  PTWRITE, INVPCID, `int`, user-level model-specific registers and
  interrupts.
- RTM: `xbegin`, `xend`, `xabort`, `xtest`, and the load tracking of
  TSXLDTRK. `xbegin` is `mov $-1, %eax` and XBEGIN with the next instruction
  as its abort handler. An abort restores every register but EAX, and the
  memory, so both ways go on with the same code and the same values; LLVM
  splits the block instead.
- the shadow stack. Its pointer is not modeled as a register: these order by
  state, with the calls and returns that move it.
- `flags.read.u64` and `flags.write.u64`, PUSHF and POP, PUSH and POPF. The
  frame leaves the red zone unused, so they need no room. As with LLVM,
  which arithmetic flags a read finds is not specified.
- direct stores and enqueued commands (MOVDIRI, MOVDIR64B, ENQCMD), the
  loads of MOVRS, the atomic updates of RAO-INT, and CMPccXADD.
"""

from __future__ import annotations

from dataclasses import dataclass

from ir.ir import Operation, Value
from isel import matchers as g
from isel.isel import isel_map_state, isel_map_value, isel_parent
from mir.mioperation import (
    MIOperandSpec,
    MIOperationName,
    new_mi_operation,
)

from .. import isel
from ..gen import instructions as insn
from ..gen.features import X86Feature
from ..operands import (
    CCODE,
    AddressOperand,
    CCodeOperand,
    ImmediateOperand,
    ReadRegister,
    WriteRegister,
    add_reg_op,
    add_reg_res,
    add_state_res,
)
from ._isel_address import match_address
from .isel_context import X86ISel


@dataclass(slots=True, frozen=True)
class _Form:
    """How one intrinsic is selected. `operands` gives each operand, by the
    name behind its `OP_`, the number of the call argument it takes, or None
    for zero. `result` is the result the call returns, by the name behind its
    `RES_`, or the condition of the flags it returns as 0 or 1."""

    opcode: MIOperationName
    feature: X86Feature | None
    operands: tuple[tuple[str, int | None], ...] = ()
    result: str | CCODE | None = None


# The target features' names in the message of a function without them.
_FEATURE_NAMES = {
    X86Feature.FeatureCMPCCXADD: "cmpccxadd",
    X86Feature.FeatureENQCMD: "enqcmd",
    X86Feature.FeatureFSGSBase: "fsgsbase",
    X86Feature.FeatureFXSR: "fxsr",
    X86Feature.FeatureINVPCID: "invpcid",
    X86Feature.FeatureMOVDIR64B: "movdir64b",
    X86Feature.FeatureMOVDIRI: "movdiri",
    X86Feature.FeatureMOVRS: "movrs",
    X86Feature.FeaturePTWRITE: "ptwrite",
    X86Feature.FeatureRAOINT: "raoint",
    X86Feature.FeatureRTM: "rtm",
    X86Feature.FeatureTSXLDTRK: "tsxldtrk",
    X86Feature.FeatureUINTR: "uintr",
    X86Feature.FeatureUSERMSR: "usermsr",
    X86Feature.FeatureXSAVE: "xsave",
    X86Feature.FeatureXSAVEC: "xsavec",
    X86Feature.FeatureXSAVEOPT: "xsaveopt",
    X86Feature.FeatureXSAVES: "xsaves",
}


def _save_area_forms() -> dict[str, _Form]:
    """The calls `(ptr area)` and `(ptr area, i32 high, i32 low)`."""
    forms = {}
    for name, opcode, address in (
        ("fxsave", insn.I_FXSAVE, "dst"),
        ("fxsave64", insn.I_FXSAVE64, "dst"),
        ("fxrstor", insn.I_FXRSTOR, "src"),
        ("fxrstor64", insn.I_FXRSTOR64, "src"),
    ):
        feature = X86Feature.FeatureFXSR
        forms[f"llvm.x86.{name}"] = _Form(opcode, feature, ((address, 0),))
    for name, opcode, feature, address in (
        ("xsave", insn.I_XSAVE, X86Feature.FeatureXSAVE, "dst"),
        ("xsave64", insn.I_XSAVE64, X86Feature.FeatureXSAVE, "dst"),
        ("xsavec", insn.I_XSAVEC, X86Feature.FeatureXSAVEC, "dst"),
        ("xsavec64", insn.I_XSAVEC64, X86Feature.FeatureXSAVEC, "dst"),
        ("xsaveopt", insn.I_XSAVEOPT, X86Feature.FeatureXSAVEOPT, "dst"),
        ("xsaveopt64", insn.I_XSAVEOPT64, X86Feature.FeatureXSAVEOPT, "dst"),
        ("xsaves", insn.I_XSAVES, X86Feature.FeatureXSAVES, "dst"),
        ("xsaves64", insn.I_XSAVES64, X86Feature.FeatureXSAVES, "dst"),
        ("xrstor", insn.I_XRSTOR, X86Feature.FeatureXSAVE, "dst"),
        ("xrstor64", insn.I_XRSTOR64, X86Feature.FeatureXSAVE, "dst"),
        ("xrstors", insn.I_XRSTORS, X86Feature.FeatureXSAVES, "dst"),
        ("xrstors64", insn.I_XRSTORS64, X86Feature.FeatureXSAVES, "dst"),
    ):
        operands = (("EDX", 1), ("EAX", 2), (address, 0))
        forms[f"llvm.x86.{name}"] = _Form(opcode, feature, operands)
    return forms


_FSGSBASE = X86Feature.FeatureFSGSBase
_PTWRITE = X86Feature.FeaturePTWRITE
_RTM = X86Feature.FeatureRTM
_TSXLDTRK = X86Feature.FeatureTSXLDTRK
_UINTR = X86Feature.FeatureUINTR
_USERMSR = X86Feature.FeatureUSERMSR
_MOVDIRI = X86Feature.FeatureMOVDIRI
_ENQCMD = X86Feature.FeatureENQCMD
_MOVRS = X86Feature.FeatureMOVRS
_RAOINT = X86Feature.FeatureRAOINT
_CMPCCXADD = X86Feature.FeatureCMPCCXADD

_CMPCCXADD_OPERANDS = (("dstsrc1", 1), ("src3", 2), ("cond", 3), ("dstsrc2", 0))

_FORMS: dict[str, _Form] = {
    **_save_area_forms(),
    "llvm.x86.rdfsbase.32": _Form(insn.I_RDFSBASE, _FSGSBASE, (), "dst"),
    "llvm.x86.rdfsbase.64": _Form(insn.I_RDFSBASE64, _FSGSBASE, (), "dst"),
    "llvm.x86.rdgsbase.32": _Form(insn.I_RDGSBASE, _FSGSBASE, (), "dst"),
    "llvm.x86.rdgsbase.64": _Form(insn.I_RDGSBASE64, _FSGSBASE, (), "dst"),
    "llvm.x86.wrfsbase.32": _Form(insn.I_WRFSBASE, _FSGSBASE, (("src", 0),)),
    "llvm.x86.wrfsbase.64": _Form(insn.I_WRFSBASE64, _FSGSBASE, (("src", 0),)),
    "llvm.x86.wrgsbase.32": _Form(insn.I_WRGSBASE, _FSGSBASE, (("src", 0),)),
    "llvm.x86.wrgsbase.64": _Form(insn.I_WRGSBASE64, _FSGSBASE, (("src", 0),)),
    "llvm.x86.rdpkru": _Form(insn.I_RDPKRUr, None, (("ECX", None),), "EAX"),
    "llvm.x86.wrpkru": _Form(
        insn.I_WRPKRUr, None, (("EAX", 0), ("ECX", None), ("EDX", None))
    ),
    "llvm.x86.ptwrite32": _Form(insn.I_PTWRITEr, _PTWRITE, (("dst", 0),)),
    "llvm.x86.ptwrite64": _Form(insn.I_PTWRITE64r, _PTWRITE, (("dst", 0),)),
    "llvm.x86.invpcid": _Form(
        insn.I_INVPCID64, X86Feature.FeatureINVPCID, (("src1", 0), ("src2", 1))
    ),
    "llvm.debugtrap": _Form(insn.I_INT3, None),
    "llvm.x86.int": _Form(insn.I_INT, None, (("trap", 0),)),
    "llvm.x86.urdmsr": _Form(insn.I_URDMSRrr, _USERMSR, (("src", 0),), "dst"),
    "llvm.x86.uwrmsr": _Form(insn.I_UWRMSRrr, _USERMSR, (("src1", 0), ("src2", 1))),
    "llvm.x86.clui": _Form(insn.I_CLUI, _UINTR),
    "llvm.x86.stui": _Form(insn.I_STUI, _UINTR),
    "llvm.x86.testui": _Form(insn.I_TESTUI, _UINTR, (), CCODE.CARRY),
    "llvm.x86.senduipi": _Form(insn.I_SENDUIPI, _UINTR, (("arg", 0),)),
    "llvm.x86.xbegin": _Form(insn.I_XBEGIN, _RTM, (), "EAX"),
    "llvm.x86.xend": _Form(insn.I_XEND, _RTM),
    "llvm.x86.xabort": _Form(insn.I_XABORT, _RTM, (("imm", 0),)),
    "llvm.x86.xtest": _Form(insn.I_XTEST, _RTM, (), CCODE.NOT_EQUAL),
    "llvm.x86.xsusldtrk": _Form(insn.I_XSUSLDTRK, _TSXLDTRK),
    "llvm.x86.xresldtrk": _Form(insn.I_XRESLDTRK, _TSXLDTRK),
    "llvm.x86.incsspd": _Form(insn.I_INCSSPD, None, (("src", 0),)),
    "llvm.x86.incsspq": _Form(insn.I_INCSSPQ, None, (("src", 0),)),
    "llvm.x86.rdsspd": _Form(insn.I_RDSSPD, None, (("src", 0),), "dst"),
    "llvm.x86.rdsspq": _Form(insn.I_RDSSPQ, None, (("src", 0),), "dst"),
    "llvm.x86.saveprevssp": _Form(insn.I_SAVEPREVSSP, None),
    "llvm.x86.rstorssp": _Form(insn.I_RSTORSSP, None, (("src", 0),)),
    "llvm.x86.setssbsy": _Form(insn.I_SETSSBSY, None),
    "llvm.x86.clrssbsy": _Form(insn.I_CLRSSBSY, None, (("src", 0),)),
    "llvm.x86.wrssd": _Form(insn.I_WRSSD, None, (("src", 0), ("dst", 1))),
    "llvm.x86.wrssq": _Form(insn.I_WRSSQ, None, (("src", 0), ("dst", 1))),
    "llvm.x86.wrussd": _Form(insn.I_WRUSSD, None, (("src", 0), ("dst", 1))),
    "llvm.x86.wrussq": _Form(insn.I_WRUSSQ, None, (("src", 0), ("dst", 1))),
    "llvm.x86.flags.read.u64": _Form(insn.I_RDFLAGS64, None, (), "dst"),
    "llvm.x86.flags.write.u64": _Form(insn.I_WRFLAGS64, None, (("src", 0),)),
    "llvm.x86.directstore32": _Form(
        insn.I_MOVDIRI32, _MOVDIRI, (("src", 1), ("dst", 0))
    ),
    "llvm.x86.directstore64": _Form(
        insn.I_MOVDIRI64, _MOVDIRI, (("src", 1), ("dst", 0))
    ),
    "llvm.x86.movdir64b": _Form(
        insn.I_MOVDIR64B64, X86Feature.FeatureMOVDIR64B, (("dst", 0), ("src", 1))
    ),
    "llvm.x86.enqcmd": _Form(
        insn.I_ENQCMD64, _ENQCMD, (("dst", 0), ("src", 1)), CCODE.EQUAL
    ),
    "llvm.x86.enqcmds": _Form(
        insn.I_ENQCMDS64, _ENQCMD, (("dst", 0), ("src", 1)), CCODE.EQUAL
    ),
    "llvm.x86.movrsqi": _Form(insn.I_MOVRS8rm, _MOVRS, (("src", 0),), "dst"),
    "llvm.x86.movrshi": _Form(insn.I_MOVRS16rm, _MOVRS, (("src", 0),), "dst"),
    "llvm.x86.movrssi": _Form(insn.I_MOVRS32rm, _MOVRS, (("src", 0),), "dst"),
    "llvm.x86.movrsdi": _Form(insn.I_MOVRS64rm, _MOVRS, (("src", 0),), "dst"),
    "llvm.x86.aadd32": _Form(insn.I_AADD32mr, _RAOINT, (("src2", 1), ("src1", 0))),
    "llvm.x86.aadd64": _Form(insn.I_AADD64mr, _RAOINT, (("src2", 1), ("src1", 0))),
    "llvm.x86.aand32": _Form(insn.I_AAND32mr, _RAOINT, (("src2", 1), ("src1", 0))),
    "llvm.x86.aand64": _Form(insn.I_AAND64mr, _RAOINT, (("src2", 1), ("src1", 0))),
    "llvm.x86.aor32": _Form(insn.I_AOR32mr, _RAOINT, (("src2", 1), ("src1", 0))),
    "llvm.x86.aor64": _Form(insn.I_AOR64mr, _RAOINT, (("src2", 1), ("src1", 0))),
    "llvm.x86.axor32": _Form(insn.I_AXOR32mr, _RAOINT, (("src2", 1), ("src1", 0))),
    "llvm.x86.axor64": _Form(insn.I_AXOR64mr, _RAOINT, (("src2", 1), ("src1", 0))),
    "llvm.x86.cmpccxadd32": _Form(
        insn.I_CMPCCXADDmr32, _CMPCCXADD, _CMPCCXADD_OPERANDS, "dst"
    ),
    "llvm.x86.cmpccxadd64": _Form(
        insn.I_CMPCCXADDmr64, _CMPCCXADD, _CMPCCXADD_OPERANDS, "dst"
    ),
}


def is_system_intrinsic(name: str) -> bool:
    return name in _FORMS


def _immediates(
    name: str, form: _Form, arguments: list[Value]
) -> dict[str, int | CCODE]:
    """The fields of the instruction's properties that constant arguments
    give."""
    fields: dict[str, int | CCODE] = {}
    for operand, number in form.operands:
        spec = getattr(form.opcode, f"OP_{operand}")
        if not isinstance(spec, (ImmediateOperand, CCodeOperand)):
            continue
        assert number is not None
        value = g.int_constant(arguments[number])
        if value is None:
            raise ValueError(f"{name} needs a constant argument {number}")
        if isinstance(spec, CCodeOperand):
            if not 0 <= value < 16:
                raise ValueError(f"{name} has no condition {value}")
            fields[operand] = CCODE(value)
        else:
            fields[operand] = value
    return fields


def isel_system(ctx: X86ISel, call: Operation, name: str) -> tuple[Value, Value | None]:
    """The state after the call `name`, and its value."""
    form = _FORMS[name]
    opcode = form.opcode
    if form.feature is not None and form.feature not in ctx.policy.features:
        raise ValueError(
            f"{name} requires the {_FEATURE_NAMES[form.feature]} target feature"
        )
    block = isel_parent(ctx, call)
    arguments = list(g.call_arguments(call))
    fields = _immediates(name, form, arguments)
    if opcode is insn.I_INT and fields["trap"] == 3:
        # The breakpoint has an encoding of its own.
        opcode, fields = insn.I_INT3, {}
        operands: tuple[tuple[str, int | None], ...] = ()
    else:
        operands = form.operands
    properties = opcode.properties_type(**fields) if fields else None
    operation = new_mi_operation(opcode, block, properties)
    isel._isel_state_op(ctx, operation, opcode.OP_state, isel._state_input(ctx, call))
    for operand, number in operands:
        spec: MIOperandSpec = getattr(opcode, f"OP_{operand}")
        if isinstance(spec, AddressOperand):
            assert number is not None
            address = match_address(
                arguments[number], ctx.data_layout, protected=ctx.protected_addresses
            )
            isel._isel_address_op(ctx, operation, spec, address)
        elif isinstance(spec, ReadRegister):
            if number is None:
                add_reg_op(operation, spec, isel._isel_int_constant(ctx, 0, 32))
            elif opcode is insn.I_INVPCID64:
                # The type is an i32 in a register read whole.
                kind = isel._register_move(
                    ctx, block, insn.I_MOV32rr, arguments[number]
                )
                add_reg_op(operation, spec, kind)
            else:
                isel._isel_reg_op(ctx, operation, spec, arguments[number])
    state = add_state_res(operation, opcode.RES_state)
    results: dict[MIOperandSpec, Value] = {
        spec: add_reg_res(operation, spec)
        for spec in opcode.operands_results
        if isinstance(spec, WriteRegister)
    }
    isel_map_state(ctx, call, state)
    if form.result is None:
        return state, None
    if isinstance(form.result, CCODE):
        value = isel._setcc(ctx, block, results[opcode.RES_EFLAGS], form.result)
    else:
        value = results[getattr(opcode, f"RES_{form.result}")]
    isel_map_value(ctx, call, value)
    return state, value
