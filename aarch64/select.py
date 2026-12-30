"""Select integer functions from the return edge back to the entry arguments."""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field, replace
from functools import partial

from ir.ir import Block, Operation, OperationName, OpOperand, Value
from ir.mutate import invalidate_operation, replace_uses_with
from isel import generic_ops as ops
from isel import matchers as g
from isel.alloca_lifetime import reachable_states, scoped_lifetime
from isel.call_signature import call_argument_attributes
from isel.calling_convention import StackBlock
from isel.carrier_extensions import carrier_extensions
from isel.carry_chain import CARRY_OPERATIONS, chained_carry
from isel.discarded_intrinsics import is_discarded_intrinsic, is_lifetime_marker
from isel.extensions import Extension, ExtensionKind
from isel.generic_ext_ops import (
    I_AddCarry,
    I_BitTest,
    I_ExtractInteger,
    I_JoinIntegers,
    I_JumpTable,
    I_PtrAdd,
    I_SMulHigh,
    I_SubBorrow,
    I_UMulHigh,
    I_WideCompare,
)
from isel.generic_print import type_text
from isel.isel import (
    Forward,
    ISelContext,
    WorklistSSAValue,
    isel_begin_function,
    isel_block,
    isel_set_or_enqueue,
)
from isel.legalize import known_extended
from isel.mir_state import standing_states
from isel.phases import GenericPhase
from isel.simplify.predicates import swapped
from isel.wide_integers import MAX_WIDE_BITS
from llvm_ir.constants import BlockAddress
from llvm_ir.data_layout import LayoutError
from llvm_ir.function import Function
from llvm_ir.gep import signed_index
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import AtomicOrdering, Predicate
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, IntegerType
from mir.arbitrary import ARBITRARY, ARBITRARY_STATE, arbitrary_state
from mir.block_address import constant_block_address_symbol
from mir.definition_order import definition_order
from mir.jump_table import MIJumpTable, block_jump_table, set_block_jump_table
from mir.mifunction import (
    MIFunction,
    copy_successor_probabilities,
    get_stack_object_name,
)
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
from mir.mistack import StackObject, frame_setup
from mir.mistate import (
    STATE_JOIN,
    input_state,
    join_states,
    optional_input_state,
    state_result,
    type_state,
)
from mir.registers import RegisterClass, assigned_register
from mir.symbol import SymbolName
from passes.refusal import RefusedInputError

from . import memory
from .atomics import (
    DMB_ISH,
    DMB_ISHLD,
    RMW_FAMILIES,
    STLUR,
    acquires,
    atomic_bits,
    atomic_opcode,
    native_atomic_rmw,
    releases,
)
from .calls import BL, BLR, TRAP, UNREACHABLE, CallProperties
from .constants import materialize
from .gen import instructions as i
from .gen import registers as r
from .instruction_lists import LOADS, SIGNED_LOADS, STORES
from .jump_tables import JUMP_TABLE_DEST32, JUMP_TABLE_DEST64
from .leaf import (
    ARGUMENT_REGISTERS,
    CARRIERS,
    boundary,
    call_locations,
    call_part_arguments,
    check_leaf_types,
    leaf_convention,
    only_without_code,
)
from .matchers import left_shift
from .moves import MOVaddr, MOVi32imm, MOVi64imm
from .operands import LogicalImmediateOperand, PageReference, encode_logical
from .overflow import OVERFLOW_BIT
from .policy import AArch64Policy
from .stack import (
    LIFETIME_END,
    LIFETIME_MARKERS,
    LIFETIME_START,
    STACK_ADDRESS,
    STACK_LOAD,
    STACK_STORE,
    StackProperties,
    make_spill_slot,
)


@dataclass(slots=True)
class Context(ISelContext):
    block: Block = field(init=False, repr=False)
    zero: Value = field(init=False, repr=False)
    link: StackObject | None = field(default=None, repr=False)
    saved_link: Value | None = field(default=None, repr=False)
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
    # What narrow carriers of the source hold above their source bits
    # (isel/carrier_extensions.py), solved at the first question.
    carriers: dict[Value, Extension] | None = field(default=None, repr=False)


def _produced(op: Operation) -> Extension | None:
    """What the selected instruction of `op` leaves above the source bits of
    its narrow result (isel/carrier_extensions.py)."""
    if op.name is ops.I_Load:
        return _load_extension(op)
    value = op.results[0]
    if op.name is ops.I_IConst and _bits(value) < 32:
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
    return None


def _load_extension(op: Operation) -> Extension | None:
    """What a narrow load leaves above its source bits, as `_transfer`
    selects it: LDRB or LDRH clear the register, unless the load is ordered,
    rounded (i7 in a byte), declared signed, or its only reader is a sext
    that LDRSB or LDRSH takes in."""
    access = op.props(ops.LoadProperties)
    data = op.results[0]
    bits = g.integer_bits(data)
    if (
        bits not in (8, 16)
        or (access.memory_bits or bits) != bits
        or access.extension is ExtensionKind.SIGN
        or access.ordering
        not in (None, AtomicOrdering.UNORDERED, AtomicOrdering.MONOTONIC)
    ):
        return None
    if len(data.uses) == 1:
        (use,) = data.uses
        if isinstance(use, OpOperand) and use.owner.name is ops.I_SExt:
            return None
    return Extension(ExtensionKind.ZERO, bits, _width(data))


def _carrier(ctx: Context, value: Value) -> Extension | None:
    """What the carrier of narrow `value` holds above its source bits."""
    if ctx.carriers is None:
        ctx.carriers = carrier_extensions(ctx.source, _produced)
    return ctx.carriers.get(value)


def _bits(value: Value) -> int:
    return 64 if g.pointer_address_space(value) is not None else g.integer_bits(value)


def _width(value: Value) -> int:
    return 32 if _bits(value) <= 32 else 64


def _container(cls: RegisterClass) -> RegisterClass:
    # Allocate whole X registers. A W operand or definition names the low
    # half, and the instruction writing W clears the other half.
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
    rd = name.RES_Xd if name is i.I_ADRP else name.RES_Rd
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
        if cls.size_bits == 32:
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
    if rd.constraint.size_bits == 32:
        result.subregister_index = r.AArch64SubReg.sub_32
    return op.add_result(result)


def _reference(ctx: Context, source: Operation) -> PageReference:
    symbol = source.props(ops.LLVMSourceProperties).value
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


def _global(ctx: Context, source: Operation) -> Value:
    ref = _reference(ctx, source)
    if not ref.got:
        return _instruction(ctx, MOVaddr, label=ref)
    page = _instruction(ctx, i.I_ADRP, label=ref)
    # A GOT entry is invariant throughout the function.
    load = new_mi_operation(i.I_LDRXui, ctx.block, i.LDRXuiProperties(ref, align=8))
    _inputs(ctx, load, (page,))
    add_mi_operand(load, type_state, arbitrary_state(ctx.function))
    rt = i.I_LDRXui.RES_Rt
    assert isinstance(rt, WriteRegister)
    address = _result(load, rt)
    load.add_result(type_state)
    return address


def _block_address(ctx: Context, source: Operation) -> Value:
    """The label an `indirectbr` of this function lands on, as llc gives
    it on Linux (mir/block_address.py); Darwin takes the same pair."""
    constant = g.payload(source.results[0])
    assert isinstance(constant, BlockAddress)
    symbol = constant_block_address_symbol(constant)
    ref = PageReference(symbol, private=True)
    return _instruction(ctx, MOVaddr, label=ref)


def _is_block_address(op: Operation) -> bool:
    return op.name is ops.I_Constant and isinstance(
        g.payload(op.results[0]), BlockAddress
    )


def _direct_page(ctx: Context, pointer: Value, size: int) -> PageReference | None:
    if len(pointer.uses) != 1:
        return None
    offset = 0
    if g.matches(pointer, I_PtrAdd):
        pointer, index = g.data_inputs(g.operation(pointer))
        constant = g.int_constant(index)
        if constant is None or not 0 < constant < 1 << 20 or constant % size:
            return None
        offset = constant
    if not g.matches(pointer, ops.I_Global) or len(pointer.uses) != 1:
        return None
    source = g.operation(pointer)
    ref = _reference(ctx, source)
    symbol = source.props(ops.LLVMSourceProperties).value
    if ref.got or not isinstance(symbol, GlobalVariable):
        return None
    # Like performGlobalAddressCombine, stay within the object's allocation
    # (one past is allowed) and the portable twenty-bit relocation limit.
    if offset:
        try:
            if offset > ctx.source.data_layout.alloc_size(symbol.value_type):
                return None
        except LayoutError:
            return None
        ref = replace(ref, addend=offset)
    # Both symbol and addend must be aligned to the access size.
    alignment = symbol.alignment or ctx.source.data_layout.abi_alignment(
        symbol.value_type
    )
    return ref if alignment >= size else None


def _constant(ctx: Context, op: Operation) -> Value:
    value = op.results[0]
    number = g.int_constant(value)
    assert number is not None
    if _bits(value) < 32:
        number &= (1 << g.integer_bits(value)) - 1
    return _materialize(ctx, number, _width(value))


def _move_width(number: int, width: int) -> int:
    return 32 if 0 <= number < 1 << 32 else width


def _materialize(ctx: Context, number: int, width: int) -> Value:
    if not number:
        return _instruction(
            ctx, i.I_ORRWrs if width == 32 else i.I_ORRXrs, None, None, shift=0
        )
    move_width = _move_width(number, width)
    moves = materialize(number, move_width)
    if len(moves) > 1:
        # One pseudo, written out after allocation (moves.py).
        pseudo = MOVi32imm if move_width == 32 else MOVi64imm
        return _instruction(ctx, pseudo, imm=number & ((1 << move_width) - 1))
    prev = None
    for move in moves:
        name = move.opcode
        if name in (i.I_ORRXrs, i.I_EORXrs, i.I_EONXrs):
            prev = _instruction(ctx, name, prev, prev, shift=move.shift)
        elif isinstance(name.OP_imm, LogicalImmediateOperand):
            prev = _instruction(ctx, name, prev, imm=move.imm)
        else:
            prev = _instruction(ctx, name, prev, imm=move.imm, shift=move.shift)
    assert prev is not None
    return prev


_REG: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    ops.I_Add: (i.I_ADDWrs, i.I_ADDXrs),
    ops.I_Sub: (i.I_SUBWrs, i.I_SUBXrs),
    ops.I_And: (i.I_ANDWrs, i.I_ANDXrs),
    ops.I_Or: (i.I_ORRWrs, i.I_ORRXrs),
    ops.I_Xor: (i.I_EORWrs, i.I_EORXrs),
}
_IMM: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    ops.I_Add: (i.I_ADDWri, i.I_ADDXri),
    ops.I_Sub: (i.I_SUBWri, i.I_SUBXri),
    ops.I_And: (i.I_ANDWri, i.I_ANDXri),
    ops.I_Or: (i.I_ORRWri, i.I_ORRXri),
    ops.I_Xor: (i.I_EORWri, i.I_EORXri),
}
_SHIFT: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    ops.I_Shl: (i.I_LSLVWr, i.I_LSLVXr),
    ops.I_LShr: (i.I_LSRVWr, i.I_LSRVXr),
    ops.I_AShr: (i.I_ASRVWr, i.I_ASRVXr),
}
_SHIFT_CODE: dict[OperationName, int] = {ops.I_LShr: 64, ops.I_AShr: 128}


def native_funnel(op: Operation) -> tuple[Value, Value, int | Value] | None:
    """Keep register counts unchanged, normalize constants for EXTR as
    a right shift of the concatenation high:low modulo the word width.
    Leave zero to generic expansion: fshl by zero returns high, not low.
    """
    props = g.call_properties(op)
    typ = props.function_type.return_type
    if not isinstance(typ, IntegerType) or typ.bits not in (32, 64) or props.bundles:
        return None
    name = op.props(ops.BuiltinCallProperties).callee_name
    left = name == f"llvm.fshl.i{typ.bits}"
    if not left and name != f"llvm.fshr.i{typ.bits}":
        return None
    args = g.call_arguments(op)
    if len(args) != 3 or any(g.value_type(v) != typ for v in args):
        return None
    high, low, amount = args
    n = g.int_constant(amount)
    if n is None:
        return high, low, amount
    if n % typ.bits == 0:
        return None
    return high, low, (-n if left else n) % typ.bits


_INVERTED: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    ops.I_And: (i.I_BICWrs, i.I_BICXrs),
    ops.I_Or: (i.I_ORNWrs, i.I_ORNXrs),
    ops.I_Xor: (i.I_EONWrs, i.I_EONXrs),
}


