"""Select the intrinsics that are one or two instructions on x86-64, or a
libm call, for x86/isel/__init__.py.

Bit counting uses LZCNT, TZCNT (BMI) and POPCNT where the policy's features
have them, and the baseline ISA otherwise. The forms follow LLVM's:

- `ctlz` is LZCNT, which counts the width for zero. An i8 is zero-extended
  and counted in 32 bits, less 24.
- Without LZCNT, `ctlz` is BSR, which leaves its destination alone for a
  zero source (the tied `fallback` operand), then XOR with width-1 turns the
  bit index into the count. A fallback of 2*width-1 makes that 64 for a zero
  i64. An i8 is zero-extended and counted in 32 bits.
- A single-use, poison-on-zero i32/i64 `ctlz` XOR width-1 selects BSR
  directly, unless the target has LZCNT with TuningFastLZCNT. The XOR's
  flags cannot be replaced by BSR's flags, which describe its source.
- `cttz` is TZCNT, or BSF with the width as fallback. For i8 and i16, a bit
  set just above the width ends the search there instead, in 32 bits.
- `ctpop` is POPCNT, of i8 and i16 zero-extended to 32 bits. Without POPCNT
  x86/isel/lower_generic.py has expanded it (isel/expand.py), and so it has
  every width but 8, 16, 32 and 64.
- `bswap` is BSWAP, or for i16 a rotation by eight.
- `bitreverse` uses a GFNI byte matrix or SSSE3 nibble lookups, with BSWAP
  for wider scalars. Without those features it swaps nibbles, pairs and
  individual bits with masks, shifts and OR.
- `{s,u}{add,sub,mul}.with.overflow` is the arithmetic instruction with SETO,
  or SETB for an unsigned sum or difference. The `{iN, i1}` result goes to
  `ISelContext.aggregate_parts` like any struct (`x86/isel/_isel_eh.py`).
  A select or branch on the overflow bit reads the instruction's flags
  with that condition instead (`_setcc_source()` in x86/isel/__init__.py):
  CMOVO, not SETO, TEST and CMOVNE.
- `trap` feeding `unreachable` through state is left to its `ud2`.
- `get.rounding` and `set.rounding` go through the x87 control word and
  MXCSR (`x86/isel/_isel_rounding.py`).
- `invariant.start` gives an unspecified pointer that only `invariant.end`
  reads, which is discarded (isel/discarded_intrinsics.py).
- `prefetch` of data is PREFETCHT0, T1, T2 or NTA by locality, and a write
  prefetch PREFETCHW where the CPU has it, as LLVM's patterns choose; in the
  state chain like a load. An instruction prefetch passes the state on, as
  LLVM drops it without PREFETCHI.
- `x86.bmi.bzhi.32`/`.64` is BZHI: only code compiled for BMI2 calls it.
- `x86.bmi.bextr.32`/`.64` is BEXTR, for code compiled for BMI.
- `x86.sse42.crc32.32.8`, `.32.16`, `.32.32` and `.64.64` are CRC32, with a
  load of the data of its width that only the call reads as the memory
  operand. It needs the `crc32` feature, as in LLVM. The 64-bit form leaves
  the upper half of its result zero (x86/extension_analysis.py).
- The cache, fence, wait and vector-state intrinsics, `x86.sse2.pause` and
  the like, are one instruction each in the state chain
  (x86/isel/_isel_cache_state.py).
- The other processor state: XSAVE, segment bases, transactions, the shadow
  stack and more (x86/isel/_isel_system.py).
- `x86.sse42.pcmp{e,i}str*128`, the string comparisons, are PCMPESTRI/M
  and PCMPISTRI/M (x86/isel/_isel_string_compare.py).
- `pdep` and `pext` are BMI2's PDEP and PEXT, of i8 and i16 in 32 bits as
  LLVM promotes them: PDEP deposits the low source bits at the mask's set
  bits, so mask bits above the width only fill result bits nobody reads;
  PEXT packs the selected bits from the bottom, and a stray mask bit above
  the width would land among the low ones, so its mask is zero-extended. A
  load of the mask of the full width that only the call reads is the
  memory operand. Without BMI2 x86/isel/lower_generic.py has expanded them
  (isel/expand.py).

Where zero is poison for `ctlz` or `cttz`, the fallback is an ARBITRARY value.
"""

from __future__ import annotations

from ir.ir import Block, Operation, Value
from isel import generic_ops
from isel import matchers as g
from isel.generic_ops import BuiltinCallProperties, MemoryAccessProperties
from isel.isel import (
    Forward,
    isel_map_state,
    isel_map_value,
    isel_parent,
)
from isel.lower_memops import is_volatile_memcpy
from llvm_ir.types import IntegerType, StructType, typ_double, typ_float
from llvm_ir.types import Type as LLVMType
from mir.arbitrary import is_arbitrary
from mir.mioperation import MIOperationName, new_mi_operation

