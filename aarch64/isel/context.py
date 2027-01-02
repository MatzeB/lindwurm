"""The selection context and what every part of AArch64 selection builds
with: instructions from their declared operand classes, constants, page
references, and the extensions a narrow carrier needs or already holds
(isel/carrier_extensions.py)."""

from __future__ import annotations

from dataclasses import dataclass, field

from graph.dominance import DominatorTree
from ir.ir import Block, Operation, OperationName, OpOperand, Value
from isel import matchers as g
from isel.call_signature import call_return_attributes
from isel.carrier_extensions import carrier_extensions
from isel.carry_chain import CARRY_OPERATIONS
from isel.dynamic_stack import StackAccess
from isel.extensions import Extension, ExtensionKind
from isel.generic_analysis.known_bits import known_bits
from isel.generic_ext_ops import (
    I_WideCompare,
)
from isel.generic_ops import (
    BuiltinCallProperties,
    I_And,
    I_AShr,
    I_BSwap,
    I_BuiltinCall,
    I_Call,
    I_ExtractElement,
    I_FCmp,
    I_FPToUI,
    I_ICmp,
    I_IConst,
    I_Load,
    I_LShr,
    I_SExt,
    I_Shl,
    I_Trunc,
    LLVMSourceProperties,
    LoadProperties,
)
from isel.isel import (
    ISelContext,
    isel_set_or_enqueue,
)
from isel.legalize import known_extended
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import AtomicOrdering
from llvm_ir.linkage import Linkage
from llvm_ir.types import IntegerType
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperationName,
    ReadRegister,
    RegisterClassOperand,
    RegisterClassResult,
    WriteRegister,
    add_mi_operand,
    new_mi_operation,
)
from mir.mistack import StackObject
from mir.registers import RegisterClass
from mir.symbol import SymbolName
from passes.refusal import RefusedInputError

from ..constants import materialize
from ..gen import registers as r
from ..gen.instructions import (
    I_ADRP,
    I_ADDSWri,
    I_ADDSXri,
    I_ANDWri,
    I_ANDXri,
    I_ASRVWr,
    I_ASRVXr,
    I_EONXrs,
    I_EORXrs,
    I_LSLVWr,
    I_LSLVXr,
    I_LSRVWr,
    I_LSRVXr,
    I_ORRXrs,
    I_SBFMWri,
    I_SBFMXri,
    I_SUBSWri,
    I_SUBSXri,
    I_UBFMWri,
    I_UBFMXri,
)
from ..moves import MOVi32imm, MOVi64imm
from ..operands import LogicalImmediateOperand, PageReference, encode_logical
from ..policy import AArch64Policy
from .matchers import (
    _bits,
    _compare_chain,
    _overflow_bit,
    _width,
    _writes_w,
)


@dataclass(slots=True)
class Context(ISelContext):
    block: Block = field(init=False, repr=False)
    asm_gotos: list[Operation] = field(default_factory=list, repr=False)
    stack_accesses: dict[Operation, list[StackAccess]] = field(
        default_factory=dict, repr=False
    )
    zero: Value = field(init=False, repr=False)
    link: StackObject | None = field(default=None, repr=False)
    saved_lr: Value | None = field(default=None, repr=False)
    after_saves: Value | None = field(default=None, repr=False)
    # The call each returning source block jumps to (tail_calls.py).
    tail_calls: dict[Block, Operation] = field(default_factory=dict, repr=False)
    # Narrow call results trusted as extended to 32 bits, with the upper
    # half of X unknown (`_call_extension()`, calls.clean_call_results()).
    trusted_results: list[Value] = field(default_factory=list, repr=False)
    # The Linux va_list tops, each paired with its negative initial offset.
    varargs: tuple[tuple[Value | None, int], ...] = field(default=(), repr=False)
    # The slot of each alloca, made once for its address and its markers.
    alloca_slots: dict[Operation, StackObject] = field(default_factory=dict, repr=False)
    # The ADDS or SUBS of each overflow bit, made once for the bit and the
    # `add` or `sub` that computes its result, whichever comes first.
    overflow_results: dict[Operation, Value] = field(default_factory=dict, repr=False)
    # Carry chains (isel/carry_chain.py): the standing states of the source,
    # made at the first link, local depths, and each link's result and NZCV.
    standing: dict[Operation, Value | None] | None = field(default=None, repr=False)
    carry_depths: dict[Operation, int] = field(default_factory=dict, repr=False)
    carry_links: dict[Operation, tuple[Value, Value]] = field(
        default_factory=dict, repr=False
    )
    wide_flags: dict[Operation, Value] = field(default_factory=dict, repr=False)
    source_states: set[Value] | None = field(default=None, repr=False)
    # The byte indices of the TBL and TBX masks loaded so far, with their
    # register size: a mask used again costs no load (lanes.py).
    table_masks: set[tuple[int, int]] = field(default_factory=set, repr=False)
    # What narrow carriers of the source hold above their source bits
    # (isel/carrier_extensions.py), solved at the first question.
    carriers: dict[Value, Extension] | None = field(default=None, repr=False)
    # The source CFG's dominators, for global addresses (pages.py).
    source_dominators: DominatorTree[Block] | None = field(default=None, repr=False)