def _rotated(ctx: Context, kind: OperationName, lhs: Value, rhs: Value) -> Value | None:
    """Logical operands alone can encode ROR, optionally inverted."""
    forms = _REG
    if g.matches(rhs, ops.I_Xor) and len(rhs.uses) == 1:
        a, b = g.data_inputs(g.operation(rhs))
        if g.int_constant(a) == -1:
            a, b = b, a
        if g.int_constant(b) == -1:
            rhs = a
            forms = _INVERTED
    if not g.matches(rhs, ops.I_BuiltinCall) or len(rhs.uses) != 1:
        return None
    funnel = native_funnel(g.operation(rhs))
    if funnel is None or funnel[0] is not funnel[1]:
        return None
    source, _, n = funnel
    if not isinstance(n, int):
        return None
    name = forms[kind][int(_width(rhs) == 64)]
    return _instruction(ctx, name, lhs, source, shift=192 + n)


def _shifted(value: Value) -> tuple[Value, int] | None:
    name = value.owner.name
    if len(value.uses) != 1:
        return None
    if shifted := left_shift(value):
        return shifted
    if name not in _SHIFT_CODE or g.integer_bits(value) != _width(value):
        return None
    source, amount = g.data_inputs(g.operation(value))
    n = g.int_constant(amount)
    if n is None or not 0 <= n < _width(value):
        return None
    return source, _SHIFT_CODE[name] + n


def _arithmetic(
    ctx: Context, kind: OperationName, lhs: Value, rhs: Value, number: int
) -> Value | None:
    width = _width(lhs)
    x = int(width == 64)
    magnitude = abs(number)
    add = (kind is ops.I_Add) == (number >= 0)
    name = _IMM[ops.I_Add if add else ops.I_Sub][x]
    if magnitude < 4096:
        return _instruction(ctx, name, lhs, imm=magnitude, shift=0)
    if magnitude < 1 << 24 and not magnitude & 4095:
        return _instruction(ctx, name, lhs, imm=magnitude >> 12, shift=12)
    if len(rhs.uses) != 1:
        return None
    # LLVM's splitAddSubImm: check the positive magnitude at the
    # instruction width, before considering the W form of a constant.
    if magnitude < 1 << 24 and len(materialize(magnitude, width)) > 1:
        high = _instruction(ctx, name, lhs, imm=magnitude >> 12, shift=12)
        return _instruction(ctx, name, high, imm=magnitude & 4095, shift=0)
    # LLVM canonicalizes subtraction to addition. Keep the cheaper
    # materialization if negating changes its length.
    cost = len(materialize(number, _move_width(number, width)))
    inverse = len(materialize(-number, _move_width(-number, width)))
    if inverse < cost or (inverse == cost and kind is ops.I_Sub):
        other = ops.I_Add if kind is ops.I_Sub else ops.I_Sub
        return _instruction(
            ctx, _REG[other][x], lhs, _materialize(ctx, -number, width), shift=0
        )
    return None


def _logical(
    ctx: Context, kind: OperationName, lhs: Value, rhs: Value, number: int
) -> Value | None:
    width = _width(lhs)
    x = int(width == 64)
    if kind is ops.I_Xor and number == -1:
        return _instruction(ctx, i.I_ORNXrs if x else i.I_ORNWrs, None, lhs, shift=0)
    name = _IMM[kind][x]
    mask = (1 << width) - 1
    bits = number & mask
    if kind is ops.I_And and len(lhs.uses) == 1 and (pair := left_shift(lhs)):
        source, left = pair
        # UBFIZ wraps the low field up by left. The bits below it were
        # already zero, so the mask there does not matter.
        field = (number & ((1 << _bits(lhs)) - 1)) >> left
        if field and not field & (field + 1):
            name = i.I_UBFMWri if width == 32 else i.I_UBFMXri
            return _instruction(
                ctx, name, source, immr=(-left) % width, imms=field.bit_length() - 1
            )
    if (
        kind is ops.I_And
        and bits
        and not bits & (bits + 1)
        and lhs.owner.name in (ops.I_LShr, ops.I_AShr)
        and len(lhs.uses) == 1
    ):
        source, amount = g.data_inputs(g.operation(lhs))
        start = g.int_constant(amount)
        # Do not include sign fill in an unsigned field.
        if start is not None and 0 <= start <= _bits(lhs) - bits.bit_length():
            name = i.I_UBFMWri if width == 32 else i.I_UBFMXri
            return _instruction(
                ctx, name, source, immr=start, imms=start + bits.bit_length() - 1
            )
    if (imm := encode_logical(bits, width)) is not None:
        return _instruction(ctx, name, lhs, imm=imm)
    if len(rhs.uses) != 1 or len(materialize(bits, width)) == 1:
        return None
    # LLVM splitBitmaskImm and splitDisjointBitmaskImm. AND first
    # keeps the entire span, then clears its holes. OR and XOR first
    # take the lowest run of ones, then the remaining disjoint bits.
    low = bits & -bits
    if kind is ops.I_And:
        first = (1 << bits.bit_length()) - low
        second = bits | (mask ^ first)
    else:
        first = bits & ~(bits + low)
        second = bits ^ first
    a = encode_logical(first, width)
    b = encode_logical(second, width)
    if a is None or b is None:
        return None
    tmp = _instruction(ctx, name, lhs, imm=a)
    return _instruction(ctx, name, tmp, imm=b)


def _extension(bits: int, signed: bool) -> int:
    # LLVM encodes UXTB, UXTH, UXTW in bits 4:3 and sign in bit 5.
    return {8: 0, 16: 8, 32: 16}[bits] | (32 if signed else 0)


def _extended(value: Value) -> tuple[Value, int] | None:
    if len(value.uses) != 1:
        return None
    shift = 0
    if scaled := left_shift(value):
        value, shift = scaled
        if shift > 4 or len(value.uses) != 1:
            return None
    name = value.owner.name
    if name in (ops.I_ZExt, ops.I_SExt):
        (source,) = g.data_inputs(g.operation(value))
        bits = _bits(source)
        # A load can supply its own extension. A W result already
        # clears the high half of its X register.
        if g.matches(source, ops.I_Load) and len(source.uses) == 1:
            return None
        if name is ops.I_ZExt and bits == 32 and _writes_w(source):
            return None
    elif name is ops.I_And:
        source, mask = g.data_inputs(g.operation(value))
        if g.int_constant(source) is not None:
            source, mask = mask, source
        n = g.int_constant(mask)
        if n is None or n <= 0 or n & (n + 1):
            return None
        bits = n.bit_length()
    else:
        return None
    if bits not in (8, 16, 32) or bits >= _bits(value):
        return None
    return source, _extension(bits, name is ops.I_SExt) | shift


def _accumulate(
    ctx: Context, accumulator: Value, product: Value, subtract: bool
) -> Value | None:
    if not g.matches(product, ops.I_Mul) or len(product.uses) != 1:
        return None
    lhs, rhs = g.data_inputs(g.operation(product))
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    number = g.int_constant(rhs)
    if number is not None:
        # Preserve shifted operands. Like LLVM, reserve even non-power
        # factors for MADD/MSUB when the product can be accumulated.
        if number == 0 or number.bit_count() == 1:
            return None
        if number & 1:
            # Fold the shift into the add instead of shifting the minuend
            # of a subtraction. For 3 the product already takes one ADD.
            if (
                number > 3
                and (number + 1).bit_count() == 1
                and g.int_constant(accumulator) is None
            ):
                shift = number.bit_length()
                x = int(_width(product) == 64)
                sub, add = _REG[ops.I_Sub][x], _REG[ops.I_Add][x]
                if subtract:
                    neg = _instruction(ctx, sub, lhs, lhs, shift=shift)
                    return _instruction(ctx, add, accumulator, neg, shift=0)
                diff = _instruction(ctx, sub, accumulator, lhs, shift=0)
                return _instruction(ctx, add, diff, lhs, shift=shift)
            if (number - 1).bit_count() == 1 or (number + 1).bit_count() == 1:
                return None
            if _fast_product(number) is not None:
                return None
    if subtract:
        name = i.I_MSUBWrrr if _width(product) == 32 else i.I_MSUBXrrr
    else:
        name = i.I_MADDWrrr if _width(product) == 32 else i.I_MADDXrrr
    addend = None if g.int_constant(accumulator) == 0 else accumulator
    return _instruction(ctx, name, lhs, rhs, addend)


def _increment(ctx: Context, op: Operation, lhs: Value, rhs: Value) -> Value | None:
    # A true comparison adds one as a zero extension, or subtracts
    # minus one as a sign extension. CSINC increments its false arm.
    extension = ops.I_SExt if op.name is ops.I_Sub else ops.I_ZExt
    if extension is ops.I_ZExt and not g.matches(rhs, extension):
        lhs, rhs = rhs, lhs
    if not g.matches(rhs, extension) or len(rhs.uses) != 1:
        return None
    (test,) = g.data_inputs(g.operation(rhs))
    condition = _local_condition(ctx, test, op.block)
    if condition is None:
        return None
    flags, cond = condition
    name = i.I_CSINCWr if _width(lhs) == 32 else i.I_CSINCXr
    return _instruction(ctx, name, lhs, lhs, flags, cond=cond ^ 1)


def _binary(ctx: Context, op: Operation) -> Value:
    if (pair := _conditional_compare(ctx, op.results[0], op.block)) is not None:
        flags, cond = pair
        return _instruction(ctx, i.I_CSINCWr, None, None, flags, cond=cond ^ 1)
    if op.name is I_PtrAdd and (ref := _direct_page(ctx, op.results[0], 1)):
        page = _instruction(ctx, i.I_ADRP, label=ref)
        return _instruction(ctx, i.I_ADDXri, page, imm=ref, shift=0)
    lhs, rhs = g.data_inputs(op)
    width = _width(lhs)
    x = int(width == 64)
    kind = ops.I_Add if op.name is I_PtrAdd else op.name
    if op.name in (ops.I_Add, ops.I_Sub) and (bit := _sibling_overflow_bit(op)):
        return _overflow_result(ctx, bit)
    if kind in (ops.I_Add, ops.I_Sub):
        combined = _accumulate(ctx, lhs, rhs, kind is ops.I_Sub)
        if combined is None and kind is ops.I_Add:
            combined = _accumulate(ctx, rhs, lhs, False)
        if combined is not None:
            return combined
        if increment := _increment(ctx, op, lhs, rhs):
            return increment
    if kind is not ops.I_Sub and g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    if (number := g.int_constant(rhs)) is not None:
        immediate = _arithmetic if kind in (ops.I_Add, ops.I_Sub) else _logical
        if (result := immediate(ctx, kind, lhs, rhs, number)) is not None:
            return result
    elif kind in (ops.I_Add, ops.I_Sub) and g.int_constant(lhs) is None:
        extended = _extended(rhs)
        if extended is None and kind is ops.I_Add:
            extended = _extended(lhs)
            if extended is not None:
                lhs = rhs
        if extended is not None:
            source, extend = extended
            forms = (
                (i.I_ADDWrx, i.I_ADDXrx)
                if kind is ops.I_Add
                else (i.I_SUBWrx, i.I_SUBXrx)
            )
            return _instruction(ctx, forms[x], lhs, source, extend=extend)
    if kind in _INVERTED:
        rotated = _rotated(ctx, kind, lhs, rhs) or _rotated(ctx, kind, rhs, lhs)
        if rotated is not None:
            return rotated
    name = _REG[kind][x]
    shift = 0
    if folded := _shifted(rhs):
        rhs, shift = folded
    elif kind is not ops.I_Sub and (folded := _shifted(lhs)):
        lhs = rhs
        rhs, shift = folded
    return _instruction(
        ctx,
        name,
        None if kind is ops.I_Sub and g.int_constant(lhs) == 0 else lhs,
        rhs,
        shift=shift,
    )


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
    if signed:
        name = i.I_SBFMWri if width == 32 else i.I_SBFMXri
        return _instruction(ctx, name, source, immr=0, imms=bits - 1)
    imm = encode_logical((1 << bits) - 1, width)
    assert imm is not None
    return _instruction(ctx, i.I_ANDWri if width == 32 else i.I_ANDXri, source, imm=imm)


def _writes_w(source: Value) -> bool:
    """Whether the i32 definition writes W and thus clears the high half."""
    return isinstance(source.owner, Operation) and source.owner.name not in (
        ops.I_Trunc,
        ops.I_PtrToInt,
        ops.I_Freeze,
        ops.I_Call,
    )


def _clears_high_bits(ctx: Context, value: Value) -> bool:
    """Whether selection clears all bits above the logical width."""
    held = _carrier(ctx, value)
    return (
        held is not None and held.covers(ExtensionKind.ZERO, _width(value))
    ) or _selection_clears(value)