from .. import isel
from ..gen import instructions as insn
from ..gen.features import X86Feature
from ..gen.registers import CLS_GR64
from ..operands import CCODE, add_address_op, add_reg_op, add_reg_res, add_state_res
from . import _isel_vectors
from ._isel_address import match_address
from ._isel_atomics import (
    is_atomic_bit_test,
    is_atomic_flag_test,
    select_atomic_bit_test,
    select_atomic_flag_test,
)
from ._isel_bswap import byte_swap
from ._isel_cache_state import is_cache_state_intrinsic, isel_cache_state
from ._isel_counters import COUNTER_INTRINSICS
from ._isel_rounding import select_rounding
from ._isel_string_compare import is_string_compare, isel_pcmpstr
from ._isel_system import is_system_intrinsic, isel_system
from .isel_context import X86ISel

# Intrinsics that are the libm function of the same name: `llvm.floor.f64`
# calls `floor`, `llvm.floor.f32` calls `floorf`.
_BSR = {16: insn.I_BSR16rr, 32: insn.I_BSR32rr, 64: insn.I_BSR64rr}
_BSF = {32: insn.I_BSF32rr, 64: insn.I_BSF64rr}
_LZCNT = {16: insn.I_LZCNT16rr, 32: insn.I_LZCNT32rr, 64: insn.I_LZCNT64rr}
_TZCNT = {32: insn.I_TZCNT32rr, 64: insn.I_TZCNT64rr}
_POPCNT = {32: insn.I_POPCNT32rr, 64: insn.I_POPCNT64rr}
# The forms reading their source from memory.
_COUNT_MEMORY_FORMS = {
    insn.I_LZCNT16rr: insn.I_LZCNT16rm,
    insn.I_LZCNT32rr: insn.I_LZCNT32rm,
    insn.I_LZCNT64rr: insn.I_LZCNT64rm,
    insn.I_TZCNT32rr: insn.I_TZCNT32rm,
    insn.I_TZCNT64rr: insn.I_TZCNT64rm,
    insn.I_POPCNT32rr: insn.I_POPCNT32rm,
    insn.I_POPCNT64rr: insn.I_POPCNT64rm,
}

# The instruction prefetch of each locality PREFETCHI has.
_PREFETCHI = {3: insn.I_PREFETCHIT0, 2: insn.I_PREFETCHIT1}
# The data prefetch of each locality, from none (0) to keep in all caches (3).
_PREFETCH = {
    0: insn.I_PREFETCHNTA,
    1: insn.I_PREFETCHT2,
    2: insn.I_PREFETCHT1,
    3: insn.I_PREFETCHT0,
}
_BZHI = {32: insn.I_BZHI32rr, 64: insn.I_BZHI64rr}
_BEXTR = {32: insn.I_BEXTR32rr, 64: insn.I_BEXTR64rr}
# PDEP and PEXT by register width, register and memory mask.
_DEPOSIT_EXTRACT = {
    ("pdep", 32): (insn.I_PDEP32rr, insn.I_PDEP32rm),
    ("pdep", 64): (insn.I_PDEP64rr, insn.I_PDEP64rm),
    ("pext", 32): (insn.I_PEXT32rr, insn.I_PEXT32rm),
    ("pext", 64): (insn.I_PEXT64rr, insn.I_PEXT64rm),
}
# CRC32 by `llvm.x86.sse42.crc32.<crc bits>.<data bits>`: the register and
# the memory form of the data operand.
_CRC32 = {
    "llvm.x86.sse42.crc32.32.8": (insn.I_CRC32r32r8, insn.I_CRC32r32m8, 8),
    "llvm.x86.sse42.crc32.32.16": (insn.I_CRC32r32r16, insn.I_CRC32r32m16, 16),
    "llvm.x86.sse42.crc32.32.32": (insn.I_CRC32r32r32, insn.I_CRC32r32m32, 32),
    "llvm.x86.sse42.crc32.64.64": (insn.I_CRC32r64r64, insn.I_CRC32r64m64, 64),
}

# The instruction and the condition of its overflow, by intrinsic and width.
_OVERFLOW: dict[str, tuple[dict[int, MIOperationName], CCODE]] = {
    "sadd": (
        {8: insn.I_ADD8rr, 16: insn.I_ADD16rr, 32: insn.I_ADD32rr, 64: insn.I_ADD64rr},
        CCODE.OVERFLOW,
    ),
    "uadd": (
        {8: insn.I_ADD8rr, 16: insn.I_ADD16rr, 32: insn.I_ADD32rr, 64: insn.I_ADD64rr},
        CCODE.BELOW,
    ),
    "ssub": (
        {8: insn.I_SUB8rr, 16: insn.I_SUB16rr, 32: insn.I_SUB32rr, 64: insn.I_SUB64rr},
        CCODE.OVERFLOW,
    ),
    "usub": (
        {8: insn.I_SUB8rr, 16: insn.I_SUB16rr, 32: insn.I_SUB32rr, 64: insn.I_SUB64rr},
        CCODE.BELOW,
    ),
    "smul": (
        {16: insn.I_IMUL16rr, 32: insn.I_IMUL32rr, 64: insn.I_IMUL64rr},
        CCODE.OVERFLOW,
    ),
    # MUL: the low half in RAX or EAX, OF set when the high half is not zero.
    "umul": ({32: insn.I_MUL32r, 64: insn.I_MUL64r}, CCODE.OVERFLOW),
}