def _produced(op: Operation) -> Extension | None:
    """What the selected instruction of `op` leaves above the source bits of
    its narrow result (isel/carrier_extensions.py)."""
    if op.name is I_Load:
        return _load_extension(op)
    value = op.results[0]
    # REV16 swaps bytes within each halfword. The upper half stays zero
    # after LDRH, but can still be dirty for an incoming i16 argument.
    if op.name is I_BSwap or (
        op.name is I_BuiltinCall
        and op.props(BuiltinCallProperties).callee_name == "llvm.bswap.i16"
    ):
        source = op.operands[0].value if op.name is I_BSwap else g.call_arguments(op)[0]
        if _bits(value) == 16 and g.matches(source, I_Load):
            return _load_extension(g.operation(source))
    if op.name is I_Call:
        return _call_extension(op, value)
    if op.name is I_IConst and _bits(value) < 32:
        # `_constant` masks a constant narrower than a word to its source
        # bits, where `value_extension()` assumes the signed value.
        bits = g.integer_bits(value)
        number = g.int_constant(value)
        assert number is not None
        masked = number & ((1 << bits) - 1)
        kind = ExtensionKind.ZERO if masked >> (bits - 1) else ExtensionKind.BOTH
        return Extension(kind, bits, _width(value))
    if _selection_clears(value):
        return Extension(ExtensionKind.ZERO, g.integer_bits(value), _width(value))
    if op.name is I_Trunc and _zero_loaded(op.operands[0].value, g.integer_bits(value)):
        # The truncation keeps the register of an LDRB or LDRH that
        # cleared it above the source bits.
        return Extension(ExtensionKind.ZERO, g.integer_bits(value), _width(value))
    return None


def _call_extension(op: Operation, value: Value) -> Extension | None:
    """A narrow result its callee extends, as `zeroext` or `signext`
    declares, to 32 bits: LLVM trusts the attribute the same way
    (AssertZext, AssertSext). AAPCS64 leaves the upper half of X open, and
    selection may forward the result anywhere a W value goes:
    `clean_call_results()` clears it where a selected read needs it."""
    names = {a.name for a in call_return_attributes(op) if not a.is_string}
    if "zeroext" in names:
        kind = ExtensionKind.ZERO
    elif "signext" in names:
        kind = ExtensionKind.SIGN
    else:
        return None
    return Extension(kind, g.integer_bits(value), min(32, _width(value)))


def _zero_loaded(value: Value, bits: int) -> bool:
    """Whether `value` is a load that zero-extends at most `bits` from
    memory into its register, as `_transfer` selects it."""
    if not g.matches(value, I_Load):
        return False
    access = g.operation(value).props(LoadProperties)
    return (
        access.extension is ExtensionKind.ZERO
        and access.memory_bits is not None
        and access.memory_bits <= bits
    )