def _selection_clears(value: Value) -> bool:
    """Whether the instruction selected for `value` itself clears the bits
    above its logical width."""
    if value.owner.name in (ops.I_ICmp, ops.I_LShr):
        # A constant shift extracts up to the logical high bit. A variable
        # shift clears padding on its input before shifting.
        return True
    if _compare_chain(value) is not None or _overflow_bit(value) is not None:
        return True
    if value.owner.name is I_WideCompare or (
        value.owner.name in CARRY_OPERATIONS and value.number == 1
    ):
        return True
    if value.owner.name is ops.I_And:
        for operand in g.data_inputs(g.operation(value)):
            mask = g.int_constant(operand)
            if mask is not None and 0 <= mask < 1 << _bits(value):
                return True
    # A narrow value its type declares zero-extended to 32 bits, written to
    # W: the old value of a narrow LSE instruction (aarch64/atomics.py).
    return (
        g.integer_bits(value) < 32
        and known_extended(value, ExtensionKind.ZERO, 32)
        and _writes_w(value)
    )


def _cast(ctx: Context, op: Operation) -> Value | Forward:
    (source,) = g.data_inputs(op)
    dest = op.results[0]
    if op.name is ops.I_ZExt and _clears_high_bits(ctx, source):
        return Forward(source)
    if op.name in (ops.I_Trunc, ops.I_PtrToInt):
        return Forward(source)
    if op.name is ops.I_IntToPtr and _bits(source) == 64:
        return Forward(source)
    # Truncation does not write W. Incoming arguments and call results have
    # unspecified high bits. Every other i32 definition writes W.
    if op.name in (ops.I_ZExt, ops.I_IntToPtr) and g.integer_bits(source) == 32:
        if _writes_w(source):
            return Forward(source)
        return _instruction(ctx, i.I_ORRWrs, None, source, shift=0)
    bits = g.integer_bits(source)
    signed = op.name is ops.I_SExt
    if _holds_extension(ctx, source, bits, _width(dest), signed):
        return Forward(source)
    return _extend(ctx, source, bits, _width(dest), signed)


def _lsl(ctx: Context, value: Value, width: int, amount: int) -> Value:
    name = i.I_UBFMWri if width == 32 else i.I_UBFMXri
    return _instruction(ctx, name, value, immr=-amount % width, imms=width - 1 - amount)


def _shift_count(count: Value, width: int) -> Value:
    """Register shifts and rotates only read the low five or six bits."""
    if g.matches(count, ops.I_And):
        source, mask = g.data_inputs(g.operation(count))
        if g.int_constant(source) is not None:
            mask, source = source, mask
        n = g.int_constant(mask)
        if n is not None and n & (width - 1) == width - 1:
            return source
    return count


def _bit_test(ctx: Context, op: Operation) -> Value:
    """Put the indexed bit in bit zero of the i1 carrier for TBZ or TBNZ."""
    mask, index = g.data_inputs(op)
    width = _width(mask)
    shift = _SHIFT[ops.I_LShr][int(width == 64)]
    return _instruction(ctx, shift, mask, _shift_count(index, width))


def _shift(ctx: Context, op: Operation) -> Value:
    lhs, rhs = g.data_inputs(op)
    width = _width(lhs)
    bits = g.integer_bits(lhs)
    signed = op.name is ops.I_AShr
    n = g.int_constant(rhs)
    if n is None:
        # W shifts read five bits. Above a narrower logical amount the
        # register can hold anything, even for a defined LLVM shift.
        if bits < 5:
            rhs = _extend(ctx, rhs, bits, width, False)
        else:
            rhs = _shift_count(rhs, width)
        if bits < width and op.name is not ops.I_Shl:
            lhs = _extend(ctx, lhs, bits, width, signed)
        return _instruction(ctx, _SHIFT[op.name][int(width == 64)], lhs, rhs)
    n %= width
    if signed:
        name = i.I_SBFMWri if width == 32 else i.I_SBFMXri
    else:
        name = i.I_UBFMWri if width == 32 else i.I_UBFMXri
    if op.name is ops.I_Shl:
        return _lsl(ctx, lhs, width, n)
    if len(lhs.uses) == 1 and n < bits and (pair := left_shift(lhs)):
        source, left = pair
        # A wrapped rotation inserts the field above zero low bits.
        return _instruction(
            ctx, name, source, immr=(n - left) % width, imms=bits - 1 - left
        )
    return _instruction(ctx, name, lhs, immr=n, imms=bits - 1)


_UNARY = ("bitreverse", "bswap", "ctlz", "cttz", "abs")


def _variable_funnel(
    ctx: Context, high: Value, low: Value, count: Value, left: bool
) -> Value:
    """Register shifts use count modulo width. The other half needs
    width - count, including a full-width shift for zero. Shift once by
    one, then by ~count, whose low bits give width - 1 - count.
    """
    width = _width(high)
    count = _shift_count(count, width)
    x = int(width == 64)
    if high is low:
        if left:
            count = _instruction(ctx, _REG[ops.I_Sub][x], None, count, shift=0)
        return _instruction(ctx, i.I_RORVXr if x else i.I_RORVWr, high, count)
    inverse = _instruction(ctx, i.I_ORNWrs, None, count, shift=0)
    if left:
        low = _instruction(
            ctx, i.I_UBFMXri if x else i.I_UBFMWri, low, immr=1, imms=width - 1
        )
    else:
        high = _lsl(ctx, high, width, 1)
    upper = _instruction(ctx, _SHIFT[ops.I_Shl][x], high, count if left else inverse)
    lower = _instruction(ctx, _SHIFT[ops.I_LShr][x], low, inverse if left else count)
    return _instruction(ctx, _REG[ops.I_Or][x], upper, lower, shift=0)


def _overflow_bit(value: Value) -> Operation | None:
    """The `OVERFLOW_BIT` builtin that defines `value` (aarch64/overflow.py)."""
    if not g.matches(value, ops.I_BuiltinCall):
        return None
    op = g.operation(value)
    name = op.props(ops.BuiltinCallProperties).callee_name
    return op if name.startswith(OVERFLOW_BIT) else None


# Signed overflow sets V; an unsigned sum carries, a difference borrows.
_OVERFLOW_ARITHMETIC = {
    "sadd": (i.I_ADDSWrs, i.I_ADDSXrs, 6),
    "uadd": (i.I_ADDSWrs, i.I_ADDSXrs, 2),
    "ssub": (i.I_SUBSWrs, i.I_SUBSXrs, 6),
    "usub": (i.I_SUBSWrs, i.I_SUBSXrs, 3),
}
# ASR #63 in a shifted-register operand: type 2 in bits 7:6.
_SIGN_SHIFT = 128 + 63


def _sibling_overflow_bit(op: Operation) -> Operation | None:
    """The overflow bit (aarch64/overflow.py) of `add` or `sub` `op`: of the
    same operands in its block, which its ADDS or SUBS also computes."""
    lhs, rhs = g.data_inputs(op)
    kinds = ("sadd", "uadd") if op.name is ops.I_Add else ("ssub", "usub")
    for use in lhs.uses:
        if not isinstance(use, OpOperand):
            continue
        bit = use.owner
        if (
            bit.block is op.block
            and (call := _overflow_bit(bit.results[0])) is not None
            and call.props(ops.BuiltinCallProperties).callee_name.removeprefix(
                OVERFLOW_BIT
            )
            in kinds
        ):
            inputs = tuple(g.call_arguments(bit))
            if inputs == (lhs, rhs) or (op.name is ops.I_Add and inputs == (rhs, lhs)):
                return bit
    return None


def _overflow_result(ctx: Context, bit: Operation) -> Value:
    """The ADDS or SUBS of the overflow bit `bit`, made once."""
    if (result := ctx.overflow_results.get(bit)) is None:
        kind = bit.props(ops.BuiltinCallProperties).callee_name.removeprefix(
            OVERFLOW_BIT
        )
        lhs, rhs = g.call_arguments(bit)
        w, x, _cond = _OVERFLOW_ARITHMETIC[kind]
        name = w if _width(lhs) == 32 else x
        result = _instruction(ctx, name, lhs, rhs, shift=0)
        ctx.overflow_results[bit] = result
    return result


def _overflow_flags(ctx: Context, op: Operation) -> tuple[Value, int]:
    """NZCV and the condition that say an `OVERFLOW_BIT` is set, as llc:
    ADDS or SUBS; the high half of a 64-bit product against zero or the
    low half's sign; a 32-bit product, from UMULL or SMULL, against its
    zero- or sign-extended low half."""
    kind = op.props(ops.BuiltinCallProperties).callee_name.removeprefix(OVERFLOW_BIT)
    lhs, rhs = g.call_arguments(op)
    word = _width(lhs) == 32
    if kind in _OVERFLOW_ARITHMETIC:
        return _flags(_overflow_result(ctx, op)), _OVERFLOW_ARITHMETIC[kind][2]
    signed = kind == "smul"
    if word:
        long = i.I_SMADDLrrr if signed else i.I_UMADDLrrr
        product = _instruction(ctx, long, lhs, rhs, None)
        if signed:
            extend = _extension(32, True)
            compare = _instruction(ctx, i.I_SUBSXrx, product, product, extend=extend)
        else:
            high = encode_logical(0xFFFF_FFFF_0000_0000, 64)
            assert high is not None
            compare = _instruction(ctx, i.I_ANDSXri, product, imm=high)
        return _flags(compare), _CONDITIONS[Predicate.NE]
    if not signed:
        high = _instruction(ctx, i.I_UMULHrr, lhs, rhs)
        flags = _compare_imm(ctx, high, 0, 64)
        assert flags is not None
        return flags, _CONDITIONS[Predicate.NE]
    high = _instruction(ctx, i.I_SMULHrr, lhs, rhs)
    low = _instruction(ctx, i.I_MADDXrrr, lhs, rhs, None)
    compare = _instruction(ctx, i.I_SUBSXrs, high, low, shift=_SIGN_SHIFT)
    return _flags(compare), _CONDITIONS[Predicate.NE]


def _builtin(ctx: Context, op: Operation) -> Value:
    if _overflow_bit(op.results[0]) is not None:
        flags, cond = _overflow_flags(ctx, op)
        return _instruction(ctx, i.I_CSINCWr, None, None, flags, cond=cond ^ 1)
    if funnel := native_funnel(op):
        high, low, n = funnel
        if isinstance(n, Value):
            left = op.props(ops.BuiltinCallProperties).callee_name.startswith(
                "llvm.fshl."
            )
            return _variable_funnel(ctx, high, low, n, left)
        name = i.I_EXTRWrri if _width(high) == 32 else i.I_EXTRXrri
        return _instruction(ctx, name, high, low, imm=n)
    kind = op.props(ops.BuiltinCallProperties).callee_name.split(".")[1]
    arg = g.call_arguments(op)[0]
    width = _width(arg)
    bits = _bits(arg)
    word = width == 32
    if kind == "abs":
        if bits < width:
            arg = _extend(ctx, arg, bits, width, True)
        flags = _compare_imm(ctx, arg, 0, width)
        assert flags is not None
        return _instruction(
            ctx,
            i.I_CSNEGWr if word else i.I_CSNEGXr,
            arg,
            arg,
            flags,
            cond=_CONDITIONS[Predicate.SGE],
        )
    if kind in ("ctlz", "cttz"):
        if bits < width:
            # A sentinel just past the field caps the count even for zero.
            if kind == "ctlz":
                shift = i.I_UBFMWri if word else i.I_UBFMXri
                arg = _instruction(ctx, shift, arg, immr=bits, imms=bits - 1)
            sentinel = bits if kind == "cttz" else width - bits - 1
            imm = encode_logical(1 << sentinel, width)
            assert imm is not None
            arg = _instruction(ctx, i.I_ORRWri if word else i.I_ORRXri, arg, imm=imm)
        if kind == "cttz":
            arg = _instruction(ctx, i.I_RBITWr if word else i.I_RBITXr, arg)
        return _instruction(ctx, i.I_CLZWr if word else i.I_CLZXr, arg)
    if kind == "bswap":
        if bits == 16:
            return _instruction(ctx, i.I_REV16Wr, arg)
        name = i.I_REVWr if word else i.I_REVXr
    else:
        name = i.I_RBITWr if word else i.I_RBITXr
    result = _instruction(ctx, name, arg)
    if bits == width:
        return result
    # Only the high bits came from the declared low bits of the source.
    shift = i.I_UBFMWri if width == 32 else i.I_UBFMXri
    return _instruction(ctx, shift, result, immr=width - bits, imms=width - 1)


def _fast_product(number: int) -> tuple[OperationName, int, int, bool] | None:
    """Two shifted ALU operations. V2 has ALULSLFast up to four places.

    The final flag says to use the intermediate as both inputs of the
    second operation. Otherwise the first input is the original value.
    """
    if number <= 1 or not number & 1:
        return None
    # (1 + 2^m) * (1 + 2^n).
    for m in range(1, 5):
        factor, rest = divmod(number, (1 << m) + 1)
        if rest == 0 and 3 <= factor <= 17 and (factor - 1).bit_count() == 1:
            return ops.I_Add, m, factor.bit_length() - 1, True
    # 1 + (1 + 2^m) * 2^n or 1 - (1 - 2^m) * 2^n.
    delta = number - 1
    n = (delta & -delta).bit_length() - 1
    if n <= 4:
        factor = delta >> n
        for kind, power in ((ops.I_Add, factor - 1), (ops.I_Sub, factor + 1)):
            if power <= 16 and power.bit_count() == 1:
                return kind, power.bit_length() - 1, n, False
    return None