def _integer_bits(source_type: LLVMType, name: str) -> int:
    if not isinstance(source_type, IntegerType) or source_type.bits not in (
        8,
        16,
        32,
        64,
    ):
        raise ValueError(f"Unsupported type in {name}: {source_type}")
    return source_type.bits


def _zero_is_poison(llvm_call: Operation, name: str) -> bool:
    flag = g.call_arguments(llvm_call)[1]
    if g.int_constant(flag) is None:
        raise ValueError(f"Invalid {name}: the zero flag is not a constant")
    return g.operation(flag).props(generic_ops.IConstProperties).value != 0


def _binary_immediate(
    op: MIOperationName, block: Block, value: Value, imm: int
) -> Value:
    operation = new_mi_operation(op, block, op.properties_type(src2=imm))
    add_reg_op(operation, op.OP_src1, value)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _bit_scan(
    ctx: X86ISel,
    op: MIOperationName,
    block: Block,
    source: Value,
    fallback: int | None,
) -> Value:
    """BSR or BSF of `source`, giving `fallback` for zero: an ARBITRARY value
    when None."""
    operation = new_mi_operation(op, block)
    fallback_value = (
        isel.isel_undef_value(CLS_GR64, block)
        if fallback is None
        else isel._isel_int_constant(ctx, fallback, 32)
    )
    add_reg_op(operation, op.OP_fallback, fallback_value)
    if g.is_selected(source, ctx.function):
        add_reg_op(operation, op.OP_src, source)
    else:
        isel._isel_reg_op(ctx, operation, op.OP_src, source)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _count(op: MIOperationName, block: Block, source: Value) -> Value:
    """LZCNT, TZCNT or POPCNT of `source`."""
    operation = new_mi_operation(op, block)
    add_reg_op(operation, op.OP_src1, source)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _count_value(
    ctx: X86ISel, llvm_call: Operation, op: MIOperationName, source_value: Value
) -> Value:
    """LZCNT, TZCNT or POPCNT of the call's argument `source_value`, which
    has the instruction's width, reading a load it alone uses from memory.
    A call in the state chain, one with operand bundles for instance, is
    left to its register form: the fold would have to move it to the load's
    state. llvm2mir takes the others off the chain by the attributes LLVM
    gives these intrinsics, also where a declaration omits them
    (llvm_ir/intrinsics.py)."""
    block = isel_parent(ctx, llvm_call)
    memory = _COUNT_MEMORY_FORMS[op]
    match = None
    if is_arbitrary(isel._state_input(ctx, llvm_call)):
        match = isel._match_load_address_operand(
            ctx, source_value, hoist_consumer=llvm_call
        )
    if match is not None:
        load, address = match
        bits = g.integer_bits(source_value)
        if (load.props(MemoryAccessProperties).memory_bits or bits) == bits:
            operation = new_mi_operation(memory, block)
            isel._isel_state_op(
                ctx, operation, memory.OP_state, isel._state_input(ctx, load)
            )
            isel._isel_address_op(ctx, operation, memory.OP_src1, address)
            isel_map_state(ctx, load, add_state_res(operation, memory.RES_state))
            result = add_reg_res(operation, memory.RES_dst)
            add_reg_res(operation, memory.RES_EFLAGS)
            return result
    return _count(op, block, _selected(ctx, source_value))


def _selected(ctx: X86ISel, source: Value) -> Value:
    if g.is_selected(source, ctx.function):
        return source
    value = isel._isel_value_now(ctx, source)
    assert value is not None
    return value


def _ctlz(ctx: X86ISel, llvm_call: Operation, name: str) -> Value:
    bits = _integer_bits(g.call_properties(llvm_call).function_type.return_type, name)
    block = isel_parent(ctx, llvm_call)
    source: Value = g.call_arguments(llvm_call)[0]
    if bits == 8:
        source = isel._isel_extended(ctx, block, source, 8, 32, signed=False)
    if X86Feature.FeatureLZCNT in ctx.policy.features:
        if bits != 8:
            return _count_value(ctx, llvm_call, _LZCNT[bits], source)
        count = _count(insn.I_LZCNT32rr, block, source)
        return _binary_immediate(insn.I_SUB32ri, block, count, 24)
    fallback = None if _zero_is_poison(llvm_call, name) else 2 * bits - 1
    index = _bit_scan(ctx, _BSR[32 if bits == 8 else bits], block, source, fallback)
    xor = insn.I_XOR64ri32 if bits == 64 else insn.I_XOR32ri
    return _binary_immediate(xor, block, index, bits - 1)