def _load_extension(op: Operation) -> Extension | None:
    """What a narrow load leaves above its source bits, as `_transfer`
    selects it: LDRB or LDRH clear the register, unless the load is ordered,
    rounded (i7 in a byte), declared signed, or its only reader is a sext
    that LDRSB or LDRSH takes in. An i1 occupies a zero or one byte."""
    access = op.props(LoadProperties)
    data = op.results[0]
    bits = g.integer_bits(data)
    if (
        bits not in (1, 8, 16)
        or (access.memory_bits or bits) != max(8, bits)
        or access.extension is ExtensionKind.SIGN
        or access.ordering
        not in (None, AtomicOrdering.UNORDERED, AtomicOrdering.MONOTONIC)
    ):
        return None
    if len(data.uses) == 1:
        (use,) = data.uses
        if isinstance(use, OpOperand) and use.owner.name is I_SExt:
            return None
    return Extension(ExtensionKind.ZERO, bits, _width(data))


def _carrier(ctx: Context, value: Value) -> Extension | None:
    """What the carrier of narrow `value` holds above its source bits."""
    if ctx.carriers is None:
        ctx.carriers = carrier_extensions(ctx.source, _produced)
    return ctx.carriers.get(value)


def _container(cls: RegisterClass) -> RegisterClass:
    # Allocate whole X registers. A W operand or definition names the low
    # half, and the instruction writing W clears the other half. S, D and
    # Q values keep their own classes.
    if cls is r.CLS_GPR32:
        return r.CLS_GPR64
    if cls is r.CLS_GPR32sp:
        return r.CLS_GPR64sp
    return cls


def _instruction(
    ctx: Context,
    name: MIOperationName,
    *inputs: Value | None,
    **fields: int | PageReference,
) -> Value:
    """Use the instruction's declared classes and tie. None denotes ZR.
    A source value queues its producer, a selected intermediate is ready."""
    op = new_mi_operation(name, ctx.block, name.properties_type(**fields))
    if name is I_ADRP:
        rd = name.RES_Xd
    elif hasattr(name, "RES_Vd"):
        rd = name.RES_Vd
    elif hasattr(name, "RES_dst"):
        rd = name.RES_dst
    else:
        rd = name.RES_Rd
    assert isinstance(rd, WriteRegister)
    _inputs(ctx, op, inputs, rd)
    return _result(op, rd)


def _inputs(
    ctx: Context,
    op: Operation,
    inputs: tuple[Value | None, ...],
    rd: WriteRegister | None = None,
) -> None:
    name = op.name
    assert isinstance(name, MIOperationName)
    for spec in name.operands_results:
        if not isinstance(spec, ReadRegister):
            continue
        cls = spec.constraint
        if cls is r.R_NZCV:
            flags = inputs[spec.operand_index]
            assert flags is not None
            add_mi_operand(op, FixedRegisterOperand(r.R_NZCV), flags)
            continue
        assert isinstance(cls, RegisterClass)
        value = inputs[spec.operand_index]
        if value is None:
            sub = r.AArch64SubReg.sub_32 if cls.size_bits == 32 else None
            add_mi_operand(op, FixedRegisterOperand(r.R_XZR, sub), ctx.zero)
            continue
        constraint = RegisterClassOperand(_container(cls))
        if _container(cls) is not cls:
            constraint.subregister_index = r.AArch64SubReg.sub_32
        if rd is not None and rd.tied_to == spec.operand_index:
            constraint.tied_to = rd.result_index
        if g.is_selected(value, ctx.function):
            add_mi_operand(op, constraint, value)
            continue
        isel_set_or_enqueue(ctx, add_mi_operand(op, constraint), value)


def _result(op: Operation, rd: WriteRegister) -> Value:
    assert isinstance(rd.constraint, RegisterClass)
    result = RegisterClassResult(
        _container(rd.constraint), rd.tied_to, early_clobber=rd.early_clobber
    )
    if _container(rd.constraint) is not rd.constraint:
        result.subregister_index = r.AArch64SubReg.sub_32
    return op.add_result(result)