def _constant_product(ctx: Context, value: Value, number: int) -> Value | None:
    """Decompose a scalar multiply as in AArch64 performMulCombine."""
    width = _width(value)
    add = _REG[ops.I_Add][int(width == 64)]
    sub = _REG[ops.I_Sub][int(width == 64)]
    if number == 0:
        return _materialize(ctx, 0, width)
    magnitude = abs(number)
    low = (magnitude & -magnitude).bit_length() - 1
    odd = magnitude >> low
    # (2^n + 1) << low. For negative factors prefer a difference
    # where possible, e.g. -3*x is x - (x << 2).
    if number > 0 and (odd - 1).bit_count() == 1:
        total = _instruction(ctx, add, value, value, shift=odd.bit_length() - 1)
        return _lsl(ctx, total, width, low) if low else total
    # (2^n - 1) << low. SUB can shift only the subtrahend.
    if (odd + 1).bit_count() == 1:
        high = odd.bit_length() + low
        if number > 0:
            return _instruction(
                ctx, sub, _lsl(ctx, value, width, high), value, shift=low
            )
        lhs = _lsl(ctx, value, width, low) if low else value
        return _instruction(ctx, sub, lhs, value, shift=high)
    if number < 0 and (magnitude - 1).bit_count() == 1:
        total = _instruction(ctx, add, value, value, shift=magnitude.bit_length() - 1)
        return _instruction(ctx, sub, None, total, shift=0)
    if plan := _fast_product(number):
        kind, m, n, reuse = plan
        name = _REG[kind][int(width == 64)]
        part = _instruction(ctx, name, value, value, shift=m)
        return _instruction(ctx, name, part if reuse else value, part, shift=n)
    return None


def _multiply(ctx: Context, op: Operation) -> Value:
    width = _width(op.results[0])
    if shifted := left_shift(op.results[0]):
        source, amount = shifted
        return _lsl(ctx, source, width, amount)
    lhs, rhs = g.data_inputs(op)
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    number = g.int_constant(rhs)
    if number is not None and number < 0 and number.bit_count() == 1:
        sub = i.I_SUBWrs if width == 32 else i.I_SUBXrs
        return _instruction(ctx, sub, None, lhs, shift=number.bit_length() - 1)
    if number is not None and (product := _constant_product(ctx, lhs, number)):
        return product
    if width == 64 and (long := _long_factors(lhs, rhs)):
        return _instruction(ctx, *long, None)
    return _instruction(
        ctx, i.I_MADDWrrr if _width(lhs) == 32 else i.I_MADDXrrr, lhs, rhs, None
    )


def _long_factors(
    lhs: Value, rhs: Value
) -> tuple[MIOperationName, Value, Value] | None:
    """SMULL or UMULL with the 32-bit sources of two factors extended the
    same way to 64 bits."""
    for extend, name in ((ops.I_SExt, i.I_SMADDLrrr), (ops.I_ZExt, i.I_UMADDLrrr)):
        if g.matches(lhs, extend) and g.matches(rhs, extend):
            (a,) = g.data_inputs(g.operation(lhs))
            (b,) = g.data_inputs(g.operation(rhs))
            if g.integer_bits(a) == 32 and g.integer_bits(b) == 32:
                return name, a, b
    return None


_DIVISION = (ops.I_SDiv, ops.I_UDiv, ops.I_SRem, ops.I_URem)


def _divide(ctx: Context, op: Operation) -> Value:
    # Division never traps here. The generic state chain prevents speculating
    # a division where zero or overflow traps on the target.
    lhs, rhs = g.data_inputs(op)
    width = _width(lhs)
    signed = op.name in (ops.I_SDiv, ops.I_SRem)
    if (bits := g.integer_bits(lhs)) < width:
        lhs = _extend(ctx, lhs, bits, width, signed)
        rhs = _extend(ctx, rhs, bits, width, signed)
    if signed:
        name = i.I_SDIVWr if width == 32 else i.I_SDIVXr
    else:
        name = i.I_UDIVWr if width == 32 else i.I_UDIVXr
    quotient = _instruction(ctx, name, lhs, rhs)
    if op.name in (ops.I_SRem, ops.I_URem):
        msub = i.I_MSUBWrrr if width == 32 else i.I_MSUBXrrr
        return _instruction(ctx, msub, quotient, rhs, lhs)
    return quotient


# ARM encodes a condition and its inverse in adjacent slots.
_CONDITIONS = {
    Predicate.EQ: 0,
    Predicate.NE: 1,
    Predicate.UGE: 2,
    Predicate.ULT: 3,
    Predicate.UGT: 8,
    Predicate.ULE: 9,
    Predicate.SGE: 10,
    Predicate.SLT: 11,
    Predicate.SGT: 12,
    Predicate.SLE: 13,
}


def _flags(result: Value) -> Value:
    return g.operation(result).add_result(FixedRegisterResult(r.R_NZCV))


# C is set for a carry out of a sum and clear for a borrow out of a
# difference: HS and LO.
_CARRY_SET = _CONDITIONS[Predicate.UGE]
_BORROW_SET = _CONDITIONS[Predicate.ULT]


def _carry_condition(link: Operation) -> int:
    """The condition under which `link` carries or borrows out."""
    return _BORROW_SET if link.name is I_SubBorrow else _CARRY_SET


def _chained(ctx: Context, carry: Value, link: Operation) -> Operation | None:
    if ctx.standing is None:
        ctx.standing = standing_states(ctx.source)
    return chained_carry(ctx.standing, ctx.carry_depths, carry, link)


def _carry_in(ctx: Context, link: Operation, carry: Value) -> Value | None:
    """The NZCV whose C holds the carry into `link`, set for a carry into a
    sum and clear for a borrow from a difference, or None for none. It
    comes from the link before where that is of the same kind; a borrow
    from an unsigned comparison is the C of its CMP; another carry is a
    value of 0 or 1, which a compare puts into C."""
    if g.int_constant(carry) == 0:
        return None
    subtract = link.name is I_SubBorrow
    producer = _chained(ctx, carry, link)
    if producer is not None and (producer.name is I_SubBorrow) == subtract:
        return _select_link(ctx, producer)[1]
    compare = g.defining_op(carry)
    if (
        subtract
        and compare is not None
        and compare.name is ops.I_ICmp
        and compare.props(ops.CompareProperties).pred is Predicate.ULT
        and compare.block is link.block
        and len(carry.uses) == 1
        and _width(compare.operands[0].value) == 64
    ):
        lhs, rhs = g.data_inputs(compare)
        return _flags(_instruction(ctx, i.I_SUBSXrs, lhs, rhs, shift=0))
    if not _clears_high_bits(ctx, carry):
        # N:immr:imms = 0 encodes the mask 1 at word width.
        carry = _instruction(ctx, i.I_ANDWri, carry, imm=0)
    if subtract:
        # 0 - b leaves C set exactly when b is zero.
        return _flags(_instruction(ctx, i.I_SUBSWrs, None, carry, shift=0))
    flags = _compare_imm(ctx, carry, 1, 32)
    assert flags is not None
    return flags


def _carry_increment(ctx: Context, link: Operation) -> Value | None:
    """`x + 0 + c` or `x - -1 - b`, whose carry out nothing reads, with the
    carry in from a link of the other kind: CINC on its condition, as a
    borrow counted in a sum, where C means the opposite."""
    lhs, rhs, carry = g.data_inputs(link)
    subtract = link.name is I_SubBorrow
    if link.results[1].uses or g.int_constant(rhs) != (-1 if subtract else 0):
        return None
    producer = _chained(ctx, carry, link)
    if producer is None or (producer.name is I_SubBorrow) == subtract:
        return None
    flags = _select_link(ctx, producer)[1]
    cond = _carry_condition(producer)
    # CSINC takes lhs + 1 where its condition fails: without the carry for
    # a sum, without the borrow for a difference.
    name = i.I_CSINCWr if _width(lhs) == 32 else i.I_CSINCXr
    return _instruction(ctx, name, lhs, lhs, flags, cond=cond if subtract else cond ^ 1)


def _select_link(ctx: Context, link: Operation) -> tuple[Value, Value]:
    """The sum or difference of a carry chain link and the NZCV with its
    carry out: ADDS or SUBS without a carry in, else ADCS or SBCS."""
    if (selected := ctx.carry_links.get(link)) is not None:
        return selected
    if (increment := _carry_increment(ctx, link)) is not None:
        # Nothing reads its carry out.
        selected = increment, increment
        ctx.carry_links[link] = selected
        return selected
    lhs, rhs, carry = g.data_inputs(link)
    subtract = link.name is I_SubBorrow
    word = _width(lhs) == 32
    flags = _carry_in(ctx, link, carry)
    left: Value | None = None if g.int_constant(lhs) == 0 else lhs
    right: Value | None = None if g.int_constant(rhs) == 0 else rhs
    if flags is None and not link.results[1].uses:
        # No carry in or out: MADD or MSUB takes a one-use product.
        combined = _accumulate(ctx, lhs, rhs, subtract)
        if combined is None and not subtract:
            combined = _accumulate(ctx, rhs, lhs, False)
        if combined is None:
            name = (i.I_SUBWrs, i.I_SUBXrs) if subtract else (i.I_ADDWrs, i.I_ADDXrs)
            left = None if g.int_constant(lhs) == 0 else lhs
            right = None if g.int_constant(rhs) == 0 else rhs
            if left is None and not subtract:
                left, right = right, left
            combined = _instruction(ctx, name[1 - word], left, right, shift=0)
        # Nothing reads the flags.
        selected = combined, combined
        ctx.carry_links[link] = selected
        return selected
    if flags is None:
        if subtract:
            name = i.I_SUBSWrs if word else i.I_SUBSXrs
        else:
            name = i.I_ADDSWrs if word else i.I_ADDSXrs
        if left is None and not subtract:
            left, right = right, left
        result = _instruction(ctx, name, left, right, shift=0)
    else:
        if subtract:
            name = i.I_SBCSWr if word else i.I_SBCSXr
        else:
            name = i.I_ADCSWr if word else i.I_ADCSXr
        result = _instruction(ctx, name, left, right, flags)
    selected = result, _flags(result)
    ctx.carry_links[link] = selected
    return selected


def _carry_value(ctx: Context, value: Value) -> Value:
    """A result of a carry chain link: its sum or difference, or for a
    reader other than the next link its carry out, CSET."""
    link = g.operation(value)
    result, flags = _select_link(ctx, link)
    if value.number == 0:
        return result
    cond = _carry_condition(link)
    return _instruction(ctx, i.I_CSINCWr, None, None, flags, cond=cond ^ 1)


def _wide_flags(ctx: Context, compare: Operation) -> tuple[Value, int]:
    """NZCV and condition of a `g.wide_compare`: CMP of the low limbs and
    SBCS of each pair above, once for all its readers."""
    pred = compare.props(ops.CompareProperties).pred
    if (flags := ctx.wide_flags.get(compare)) is None:
        inputs = g.data_inputs(compare)
        count = len(inputs) // 2
        # A zero limb is XZR.
        left, right = (
            [None if g.int_constant(v) == 0 else v for v in side]
            for side in (inputs[:count], inputs[count:])
        )
        flags = _flags(_instruction(ctx, i.I_SUBSXrs, left[0], right[0], shift=0))
        for lhs, rhs in zip(left[1:], right[1:], strict=True):
            flags = _flags(_instruction(ctx, i.I_SBCSXr, lhs, rhs, flags))
        ctx.wide_flags[compare] = flags
    return flags, _CONDITIONS[pred]


def _wide_boolean(ctx: Context, op: Operation) -> Value:
    flags, cond = _wide_flags(ctx, op)
    return _instruction(ctx, i.I_CSINCWr, None, None, flags, cond=cond ^ 1)


def _compare_imm(ctx: Context, lhs: Value, number: int, width: int) -> Value | None:
    magnitude = abs(number)
    shift = 12 if magnitude >= 4096 else 0
    if magnitude >= 4096 << shift or magnitude & ((1 << shift) - 1):
        return None
    # Adding the opposite gives the same NZCV for a nonzero encodable
    # magnitude. Zero needs SUBS for the carry flag.
    if number < 0:
        name = i.I_ADDSWri if width == 32 else i.I_ADDSXri
    else:
        name = i.I_SUBSWri if width == 32 else i.I_SUBSXri
    return _flags(_instruction(ctx, name, lhs, imm=magnitude >> shift, shift=shift))