def select_bit_scan_index(ctx: X86ISel, xor: Operation) -> Value | None:
    """Fold a private poison-on-zero ctlz XOR width-1 to a BSR index.

    Keep LZCNT on targets that tune it faster than BSR, as LLVM does. BSR
    uses the existing tied ARBITRARY fallback: zero has no defined result.
    No flags of the XOR survive this fold; BSR's ZF describes its input.
    """
    bits = g.integer_bits(xor.results[0])
    if bits not in (32, 64) or (
        X86Feature.FeatureLZCNT in ctx.policy.features
        and X86Feature.TuningFastLZCNT in ctx.policy.features
    ):
        return None
    lhs, rhs = g.data_inputs(xor)
    for count, mask in ((lhs, rhs), (rhs, lhs)):
        if (
            g.int_constant(mask) != bits - 1
            or not g.matches(count, generic_ops.I_BuiltinCall)
            or g.integer_bits(count) != bits
            or len(g.data_uses(count)) != 1
        ):
            continue
        call = g.operation(count)
        name = f"llvm.ctlz.i{bits}"
        if (
            call.props(BuiltinCallProperties).callee_name != name
            or g.call_properties(call).bundles
            or not _zero_is_poison(call, name)
        ):
            continue
        source = g.call_arguments(call)[0]
        isel._isel_builtin_state(ctx, call)
        return _bit_scan(ctx, _BSR[bits], isel_parent(ctx, xor), source, None)
    return None


def _cttz(ctx: X86ISel, llvm_call: Operation, name: str) -> Value:
    bits = _integer_bits(g.call_properties(llvm_call).function_type.return_type, name)
    zero_is_poison = _zero_is_poison(llvm_call, name)
    tzcnt = X86Feature.FeatureBMI in ctx.policy.features
    block = isel_parent(ctx, llvm_call)
    source_value = g.call_arguments(llvm_call)[0]
    if bits >= 32:
        if tzcnt:
            return _count_value(ctx, llvm_call, _TZCNT[bits], source_value)
        fallback = None if zero_is_poison else bits
        return _bit_scan(ctx, _BSF[bits], block, source_value, fallback)
    # Whatever the register holds above the width lies above the lowest set
    # bit of a value that is not zero.
    source = _selected(ctx, source_value)
    if not zero_is_poison:
        source = _binary_immediate(insn.I_OR32ri, block, source, 1 << bits)
    if tzcnt:
        return _count(insn.I_TZCNT32rr, block, source)
    return _bit_scan(ctx, _BSF[32], block, source, None)


def _ctpop(ctx: X86ISel, llvm_call: Operation, name: str) -> Value:
    bits = _integer_bits(g.call_properties(llvm_call).function_type.return_type, name)
    if X86Feature.FeaturePOPCNT not in ctx.policy.features:
        raise ValueError(f"{name} without POPCNT has not been expanded")
    source: Value = g.call_arguments(llvm_call)[0]
    if bits >= 32:
        return _count_value(ctx, llvm_call, _POPCNT[bits], source)
    block = isel_parent(ctx, llvm_call)
    source = isel._isel_extended(ctx, block, source, bits, 32, signed=False)
    return _count(insn.I_POPCNT32rr, block, source)


def _bswap(ctx: X86ISel, llvm_call: Operation, name: str) -> Value:
    bits = _integer_bits(g.call_properties(llvm_call).function_type.return_type, name)
    (source_value,) = g.call_arguments(llvm_call)
    if bits == 8:
        raise ValueError(f"Invalid {name}")
    return byte_swap(ctx, llvm_call, source_value, bits)