def _reference(ctx: Context, source: Operation) -> PageReference:
    symbol = source.props(LLVMSourceProperties).value
    assert isinstance(symbol, GlobalValue)
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    # A missing weak definition resolves to zero, potentially outside
    # ADRP range even when the input marks the reference dso_local.
    if symbol.linkage is Linkage.EXTERNAL_WEAK:
        return PageReference(SymbolName(symbol.name), got=True)
    if isinstance(symbol, GlobalVariable) and symbol.code_model not in (None, "small"):
        raise RefusedInputError(
            f"@{symbol.name}: unsupported AArch64 code model {symbol.code_model}"
        )
    local = symbol.dso_local
    # Mach-O binds strong data definitions in the image directly.
    # MIR captures retain their initializers, but function bodies need
    # not be present. Keep the GOT for nonlocal function addresses.
    if (
        policy.darwin
        and isinstance(symbol, GlobalVariable)
        and symbol.linkage is Linkage.EXTERNAL
        and symbol.initializer is not None
    ):
        local = True
    return PageReference(
        SymbolName(symbol.name),
        got=not local,
        private=symbol.linkage is Linkage.PRIVATE,
    )


def _move_width(number: int, width: int) -> int:
    return 32 if 0 <= number < 1 << 32 else width


def _materialize(ctx: Context, number: int, width: int) -> Value:
    move_width = _move_width(number, width) if number else max(width, 32)
    moves = materialize(number, move_width)
    if (
        not number
        or len(moves) > 1
        or isinstance(moves[0].opcode.OP_imm, LogicalImmediateOperand)
    ):
        # One pseudo, written out after allocation (moves.py): the zero and
        # a logical immediate read the zero register, which would keep the
        # allocator from rebuilding them.
        pseudo = MOVi32imm if move_width == 32 else MOVi64imm
        return _instruction(ctx, pseudo, imm=number & ((1 << move_width) - 1))
    prev = None
    for move in moves:
        name = move.opcode
        if name in (I_ORRXrs, I_EORXrs, I_EONXrs):
            prev = _instruction(ctx, name, prev, prev, shift=move.shift)
        elif isinstance(name.OP_imm, LogicalImmediateOperand):
            prev = _instruction(ctx, name, prev, imm=move.imm)
        else:
            prev = _instruction(ctx, name, prev, imm=move.imm, shift=move.shift)
    assert prev is not None
    return prev


_SHIFT: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    I_Shl: (I_LSLVWr, I_LSLVXr),
    I_LShr: (I_LSRVWr, I_LSRVXr),
    I_AShr: (I_ASRVWr, I_ASRVXr),
}


def _holds_extension(
    ctx: Context, source: Value, bits: int, width: int, signed: bool
) -> bool:
    """Whether the carrier of `source` already holds it extended from `bits`
    to `width` (isel/carrier_extensions.py)."""
    held = _carrier(ctx, source)
    kind = ExtensionKind.SIGN if signed else ExtensionKind.ZERO
    return held is not None and held.source_bits == bits and held.covers(kind, width)


def _extend(ctx: Context, source: Value, bits: int, width: int, signed: bool) -> Value:
    """`source` extended, for an operand of `_instruction`: the generic
    value itself where its carrier holds the extension already. A caller
    that takes the result as a selected value asks `_holds_extension()`."""
    if _holds_extension(ctx, source, bits, width, signed):
        return source
    if (field := _shifted_field(source, bits, width, signed)) is not None:
        value, start = field
        # SBFX fills its whole register with the sign: into X only for an X
        # extension, since a W result is taken to have bits 32 to 63 clear.
        x = (width if signed else _width(value)) == 64
        if signed:
            name = I_SBFMXri if x else I_SBFMWri
        else:
            name = I_UBFMXri if x else I_UBFMWri
        return _instruction(ctx, name, value, immr=start, imms=start + bits - 1)
    if signed:
        name = I_SBFMWri if width == 32 else I_SBFMXri
        return _instruction(ctx, name, source, immr=0, imms=bits - 1)
    imm = encode_logical((1 << bits) - 1, width)
    assert imm is not None
    return _instruction(ctx, I_ANDWri if width == 32 else I_ANDXri, source, imm=imm)