def _zero_filled_load(value: Value) -> bool:
    """A direct LDRB or LDRH defines the whole W register. A rounded
    load such as i7 can still have padding inside the byte."""
    if not g.matches(value, ops.I_Load) or _bits(value) not in (8, 16):
        return False
    access = g.operation(value).props(ops.LoadProperties)
    return access.extension is not ExtensionKind.SIGN and (
        access.memory_bits or _bits(value)
    ) <= _bits(value)


def _compare_operand(ctx: Context, value: Value, signed: bool) -> Value:
    if not signed and _zero_filled_load(value):
        return value
    return _extend(ctx, value, _bits(value), _width(value), signed)


def _compare_inputs(op: Operation) -> tuple[Predicate, Value, Value, bool, int | None]:
    """Put constants on the right and extend them as the predicate requires."""
    pred = op.props(ops.CompareProperties).pred
    lhs, rhs = g.data_inputs(op)
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
        pred = swapped(pred)
    width = _width(lhs)
    bits = _bits(lhs)
    signed = pred in (Predicate.SGT, Predicate.SGE, Predicate.SLT, Predicate.SLE)
    number = g.int_constant(rhs)
    if number is not None and bits < width:
        # i1 true is stored as 1 but compares as -1.
        number = signed_index(number, bits) if signed else number & ((1 << bits) - 1)
    return pred, lhs, rhs, signed, number


def _sign_test(pred: Predicate, number: int | None) -> bool:
    return (number == 0 and pred in (Predicate.SLT, Predicate.SGE)) or (
        number == -1 and pred in (Predicate.SLE, Predicate.SGT)
    )


def _icmp(ctx: Context, op: Operation) -> tuple[Value, int]:
    pred, lhs, rhs, signed, number = _compare_inputs(op)
    width = _width(lhs)
    bits = _bits(lhs)
    if _compares_and_with_zero(pred, lhs, number):
        flags = _test_and(ctx, *g.data_inputs(g.operation(lhs)))
        if flags is not None:
            return flags, _CONDITIONS[pred]
    extended = None
    if bits < width:
        if _sign_test(pred, number):
            # Test the logical sign bit, ignoring the carrier padding.
            imm = encode_logical(1 << (bits - 1), width)
            assert imm is not None
            name = i.I_ANDSWri if width == 32 else i.I_ANDSXri
            flags = _flags(_instruction(ctx, name, lhs, imm=imm))
            return flags, _CONDITIONS[
                Predicate.NE if pred in (Predicate.SLT, Predicate.SLE) else Predicate.EQ
            ]
        # CMP can extend its right operand for free. Keep the load on
        # the left when the other operand needs that extension.
        if not signed and _zero_filled_load(rhs) and not _zero_filled_load(lhs):
            lhs, rhs = rhs, lhs
            pred = swapped(pred)
        lhs = _compare_operand(ctx, lhs, signed)
        if number is None:
            if bits in (8, 16):
                extended = rhs, _extension(bits, signed)
            else:
                rhs = _compare_operand(ctx, rhs, signed)
    elif number is None:
        extended = _extended(rhs)
        if extended is None and (extended := _extended(lhs)) is not None:
            pred = swapped(pred)
            lhs = rhs
    if extended is not None:
        source, extend = extended
        name = i.I_SUBSWrx if width == 32 else i.I_SUBSXrx
        return _flags(_instruction(ctx, name, lhs, source, extend=extend)), _CONDITIONS[
            pred
        ]
    if number is not None:
        flags = _compare_imm(ctx, lhs, number, width)
        if flags is not None:
            return flags, _CONDITIONS[pred]
        # Exchange a strict signed bound for an inclusive neighbour when
        # that exposes an immediate, e.g. x > -4097 becomes x >= -4096.
        if pred in (Predicate.SGT, Predicate.SLT):
            greater = pred is Predicate.SGT
            flags = _compare_imm(ctx, lhs, number + (1 if greater else -1), width)
            if flags is not None:
                return flags, _CONDITIONS[Predicate.SGE if greater else Predicate.SLE]
        if bits < width:
            rhs = _materialize(ctx, number, width)
    name = i.I_SUBSWrs if width == 32 else i.I_SUBSXrs
    return _flags(_instruction(ctx, name, lhs, rhs, shift=0)), _CONDITIONS[pred]


def _test_bit(ctx: Context, value: Value, bit: int, nonzero: bool) -> None:
    if g.matches(value, ops.I_Trunc):
        (value,) = g.data_inputs(g.operation(value))
    if g.matches(value, ops.I_LShr) or g.matches(value, ops.I_AShr):
        source, shift = g.data_inputs(g.operation(value))
        amount = g.int_constant(shift)
        bits = _bits(source)
        # A shared arithmetic shift still has to run. Keep testing
        # its sign fill there instead of extending the input lifetime.
        sign_fill = g.matches(value, ops.I_AShr) and len(value.uses) == 1
        limit = bits if sign_fill else bits - bit
        if amount is not None and 0 <= amount < limit:
            bit = min(bit + amount, bits - 1)
            value = source
    if bit < 32:
        name = i.I_TBNZW if nonzero else i.I_TBZW
    else:
        name = i.I_TBNZX if nonzero else i.I_TBZX
    branch = new_mi_operation(name, ctx.block, name.properties_type(bit_off=bit))
    _inputs(ctx, branch, (value,))


def _compares_and_with_zero(pred: Predicate, lhs: Value, number: int | None) -> bool:
    return (
        number == 0
        and pred in (Predicate.EQ, Predicate.NE)
        and len(lhs.uses) == 1
        and g.matches(lhs, ops.I_And)
    )


def _test_and(ctx: Context, source: Value, mask: Value) -> Value | None:
    """Select TST for a private AND, ignoring carrier padding."""
    if g.int_constant(source) is not None:
        mask, source = source, mask
    width = _width(source)
    bits = _bits(source)
    if (n := g.int_constant(mask)) is not None:
        imm = encode_logical(n & ((1 << bits) - 1), width)
        if imm is None:
            return None
        name = i.I_ANDSWri if width == 32 else i.I_ANDSXri
        result = _instruction(ctx, name, source, imm=imm)
    elif bits == width:
        name = i.I_ANDSWrs if width == 32 else i.I_ANDSXrs
        amount = 0
        if folded := _shifted(mask):
            mask, amount = folded
        elif folded := _shifted(source):
            source = mask
            mask, amount = folded
        result = _instruction(ctx, name, source, mask, shift=amount)
    else:
        return None
    return _flags(result)


def _branch_on_and(ctx: Context, source: Value, mask: Value, nonzero: bool) -> bool:
    width = _width(source)
    if _bits(source) == width and g.int_constant(mask) is None:
        # A private 1 << count needs no one in a register. Shift the
        # tested bit down instead and branch on bit zero.
        for data, bit in ((source, mask), (mask, source)):
            if len(bit.uses) == 1 and g.matches(bit, ops.I_Shl):
                one, count = g.data_inputs(g.operation(bit))
                if g.int_constant(one) == 1 and g.int_constant(count) is None:
                    shift = _SHIFT[ops.I_LShr][int(width == 64)]
                    low = _instruction(ctx, shift, data, _shift_count(count, width))
                    _test_bit(ctx, low, 0, nonzero)
                    return True
    flags = _test_and(ctx, source, mask)
    if flags is None:
        return False
    _flag_branch(ctx, flags, int(nonzero))
    return True


def _compare_branch(ctx: Context, op: Operation) -> bool:
    pred = op.props(ops.CompareProperties).pred
    lhs, rhs = g.data_inputs(op)
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
        pred = swapped(pred)
    number = g.int_constant(rhs)
    if number is None:
        return False
    bits = _bits(lhs)
    number = signed_index(number, bits)
    if _sign_test(pred, number):
        _test_bit(ctx, lhs, bits - 1, pred in (Predicate.SLT, Predicate.SLE))
        return True
    if pred not in (Predicate.EQ, Predicate.NE):
        return False
    nonzero = pred is Predicate.NE
    if bits == 1:
        _test_bit(ctx, lhs, 0, nonzero != (number != 0))
        return True
    if g.matches(lhs, ops.I_And):
        source, mask = g.data_inputs(g.operation(lhs))
        if g.int_constant(source) is not None:
            mask, source = source, mask
        n = g.int_constant(mask)
        if n is not None and number in (0, signed_index(n, bits)):
            n &= (1 << bits) - 1
            if n.bit_count() == 1:
                _test_bit(ctx, source, n.bit_length() - 1, nonzero != (number != 0))
                return True
        if (
            number == 0
            and len(lhs.uses) == len(op.results[0].uses) == 1
            and g.operation(lhs).block is op.block
            and _branch_on_and(ctx, source, mask, nonzero)
        ):
            return True
    if number != 0:
        return False
    if g.matches(lhs, ops.I_ZExt) and len(lhs.uses) == 1:
        (test,) = g.data_inputs(g.operation(lhs))
        if (
            g.matches(test, ops.I_ICmp)
            and len(test.uses) == 1
            and g.operation(test).block is op.block
        ):
            flags, cond = _icmp(ctx, g.operation(test))
            _flag_branch(ctx, flags, cond if nonzero else cond ^ 1)
            return True
    width = _width(lhs)
    if bits < width:
        lhs = _compare_operand(ctx, lhs, False)
    if width == 32:
        name = i.I_CBNZW if nonzero else i.I_CBZW
    else:
        name = i.I_CBNZX if nonzero else i.I_CBZX
    _inputs(ctx, new_mi_operation(name, ctx.block), (lhs,))
    return True


# One NZCV literal satisfying each condition from EQ through LE.
# Toggling the condition's low bit gives its inverse.
_TRUE_FLAGS = (4, 0, 2, 0, 8, 0, 1, 0, 2, 0, 0, 8, 0, 4)


@dataclass(slots=True)
class _CompareChain:
    first: Operation
    # The comparison and whether it is joined by OR instead of AND.
    links: list[tuple[Operation, bool]] = field(default_factory=list)

    def can_follow(self, either: bool) -> bool:
        return all(link == either for _, link in self.links)

    def prefer_first(self) -> bool:
        pred, lhs, _, _, number = _compare_inputs(self.first)
        return _compares_and_with_zero(pred, lhs, number) or (
            number is not None and abs(number) >= 32
        )


def _compare_chain(value: Value, depth: int = 0) -> _CompareChain | None:
    """Flatten a private boolean tree to a left fold, as LLVM's
    canEmitConjunction and emitConjunctionRec do. A mixed subtree must
    go first: only a run of the parent connective can be appended to
    the accumulated flags. For OR invert the gate and fallback instead
    of negating all the leaves. Keep LLVM's depth bound."""
    if len(value.uses) != 1:
        return None
    if depth and g.matches(value, ops.I_ICmp):
        return _CompareChain(g.operation(value))
    if depth > 6:
        return None
    kind = value.owner.name
    if kind not in (ops.I_And, ops.I_Or, ops.I_Select) or _bits(value) != 1:
        return None
    op = g.operation(value)
    if kind is ops.I_Select:
        a, yes, no = g.data_inputs(op)
        # Both compares already execute in this block. Even a poison
        # input gives a concrete machine bit, which cannot change false
        # AND it or true OR it. Either order works without speculating
        # the inputs or inferring anything about the ignored arm.
        if g.int_constant(no) == 0:
            b, either = yes, False
        elif g.int_constant(yes) == 1:
            b, either = no, True
        else:
            return None
    else:
        a, b = g.data_inputs(op)
        either = kind is ops.I_Or
    left = _compare_chain(a, depth + 1)
    if left is None or left.first.block is not op.block:
        return None
    right = _compare_chain(b, depth + 1)
    if right is None or right.first.block is not op.block:
        return None
    if not right.can_follow(either):
        if not left.can_follow(either):
            return None
        left, right = right, left
    elif left.can_follow(either) and right.prefer_first() and not left.prefer_first():
        left, right = right, left
    left.links.append((right.first, either))
    left.links.extend(right.links)
    return left


def _conditional_compare(
    ctx: Context, value: Value, block: Block
) -> tuple[Value, int] | None:
    """Keep the whole chain in NZCV with one reader of each definition."""
    chain = _compare_chain(value)
    if chain is None or chain.first.block is not block:
        return None
    flags, cond = _icmp(ctx, chain.first)
    for compare, either in chain.links:
        flags, cond = _compare_link(ctx, compare, either, flags, cond)
    return flags, cond