def _combine(op: MIOperationName, block: Block, first: Value, second: Value) -> Value:
    operation = new_mi_operation(op, block)
    add_reg_op(operation, op.OP_src1, first)
    add_reg_op(operation, op.OP_src2, second)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _bitreverse(ctx: X86ISel, llvm_call: Operation, name: str) -> Value:
    bits = _integer_bits(g.call_properties(llvm_call).function_type.return_type, name)
    block = isel_parent(ctx, llvm_call)
    (source_value,) = g.call_arguments(llvm_call)
    if ctx.policy.features & (X86Feature.FeatureGFNI | X86Feature.FeatureSSSE3):
        # Move only the logical scalar bits; the rest of the XMM carrier
        # does not contribute to any observed byte.
        source = (
            byte_swap(ctx, llvm_call, source_value, bits) if bits > 8 else source_value
        )
        move = insn.I_MOV64toPQIrr if bits == 64 else insn.I_MOVDI2PDIrr
        value = isel._register_move(ctx, block, move, source)
        value = _isel_vectors.reverse_bits(ctx, block, value, 8)
        move = insn.I_MOVPQIto64rr if bits == 64 else insn.I_MOVPDI2DIrr
        return isel._register_move(ctx, block, move, value)
    if bits == 8:
        value = isel._isel_value_now(ctx, source_value)
        assert value is not None
    else:
        value = _bswap(ctx, llvm_call, name)
    wide = bits == 64
    shl = insn.I_SHL64ri if wide else insn.I_SHL32ri
    shr = insn.I_SHR64ri if wide else insn.I_SHR32ri
    or_ = insn.I_OR64rr if wide else insn.I_OR32rr
    # Swap nibbles, then pairs of bits, then bits:
    # ((v & m) << s) | ((v >> s) & m). The masks keep what the register
    # holds above a narrow value out of it.
    for shift, pattern in ((4, 0x0F), (2, 0x33), (1, 0x55)):
        mask = int.from_bytes(bytes([pattern]) * (bits // 8), "little")
        if wide:
            mask_value = isel._isel_int_constant(ctx, mask, 64)
            low = _combine(insn.I_AND64rr, block, value, mask_value)
        else:
            low = _binary_immediate(insn.I_AND32ri, block, value, mask)
        low = _binary_immediate(shl, block, low, shift)
        high = _binary_immediate(shr, block, value, shift)
        if wide:
            high = _combine(insn.I_AND64rr, block, high, mask_value)
        else:
            high = _binary_immediate(insn.I_AND32ri, block, high, mask)
        value = _combine(or_, block, low, high)
    return value


def _with_overflow(
    ctx: X86ISel, llvm_call: Operation, name: str, kind: str
) -> tuple[Value, Value]:
    source_type = g.call_properties(llvm_call).function_type.return_type
    if not isinstance(source_type, StructType) or len(source_type.contained_types) != 2:
        raise ValueError(f"Invalid {name}")
    bits = _integer_bits(source_type.contained_types[0], name)
    forms, condition = _OVERFLOW[kind]
    op = forms.get(bits)
    if op is None:
        raise ValueError(f"Unsupported width in {name}")
    block = isel_parent(ctx, llvm_call)
    first, second = g.call_arguments(llvm_call)
    operation = new_mi_operation(op, block)
    if op is insn.I_MUL64r:
        isel._isel_reg_op(ctx, operation, op.OP_RAX, first)
        isel._isel_reg_op(ctx, operation, op.OP_src1, second)
        value = add_reg_res(operation, op.RES_RAX)
        add_reg_res(operation, op.RES_RDX)
    elif op is insn.I_MUL32r:
        isel._isel_reg_op(ctx, operation, op.OP_EAX, first)
        isel._isel_reg_op(ctx, operation, op.OP_src1, second)
        value = add_reg_res(operation, op.RES_EAX)
        add_reg_res(operation, op.RES_EDX)
    else:
        isel._isel_reg_op(ctx, operation, op.OP_src1, first)
        isel._isel_reg_op(ctx, operation, op.OP_src2, second)
        value = add_reg_res(operation, op.RES_dst)
    flags = add_reg_res(operation, op.RES_EFLAGS)
    return value, isel._setcc(ctx, block, flags, condition)


def _prefetch(ctx: X86ISel, llvm_call: Operation, name: str) -> Value | Forward:
    """The state after `llvm.prefetch.p0(ptr, i32 rw, i32 locality, i32 data)`."""
    arguments = g.call_arguments(llvm_call)
    flags = [g.int_constant(argument) for argument in arguments[1:]]
    if name != "llvm.prefetch.p0" or len(flags) != 3:
        raise ValueError(f"Invalid prefetch intrinsic {name}")
    write, locality, data = flags
    if (
        write not in (0, 1)
        or locality is None
        or locality not in _PREFETCH
        or data not in (0, 1)
    ):
        raise ValueError(f"Invalid prefetch intrinsic {name}")
    if not data:
        # An instruction prefetch, at the two locality levels it has.
        if (
            X86Feature.FeaturePREFETCHI not in ctx.policy.features
            or locality not in _PREFETCHI
        ):
            return isel._isel_builtin_state(ctx, llvm_call)
        op = _PREFETCHI[locality]
        spec = op.OP_src
    elif write and X86Feature.FeaturePRFCHW in ctx.policy.features:
        op, spec = insn.I_PREFETCHW, insn.I_PREFETCHW.OP_addr
    else:
        op = _PREFETCH[locality]
        spec = op.OP_src
    operation = new_mi_operation(op, isel_parent(ctx, llvm_call))
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, llvm_call))
    address = match_address(
        arguments[0], ctx.data_layout, protected=ctx.protected_addresses
    )
    isel._isel_address_op(ctx, operation, spec, address)
    state = add_state_res(operation, op.RES_state)
    isel_map_state(ctx, llvm_call, state)
    return state