def _shifted_field(
    source: Value, bits: int, width: int, signed: bool
) -> tuple[Value, int] | None:
    """A truncation of a shift right by a constant, read by nothing else:
    its extension is one UBFX or SBFX of the field, as llc's. The field
    must lie inside the shifted value. UBFX in either size clears what lies
    above the field. SBFX takes the size of the extension: an X one fills
    bits 32 to 63, which a W result must leave clear, so a sign extension
    to W takes an X value's field only below bit 32 and a W field gives no
    sign extension to X."""
    if source.owner.name is not I_Trunc or len(source.uses) != 1:
        return None
    (shifted,) = g.data_inputs(g.operation(source))
    if shifted.owner.name not in (I_LShr, I_AShr) or len(shifted.uses) != 1:
        return None
    value, amount = g.data_inputs(g.operation(shifted))
    start = g.int_constant(amount)
    if start is None or start < 0 or start + bits > _bits(value):
        return None
    if signed and _width(value) != width and (width == 64 or start + bits > 32):
        return None
    return value, start


def _clears_high_bits(ctx: Context, value: Value) -> bool:
    """Whether selection clears all bits above the logical width."""
    held = _carrier(ctx, value)
    return (
        held is not None and held.covers(ExtensionKind.ZERO, _width(value))
    ) or _selection_clears(value)


def _selection_clears(value: Value) -> bool:
    """Whether the instruction selected for `value` itself clears the bits
    above its logical width."""
    if value.owner.name is I_Trunc and _bits(value) == 1:
        source = g.operation(value).operands[0].value
        # A narrower source can itself have dirty carrier bits.
        if _bits(source) >= 32:
            known = known_bits(source)
            return known is not None and known.maximum <= 1
    if value.owner.name is I_ExtractElement:
        return True  # UMOV zero-extends each integer lane.
    if value.owner.name is I_FPToUI and _bits(value) < _width(value):
        # FCVTZS: a result outside the unsigned range is poison.
        return True
    if value.owner.name is I_BuiltinCall and g.operation(value).props(
        BuiltinCallProperties
    ).callee_name.startswith("llvm.fptoui.sat."):
        # FCVTZU and a clamp to the unsigned maximum.
        return True
    if (
        value.owner.name is I_BuiltinCall
        and g.operation(value)
        .props(BuiltinCallProperties)
        .callee_name.startswith("llvm.vector.reduce.")
        and isinstance(g.value_type(value), IntegerType)
    ):
        # An integer reduction ends in UMOV of its lane (`reduction()`).
        return True
    if value.owner.name in (I_ICmp, I_FCmp, I_LShr):
        # A compare is CSET or a constant 0 or 1. A constant shift extracts
        # up to the logical high bit. A variable shift clears padding on its
        # input before shifting.
        return True
    if _compare_chain(value) is not None or _overflow_bit(value) is not None:
        return True
    if value.owner.name is I_WideCompare or (
        value.owner.name in CARRY_OPERATIONS and value.number == 1
    ):
        return True
    if value.owner.name is I_And:
        for operand in g.data_inputs(g.operation(value)):
            mask = g.int_constant(operand)
            if mask is not None and 0 <= mask < 1 << _bits(value):
                return True
    # A narrow value its type declares zero-extended to 32 bits, written to
    # W: the old value of a narrow LSE instruction (aarch64/isel/atomics.py).
    return (
        g.integer_bits(value) < 32
        and known_extended(value, ExtensionKind.ZERO, 32)
        and _writes_w(value)
    )


def _lsl(ctx: Context, value: Value, width: int, amount: int) -> Value:
    name = I_UBFMWri if width == 32 else I_UBFMXri
    return _instruction(ctx, name, value, immr=-amount % width, imms=width - 1 - amount)


def _flags(result: Value) -> Value:
    return g.operation(result).add_result(FixedRegisterResult(r.R_NZCV))


def _compare_imm(ctx: Context, lhs: Value, number: int, width: int) -> Value | None:
    magnitude = abs(number)
    shift = 12 if magnitude >= 4096 else 0
    if magnitude >= 4096 << shift or magnitude & ((1 << shift) - 1):
        return None
    # Adding the opposite gives the same NZCV for a nonzero encodable
    # magnitude. Zero needs SUBS for the carry flag.
    if number < 0:
        name = I_ADDSWri if width == 32 else I_ADDSXri
    else:
        name = I_SUBSWri if width == 32 else I_SUBSXri
    return _flags(_instruction(ctx, name, lhs, imm=magnitude >> shift, shift=shift))