def _compare_link(
    ctx: Context, second: Operation, either: bool, flags: Value, cond: int
) -> tuple[Value, int]:
    pred, lhs, rhs, signed, number = _compare_inputs(second)
    bits = _bits(lhs)
    width = _width(lhs)
    # For AND compare again if the first test passed, else supply
    # flags making the second test false. OR reverses both choices.
    result = _CONDITIONS[pred]
    fallback = _TRUE_FLAGS[result if either else result ^ 1]
    if bits < width:
        lhs = _compare_operand(ctx, lhs, signed)
    if number is None or abs(number) >= 32:
        if number is not None:
            rhs = _materialize(ctx, number, width)
        elif bits < width:
            rhs = _compare_operand(ctx, rhs, signed)
        name = i.I_CCMPWr if width == 32 else i.I_CCMPXr
        props = name.properties_type(nzcv=fallback, cond=cond ^ either)
        inputs = (lhs, rhs, flags)
    else:
        if number < 0:
            name = i.I_CCMNWi if width == 32 else i.I_CCMNXi
        else:
            name = i.I_CCMPWi if width == 32 else i.I_CCMPXi
        props = name.properties_type(imm=abs(number), nzcv=fallback, cond=cond ^ either)
        inputs = (lhs, flags)
    selected = new_mi_operation(name, ctx.block, props)
    _inputs(ctx, selected, inputs)
    return selected.add_result(FixedRegisterResult(r.R_NZCV)), result


def _branch(ctx: Context, value: Value, source: Block) -> None:
    if len(value.uses) == 1 and (pair := _conditional_compare(ctx, value, source)):
        _flag_branch(ctx, *pair)
        return
    bit = _overflow_bit(value)
    if bit is not None and len(value.uses) == 1 and bit.block is source:
        props = bit.props(ops.BuiltinCallProperties)
        if (
            props.callee_name == OVERFLOW_BIT + "umul"
            and _width(g.call_arguments(bit)[0]) == 64
        ):
            # The high half of the product is not zero.
            high = _instruction(ctx, i.I_UMULHrr, *g.call_arguments(bit))
            _inputs(ctx, new_mi_operation(i.I_CBNZX, ctx.block), (high,))
            return
        _flag_branch(ctx, *_overflow_flags(ctx, bit))
        return
    if (
        g.matches(value, I_WideCompare)
        and len(value.uses) == 1
        and g.operation(value).block is source
    ):
        _flag_branch(ctx, *_wide_flags(ctx, g.operation(value)))
        return
    # A materialized i1 can have arbitrary bits above bit zero.
    if not g.matches(value, ops.I_ICmp) or not _condition_readers(value):
        _test_bit(ctx, value, 0, True)
    elif not _compare_branch(ctx, g.operation(value)):
        _flag_branch(ctx, *_icmp(ctx, g.operation(value)))


def _flag_branch(ctx: Context, flags: Value, cond: int) -> None:
    branch = new_mi_operation(i.I_Bcc, ctx.block, i.BccProperties(cond))
    add_mi_operand(branch, FixedRegisterOperand(r.R_NZCV), flags)


def _condition_readers(value: Value) -> bool:
    """Whether each reader can compare for itself, even in another block.

    The inputs already dominate the readers. Only the test follows them,
    as in LLVM's sinkCmpExpression. Edge and data uses need a boolean.
    Within a block reuse_aarch64_flags drops a compare NZCV still holds.
    """
    for use in value.uses:
        if not isinstance(use, OpOperand):
            return False
        owner = use.owner
        block = owner.block
        if owner.name is ops.I_Select:
            test, lhs, rhs = g.data_inputs(owner)
            if test is not value or lhs is value or rhs is value:
                return False
        elif owner is not block.terminator() or len(block.outs) != 2:
            return False
    return True


def _local_condition(
    ctx: Context, value: Value, block: Block
) -> tuple[Value, int] | None:
    """Keep NZCV local and give it exactly one reader."""
    if g.matches(value, ops.I_ICmp) and _condition_readers(value):
        return _icmp(ctx, g.operation(value))
    if len(value.uses) != 1:
        return None
    if g.matches(value, ops.I_ICmp) and g.operation(value).block is block:
        return _icmp(ctx, g.operation(value))
    if (bit := _overflow_bit(value)) is not None and bit.block is block:
        return _overflow_flags(ctx, bit)
    if g.matches(value, I_WideCompare) and g.operation(value).block is block:
        return _wide_flags(ctx, g.operation(value))
    return _conditional_compare(ctx, value, block)


def _condition(ctx: Context, value: Value, block: Block) -> tuple[Value, int]:
    if condition := _local_condition(ctx, value, block):
        return condition
    # Other uses take the integer boolean. A passed i1 can have dirty high bits.
    if g.matches(value, ops.I_ICmp):
        return _flags(_instruction(ctx, i.I_SUBSWri, value, imm=0, shift=0)), 1
    # N:immr:imms = 0 encodes the mask 1 at word width.
    return _flags(_instruction(ctx, i.I_ANDSWri, value, imm=0)), 1


def _boolean(ctx: Context, op: Operation) -> Value:
    flags, cond = _icmp(ctx, op)
    return _instruction(ctx, i.I_CSINCWr, None, None, flags, cond=cond ^ 1)


def _select_arm(value: Value) -> tuple[MIOperationName, Value | None] | None:
    """A transform CSEL can apply to its false input, including ZR."""
    word = _width(value) == 32
    inc = i.I_CSINCWr if word else i.I_CSINCXr
    inv = i.I_CSINVWr if word else i.I_CSINVXr
    number = g.int_constant(value)
    if number == 1:
        return inc, None
    if number == -1:
        return inv, None
    if len(value.uses) != 1:
        return None
    name = value.owner.name
    if name not in (ops.I_Add, ops.I_Xor, ops.I_Sub):
        return None
    lhs, rhs = g.data_inputs(g.operation(value))
    if name is ops.I_Sub:
        if g.int_constant(lhs) == 0:
            return (i.I_CSNEGWr if word else i.I_CSNEGXr), rhs
        return None
    if g.int_constant(lhs) is not None:
        lhs, rhs = rhs, lhs
    if name is ops.I_Add and g.int_constant(rhs) == 1:
        return inc, lhs
    if name is ops.I_Xor and g.int_constant(rhs) == -1:
        return inv, lhs
    return None


def _select(ctx: Context, op: Operation) -> Value:
    if (pair := _conditional_compare(ctx, op.results[0], op.block)) is not None:
        flags, cond = pair
        return _instruction(ctx, i.I_CSINCWr, None, None, flags, cond=cond ^ 1)
    test, lhs, rhs = g.data_inputs(op)
    flags, cond = _condition(ctx, test, op.block)
    name = i.I_CSELWr if _width(lhs) == 32 else i.I_CSELXr
    arm = _select_arm(rhs)
    if arm is None and (arm := _select_arm(lhs)) is not None:
        lhs = rhs
        cond ^= 1
    if arm is not None:
        name, other = arm
    else:
        other = None if g.int_constant(rhs) == 0 else rhs
    first = None if g.int_constant(lhs) == 0 else lhs
    return _instruction(ctx, name, first, other, flags, cond=cond)


def _fixed_slot(function: MIFunction, op: Operation) -> StackObject:
    props = op.props(ops.AllocaProperties)
    count = op.operands[0].value
    n = g.int_constant(count)
    if props.align > 16:
        raise RefusedInputError(
            f"@{function.name}: unsupported alloca alignment {props.align}"
        )
    if (
        op.block is not function.entry()
        or n is None
        or optional_input_state(op) is not None
        or props.inalloca
        or props.swifterror
    ):
        raise RefusedInputError(f"@{function.name}: unsupported AArch64 alloca")
    layout = function.data_layout
    size = layout.alloc_size(props.allocated_type) * (n & ((1 << _bits(count)) - 1))
    align = props.align or layout.abi_alignment(props.allocated_type)
    if size >= 1 << 31 or align > 16:
        raise RefusedInputError(
            f"@{function.name}: unsupported alloca size {size}, alignment {align}"
        )
    return StackObject(max(1, size), align)


def _source_states(ctx: Context) -> set[Value]:
    if ctx.source_states is None:
        ctx.source_states = reachable_states(ctx.source)
    return ctx.source_states


def _alloca_slot(ctx: Context, op: Operation) -> StackObject:
    """As x86: an alloca shares storage only by its proven lifetime regions
    (isel/alloca_lifetime.py)."""
    slot = ctx.alloca_slots.get(op)
    if slot is None:
        slot = ctx.alloca_slots[op] = _fixed_slot(ctx.source, op)
        slot.lifetime_scoped, slot.does_not_escape = scoped_lifetime(
            ctx.source, op.results[0], slot.size_bytes, partial(_source_states, ctx)
        )
    return slot


def _lifetime(ctx: Context, op: Operation, state: Value) -> Value:
    """A marker of a whole alloca in state order, or nothing: unknown pointers
    and partial extents stay opaque."""
    args = g.call_arguments(op)
    pointer = args[-1]
    if not g.matches(pointer, ops.I_Alloca):
        return state
    slot = _alloca_slot(ctx, g.operation(pointer))
    size = g.int_constant(args[0]) if len(args) == 2 else -1
    if size not in (-1, slot.size_bytes):
        return state
    name = op.props(ops.BuiltinCallProperties).callee_name
    opcode = LIFETIME_START if name.startswith("llvm.lifetime.start") else LIFETIME_END
    props = StackProperties()
    props.slot = slot
    marker = new_mi_operation(opcode, ctx.block, props)
    add_mi_operand(marker, type_state, state)
    return marker.add_result(type_state)


def _discard_unused_lifetimes(function: MIFunction) -> None:
    """Give no storage to an alloca nothing but its markers refers to."""
    used = {
        op.props(StackProperties).slot
        for block in function.blocks
        for op in block.operations
        if op.name is STACK_ADDRESS
    }
    for block in function.blocks:
        for op in list(block.operations):
            if op.name in LIFETIME_MARKERS:
                slot = op.props(StackProperties).slot
                if slot in used:
                    get_stack_object_name(function, slot)
                    continue
                replace_uses_with(op.results[0], op.operands[0].value)
                invalidate_operation(op)


def _alloca(ctx: Context, op: Operation) -> Value:
    props = StackProperties()
    props.slot = _alloca_slot(ctx, op)
    get_stack_object_name(ctx.function, props.slot)
    address = new_mi_operation(STACK_ADDRESS, ctx.entry, props)
    add_mi_operand(address, type_state, frame_setup(ctx.function))
    return address.add_result(RegisterClassResult(r.CLS_GPR64))


_RULES: dict[OperationName, Callable[[Context, Operation], Value | Forward]] = {
    ops.I_BuiltinCall: _builtin,
    ops.I_Alloca: _alloca,
    ops.I_ICmp: _boolean,
    I_WideCompare: _wide_boolean,
    I_AddCarry: lambda ctx, op: _select_link(ctx, op)[0],
    I_SubBorrow: lambda ctx, op: _select_link(ctx, op)[0],
    ops.I_Select: _select,
    ops.I_IConst: _constant,
    ops.I_Global: _global,
    ops.I_Constant: _block_address,
    # The old value of a compare-exchange, which `_cmpxchg()` maps.
    ops.I_ExtractValue: lambda _ctx, op: Forward(op.operands[0].value),
    I_PtrAdd: _binary,
    I_BitTest: _bit_test,
    ARBITRARY: lambda ctx, op: _materialize(ctx, 0, _width(op.results[0])),
    **dict.fromkeys(_REG, _binary),
    **dict.fromkeys(_SHIFT, _shift),
    ops.I_Mul: _multiply,
    I_UMulHigh: lambda ctx, op: _instruction(ctx, i.I_UMULHrr, *g.data_inputs(op)),
    I_SMulHigh: lambda ctx, op: _instruction(ctx, i.I_SMULHrr, *g.data_inputs(op)),
    **dict.fromkeys(_DIVISION, _divide),
    ops.I_Freeze: lambda _ctx, op: Forward(op.operands[0].value),
    ops.I_PtrToInt: _cast,
    ops.I_IntToPtr: _cast,
    ops.I_Trunc: _cast,
    ops.I_SExt: _cast,
    ops.I_ZExt: _cast,
}


def _check_leaf(function: MIFunction, *, before_legalization: bool) -> None:
    """Reject unsupported consumers before their address or global operands.
    A standalone selection may have skipped the earlier check."""
    check_leaf_types(function, wide=before_legalization)
    order = definition_order(function.blocks)
    for block in function.blocks[:-1]:
        for op in reversed(order[block]):
            _check_operation(function, op, before_legalization)