def _stack_protector(ctx: X86ISel, llvm_call: Operation) -> Value:
    """The state after `llvm.stackprotector(ptr guard, ptr slot)`: the store
    of the guard into its slot, a static alloca, which frame layout then
    puts above the other locals (llvm_transform/stack_protector.py)."""
    guard, slot = g.call_arguments(llvm_call)
    if not isel._is_static_alloca(ctx, slot):
        raise ValueError("llvm.stackprotector requires a static alloca slot")
    stack_object = isel._alloca_slot(ctx, g.operation(slot))
    stack_object.protector = True
    op = insn.I_MOV64mr
    operation = new_mi_operation(op, isel_parent(ctx, llvm_call))
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, llvm_call))
    isel._isel_reg_op(ctx, operation, op.OP_src, guard)
    add_address_op(
        operation, op.OP_dst, isel._stack_address(stack_object), None, None, 0
    )
    state = add_state_res(operation, op.RES_state)
    isel_map_state(ctx, llvm_call, state)
    return state


def _bzhi(ctx: X86ISel, llvm_call: Operation, name: str) -> Value:
    """`llvm.x86.bmi.bzhi.N(src, index)`: `src` with the bits from `index` up
    cleared."""
    bits = _integer_bits(g.call_properties(llvm_call).function_type.return_type, name)
    if bits not in _BZHI:
        raise ValueError(f"Invalid bzhi intrinsic {name}")
    source, index = (_selected(ctx, v) for v in g.call_arguments(llvm_call))
    return _combine(_BZHI[bits], isel_parent(ctx, llvm_call), source, index)


def _bextr(ctx: X86ISel, llvm_call: Operation, name: str) -> Value:
    """`llvm.x86.bmi.bextr.N(src, control)`: the field of `src` that
    `control` places, its start in bits 0-7 and its length in bits 8-15."""
    bits = _integer_bits(g.call_properties(llvm_call).function_type.return_type, name)
    if bits not in _BEXTR:
        raise ValueError(f"Invalid bextr intrinsic {name}")
    source, control = (_selected(ctx, v) for v in g.call_arguments(llvm_call))
    return _combine(_BEXTR[bits], isel_parent(ctx, llvm_call), source, control)


def _deposit_extract(ctx: X86ISel, llvm_call: Operation, name: str, base: str) -> Value:
    """`llvm.pdep.iN(src, mask)` or `llvm.pext.iN(src, mask)`."""
    bits = _integer_bits(g.call_properties(llvm_call).function_type.return_type, name)
    if (
        name != f"llvm.{base}.i{bits}"
        or X86Feature.FeatureBMI2 not in ctx.policy.features
    ):
        raise ValueError(f"Invalid {base} intrinsic {name}")
    block = isel_parent(ctx, llvm_call)
    source, mask = g.call_arguments(llvm_call)
    register, memory = _DEPOSIT_EXTRACT[base, max(bits, 32)]
    match = None
    if bits in (32, 64) and is_arbitrary(isel._state_input(ctx, llvm_call)):
        match = isel._match_load_address_operand(ctx, mask, hoist_consumer=llvm_call)
    if match is not None:
        load, address = match
        if (load.props(MemoryAccessProperties).memory_bits or bits) == bits:
            operation = new_mi_operation(memory, block)
            isel._isel_state_op(
                ctx, operation, memory.OP_state, isel._state_input(ctx, load)
            )
            isel._isel_reg_op(ctx, operation, memory.OP_src1, source)
            isel._isel_address_op(ctx, operation, memory.OP_src2, address)
            isel_map_state(ctx, load, add_state_res(operation, memory.RES_state))
            return add_reg_res(operation, memory.RES_dst)
    if base == "pext" and bits < 32:
        selected_mask = isel._isel_extended(ctx, block, mask, bits, 32, signed=False)
    else:
        selected_mask = _selected(ctx, mask)
    operation = new_mi_operation(register, block)
    add_reg_op(operation, register.OP_src1, _selected(ctx, source))
    add_reg_op(operation, register.OP_src2, selected_mask)
    return add_reg_res(operation, register.RES_dst)


def _crc32(ctx: X86ISel, llvm_call: Operation, name: str) -> Value:
    """`llvm.x86.sse42.crc32.N.M(crc, data)`: CRC32, the CRC-32C of `data`
    continuing `crc`, with a load of the data that only the call reads as
    the memory operand. LLVM selects it with the `crc32` feature only, which
    `-msse4.2` brings; without it there is no fallback."""
    register, memory, bits = _CRC32[name]
    if X86Feature.FeatureCRC32 not in ctx.policy.features:
        raise ValueError(f"{name} requires the crc32 target feature")
    block = isel_parent(ctx, llvm_call)
    crc, data = g.call_arguments(llvm_call)
    # LLVM's x86 intrinsics are not `speculatable`, so llvm2mir keeps the call
    # in the state chain; CRC32 has no effects, so it moves to the load's
    # state as the hoisted consumer, and the call passes its state on.
    match = isel._match_load_address_operand(ctx, data, hoist_consumer=llvm_call)
    if match is not None:
        load, address = match
        if (load.props(MemoryAccessProperties).memory_bits or bits) == bits:
            operation = new_mi_operation(memory, block)
            isel._isel_state_op(
                ctx, operation, memory.OP_state, isel._state_input(ctx, load)
            )
            isel._isel_reg_op(ctx, operation, memory.OP_src1, crc)
            isel._isel_address_op(ctx, operation, memory.OP_src2, address)
            isel_map_state(ctx, load, add_state_res(operation, memory.RES_state))
            return add_reg_res(operation, memory.RES_dst)
    operation = new_mi_operation(register, block)
    add_reg_op(operation, register.OP_src1, _selected(ctx, crc))
    add_reg_op(operation, register.OP_src2, _selected(ctx, data))
    return add_reg_res(operation, register.RES_dst)


_RDRAND = {
    "llvm.x86.rdrand.16": insn.I_RDRAND16r,
    "llvm.x86.rdrand.32": insn.I_RDRAND32r,
    "llvm.x86.rdrand.64": insn.I_RDRAND64r,
    "llvm.x86.rdseed.16": insn.I_RDSEED16r,
    "llvm.x86.rdseed.32": insn.I_RDSEED32r,
    "llvm.x86.rdseed.64": insn.I_RDSEED64r,
}


def isel_rdrand(ctx: X86ISel, call: Operation, name: str) -> Value:
    """Read one hardware random value or seed and return success as a
    zero-extended CF."""
    feature, spelling = (
        (X86Feature.FeatureRDSEED, "rdseed")
        if name.startswith("llvm.x86.rdseed.")
        else (X86Feature.FeatureRDRAND, "rdrnd")
    )
    if feature not in ctx.policy.features:
        raise ValueError(f"{name} requires {spelling}")
    block = isel_parent(ctx, call)
    op = _RDRAND[name]
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
    state = add_state_res(operation, op.RES_state)
    value = add_reg_res(operation, op.RES_dst)
    flags = add_reg_res(operation, op.RES_EFLAGS)
    ctx.aggregate_parts[g.result_value(call)] = (
        value,
        isel._setcc(ctx, block, flags, CCODE.CARRY),
    )
    isel_map_state(ctx, call, state)
    return state


def isel_sse2_maskmov_dqu(ctx: X86ISel, call: Operation) -> Value:
    """Store the enabled bytes, with the destination in RDI."""
    if X86Feature.FeatureSSE2 not in ctx.policy.features:
        raise ValueError("llvm.x86.sse2.maskmov.dqu requires sse2")
    op = (
        insn.I_VMASKMOVDQU64
        if X86Feature.FeatureAVX in ctx.policy.features
        else insn.I_MASKMOVDQU64
    )
    source, mask, address = g.call_arguments(call)
    operation = new_mi_operation(op, isel_parent(ctx, call))
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
    isel._isel_reg_op(ctx, operation, op.OP_RDI, address)
    isel._isel_reg_op(ctx, operation, op.OP_src, source)
    isel._isel_reg_op(ctx, operation, op.OP_mask, mask)
    state = add_state_res(operation, op.RES_state)
    isel_map_state(ctx, call, state)
    return state


def _volatile_memcpy(ctx: X86ISel, call: Operation) -> Value:
    """Keep the byte reads and writes in the state chain, even for a variable size."""
    destination, source, length, _volatile = g.call_arguments(call)
    block = isel_parent(ctx, call)
    bits = isel._gpr_bits(length)
    count = (
        isel._isel_extended(ctx, block, length, bits, 64, signed=False)
        if bits < 64
        else _selected(ctx, length)
    )
    op = insn.I_REP_MOVSB_64
    operation = new_mi_operation(op, block)
    isel._isel_state_op(ctx, operation, op.OP_state, isel._state_input(ctx, call))
    add_reg_op(operation, op.OP_RCX, count)
    isel._isel_reg_op(ctx, operation, op.OP_RDI, destination)
    isel._isel_reg_op(ctx, operation, op.OP_RSI, source)
    state = add_state_res(operation, op.RES_state)
    for result in (op.RES_RCX, op.RES_RDI, op.RES_RSI):
        add_reg_res(operation, result)
    isel_map_state(ctx, call, state)
    return state


_ROUND_TO_INTEGER = {
    (typ_float, 32): (insn.I_CVTSS2SIrr, insn.I_VCVTSS2SIrr),
    (typ_float, 64): (insn.I_CVTSS2SI64rr, insn.I_VCVTSS2SI64rr),
    (typ_double, 32): (insn.I_CVTSD2SIrr, insn.I_VCVTSD2SIrr),
    (typ_double, 64): (insn.I_CVTSD2SI64rr, insn.I_VCVTSD2SI64rr),
}