def _check_operation(
    function: MIFunction, op: Operation, before_legalization: bool
) -> None:
    if op.name in (
        ops.I_Return,
        ops.I_Unreachable,
        ops.I_Br,
        ops.I_IndirectBr,
        I_JumpTable,
        STATE_JOIN,
        ARBITRARY_STATE,
    ):
        return
    if before_legalization and op.name in (ops.I_UndefValue, ops.I_PoisonValue):
        return
    if op.results and all(only_without_code(v) for v in op.results):
        return
    if op.name in (I_JoinIntegers, I_ExtractInteger) and (
        before_legalization or not op.results[0].uses
    ):
        # The parts of an i128 that arrives in registers, which wide integer
        # lowering passes to its users.
        return
    if op.name in (ops.I_Load, ops.I_Store):
        access = op.props(ops.MemoryAccessProperties)
        data = op.results[0] if op.name is ops.I_Load else op.operands[0].value
        bits = access.memory_bits or _bits(data)
        width = CARRIERS.memory_bits(bits) if before_legalization else bits
        if before_legalization and 64 < bits <= MAX_WIDE_BITS:
            # Wide integer lowering splits it into words.
            width = 64
        if width is None or width not in LOADS:
            raise RefusedInputError(
                f"@{function.name}: unsupported AArch64 {op.name.name} i{bits}"
            )
        if access.ordering is not None:
            _check_atomic_alignment(function, op, access.align, bits)
        return
    if op.name is ops.I_Fence:
        return
    if op.name in (ops.I_AtomicRMW, ops.I_AtomicCmpXchg):
        _check_lse(function, op)
        return
    if (
        op.name is ops.I_ExtractValue
        and g.matches(op.operands[0].value, ops.I_AtomicCmpXchg)
        and op.props(ops.IndicesProperties).indices == (0,)
    ):
        return
    if op.name is ops.I_BuiltinCall:
        name = op.props(ops.BuiltinCallProperties).callee_name
        kind = name.split(".")[1] if name.startswith("llvm.") else ""
        if native_funnel(op) is not None or name.startswith(OVERFLOW_BIT):
            return
        if kind in _UNARY:
            props = g.call_properties(op)
            typ = props.function_type.return_type
            args = g.call_arguments(op)
            if (
                isinstance(typ, IntegerType)
                and name == f"llvm.{kind}.i{typ.bits}"
                and (kind != "bswap" or typ.bits % 16 == 0)
                and not props.bundles
                and len(args) == (1 if kind in ("bitreverse", "bswap") else 2)
                and g.value_type(args[0]) == typ
            ):
                return
        if (
            name.split(".")[:2] == ["llvm", "va_end"]
            or is_discarded_intrinsic(name)
            or is_lifetime_marker(name)
        ):
            return
        if (
            name.split(".")[:2] == ["llvm", "va_start"]
            and isinstance(function.policy, AArch64Policy)
            and function.policy.darwin
        ):
            decl = function.declaration
            if (
                decl is not None
                and isinstance(decl.value_type, FunctionType)
                and decl.value_type.variable_arguments
            ):
                return
        raise RefusedInputError(f"@{function.name}: unsupported AArch64 call @{name}")
    if op.name is ops.I_Call:
        call_locations(function, op)
        return
    if op.name is ops.I_Alloca:
        _fixed_slot(function, op)
        return
    if op.name is ops.I_Constant and (before_legalization or _is_block_address(op)):
        return
    if op.name not in _RULES or op.name is ops.I_Constant:
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 operation {op.name.name}"
        )


def _check_atomic_alignment(
    function: MIFunction, op: Operation, align: int, bits: int
) -> None:
    """An atomic access is one instruction only at its natural alignment;
    LLVM calls the library otherwise."""
    if align < bits // 8:
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 unaligned atomic {op.name.name}"
        )


def _check_lse(function: MIFunction, op: Operation) -> None:
    """One LSE instruction: llc makes loops of exclusive accesses or calls
    the library's helpers without LSE, which are not done here."""
    policy = function.policy
    assert isinstance(policy, AArch64Policy)
    if op.name is ops.I_AtomicRMW:
        props = op.props(ops.AtomicRMWProperties)
        typ = g.value_type(op.results[0])
        what = f"atomicrmw {props.operation} {type_text(typ)}"
        native = native_atomic_rmw(props.operation, typ, True)
        align = props.align
    else:
        cmpxchg = op.props(ops.AtomicCmpXchgProperties)
        typ = g.value_type(op.operands[1].value)
        what = f"cmpxchg {type_text(typ)}"
        native = atomic_bits(typ) is not None and all(
            isinstance(use, OpOperand) and use.owner.name is ops.I_ExtractValue
            for use in op.results[0].uses
        )
        align = cmpxchg.align
    if not native:
        raise RefusedInputError(f"@{function.name}: unsupported AArch64 {what}")
    if "lse" not in policy.features:
        raise RefusedInputError(f"@{function.name}: AArch64 {what} needs LSE")
    bits = atomic_bits(typ)
    assert bits is not None
    _check_atomic_alignment(function, op, align, bits)


def check_aarch64_leaf(function: MIFunction) -> None:
    GenericPhase.VECTOR_PIECES.enter(function)
    _check_leaf(function, before_legalization=True)


def _ordered_transfer(
    ctx: Context, op: Operation, ordering: AtomicOrdering, bits: int, state: Value
) -> Value:
    """An acquiring load or a releasing store, of one base register. An
    acquire load takes LDAPR where the processor has it, as llc."""
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    if op.name is ops.I_Load:
        family = "LDAR"
        if ordering is AtomicOrdering.ACQUIRE and "rcpc" in policy.features:
            family = "LDAPR"
        name = atomic_opcode(family, bits)
        selected = new_mi_operation(name, ctx.block)
        _inputs(ctx, selected, (op.operands[0].value,))
        rt = name.RES_Rt
        assert isinstance(rt, WriteRegister)
        ctx.value_map[op.results[0]] = _result(selected, rt)
    else:
        data, pointer = op.operands[0].value, op.operands[1].value
        offset = _signed_offset(pointer) if "rcpc-immo" in policy.features else None
        if offset is None:
            selected = new_mi_operation(atomic_opcode("STLR", bits), ctx.block)
        else:
            name = STLUR[bits]
            pointer, displacement = offset
            selected = new_mi_operation(
                name, ctx.block, name.properties_type(offset=displacement)
            )
        _inputs(ctx, selected, (None if g.int_constant(data) == 0 else data, pointer))
    add_mi_operand(selected, type_state, state)
    return selected.add_result(type_state)


def _signed_offset(pointer: Value) -> tuple[Value, int] | None:
    """The base and nonzero nine-bit byte offset of a pointer, as STLUR
    takes them."""
    if not g.matches(pointer, I_PtrAdd):
        return None
    base, index = g.data_inputs(g.operation(pointer))
    constant = g.int_constant(index)
    if constant is None or constant == 0 or not -256 <= constant < 256:
        return None
    return base, constant


def _atomic_rmw(ctx: Context, op: Operation, state: Value) -> Value:
    """One LSE instruction; `sub` adds the negated value, `and` clears its
    complement."""
    props = op.props(ops.AtomicRMWProperties)
    bits = atomic_bits(g.value_type(op.results[0]))
    assert bits is not None
    pointer, value = op.operands[0].value, op.operands[1].value
    wide = bits == 64
    width = 64 if wide else 32
    operand: Value | None = None if g.int_constant(value) == 0 else value
    constant = g.int_constant(value)
    if props.operation in ("sub", "and") and constant is not None:
        # Negated or complemented here, as llc does.
        changed = -constant if props.operation == "sub" else ~constant
        mask = (1 << width) - 1
        operand = (
            None if changed & mask == 0 else _materialize(ctx, changed & mask, width)
        )
    elif props.operation == "sub" and operand is not None:
        operand = _instruction(
            ctx, i.I_SUBXrs if wide else i.I_SUBWrs, None, operand, shift=0
        )
    elif props.operation == "and":
        operand = _instruction(
            ctx, i.I_ORNXrs if wide else i.I_ORNWrs, None, operand, shift=0
        )
    name = atomic_opcode(
        RMW_FAMILIES[props.operation],
        bits,
        acquire=acquires(props.ordering),
        release=releases(props.ordering),
    )
    selected = new_mi_operation(name, ctx.block)
    _inputs(ctx, selected, (operand, pointer))
    add_mi_operand(selected, type_state, state)
    rt = name.RES_Rt
    assert isinstance(rt, WriteRegister)
    ctx.value_map[op.results[0]] = _result(selected, rt)
    return selected.add_result(type_state)


def _cmpxchg(ctx: Context, op: Operation, state: Value) -> Value:
    """CAS; its result is the old value, which `extractvalue 0` reads. The
    orderings merge as llc's: acquire if either acquires, release if the
    success releases or the failure is sequentially consistent."""
    props = op.props(ops.AtomicCmpXchgProperties)
    pointer, expected, new = (o.value for o in op.operands[:3])
    bits = atomic_bits(g.value_type(expected))
    assert bits is not None
    name = atomic_opcode(
        "CAS",
        bits,
        acquire=acquires(props.success_ordering) or acquires(props.failure_ordering),
        release=releases(props.success_ordering)
        or props.failure_ordering is AtomicOrdering.SEQUENTIALLY_CONSISTENT,
    )
    selected = new_mi_operation(name, ctx.block)
    out = name.RES_out
    assert isinstance(out, WriteRegister)
    _inputs(
        ctx,
        selected,
        # The result is tied to the expected value, which needs a register.
        (expected, None if g.int_constant(new) == 0 else new, pointer),
        out,
    )
    add_mi_operand(selected, type_state, state)
    ctx.value_map[op.results[0]] = _result(selected, out)
    return selected.add_result(type_state)


def _fence(ctx: Context, op: Operation, state: Value) -> Value:
    """DMB ISHLD orders earlier loads, DMB ISH all accesses, as llc. A fence
    within one thread makes no code: the state chain orders it."""
    props = op.props(ops.FenceProperties)
    if props.sync_scope == b"singlethread":
        return state
    option = DMB_ISHLD if props.ordering is AtomicOrdering.ACQUIRE else DMB_ISH
    barrier = new_mi_operation(i.I_DMB, ctx.block, i.DMBProperties(CRm=option))
    add_mi_operand(barrier, type_state, state)
    return barrier.add_result(type_state)


def _jump_table(ctx: Context, source: Block, term: Operation) -> None:
    """The destination of the table entry, then BR (aarch64/jump_tables.py).
    The table moves to the selected block, its slots the same edges."""
    table = block_jump_table(source)
    assert table is not None
    set_block_jump_table(ctx.block, MIJumpTable(table.entries))
    index = term.operands[0].value
    name = JUMP_TABLE_DEST32 if _width(index) == 32 else JUMP_TABLE_DEST64
    dest = new_mi_operation(name, ctx.block)
    _inputs(ctx, dest, (index,))
    dst, scratch = name.RES_dst, name.RES_scratch
    assert isinstance(dst, WriteRegister) and isinstance(scratch, WriteRegister)
    target = _result(dest, dst)
    _result(dest, scratch)
    _inputs(ctx, new_mi_operation(i.I_BR, ctx.block), (target,))