def _round_to_integer(ctx: X86ISel, call: Operation) -> tuple[Value, Value]:
    """LRINT and LLRINT use MXCSR rounding, unlike truncating FP casts."""
    (source,) = g.call_arguments(call)
    typ = g.call_properties(call).function_type.return_type
    if (
        not isinstance(typ, IntegerType)
        or (g.value_type(source), typ.bits) not in _ROUND_TO_INTEGER
    ):
        raise ValueError("Unsupported scalar lrint/llrint type")
    legacy, vex = _ROUND_TO_INTEGER[g.value_type(source), typ.bits]
    opcode = vex if X86Feature.FeatureAVX in ctx.policy.features else legacy
    operation = new_mi_operation(opcode, isel_parent(ctx, call))
    isel._isel_state_op(ctx, operation, opcode.OP_state, isel._state_input(ctx, call))
    isel._isel_reg_op(ctx, operation, opcode.OP_src, source)
    state = add_state_res(operation, opcode.RES_state)
    result = add_reg_res(operation, opcode.RES_dst)
    isel_map_state(ctx, call, state)
    isel_map_value(ctx, call, result)
    return state, result


def select_intrinsic(
    ctx: X86ISel, llvm_call: Operation, name: str
) -> tuple[Value | Forward, Value | None] | None:
    """The state and value of the intrinsic `name`, or None when it is not
    one of this module's."""
    if (counter := COUNTER_INTRINSICS.get(name)) is not None:
        return counter(ctx, llvm_call)
    if is_cache_state_intrinsic(name):
        return isel_cache_state(ctx, llvm_call, name)
    if is_system_intrinsic(name):
        return isel_system(ctx, llvm_call, name)
    if is_atomic_bit_test(name):
        return select_atomic_bit_test(ctx, llvm_call)
    if is_atomic_flag_test(name):
        return select_atomic_flag_test(ctx, llvm_call)
    if name in _RDRAND:
        if (state := ctx.state_map.get(llvm_call)) is not None:
            assert isinstance(state, Value)
            return state, None
        return isel_rdrand(ctx, llvm_call, name), None
    if name == "llvm.x86.sse2.maskmov.dqu":
        return isel_sse2_maskmov_dqu(ctx, llvm_call), None
    if name.startswith("llvm.memcpy.") and is_volatile_memcpy(llvm_call, 64):
        return _volatile_memcpy(ctx, llvm_call), None
    parts = name.split(".")
    base = parts[1] if len(parts) > 1 else ""
    if base in ("ctlz", "cttz", "ctpop", "bswap", "bitreverse"):
        select = {
            "ctlz": _ctlz,
            "cttz": _cttz,
            "ctpop": _ctpop,
            "bswap": _bswap,
            "bitreverse": _bitreverse,
        }[base]
        result = select(ctx, llvm_call, name)
    elif base in ("lrint", "llrint"):
        return _round_to_integer(ctx, llvm_call)
    elif base in _OVERFLOW and parts[2:4] == ["with", "overflow"]:
        if g.result_value(llvm_call) not in ctx.aggregate_parts:
            ctx.aggregate_parts[g.result_value(llvm_call)] = _with_overflow(
                ctx, llvm_call, name, base
            )
        return isel._isel_builtin_state(ctx, llvm_call), None
    elif base == "trap":
        terminator = llvm_call.block.terminator()
        if (
            terminator.name is not generic_ops.I_Unreachable
            or isel._state_input(ctx, terminator) is not llvm_call.results[-1]
        ):
            raise ValueError("llvm.trap requires unreachable consuming its state")
        return isel._isel_builtin_state(ctx, llvm_call), None
    elif base in ("get", "set") and parts[2:] == ["rounding"]:
        return select_rounding(ctx, llvm_call, name)
    elif base == "invariant" and parts[2:3] == ["start"]:
        result = isel.isel_undef_value(CLS_GR64, isel_parent(ctx, llvm_call))
    elif base == "prefetch":
        return _prefetch(ctx, llvm_call, name), None
    elif name == "llvm.stackprotector":
        return _stack_protector(ctx, llvm_call), None
    elif name in ("llvm.x86.bmi.bzhi.32", "llvm.x86.bmi.bzhi.64"):
        result = _bzhi(ctx, llvm_call, name)
    elif name in ("llvm.x86.bmi.bextr.32", "llvm.x86.bmi.bextr.64"):
        result = _bextr(ctx, llvm_call, name)
    elif base in ("pdep", "pext"):
        result = _deposit_extract(ctx, llvm_call, name, base)
    elif name in _CRC32:
        result = _crc32(ctx, llvm_call, name)
    elif is_string_compare(name):
        result = isel_pcmpstr(ctx, llvm_call, name)
    else:
        return None
    isel_map_value(ctx, llvm_call, result)
    return isel._isel_builtin_state(ctx, llvm_call), result