def _transfer(ctx: Context, op: Operation, state: Value) -> Value:
    load = op.name is ops.I_Load
    data = op.results[0] if load else op.operands[0].value
    access = op.props(ops.MemoryAccessProperties)
    bits = access.memory_bits or _bits(data)
    policy = ctx.function.policy
    assert isinstance(policy, AArch64Policy)
    alignment = access.align or ctx.source.data_layout.abi_alignment(g.value_type(data))
    # Unordered and monotonic accesses are plain ones, as llc's; the state
    # chain keeps them in place.
    ordering = access.ordering
    if ordering is not None and ordering not in (
        AtomicOrdering.UNORDERED,
        AtomicOrdering.MONOTONIC,
    ):
        return _ordered_transfer(ctx, op, ordering, bits, state)
    if "strict-align" in policy.features and alignment < bits // 8:
        raise RefusedInputError(
            f"@{ctx.source.name}: unaligned {op.name.name} with strict-align"
        )
    # Shared extensions can be part of the legalized load. Fold a
    # single local user here, without changing the width of the access.
    dest = data
    signed = load and op.props(ops.LoadProperties).extension is ExtensionKind.SIGN
    if load and bits == _bits(data) and len(data.uses) == 1:
        (use,) = data.uses
        if isinstance(use, OpOperand) and use.owner.name in (ops.I_SExt, ops.I_ZExt):
            dest = use.owner.results[0]
            signed = use.owner.name is ops.I_SExt
    if signed:
        forms = SIGNED_LOADS[bits, _width(dest)]
    else:
        forms = (LOADS if load else STORES)[bits]
    pointer = op.operands[0 if load else 1].value
    if ref := _direct_page(ctx, pointer, bits // 8):
        name = forms.scaled
        inputs = (_instruction(ctx, i.I_ADRP, label=ref),)
        props = name.properties_type(
            offset=ref, align=alignment, volatile=access.volatile
        )
    else:
        name, inputs, fields = memory.address(pointer, forms, bits // 8)
        props = name.properties_type(
            **fields, align=alignment, volatile=access.volatile
        )
    selected = new_mi_operation(name, ctx.block, props)
    if not load:
        inputs = (None if g.int_constant(data) == 0 else data, *inputs)
    _inputs(ctx, selected, inputs)
    add_mi_operand(selected, type_state, state)
    if load:
        rt = name.RES_Rt
        assert isinstance(rt, WriteRegister)
        ctx.value_map[dest] = _result(selected, rt)
        # An indexed address can use the original W index even when
        # its extension was folded into this load.
        ctx.value_map[data] = ctx.value_map[dest]
    return selected.add_result(type_state)


def _argument_slot(ctx: Context, loc: StackBlock, *, incoming: bool) -> StackProperties:
    props = StackProperties()
    slot = StackObject(loc.size, loc.align)
    if incoming:
        slot.incoming_offset = loc.offset
    else:
        slot.outgoing_offset = loc.offset
    get_stack_object_name(ctx.function, slot)
    props.slot = slot
    return props


def _incoming(ctx: Context, loc: StackBlock) -> Value:
    load = new_mi_operation(
        STACK_LOAD, ctx.entry, _argument_slot(ctx, loc, incoming=True)
    )
    add_mi_operand(load, type_state, frame_setup(ctx.function))
    typ = RegisterClassResult(r.CLS_GPR64)
    value = load.add_result(typ)
    load.add_result(type_state)
    return value


def _outgoing(ctx: Context, arg: Value, loc: StackBlock, state: Value) -> Value:
    store = new_mi_operation(
        STACK_STORE, ctx.block, _argument_slot(ctx, loc, incoming=False)
    )
    read = RegisterClassOperand(r.CLS_GPR64)
    operand = add_mi_operand(store, read)
    if g.is_selected(arg, ctx.function):
        operand.set(arg)
    else:
        isel_set_or_enqueue(ctx, operand, arg)
    add_mi_operand(store, type_state, state)
    return store.add_result(type_state)


def _call(ctx: Context, op: Operation, state: Value) -> Value:
    regs = call_locations(ctx.source, op)
    target = op.operands[0].value
    symbol = g.payload(target)
    if isinstance(symbol, Function):
        call = new_mi_operation(
            BL,
            ctx.block,
            CallProperties(SymbolName(symbol.name), symbol.linkage is Linkage.PRIVATE),
        )
    else:
        call = new_mi_operation(BLR, ctx.block)
    dependency = add_mi_operand(call, type_state, state)
    if call.name is BLR:
        isel_set_or_enqueue(
            ctx, add_mi_operand(call, RegisterClassOperand(r.CLS_GPR64)), target
        )
    for index, arg, reg in zip(
        call_part_arguments(ctx.source, op), g.call_arguments(op), regs, strict=True
    ):
        ext = next(
            (
                a.name
                for a in (() if index is None else call_argument_attributes(op, index))
                if a.name in ("signext", "zeroext")
            ),
            None,
        )
        bits = _bits(arg)
        width = _width(arg)
        if isinstance(reg, StackBlock):
            # Extend over the actual bytes the callee can load, irrespective
            # of the distance between neighboring argument slots.
            if bits < reg.size * 8 and (ext or bits == 1):
                arg = _extend(ctx, arg, bits, width, ext == "signext")
            state = _outgoing(ctx, arg, reg, state)
            continue
        constraint = boundary(ctx.source, arg, reg)
        operand = add_mi_operand(
            call, FixedRegisterOperand(reg, constraint.subregister_index)
        )
        if (
            bits < width
            and ext
            and not _holds_extension(ctx, arg, bits, width, ext == "signext")
        ):
            operand.set(_extend(ctx, arg, bits, width, ext == "signext"))
        else:
            isel_set_or_enqueue(ctx, operand, arg)
    dependency.set(state)
    after = call.add_result(type_state)
    call.add_result(FixedRegisterResult(r.R_LR))
    data = [result for result in op.results if result.type is not type_state]
    for result, reg in zip(data, ARGUMENT_REGISTERS, strict=False):
        ctx.value_map[result] = call.add_result(boundary(ctx.source, result, reg))
    return after


def _save_link(ctx: Context) -> None:
    """Make the reserved LR lifetime explicit before the allocator sees calls."""
    lr = next(s.entry for s in ctx.callee_saves if assigned_register(s.entry) is r.R_LR)
    props = StackProperties()
    ctx.link = props.slot = make_spill_slot(lr)
    get_stack_object_name(ctx.function, props.slot)
    store = new_mi_operation(STACK_STORE, ctx.entry, props)
    add_mi_operand(store, FixedRegisterOperand(r.R_LR), lr)
    add_mi_operand(store, type_state, frame_setup(ctx.function))
    ctx.saved_link = store.add_result(type_state)


def _va_start(ctx: Context, op: Operation, state: Value) -> Value:
    # Darwin va_list is a pointer to the first unnamed stack argument.
    loc = StackBlock(ctx.calling_convention.stack_end(), 8, 8)
    address = new_mi_operation(
        STACK_ADDRESS, ctx.entry, _argument_slot(ctx, loc, incoming=True)
    )
    add_mi_operand(address, type_state, frame_setup(ctx.function))
    first = address.add_result(RegisterClassResult(r.CLS_GPR64))
    store = new_mi_operation(i.I_STRXui, ctx.block, i.STRXuiProperties(0, align=8))
    _inputs(ctx, store, (first, op.operands[0].value))
    add_mi_operand(store, type_state, state)
    return store.add_result(type_state)


def _effects(
    ctx: Context, entry: Block, order: list[Operation], states: dict[Value, Value]
) -> Value | None:
    """Map states in definition order and return the last call's state."""
    states[entry.arguments[0]] = ctx.block.arguments[0]
    if entry is ctx.source.entry() and ctx.saved_link is not None:
        states[entry.arguments[0]] = ctx.saved_link
    initial = previous_call = states[entry.arguments[0]]
    for op in order:
        if op.name is ops.I_BuiltinCall:
            # Intrinsics without code pass their state on; some have none
            # (isel/call_state.py).
            source = optional_input_state(op)
            if source is None or not any(v.type is type_state for v in op.results):
                continue
            state = states[source]
            callee = op.props(ops.BuiltinCallProperties).callee_name
            if callee.split(".")[:2] == ["llvm", "va_start"]:
                state = _va_start(ctx, op, state)
            elif is_lifetime_marker(callee):
                state = _lifetime(ctx, op, state)
        elif op.name is ops.I_Call:
            # Otherwise independent calls can reuse the same outgoing slots.
            source = optional_input_state(op)
            dependency = (
                previous_call
                if source is None
                else join_states(ctx.block, (states[source], previous_call))
            )
            previous_call = state = _call(ctx, op, dependency)
            if not any(v.type is type_state for v in op.results):
                continue
        elif op.name is STATE_JOIN:
            state = join_states(ctx.block, (states[o.value] for o in op.operands))
        elif op.name is ARBITRARY_STATE:
            state = arbitrary_state(ctx.function)
        elif op.name in (ops.I_Load, ops.I_Store):
            state = _transfer(ctx, op, states[input_state(op)])
        elif op.name is ops.I_Fence:
            state = _fence(ctx, op, states[input_state(op)])
        elif op.name is ops.I_AtomicRMW:
            state = _atomic_rmw(ctx, op, states[input_state(op)])
        elif op.name is ops.I_AtomicCmpXchg:
            state = _cmpxchg(ctx, op, states[input_state(op)])
        elif op.name in _DIVISION and len(op.results) == 2:
            state = states[input_state(op)]
        else:
            continue
        states[state_result(op)] = state
    return None if previous_call is initial else previous_call


def _return(ctx: Context, source_block: Block, state: Value) -> None:
    """Read the incoming LR at RET and keep it through the callee-save edge."""
    lr = next(
        saved.entry
        for saved in ctx.callee_saves
        if assigned_register(saved.entry) is r.R_LR
    )
    if ctx.link is not None:
        props = StackProperties()
        props.slot = ctx.link
        load = new_mi_operation(STACK_LOAD, ctx.block, props)
        add_mi_operand(load, type_state, state)
        lr = load.add_result(FixedRegisterResult(r.R_LR))
        state = load.add_result(type_state)
    ret = new_mi_operation(i.I_RET, ctx.block)
    add_mi_operand(ret, FixedRegisterOperand(r.R_LR), lr)
    edge = ctx.block.add_successor(ctx.exit, [state])
    for operand in source_block.outs[0].operands[1:]:
        source = operand.value
        decl = ctx.source.declaration
        bits = _bits(source)
        if bits < _width(source) and decl is not None:
            extension = next(
                (
                    a.name
                    for a in decl.return_attributes
                    if a.name in ("signext", "zeroext")
                ),
                None,
            )
            signed = extension == "signext"
            if extension is not None and not _holds_extension(
                ctx, source, bits, _width(source), signed
            ):
                edge.add_operand(_extend(ctx, source, bits, _width(source), signed))
                continue
        isel_set_or_enqueue(ctx, edge.add_operand(), source)
    for saved in ctx.callee_saves:
        edge.add_operand(
            lr if assigned_register(saved.entry) is r.R_LR else saved.entry
        )


def _control_flow(ctx: Context) -> None:
    blocks = ctx.source.blocks[:-1]
    for source in blocks[1:]:
        block = isel_block(ctx, source)
        block.add_argument(type_state)
        for arg in source.arguments[1:]:
            result = RegisterClassResult(r.CLS_GPR64)
            if _width(arg) == 32:
                result.subregister_index = r.AArch64SubReg.sub_32
            ctx.value_map[arg] = block.add_argument(result)
    # ARBITRARY_STATE lives in the entry block and can feed any block.
    states: dict[Value, Value] = {}
    order = definition_order(ctx.source.blocks)
    for source in blocks:
        ctx.block = isel_block(ctx, source)
        last_call = _effects(ctx, source, order[source], states)
        term = source.terminator()
        if term.name is ops.I_Return:
            state = states[source.outs[0].operands[0].value]
            # Even a call outside the memory chain overwrites LR.
            if last_call is not None:
                state = join_states(ctx.block, (state, last_call))
            _return(ctx, source, state)
            continue
        if term.name is ops.I_Unreachable:
            dependency = input_state(term)
            producer = dependency.owner
            noreturn = isinstance(producer, Operation) and ops.is_noreturn_call(
                producer
            )
            policy = ctx.function.policy
            assert isinstance(policy, AArch64Policy)
            name = TRAP if policy.darwin and not noreturn else UNREACHABLE
            stop = new_mi_operation(name, ctx.block)
            add_mi_operand(stop, type_state, states[dependency])
            stop.add_result(type_state)
            continue
        if term.name is ops.I_IndirectBr:
            _inputs(ctx, new_mi_operation(i.I_BR, ctx.block), (term.operands[0].value,))
        elif term.name is I_JumpTable:
            _jump_table(ctx, source, term)
        elif len(source.outs) == 1:
            new_mi_operation(i.I_B, ctx.block)
        else:
            _branch(ctx, term.operands[0].value, source)
        for old in source.outs:
            dest = isel_block(ctx, old.dest)
            edge = ctx.block.add_successor(dest, [states[old.operands[0].value]])
            for operand in old.operands[1:]:
                isel_set_or_enqueue(ctx, edge.add_operand(), operand.value)
        copy_successor_probabilities(source, ctx.block)


def aarch64_select_instructions(
    source: MIFunction, policy: AArch64Policy
) -> MIFunction:
    """Preserve the incoming dependencies of ordinary integer transfers."""
    GenericPhase.SCALAR_CARRIERS.require(source, "aarch64_select_instructions")
    _check_leaf(source, before_legalization=False)
    if source.data_layout.index_size_bits() != 64:
        raise RefusedInputError(
            f"@{source.name}: AArch64 addresses need 64-bit indices"
        )
    ctx = isel_begin_function(Context, leaf_convention(source), source)
    ctx.function.policy = policy
    ctx.zero = ctx.entry.add_argument(FixedRegisterResult(r.R_XZR))
    arguments = iter(ctx.arguments)
    for arg, loc in zip(
        source.entry().arguments[1:],
        ctx.calling_convention.argument_locations,
        strict=True,
    ):
        if isinstance(loc, StackBlock):
            if arg.uses:
                ctx.value_map[arg] = _incoming(ctx, loc)
            continue
        selected = next(arguments)
        assert isinstance(selected.type, FixedRegisterResult)
        selected.type = boundary(source, arg, selected.type.register)
        ctx.value_map[arg] = selected
    if any(op.name is ops.I_Call for b in source.blocks for op in b):
        _save_link(ctx)
    _control_flow(ctx)
    while ctx.worklist:
        item = ctx.worklist.pop()
        assert isinstance(item, WorklistSSAValue)
        value = item.source_value
        result = ctx.value_map.get(value)
        if result is None:
            op = g.operation(value)
            ctx.block = isel_block(ctx, op.block)
            if op.name in CARRY_OPERATIONS:
                selected_value = _carry_value(ctx, value)
            else:
                selected_value = _RULES[op.name](ctx, op)
            if isinstance(selected_value, Forward):
                isel_set_or_enqueue(ctx, item.operand, selected_value.source_value)
                continue
            result = selected_value
            ctx.value_map[value] = result
        assert isinstance(result, Value)
        item.operand.set(result)
    assert source.module is not None
    _discard_unused_lifetimes(ctx.function)
    source.module.replace(source, ctx.function)
    return ctx.function
