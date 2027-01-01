from __future__ import annotations

from collections.abc import Callable, Sequence
from copy import copy
from dataclasses import dataclass, field, replace
from functools import partial
from math import gcd
from typing import Never, cast

from graph.dfs import postorder as postorder
from graph.loops import Loop, LoopInfo, compute_loopinfo
from ir.ir import (
    INVALID_BLOCK,
    INVALID_VALUE,
    TERMINATOR,
    Block,
    BlockEdge,
    BlockEdgeOperand,
    Operand,
    Operation,
    OperationName,
    OpOperand,
    Type,
    Value,
)
from ir.ir import (
    predecessor_blocks as predecessor_blocks,
)
from ir.ir import (
    successor_blocks as successor_blocks,
)
from ir.mutate import invalidate_operation, replace_uses_with
from ir.print import format_operation_name
from isel import dynamic_stack, generic_ops
from isel import matchers as g
from isel.alloca_lifetime import reachable_states, scoped_lifetime
from isel.branch_conditions import logical_parts
from isel.call_signature import call_argument_attributes, call_argument_types
from isel.calling_convention import CallingConvention, StackBlock
from isel.calls import callee_name
from isel.discarded_intrinsics import is_discarded_intrinsic, is_lifetime_marker
from isel.exceptions import function_exceptions
from isel.extensions import ExtensionKind
from isel.generic_analysis.bounds import dominated_upper_bound, unsigned_upper_bound
from isel.generic_analysis.demanded_bits import demanded_low_bits, signed_low_bits
from isel.generic_ext_ops import (
    I_FMA,
    FMAProperties,
    I_BitTest,
    I_ExtractInteger,
    I_Gather,
    I_JumpTable,
    I_PtrAdd,
    I_Scatter,
    I_SExtInReg,
    I_UMulHigh,
    I_WideCompare,
    I_ZExtInReg,
)
from isel.generic_ops import (
    AllocaProperties,
    BuiltinCallProperties,
    CompareProperties,
    LegalizedScalarType,
    LLVMValueType,
    MemoryAccessProperties,
)
from isel.generic_ops import (
    CallProperties as CallProperties,
)
from isel.half_bits import HALF_TYPES
from isel.isel import (
    Forward,
    WorklistSSAValue,
    WorklistStateValue,
    isel_add_callee_save_return_operands,
    isel_begin_function,
    isel_block,
    isel_enqueue_state_value,
    isel_enqueue_terminator,
    isel_map_state,
    isel_map_value,
    isel_parent,
    isel_set,
    isel_set_or_enqueue,
    make_operand_constraint,
)
from isel.legalize import known_extended
from isel.lower_memops import plan_memory_accesses
from isel.magic_division import (
    bounded_unsigned_division,
    exact_division,
    is_power_of_two,
    signed_division,
    unsigned_division,
)
from isel.masked_memory import MaskedKind, masked_kind
from isel.memory_disambiguate import address_difference, memory_address
from isel.mir_state import (
    contract_load_state,
    load_fold_crosses_barrier,
    load_fold_would_cycle,
    sink_load_state,
    standing_states,
)
from isel.phases import GenericPhase
from isel.pool_entries import pool_name_prefix
from isel.tail_calls import (
    is_musttail,
    last_call,
    musttail_error,
    tail_call_obstacle,
)
from isel.unread_loads import unordered_load
from llvm_ir.constants import BlockAddress as LLVMBlockAddress
from llvm_ir.constants import Constant as LLVMConstant
from llvm_ir.constants import ConstantFP as LLVMConstantFP
from llvm_ir.constants import UndefValue as LLVMUndefValue
from llvm_ir.float_format import FORMATS, FloatClass, decode
from llvm_ir.function import Function as LLVMFunction
from llvm_ir.globals import GlobalValue as LLVMGlobalValue
from llvm_ir.globals import GlobalVariable as LLVMGlobalVariable
from llvm_ir.instructions import (
    FLAG_DISJOINT,
    FLAG_EXACT,
    FLAG_NNEG,
    FLAG_NUW,
    TailCallKind,
)
from llvm_ir.instructions import Predicate as LLVMPredicate
from llvm_ir.target import ObjectFormat
from llvm_ir.types import FunctionType as LLVMFunctionType
from llvm_ir.types import IntegerType as LLVMIntegerType
from llvm_ir.types import PointerType as LLVMPointerType
from llvm_ir.types import Type as LLVMType
from llvm_ir.types import VectorType as LLVMVectorType
from llvm_ir.types import typ_double, typ_float, typ_fp128, typ_x86_fp80
from llvm_ir.types import typ_void as llvm_typ_void
from mir.arbitrary import (
    ARBITRARY,
    ARBITRARY_STATE,
    ArbitraryProperties,
    is_arbitrary,
    is_arbitrary_instance,
    new_arbitrary,
)
from mir.block_address import constant_block_address_symbol
from mir.dead_arguments import remove_unused_block_arguments
from mir.definition_order import definition_order, sort_incoming_edges
from mir.infinite_loops import LOOP_INFINITE
from mir.mifunction import (
    DYNAMIC_STACK,
    MIFunction,
    copy_successor_probabilities,
    is_abnormal_entry,
    is_landing_pad,
)
from mir.mifunction import (
    get_value_name as get_value_name,
)
from mir.mifunction import (
    set_successor_probabilities as set_successor_probabilities,
)
from mir.mifunction import (
    set_value_name as set_value_name,
)
from mir.mifunction import (
    successor_probabilities as successor_probabilities,
)
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    MIOperandSpec,
    MIOperation,
    MIOperationName,
    MIOperationProperties,
    OperandConstraintType,
    ReadRegister,
    ReadState,
    RegisterClassOperand,
    RegisterClassResult,
    RegisterValueType,
    WriteRegister,
    add_mi_operand,
    new_mi_operation,
    operand_constraints,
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
from mir.mistate import StateType as StateType
from mir.pseudo_probe import call_probe, set_call_probe
from mir.registers import Register, RegisterClass, assigned_register
from mir.returns_twice import ABNORMAL_DISPATCH, is_dispatch
from mir.symbol import SymbolName
from passes.refusal import RefusedInputError
from x86 import fp80_call
from x86.division import (
    I_DIV64r_FAST32,
    I_DIV64r_GUARDED,
    I_DIV64r_SHORT_DIVIDEND,
    I_IDIV64r_GUARDED,
)
from x86.isel.abi_phases import ABIPlan
from x86.isel.legalize import EXTENDING_LOAD_FORMS, prune_constant_pool
from x86.policy import X86Policy, decide_frame_pointer
from x86.traits import MAY_STORE

from .. import vex
from ..callee_saves import PUSH_ORDER
from ..calling_convention import (
    FP_PARAMETER_REGS,
    GR_PARAMETER_REGS,
    VECTOR_PARAMETER_REGS,
    decide_calling_conv,
    memory_arguments,
    memory_pieces,
    nest_index,
    sret_index,
)
from ..extension_analysis import KnownExtensions, x86_extension_rule
from ..frame import STACK_ALIGNMENT, stack_addresses
from ..gen import instructions as x86_instructions
from ..gen.features import X86Feature
from ..gen.instructions import (
    I_CDQ,
    I_CQO,
    I_JCC_1,
    I_JMP_1,
    I_REP_MOVSQ_64,
    I_RET64,
    I_TRAP,
    I_ADD32ri,
    I_ADD32rm,
    I_ADD32rr,
    I_ADD64ri32,
    I_ADD64rm,
    I_ADD64rr,
    I_ADDSDrm,
    I_ADDSDrr,
    I_ADDSSrm,
    I_ADDSSrr,
    I_AND32ri,
    I_AND32rm,
    I_AND32rr,
    I_AND64ri32,
    I_AND64rm,
    I_AND64rr,
    I_ANDN32rm,
    I_ANDN32rr,
    I_ANDN64rm,
    I_ANDN64rr,
    I_ANDPSrr,
    I_BT32ri8,
    I_BT32rr,
    I_BT64ri8,
    I_BT64rr,
    I_CALL64m,
    I_CALL64m_INVOKE,
    I_CALL64pcrel32,
    I_CALL64pcrel32_INVOKE,
    I_CALL64r,
    I_CALL64r_INVOKE,
    I_CMOV32rr,
    I_CMOV64rr,
    I_CMP8mi,
    I_CMP8mr,
    I_CMP8ri,
    I_CMP8rm,
    I_CMP8rr,
    I_CMP16mi,
    I_CMP16mr,
    I_CMP16ri,
    I_CMP16rm,
    I_CMP16rr,
    I_CMP32mi,
    I_CMP32mr,
    I_CMP32ri,
    I_CMP32rm,
    I_CMP32rr,
    I_CMP64mi32,
    I_CMP64mr,
    I_CMP64ri32,
    I_CMP64rm,
    I_CMP64rr,
    I_CVTSD2SSrr,
    I_CVTSI2SDrr,
    I_CVTSI2SSrr,
    I_CVTSI642SDrr,
    I_CVTSI642SSrr,
    I_CVTSS2SDrr,
    I_CVTTSD2SI64rr,
    I_CVTTSD2SIrr,
    I_CVTTSS2SI64rr,
    I_CVTTSS2SIrr,
    I_DIV32r,
    I_DIV64r,
    I_DIVSDrm,
    I_DIVSDrr,
    I_DIVSSrm,
    I_DIVSSrr,
    I_IDIV32r,
    I_IDIV64r,
    I_IMUL32rm,
    I_IMUL32rmi,
    I_IMUL32rr,
    I_IMUL32rri,
    I_IMUL64r,
    I_IMUL64rm,
    I_IMUL64rmi32,
    I_IMUL64rr,
    I_IMUL64rri32,
    I_JMP64m,
    I_JMP64r,
    I_LEA64_32r,
    I_LEA64r,
    I_MOV8mi,
    I_MOV8mr,
    I_MOV16mi,
    I_MOV16mr,
    I_MOV32mi,
    I_MOV32mr,
    I_MOV32ri,
    I_MOV32rm,
    I_MOV32rr,
    I_MOV64mi32,
    I_MOV64mr,
    I_MOV64ri,
    I_MOV64ri32,
    I_MOV64rm,
    I_MOV64rr,
    I_MOV64toPQIrr,
    I_MOVDI2PDIrr,
    I_MOVPDI2DIrr,
    I_MOVPQIto64rr,
    I_MOVSDmr,
    I_MOVSDrm,
    I_MOVSSmr,
    I_MOVSSrm,
    I_MOVSX32rm8,
    I_MOVSX32rm16,
    I_MOVSX32rr8,
    I_MOVSX32rr16,
    I_MOVSX64rm8,
    I_MOVSX64rm16,
    I_MOVSX64rm32,
    I_MOVSX64rr8,
    I_MOVSX64rr16,
    I_MOVSX64rr32,
    I_MOVUPSmr,
    I_MOVUPSrm,
    I_MOVZX32rm8,
    I_MOVZX32rm16,
    I_MOVZX32rr8,
    I_MOVZX32rr16,
    I_MUL64r,
    I_MULSDrm,
    I_MULSDrr,
    I_MULSSrm,
    I_MULSSrr,
    I_NEG8r,
    I_NEG32r,
    I_NEG64r,
    I_NOT32r,
    I_NOT64r,
    I_OR32ri,
    I_OR32rm,
    I_OR32rr,
    I_OR64ri32,
    I_OR64rm,
    I_OR64rr,
    I_ORPSrr,
    I_ROL8rCL,
    I_ROL8ri,
    I_ROL16rCL,
    I_ROL16ri,
    I_ROL32rCL,
    I_ROL32ri,
    I_ROL64rCL,
    I_ROL64ri,
    I_ROR8rCL,
    I_ROR8ri,
    I_ROR16rCL,
    I_ROR16ri,
    I_ROR32rCL,
    I_ROR32ri,
    I_ROR64rCL,
    I_ROR64ri,
    I_ROUNDSDri,
    I_ROUNDSSri,
    I_SAR32rCL,
    I_SAR32ri,
    I_SAR64rCL,
    I_SAR64ri,
    I_SBB64ri32,
    I_SETCCr,
    I_SHL32rCL,
    I_SHL32ri,
    I_SHL64rCL,
    I_SHL64ri,
    I_SHLD16rrCL,
    I_SHLD16rri8,
    I_SHLD32rrCL,
    I_SHLD32rri8,
    I_SHLD64rrCL,
    I_SHLD64rri8,
    I_SHR32rCL,
    I_SHR32ri,
    I_SHR64rCL,
    I_SHR64ri,
    I_SHRD16rrCL,
    I_SHRD16rri8,
    I_SHRD32rrCL,
    I_SHRD32rri8,
    I_SHRD64rrCL,
    I_SHRD64rri8,
    I_SQRTSDr,
    I_SQRTSSr,
    I_SUB32ri,
    I_SUB32rm,
    I_SUB32rr,
    I_SUB64ri32,
    I_SUB64rm,
    I_SUB64rr,
    I_SUBSDrm,
    I_SUBSDrr,
    I_SUBSSrm,
    I_SUBSSrr,
    I_TAILJMPd64,
    I_TAILJMPm64,
    I_TAILJMPr64,
    I_TEST8mi,
    I_TEST8mr,
    I_TEST8ri,
    I_TEST8rr,
    I_TEST16mi,
    I_TEST16mr,
    I_TEST16ri,
    I_TEST16rr,
    I_TEST32mi,
    I_TEST32mr,
    I_TEST32ri,
    I_TEST32rr,
    I_TEST64mi32,
    I_TEST64mr,
    I_TEST64ri32,
    I_TEST64rr,
    I_UCOMISDrm,
    I_UCOMISDrr,
    I_UCOMISSrm,
    I_UCOMISSrr,
    I_XOR32ri,
    I_XOR32rm,
    I_XOR32rr,
    I_XOR64ri32,
    I_XOR64rm,
    I_XOR64rr,
    I_XORPSrr,
    SETCCrProperties,
)
from ..gen.registers import (
    CLS_GR64,
    CLS_GR64_TC,
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
    CLS_VR512,
    R_CL,
    R_R10,
    R_RAX,
    R_RCX,
    R_RDX,
    R_RIP,
    R_RSP,
    X86SubReg,
)
from ..generic_ops import (
    I_CmpXchgPair,
    I_FloatAbs,
    I_FloatAnd,
    I_FloatNeg,
    I_FloatOr,
    I_FloatSign,
    I_FP80FromBits,
    I_FP80HighBits,
    I_FP80LowBits,
    I_FPToUI64,
    I_ThreadPointer,
    I_TLSAddress,
    I_TLSDescriptor,
    I_TLSModuleBase,
    I_TLSOffset,
    I_TLVAddress,
)
from ..instruction_lists import (
    FMA_FORMS,
    INT_TO_FP_MEMORY_FORMS,
    ROUNDING_IMMEDIATES,
    VEX_INT_MEMORY_CONVERSIONS,
    flag_producer_kind,
)
from ..lifetime import LIFETIME_END, LIFETIME_START, discard_unused_lifetimes
from ..mutate import make_jump as make_jump
from ..mutate import negate_ccode
from ..operands import (
    CCODE,
    CCODE_INVERTED,
    SEGMENT_ADDRESS_SPACES,
    AddressOperand,
    AddressProperties,
    ConstantAddress,
    MemorySourceProperties,
    RelocationType,
    Segment,
    add_address_op,
    add_high_byte_op,
    add_reg_op,
    add_reg_res,
    add_reg_res_direct,
    add_state_op,
    add_state_res,
    adjust_register_operand,
    ccode_needs_parity,
)
from ..trap import I_TRAP_KEEP, I_UNREACHABLE, I_UNREACHABLE_KEEP
from . import (
    _isel_atomics,
    _isel_bswap,
    _isel_carry,
    _isel_dynamic_stack,
    _isel_eh,
    _isel_fp80,
    _isel_fp_select,
    _isel_frame_intrinsics,
    _isel_gather,
    _isel_inline_asm,
    _isel_intrinsics,
    _isel_simd,
    _isel_switch,
    _isel_tls,
    _isel_vectors,
)
from ._isel_address import (
    AddressMatch,
    latency_address_folds,
    match_address,
    protected_addresses,
    selected_displacement_base,
    selected_stack_address,
)
from .compress_expand import compress_expand
from .divrem import division_pairs
from .isel_context import VarArgs, X86ISel
from .memops import memory_lowering_policy
from .scatter_intrinsics import SCATTER_INTRINSICS
from .simd_intrinsics import SIMD_INTRINSICS
from .vector import (
    TRUNCATING_STORES,
    require_vector_features,
    vector_bits,
    vector_register_bits,
)


def _isel_reg_op_direct(
    ctx: X86ISel,
    operation: MIOperation,
    constraint: OperandConstraintType,
    source_value: Value,
) -> OpOperand:
    assert isinstance(source_value, Value)
    adjust_register_operand(constraint)
    operand = add_mi_operand(operation, constraint)
    isel_set_or_enqueue(ctx, operand, source_value)
    return operand


def _isel_reg_op(
    ctx: X86ISel,
    operation: MIOperation,
    operand_spec: MIOperandSpec,
    source_value: Value,
) -> OpOperand:
    assert isinstance(operand_spec, ReadRegister)
    assert operand_spec.operand_index == len(operation.operands)
    type = make_operand_constraint(operand_spec.constraint)
    return _isel_reg_op_direct(ctx, operation, type, source_value)


def _isel_constrained_register(
    ctx: X86ISel, block: Block, source: Value, register_class: RegisterClass
) -> Value:
    """Copy into a class that need not overlap the source's fixed register.

    Tail targets must leave callee-saved registers before the epilogue pops
    them. A class constraint alone cannot read an inline-asm result fixed in
    such a register; the explicit copy provides that transition. The combiner
    removes it where the jump passes the target on as an argument
    (`_combine_tail_target()`).
    """
    move = new_mi_operation(I_MOV64rr, block)
    _isel_reg_op(ctx, move, I_MOV64rr.OP_src, source)
    return add_reg_res_direct(move, RegisterClassResult(register_class))


def _isel_stack_address(
    ctx: X86ISel, value: Value | None, offset: int, segment: Segment | None
) -> ConstantAddress | None:
    """A generic alloca or an already mapped frame-object address."""
    if value is None:
        return None
    if _is_static_alloca(ctx, value):
        return _stack_address(_alloca_slot(ctx, g.operation(value)), offset)
    if segment is not None:
        return None
    selected = value if g.is_selected(value, ctx.function) else ctx.value_map.get(value)
    return (
        selected_stack_address(selected, offset)
        if isinstance(selected, Value)
        else None
    )


# LLVM's small code model leaves headroom for offsets within an object.
_SMALL_SYMBOL_OFFSET = 16 * 1024 * 1024


def _static_indexed_address(address: AddressMatch) -> AddressMatch:
    """Move a locally bound symbol from a register into disp32."""
    constant = address.address
    if (
        address.base is None
        or address.index is None
        or address.segment is not None
        or (constant is not None and constant.symbol_or_stackaddress is not None)
    ):
        return address
    offset = constant.offset if constant is not None else 0
    if offset >= _SMALL_SYMBOL_OFFSET:
        return address
    base, index = address.base, address.index
    global_value = g.payload(base)
    if address.scale == 0 and not isinstance(global_value, LLVMGlobalValue):
        base, index = index, base
        global_value = g.payload(base)
    if not isinstance(global_value, LLVMGlobalValue) or not global_value.dso_local:
        return address
    displacement = ConstantAddress(
        offset, RelocationType.ABSOLUTE, SymbolName(global_value.name)
    )
    if address.scale == 0:
        # An unscaled register can be the base. This avoids requiring a
        # SIB byte and keeps the address eligible for Intel micro-fusion.
        return AddressMatch(displacement, index, None, 0)
    return AddressMatch(displacement, None, index, address.scale)


def _isel_address_op(
    ctx: X86ISel,
    operation: MIOperation,
    operand_spec: MIOperandSpec,
    address: AddressMatch,
    *,
    register_class: RegisterClass = CLS_GR64,
) -> None:
    assert isinstance(operand_spec, AddressOperand)
    operation_properties = operation.properties
    spec_name = operand_spec.name
    assert spec_name is not None
    properties = getattr(operation_properties, spec_name)
    assert isinstance(properties, AddressProperties)
    _fill_address(ctx, operation, properties, address, register_class)


def _fill_address(
    ctx: X86ISel,
    operation: MIOperation,
    properties: AddressProperties,
    address: AddressMatch,
    register_class: RegisterClass = CLS_GR64,
) -> None:
    if ctx.policy.static_relocation:
        address = _static_indexed_address(address)
    properties.address = address.address
    properties.scale = address.scale
    # A LEA computes the offset only; its segment would be ignored.
    assert address.segment is None or operation.name not in (I_LEA64r, I_LEA64_32r)
    properties.segment = address.segment
    llvm_base = address.base
    llvm_index = address.index
    stack = None
    constant = address.address
    if constant is None or (
        constant.relocation is RelocationType.ABSOLUTE
        and constant.symbol_or_stackaddress is None
    ):
        offset = constant.offset if constant is not None else 0
        stack = _isel_stack_address(ctx, llvm_base, offset, address.segment)
        if stack is None and llvm_index is not None and address.scale == 0:
            # Addition at scale one is commutative: the frame object must
            # become the base, since frame lowering supplies RSP or RBP.
            stack = _isel_stack_address(ctx, llvm_index, offset, address.segment)
            if stack is not None:
                llvm_base, llvm_index = llvm_index, llvm_base
        if stack is not None:
            properties.address = stack
            llvm_base = None
    if llvm_base is not None:
        constraint = RegisterClassOperand(register_class)
        operand = add_mi_operand(operation, constraint)
        properties.base = operand.number
        if register_class is CLS_GR64:
            isel_set_or_enqueue(ctx, operand, llvm_base)
        else:
            operand.set(
                _isel_constrained_register(
                    ctx, operation.block, llvm_base, register_class
                )
            )
    if llvm_index is not None:
        constraint = RegisterClassOperand(register_class)
        operand = add_mi_operand(operation, constraint)
        properties.index = operand.number
        if register_class is CLS_GR64:
            isel_set_or_enqueue(ctx, operand, llvm_index)
        else:
            operand.set(
                _isel_constrained_register(
                    ctx, operation.block, llvm_index, register_class
                )
            )
    if stack is not None:
        # As add_address_op(): a direct stack access needs the frame set up.
        add_mi_operand(operation, type_state, frame_setup(ctx.function))


def _state_ref_value(ctx: X86ISel, reference: Value) -> Value | Forward:
    if isinstance(reference.owner, Block):
        source = reference.owner
        _enqueue_predecessors(ctx, source)
        return _add_block_arguments(ctx, source)
    assert isinstance(reference.owner, Operation)
    operation = reference.owner
    if operation.name is ARBITRARY_STATE:
        return isel_arbitrary_state(ctx)
    if operation.name is not STATE_JOIN:
        return Forward(reference)
    known = ctx.state_joins.get(reference)
    if known is not None:
        return known
    selected = new_mi_operation(STATE_JOIN, isel_block(ctx, operation.block))
    result = selected.add_result(type_state)
    ctx.state_joins[reference] = result
    for operand in operation.operands:
        _set_or_enqueue_state(ctx, add_mi_operand(selected, type_state), operand.value)
    return result


def _set_or_enqueue_state(ctx: X86ISel, operand: Operand, reference: Value) -> None:
    state = _state_ref_value(ctx, reference)
    if isinstance(state, Forward):
        assert isinstance(state.source_value.owner, Operation)
        assert state.source_value.type is type_state
        isel_enqueue_state_value(ctx, operand, state.source_value.owner)
    else:
        operand.set(state)


def _state_input(ctx: X86ISel, instruction: Operation) -> Value:
    state = optional_input_state(instruction)
    return state if state is not None else isel_arbitrary_state(ctx)


def _isel_state_op(
    ctx: X86ISel,
    operation: MIOperation,
    operand_spec: MIOperandSpec,
    state: Value,
) -> None:
    assert isinstance(operand_spec, ReadState)
    assert operand_spec.operand_index == len(operation.operands)
    _set_or_enqueue_state(ctx, add_mi_operand(operation, type_state), state)


def _register_class_for_type(mir_type: Type) -> RegisterClass:
    if isinstance(mir_type, LegalizedScalarType):
        assert mir_type.carrier_bits in (32, 64)
        return CLS_GR64
    assert isinstance(mir_type, LLVMValueType)
    ir_type = mir_type.llvm_type
    if isinstance(ir_type, LLVMVectorType):
        return {256: CLS_VR256, 512: CLS_VR512}.get(vector_bits(ir_type), CLS_VR128)
    if ir_type in (typ_float, typ_double, typ_x86_fp80) or ir_type in HALF_TYPES:
        return CLS_VR128
    if isinstance(ir_type, LLVMIntegerType):
        assert ir_type.bits <= 64
        return CLS_GR64
    raise Exception("TODO unhandled type")


def _isel_jumptarget(
    ctx: X86ISel,
    source_block: Block,
    source_dest: Block,
    *,
    source: Block | None = None,
    state: Value | None = None,
    values: tuple[Value, ...] | None = None,
) -> BlockEdge:
    _add_block_arguments(ctx, source_dest)
    if source is None:
        source = isel_block(ctx, source_block)
    dest = isel_block(ctx, source_dest)
    assert len(dest.arguments) > 0
    edge = source.add_successor(dest)
    state_operand = edge.add_operand()
    if state is None:
        _set_or_enqueue_block_end(ctx, state_operand, source_block)
    else:
        state_operand.set(state)
    if values is None:
        values = tuple(_isel_eh.edge_values(ctx, source_block, source_dest))
    assert len(values) + 1 == len(dest.arguments)
    for value in values:
        operand = edge.add_operand()
        if g.is_selected(value, ctx.function):
            operand.set(value)
        else:
            isel_set_or_enqueue(ctx, operand, value)
    return edge


def _enqueue_predecessors(ctx: X86ISel, source_block: Block) -> None:
    predecessors = [edge.source for edge in source_block.ins]
    for ir_pred_block in predecessors:
        # A landing pad follows its invoke, which asks for it (select_invoke).
        if is_landing_pad(ir_pred_block) and ir_pred_block.ins:
            ir_pred_block = ir_pred_block.ins[0].source
        llvm_terminator = ir_pred_block.terminator()
        isel_enqueue_terminator(ctx, llvm_terminator)


def _add_block_arguments(ctx: X86ISel, source_block: Block) -> Value:
    block = isel_block(ctx, source_block)
    # Already added arguments?
    if len(block.arguments) > 0:
        if block is ctx.entry:
            return ctx.entry_state
        return block.arguments[0]
    state_argument = block.add_argument(type_state)
    if is_landing_pad(source_block):
        _isel_eh.landing_pad_arguments(ctx, source_block, block)
        return state_argument
    if is_abnormal_entry(source_block) and not is_dispatch(source_block):
        _isel_eh.arrival_arguments(ctx, source_block, block)
        return state_argument
    for argument in source_block.arguments[1:]:
        _isel_eh.parameter_block_arguments(ctx, block, argument)
    return state_argument


def _set_or_enqueue_block_end(
    ctx: X86ISel,
    operand: Operand,
    source_block: Block,
) -> None:
    if source_block.outs:
        state = source_block.outs[0].operands[0].value
        # Invoke successors both leave with the call's output state.
        assert all(edge.operands[0].value is state for edge in source_block.outs)
    else:
        state = _state_input(ctx, source_block.terminator())
    _set_or_enqueue_state(ctx, operand, state)


LLVM_PREDICATE_TO_CCODE: dict[LLVMPredicate, CCODE] = {
    LLVMPredicate.EQ: CCODE.EQUAL,
    LLVMPredicate.NE: CCODE.NOT_EQUAL,
    LLVMPredicate.SLT: CCODE.LESS,  # Note: use SIGN for nsw variant!
    LLVMPredicate.SGT: CCODE.GREATER,
    LLVMPredicate.SLE: CCODE.LESS_EQUAL,
    LLVMPredicate.SGE: CCODE.GREATER_EQUAL,  # Note: use NOT_SIGN for nsw!
    LLVMPredicate.ULT: CCODE.BELOW,
    LLVMPredicate.UGT: CCODE.ABOVE,
    LLVMPredicate.ULE: CCODE.BELOW_EQUAL,
    LLVMPredicate.UGE: CCODE.ABOVE_EQUAL,
}


def _match_immediate_simple(source_value: Value) -> int | None:
    if g.is_undef_or_poison(source_value) or _frozen_undefined_once(source_value):
        # Any value does for undef and poison; see `_isel_undef_value()`.
        return 0
    return g.int_constant(source_value)


def _frozen_undefined_once(value: Value) -> bool:
    """A freeze of undef or poison with one reader, in its block: that read
    alone sees its bits, so they may be an immediate's
    (doc/arbitrary_and_undef.md)."""
    if not g.matches(value, generic_ops.I_Freeze):
        return False
    owner = g.operation(value)
    uses = value.uses
    return (
        g.is_undef_or_poison(g.data_inputs(owner)[0])
        and len(uses) == 1
        and _reader_block(uses[0]) is owner.block
    )


def _match_immediate(source_value: Value, size: int) -> int | None:
    value = _match_immediate_simple(source_value)
    if value is None:
        return None
    if value < 0:
        if value < -(1 << (size - 1)):
            return None
        value &= (1 << size) - 1

    max_value = (1 << size) - 1
    if value > max_value:
        return None
    return value


def _gpr_bits(value: Value) -> int:
    """Logical integer width, or the legalized carrier width for pointers.

    Narrow integer comparisons, casts, and memory accesses still need their
    logical width independently of the register carrying their value.
    """
    source_type = g.value_type(value)
    if isinstance(source_type, LLVMIntegerType):
        return source_type.bits
    if isinstance(value.type, LegalizedScalarType):
        return value.type.carrier_bits
    raise ValueError("Expected an integer or legalized scalar value")


def _match_arithmetic_immediate(source_value: Value) -> int | None:
    """64-bit arithmetic and stores sign-extend their 32-bit immediate."""
    if _gpr_bits(source_value) <= 32:
        return _match_immediate(source_value, 32)
    value = _match_immediate_simple(source_value)
    if value is None:
        return None
    value &= (1 << 64) - 1
    if value >= 1 << 63:
        value -= 1 << 64
    return value if -(1 << 31) <= value < 1 << 31 else None


def _match_symbol_immediate(ctx: X86ISel, value: Value) -> ConstantAddress | None:
    """The address of a symbol, plus an offset, that the sign-extended 32-bit
    immediate of a 64-bit instruction holds: under the static relocation
    model and the small code model, of a symbol bound at link time, with an
    offset that cannot leave the low 2 GB, as LLVM's selection of an
    X86ISD::Wrapper (`isOffsetSuitableForCodeModel()`)."""
    if not ctx.policy.static_relocation:
        return None
    offset = 0
    while value.owner.name in (I_PtrAdd, generic_ops.I_PtrToInt):
        inputs = g.data_inputs(g.operation(value))
        if value.owner.name is I_PtrAdd:
            addend = g.int_constant(inputs[1])
            if addend is None:
                return None
            offset += addend
        elif _gpr_bits(value) != 64:
            return None
        value = inputs[0]
    symbol = g.payload(value)
    if (
        not isinstance(symbol, LLVMGlobalValue)
        or not symbol.dso_local
        or not 0 <= offset < _SMALL_SYMBOL_OFFSET
        or (
            isinstance(symbol, LLVMGlobalVariable)
            and (
                symbol.thread_local_mode is not None
                or symbol.code_model not in (None, "tiny", "small")
            )
        )
    ):
        return None
    return ConstantAddress(offset, RelocationType.ABSOLUTE, SymbolName(symbol.name))


def _is_independent_load(ctx: X86ISel, load: Operation) -> bool:
    """A read whose value can be shared without contracting a state edge."""
    return is_arbitrary(_state_input(ctx, load)) and all(
        not result.uses for result in load.results if result.type is type_state
    )


def _match_load_address_operand(
    ctx: X86ISel,
    source_value: Value,
    *,
    hoist_consumer: Operation | None = None,
    hoist_inputs: tuple[Value, ...] | None = None,
    preserve_volatile: bool = False,
    absorbed: tuple[Operation, ...] = (),
) -> tuple[Operation, AddressMatch] | None:
    """Match a load, optionally moving its sole pure user to the load's state.

    The caller must know that `hoist_consumer` has no ordered effects. Its
    other operands may not depend on the load's outputs. Mapping the folded
    load's state then keeps the new instruction before intervening effects,
    even if the user followed them in the unscheduled operation list.
    `hoist_inputs` supplies the exact replacement inputs when selection
    absorbs intermediate operations in an instruction idiom.
    `preserve_volatile` permits a volatile read only with this pure-consumer
    hoist: its width, address and input/output state must all be retained.

    An idiom reading the load more than once, such as BLSR's `x & (x - 1)`,
    names its outer operation as `hoist_consumer` and the operations it
    absorbs as `absorbed`: every use of the load must be one of theirs. Its
    `hoist_inputs` are then the folded instruction's, the load alone.
    """
    if not isinstance(source_value.owner, Operation):
        return None
    frozen = None
    if source_value.owner.name is generic_ops.I_Freeze and len(source_value.uses) == 1:
        # The bits an instruction reads from memory are fixed: a freeze of a
        # load it reads changes nothing, and selecting the freeze goes unasked.
        frozen = source_value
        source_value = source_value.owner.operands[0].value
        if not isinstance(source_value.owner, Operation) or frozen in ctx.value_map:
            return None
    load = source_value.owner
    if load.name is not generic_ops.I_Load:
        return None
    access = load.props(generic_ops.LoadProperties)
    if (
        access.extension is not None
        or access.ordering is not None
        or (access.volatile and (not preserve_volatile or hoist_consumer is None))
    ):
        return None
    if absorbed:
        readers = (hoist_consumer, *absorbed)
        if frozen is not None or any(
            not isinstance(use, OpOperand)
            or not any(use.owner is reader for reader in readers)
            for use in source_value.uses
        ):
            return None
    elif len(source_value.uses) != 1:
        return None
    if not load.props(MemoryAccessProperties).volatile and _is_independent_load(
        ctx, load
    ):
        # Keep shared reads available for placement to hoist and retain in a
        # register. A sole reader can fold without contracting the unused state
        # output, including across blocks, for legalized constant-pool loads.
        return load, match_address(
            load.operands[0].value,
            ctx.data_layout,
            protected=ctx.protected_addresses,
            open_shared=ctx.latency_folds.get(load, frozenset()),
        )
    use = (frozen or source_value).uses[0]
    if not isinstance(use, OpOperand):
        return None
    user = hoist_consumer if absorbed and hoist_consumer is not None else use.owner
    # Check the actual consumer's inputs for dependencies on the load.
    consumer = hoist_consumer or user
    if frozen is not None:
        # The consumer reads the freeze, which folds with the load.
        hoist_inputs = tuple(
            source_value if value is frozen else value
            for value in (
                hoist_inputs
                if hoist_inputs is not None
                else tuple(operand.value for operand in consumer.operands)
            )
        )
    # Sibling loads with the same input state can be crossed. Other effects
    # block folding unless the caller permits hoisting this exact pure user.
    # Its data dependencies must never close a cycle through the load's output
    # state in this unscheduled graph.
    if (
        source_value in ctx.value_map
        or load in ctx.state_map
        or load.block is not consumer.block
        or (
            user is not hoist_consumer
            and load_fold_crosses_barrier(ctx.standing, load, user)
            and not _sink_load_to_user(ctx, load, user)
        )
        or load_fold_would_cycle(load, consumer, data_inputs=hoist_inputs)
    ):
        return None
    load_ptr = load.operands[0].value
    address = match_address(
        load_ptr,
        ctx.data_layout,
        protected=ctx.protected_addresses,
        open_shared=ctx.latency_folds.get(load, frozenset()),
    )
    return load, address


def _sink_load_to_user(ctx: X86ISel, load: Operation, user: Operation) -> bool:
    """Move the load to read at the state the user stands at, where the
    instruction taking it as a memory operand stands, if the effects in
    between do not write its bytes (sink_load_state())."""
    target = ctx.standing.get(user)
    if (
        target is None
        or not isinstance(target.owner, Operation)
        or target.owner.block is not load.block
    ):
        return False
    return sink_load_state(
        load, target, ctx.data_layout, ctx.policy.disambiguation, ctx.state_map
    )


def _match_binary_load(
    ctx: X86ISel,
    lhs: Value,
    rhs: Value,
    *,
    commutative: bool,
    foldable: Callable[
        [X86ISel, Value], tuple[Operation, AddressMatch] | None
    ] = _match_load_address_operand,
) -> tuple[Value, tuple[Operation, AddressMatch] | None]:
    """Choose the register operand and a legal memory operand for a binary op.

    Prefer an ordered load over an independent read such as a constant-pool
    load. Keeping the independent value in a register lets placement share
    it and hoist it out of loops instead of rereading it at every arithmetic
    operation. The callback retains each instruction family's folding rules.
    """
    match = foldable(ctx, rhs)
    if commutative and (match is None or _is_independent_load(ctx, match[0])):
        other = foldable(ctx, lhs)
        if other is not None and (
            match is None or not _is_independent_load(ctx, other[0])
        ):
            return rhs, other
    return lhs, match


# Per width, the left and the right rotate: by an immediate, and by CL.
_ROTATES = {
    8: ((I_ROL8ri, I_ROL8rCL), (I_ROR8ri, I_ROR8rCL)),
    16: ((I_ROL16ri, I_ROL16rCL), (I_ROR16ri, I_ROR16rCL)),
    32: ((I_ROL32ri, I_ROL32rCL), (I_ROR32ri, I_ROR32rCL)),
    64: ((I_ROL64ri, I_ROL64rCL), (I_ROR64ri, I_ROR64rCL)),
}
# The same for funnels of two values, SHLD and SHRD.
_DOUBLE_SHIFTS = {
    16: ((I_SHLD16rri8, I_SHLD16rrCL), (I_SHRD16rri8, I_SHRD16rrCL)),
    32: ((I_SHLD32rri8, I_SHLD32rrCL), (I_SHRD32rri8, I_SHRD32rrCL)),
    64: ((I_SHLD64rri8, I_SHLD64rrCL), (I_SHRD64rri8, I_SHRD64rrCL)),
}


def _isel_funnel_shift(
    ctx: X86ISel,
    source_value: Operation,
    first: Value,
    second: Value,
    count: Value,
    *,
    left: bool,
) -> Value:
    """Select `fshl`/`fshr`, using a rotate when both sources are equal.

    Every width has a rotate; `shld`/`shrd` exist for 16 bits and up, and
    an 8-bit funnel of two values was expanded before selection
    (expand_byte_funnel_shift())."""
    bits = _gpr_bits(source_value.results[0])
    rotates = _ROTATES.get(bits)
    doubles = _DOUBLE_SHIFTS.get(bits)
    if rotates is None or (first is not second and doubles is None):
        raise Exception(f"Funnel shift width not supported: i{bits}")
    if first is second:
        immediate, variable = rotates[0] if left else rotates[1]
    else:
        assert doubles is not None
        immediate, variable = doubles[0] if left else doubles[1]

    # SHLD shifts its first source left and fills its low bits from the second;
    # SHRD shifts its first source right and fills its high bits from the second.
    destination, source = (first, second) if left else (second, first)
    block = isel_parent(ctx, source_value)
    imm = _match_immediate_simple(count)
    if imm is not None:
        if (
            first is second
            and bits >= 32
            and X86Feature.FeatureBMI2 in ctx.policy.features
        ):
            # BMI2 has only a right rotate. Reverse a left rotate's count;
            # unlike ROR/ROL, RORX has no destination tie or flag clobber,
            # and it reads a load of the rotated value from memory.
            op = (
                x86_instructions.I_RORX32ri
                if bits == 32
                else x86_instructions.I_RORX64ri
            )
            amount = (-imm if left else imm) % bits
            match = _match_rotated_load(ctx, source_value, destination, bits)
            if match is not None:
                llvm_load, address = match
                op = (
                    x86_instructions.I_RORX32mi
                    if bits == 32
                    else x86_instructions.I_RORX64mi
                )
                operation = new_mi_operation(op, block, op.properties_type(src2=amount))
                _isel_state_op(
                    ctx, operation, op.OP_state, _state_input(ctx, llvm_load)
                )
                _isel_address_op(ctx, operation, op.OP_src1, address)
                isel_map_state(ctx, llvm_load, add_state_res(operation, op.RES_state))
                return add_reg_res(operation, op.RES_dst)
            operation = new_mi_operation(op, block, op.properties_type(src2=amount))
            _isel_reg_op(ctx, operation, op.OP_src1, destination)
            return add_reg_res(operation, op.RES_dst)
        op = immediate
        if first is second:
            properties = op.properties_type(src2=imm % bits)
        else:
            properties = op.properties_type(src3=imm % bits)
        operation = new_mi_operation(op, block, properties)
        _isel_reg_op(ctx, operation, op.OP_src1, destination)
        if first is not second:
            _isel_reg_op(ctx, operation, op.OP_src2, source)
    else:
        op = variable
        operation = new_mi_operation(op, block)
        if bits == 16 and first is not second:
            # The count is modulo 16, but SHLD and SHRD take it modulo 32
            # and leave the result undefined above 16, as llc masks it.
            mask = new_mi_operation(
                I_AND32ri, block, I_AND32ri.properties_type(src2=15)
            )
            _isel_reg_op(ctx, mask, I_AND32ri.OP_src1, count)
            masked = add_reg_res(mask, I_AND32ri.RES_dst)
            add_reg_res(mask, I_AND32ri.RES_EFLAGS)
            add_reg_op(operation, op.OP_CL, masked)
        else:
            _isel_reg_op(ctx, operation, op.OP_CL, count)
        _isel_reg_op(ctx, operation, op.OP_src1, destination)
        if first is not second:
            _isel_reg_op(ctx, operation, op.OP_src2, source)

        constraints = operand_constraints(operation)
        cl_constraint = constraints[cast(ReadRegister, op.OP_CL).operand_index]
        assert isinstance(cl_constraint, FixedRegisterOperand)
        assert cl_constraint.expected_register is R_CL
        cl_constraint.expected_register = R_RCX
        cl_constraint.subregister_index = X86SubReg.sub_8bit

    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _match_rotated_load(
    ctx: X86ISel, source_value: Operation, rotated: Value, bits: int
) -> tuple[Operation, AddressMatch] | None:
    """A load of `rotated` of the rotate's width that RORX reads from
    memory, as llc folds it, volatile too: RORX reads it once, at its
    width. The rotate reads it twice: the `fshl`/`fshr` call, which moves
    to the load's state where it is off the state chain, or the two shifts
    an `or` absorbs."""
    if source_value.name is generic_ops.I_Or:
        absorbed = tuple(g.operation(value) for value in g.data_inputs(source_value))
    elif source_value.name is generic_ops.I_BuiltinCall and is_arbitrary(
        _state_input(ctx, source_value)
    ):
        absorbed = (source_value,)
    else:
        return None
    match = _match_load_address_operand(
        ctx,
        rotated,
        hoist_consumer=source_value,
        hoist_inputs=(rotated,),
        preserve_volatile=True,
        absorbed=absorbed,
    )
    if (
        match is None
        or (match[0].props(MemoryAccessProperties).memory_bits or bits) != bits
    ):
        return None
    return match


def _match_masked_count(source_value: Value, mask: int) -> Value | None:
    if not g.matches(source_value, generic_ops.I_And):
        return None
    lhs, rhs = g.data_inputs(g.operation(source_value))
    if _match_immediate_simple(lhs) == mask:
        return rhs
    if _match_immediate_simple(rhs) == mask:
        return lhs
    return None


def _match_negation(source_value: Value) -> Value | None:
    if not g.matches(source_value, generic_ops.I_Sub):
        return None
    lhs, rhs = g.data_inputs(g.operation(source_value))
    return rhs if _match_immediate_simple(lhs) == 0 else None


def _match_funnel_shift_amount(
    primary: Value,
    complement: Value,
    bits: int,
    *,
    rotate: bool,
) -> Value | None:
    """Match the UB-safe shift-count forms InstCombine turns into fshl/fshr."""
    primary_imm = _match_immediate_simple(primary)
    complement_imm = _match_immediate_simple(complement)
    if primary_imm is not None and complement_imm is not None:
        if (
            0 <= primary_imm < bits
            and 0 <= complement_imm < bits
            and primary_imm + complement_imm == bits
        ):
            return primary
        return None

    if not rotate:
        return None

    mask = bits - 1
    primary_masked = _match_masked_count(primary, mask)
    if (
        g.matches(complement, generic_ops.I_Sub)
        and _match_immediate_simple(g.input_value(complement, 0)) == bits
        and (g.input_value(complement, 1) is primary)
        and (primary_masked is not None)
    ):
        return primary

    complement_masked = _match_masked_count(complement, mask)
    if complement_masked is not None:
        negated = _match_negation(complement_masked)
        if negated is primary:
            return primary
        if primary_masked is not None and negated is primary_masked:
            return primary
    return None


def _match_or_funnel_shift(
    llvm_or: Operation,
) -> tuple[bool, Value, Value, Value] | None:
    """Match InstCombine's canonical opposite-shift funnel-shift idioms."""
    lhs, rhs = g.data_inputs(llvm_or)
    if g.matches(lhs, generic_ops.I_LShr) and g.matches(rhs, generic_ops.I_Shl):
        lhs, rhs = rhs, lhs
    if not g.matches(lhs, generic_ops.I_Shl) or not g.matches(rhs, generic_ops.I_LShr):
        return None
    if len(g.data_uses(lhs)) != 1 or len(g.data_uses(rhs)) != 1:
        return None

    first, left_count = g.data_inputs(g.operation(lhs))
    second, right_count = g.data_inputs(g.operation(rhs))
    bits = _gpr_bits(llvm_or.results[0])
    if bits not in (32, 64):
        return None

    if (
        count := _match_funnel_shift_amount(
            left_count, right_count, bits, rotate=first is second
        )
    ) is not None:
        return True, first, second, count
    if (
        count := _match_funnel_shift_amount(
            right_count, left_count, bits, rotate=first is second
        )
    ) is not None:
        return False, first, second, count
    return None


def isel_undef_value(register_class: RegisterClass, block: Block) -> Value:
    """Bits nobody chose, of `register_class`, for reads in `block`: a fresh
    ARBITRARY there (doc/arbitrary_and_undef.md). It stays uncommitted, never
    live, while one read in `block` is all it has."""
    operation = new_mi_operation(ARBITRARY, block, ArbitraryProperties(register_class))
    return add_reg_res_direct(operation, RegisterClassResult(register_class))


def isel_arbitrary_state(ctx: X86ISel) -> Value:
    """A state value nothing is ordered after: the function's one
    ARBITRARY_STATE. What reads memory that never changes, the constant
    pool, takes it, and is then free to move and to be recreated."""
    value = ctx.arbitrary_state
    if value is None:
        operation = new_mi_operation(
            ARBITRARY_STATE, ctx.entry, MIOperationProperties()
        )
        value = operation.add_result(type_state)
        ctx.arbitrary_state = value
    return value


def _rounding_intrinsic(ctx: X86ISel, name: str | None) -> tuple[LLVMType, int] | None:
    """The type and the `roundss`/`roundsd` immediate of a scalar rounding
    intrinsic, `llvm.floor.f64` and the like, with SSE4.1."""
    if name is None or X86Feature.FeatureSSE41 not in ctx.policy.features:
        return None
    parts = name.split(".")
    if len(parts) != 3 or parts[0] != "llvm" or parts[1] not in ROUNDING_IMMEDIATES:
        return None
    typ = {"f32": typ_float, "f64": typ_double}.get(parts[2])
    if typ is None:
        return None
    return typ, ROUNDING_IMMEDIATES[parts[1]]


def _isel_builtin_state(ctx: X86ISel, llvm_call: Operation) -> Value | Forward:
    """Pass the state before `llvm_call` on: for an instruction in the state
    chain that turned out to need no ordering."""
    state = _state_ref_value(ctx, _state_input(ctx, llvm_call))
    isel_map_state(ctx, llvm_call, state)
    return state


def _stack_address(slot: StackObject, offset: int = 0) -> ConstantAddress:
    return ConstantAddress(
        offset=offset,
        relocation=RelocationType.STACK_ADDRESS,
        symbol_or_stackaddress=slot,
    )


def _stack_pointer(ctx: X86ISel, slot: StackObject, offset: int = 0) -> Value:
    operation = new_mi_operation(I_LEA64r, ctx.entry)
    address = _stack_address(slot, offset)
    add_address_op(operation, I_LEA64r.OP_src, address, None, None, 0)
    return add_reg_res(operation, I_LEA64r.RES_dst)


def _member_moves(typ: LLVMType) -> tuple[MIOperationName, MIOperationName]:
    """The load and the store of a piece of a result in memory
    (`memory_pieces()`)."""
    if typ is typ_float:
        return I_MOVSSrm, I_MOVSSmr
    if typ is typ_double:
        return I_MOVSDrm, I_MOVSDmr
    if typ is typ_x86_fp80:
        return _isel_fp80.opcodes.LOAD80, _isel_fp80.opcodes.STORE80
    if isinstance(typ, LLVMVectorType) or typ is typ_fp128:
        return I_MOVUPSrm, I_MOVUPSmr
    bits = (
        64
        if isinstance(typ, LLVMPointerType)
        else typ.bits
        if isinstance(typ, LLVMIntegerType)
        else 0
    )
    moves = {
        8: (I_MOVZX32rm8, I_MOV8mr),
        16: (I_MOVZX32rm16, I_MOV16mr),
        32: (I_MOV32rm, I_MOV32mr),
        64: (I_MOV64rm, I_MOV64mr),
    }.get(bits)
    if moves is None:
        raise ValueError(f"Unsupported piece of a result in memory: {typ}")
    return moves


def _incoming_slot(ctx: X86ISel, location: int, size: int, align: int) -> StackObject:
    """The incoming argument slot of `size` bytes at byte `location` of the
    caller's stack arguments, one object for every access."""
    key = (location, size)
    slot = ctx.incoming_slots.get(key)
    if slot is None:
        slot = StackObject(size, align, incoming_offset=8 + location)
        ctx.incoming_slots[key] = slot
    return slot


def _forwards_stack_arguments(function: MIFunction) -> bool:
    """Whether a `musttail` call may store to the incoming arguments, as one
    passing stack arguments does (`_isel_call()`)."""
    return any(
        operation.name is generic_ops.I_Call
        and g.call_properties(operation).tail_kind is TailCallKind.MUSTTAIL
        for block in function
        for operation in block
    )


def _incoming_stack_value(ctx: X86ISel, location: int, typ: LLVMType) -> Value:
    """Load an argument of `typ` from its incoming stack slot at the entry."""
    extended = typ is typ_x86_fp80
    if isinstance(typ, LLVMVectorType) and typ.num_elements == 1:
        typ = typ.element_type  # Passed as the scalar.
    vector = isinstance(typ, LLVMVectorType)
    wide = extended or vector
    slot = _incoming_slot(ctx, location, 16 if wide else 8, 16 if wide else 8)
    op = (
        _isel_fp80.opcodes.LOAD80
        if extended
        else I_MOVUPSrm
        if vector
        else I_MOVSSrm
        if typ is typ_float or typ in HALF_TYPES
        else I_MOVSDrm
        if typ is typ_double
        else I_MOV64rm
    )
    operation = new_mi_operation(op, ctx.entry)
    if (
        ctx.policy.stack_argument_homes
        and not extended
        and not _forwards_stack_arguments(ctx.source)
    ):
        # Nothing writes the slot: only a musttail call passes stack
        # arguments (_match_tail_call()), and only a memory argument's block
        # has its address taken. So the load depends on the frame alone,
        # like a reload, and may run anywhere and again.
        add_state_op(operation, op.OP_state, frame_setup(ctx.function))
        add_address_op(operation, op.OP_src, _stack_address(slot), None, None, 0)
        add_state_res(operation, op.RES_state)
        return add_reg_res(operation, op.RES_dst)
    add_state_op(operation, op.OP_state, ctx.entry_state)
    add_address_op(operation, op.OP_src, _stack_address(slot), None, None, 0)
    if extended:
        _isel_fp80._scratch_addresses(ctx, operation, op)
    ctx.entry_state = add_state_res(operation, op.RES_state)
    return add_reg_res(operation, op.RES_dst)


# What a variadic call may pass in registers besides its named arguments:
# the integer and vector argument registers, and in AL the count of the
# vector ones. A musttail call forwarding variadic arguments passes on what
# the function received in them.
_VARIADIC_REGISTERS = (*GR_PARAMETER_REGS, *FP_PARAMETER_REGS, R_RAX)


def _received_register(ctx: X86ISel, register: Register) -> Value:
    """The entry's value of an argument register no named argument takes."""
    value = ctx.received_registers.get(register)
    if value is None:
        value = ctx.entry.add_argument(FixedRegisterResult(register))
        ctx.received_registers[register] = value
    return value


def _setup_function_arguments(ctx: X86ISel) -> None:
    """Capture incoming values before the body can overwrite their locations."""
    arguments = ctx.source.entry().arguments[1:]
    function_type = cast(
        LLVMFunctionType, g.function_declaration(ctx.source).value_type
    )
    convention = ctx.calling_convention
    register_values = dict(zip(convention.arguments, ctx.arguments, strict=True))
    if any(
        operation.name is generic_ops.I_Call
        and g.call_properties(operation).forwards_variadic_arguments
        for block in ctx.source
        for operation in block
    ):
        # What a musttail call forwards arrives with the named arguments.
        for register in _VARIADIC_REGISTERS:
            if register not in register_values:
                _received_register(ctx, register)
    locations = iter(convention.argument_locations)
    if convention.return_pointer:
        location = next(locations)
        assert isinstance(location, Register)
        ctx.return_pointer = register_values[location]
    for llvm_arg in arguments:
        members = _isel_eh.abi_parts(g.value_type(llvm_arg))
        if members is not None:
            # A wide integer, struct or array: a value per member, as it
            # arrives.
            parts: list[Value] = []
            for member in members:
                location = next(locations)
                if isinstance(location, (int, StackBlock)):
                    # The block is the 16-byte slot of an fp80 or a vector.
                    parts.append(
                        _incoming_stack_value(
                            ctx,
                            location.offset
                            if isinstance(location, StackBlock)
                            else location,
                            member,
                        )
                    )
                else:
                    assert isinstance(location, Register)
                    parts.append(register_values[location])
            ctx.aggregate_parts[llvm_arg] = _isel_eh.from_abi_parts(
                ctx, g.value_type(llvm_arg), parts, ctx.entry
            )
            continue
        location = next(locations)
        if isinstance(location, StackBlock) and (
            g.value_type(llvm_arg) is typ_x86_fp80
            or isinstance(g.value_type(llvm_arg), LLVMVectorType)
        ):
            # An fp80 or a vector of up to 16 bytes, in its 16-byte slot.
            isel_map_value(
                ctx,
                llvm_arg,
                _incoming_stack_value(ctx, location.offset, g.value_type(llvm_arg)),
            )
            continue
        if isinstance(location, StackBlock):
            # The caller copied the memory there: its address is the value.
            block_slot = _incoming_slot(
                ctx, location.offset, location.size, location.align
            )
            ctx.stack_arguments[llvm_arg] = location
            isel_map_value(ctx, llvm_arg, _stack_pointer(ctx, block_slot))
            continue
        if not isinstance(location, int):
            argument = register_values[location]
            source_type = llvm_arg.type
            if (
                isinstance(source_type, RegisterValueType)
                and source_type.register_constraint is not None
            ):
                argument.type = replace(source_type.register_constraint)
            isel_map_value(ctx, llvm_arg, argument)
            continue
        ctx.stack_arguments[llvm_arg] = location
        isel_map_value(
            ctx, llvm_arg, _incoming_stack_value(ctx, location, g.value_type(llvm_arg))
        )

    starts = [
        inst
        for block in ctx.source
        for inst in block
        if inst.name is generic_ops.I_BuiltinCall
        and (
            inst.props(BuiltinCallProperties).callee_name.split(".")[:2]
            == ["llvm", "va_start"]
        )
    ]
    if not starts:
        return
    if not function_type.variable_arguments:
        raise ValueError("va_start requires a variadic function")
    info = VarArgs(
        StackObject(176, 16, name="varargs.registers"),
        StackObject(
            0,
            8,
            name="varargs.overflow",
            incoming_offset=8 + convention.stack_end(),
        ),
        sum(reg in GR_PARAMETER_REGS for reg in convention.arguments) * 8,
        48 + sum(reg in VECTOR_PARAMETER_REGS for reg in convention.arguments) * 16,
    )
    ctx.varargs = info
    registers = (*GR_PARAMETER_REGS, *FP_PARAMETER_REGS)
    for index, register in enumerate(registers):
        if register in register_values:
            value = register_values[register]
        else:
            value = _received_register(ctx, register)
        op = I_MOV64mr if index < 6 else I_MOVUPSmr
        offset = index * 8 if index < 6 else 48 + (index - 6) * 16
        operation = new_mi_operation(op, ctx.entry)
        add_state_op(operation, op.OP_state, ctx.entry_state)
        add_reg_op(operation, op.OP_src, value)
        add_address_op(
            operation, op.OP_dst, _stack_address(info.save_area, offset), None, None, 0
        )
        ctx.entry_state = add_state_res(operation, op.RES_state)


@dataclass(slots=True)
class _MemoryAccess:
    """Stateful accesses used by va_start/copy/arg and outgoing arguments."""

    ctx: X86ISel
    anchor: Operation
    state: Value | None = None
    optional_input_state: Value | None = field(default=None, repr=False)
    first_state: OpOperand | None = field(default=None, init=False, repr=False)
    # Where the accesses go, by default the anchor's block.
    block: Block | None = field(default=None, repr=False)

    def address(
        self,
        operation: MIOperation,
        spec: MIOperandSpec,
        base: Value | StackObject,
        offset: int,
    ) -> None:
        if isinstance(base, StackObject):
            add_address_op(operation, spec, _stack_address(base, offset), None, None, 0)
            return
        if g.is_selected(base, self.ctx.function):
            stack = selected_stack_address(base, offset)
            add_address_op(
                operation,
                spec,
                stack if stack is not None else ConstantAddress(offset=offset),
                None if stack is not None else base,
                None,
                0,
            )
        else:
            _isel_address_op(
                self.ctx,
                operation,
                spec,
                AddressMatch(ConstantAddress(offset=offset), base, None, 0),
            )

    def begin(
        self, op: MIOperationName, properties: MIOperationProperties | None = None
    ) -> MIOperation:
        block = self.block
        if block is None:
            block = isel_parent(self.ctx, self.anchor)
        operation = new_mi_operation(op, block, properties)
        if self.state is None:
            _isel_state_op(
                self.ctx,
                operation,
                op.OP_state,
                self.optional_input_state
                if self.optional_input_state is not None
                else _state_input(self.ctx, self.anchor),
            )
            self.first_state = operation.operands[0]
        else:
            add_state_op(operation, op.OP_state, self.state)
        return operation

    def load(
        self, op: MIOperationName, base: Value | StackObject, offset: int
    ) -> Value:
        operation = self.begin(op)
        self.address(operation, op.OP_src, base, offset)
        if op is _isel_fp80.opcodes.LOAD80:
            _isel_fp80._scratch_addresses(self.ctx, operation, op)
        self.state = add_state_res(operation, op.RES_state)
        return add_reg_res(operation, op.RES_dst)

    def store(
        self,
        op: MIOperationName,
        base: Value | StackObject,
        offset: int,
        value: Value,
    ) -> None:
        symbol = None
        if op is I_MOV64mr and not g.is_selected(value, self.ctx.function):
            symbol = _match_symbol_immediate(self.ctx, value)
        if symbol is not None:
            op = I_MOV64mi32
            operation = self.begin(op, op.properties_type(src=symbol))
        else:
            operation = self.begin(op)
        if symbol is not None:
            pass  # The immediate is the value.
        elif g.is_selected(value, self.ctx.function):
            add_reg_op(operation, op.OP_src, value)
        else:
            _isel_reg_op(self.ctx, operation, op.OP_src, value)
        self.address(operation, op.OP_dst, base, offset)
        if op is _isel_fp80.opcodes.STORE80:
            _isel_fp80._scratch_addresses(self.ctx, operation, op)
        self.state = add_state_res(operation, op.RES_state)

    def finish(self) -> Value:
        assert self.state is not None
        isel_map_state(self.ctx, self.anchor, self.state)
        return self.state


# Raw bit transfers for the shared memory policy's legal access widths.
# AVX alone permits the YMM moves; no packed integer arithmetic is needed.
_COPY_MOVES = {
    32: (x86_instructions.I_VMOVUPSYrm, x86_instructions.I_VMOVUPSYmr),
    16: (I_MOVUPSrm, I_MOVUPSmr),
    8: (I_MOV64rm, I_MOV64mr),
    4: (I_MOV32rm, I_MOV32mr),
    2: (I_MOVZX32rm16, I_MOV16mr),
    1: (I_MOVZX32rm8, I_MOV8mr),
}


def _repeat_move_quadwords(
    ctx: X86ISel,
    stack_access: _MemoryAccess,
    source: Value,
    destination: Value | StackObject,
    base: int,
    count: int,
) -> None:
    """`rep movsq` of `count` quadwords from `source` to `destination` plus
    `base`, in `stack_access`'s state chain."""
    block = isel_parent(ctx, stack_access.anchor)
    lea = new_mi_operation(I_LEA64r, block)
    if isinstance(destination, StackObject):
        add_address_op(
            lea, I_LEA64r.OP_src, _stack_address(destination, base), None, None, 0
        )
    else:
        add_address_op(
            lea, I_LEA64r.OP_src, ConstantAddress(offset=base), destination, None, 0
        )
    target = add_reg_res(lea, I_LEA64r.RES_dst)
    op = I_REP_MOVSQ_64
    operation = stack_access.begin(op)
    add_reg_op(operation, op.OP_RCX, _isel_int_constant(ctx, count, 64))
    add_reg_op(operation, op.OP_RDI, target)
    add_reg_op(operation, op.OP_RSI, source)
    stack_access.state = add_state_res(operation, op.RES_state)
    for result in (op.RES_RCX, op.RES_RDI, op.RES_RSI):
        add_reg_res(operation, result)


def _copy_byval(
    ctx: X86ISel,
    stack_access: _MemoryAccess,
    pointer: Value | StackObject,
    location: StackBlock,
    area_pointer: Value | None,
    source_alignment: int,
    destination_slot: StackObject | None = None,
) -> None:
    """Copy the memory a `byval` argument points to into its block of the
    outgoing arguments, in the call's state chain, as LLVM's
    CreateCopyOfByValArgument does. Use the memcpy policy's widths,
    alignments, overlapping final chunks and store budget. If the plan
    exceeds that budget, `rep movsq` copies the quadwords and ordinary
    moves copy the tail. The outgoing block is private; overlapping tail
    chunks do not imply overlapping source/destination ranges.
    `destination_slot` replaces the outgoing block, for a tail call's
    temporary copy and the incoming block it fills (`_isel_call()`)."""
    assert location.align <= STACK_ALIGNMENT or (
        area_pointer is not None or destination_slot is not None
    )
    source = pointer
    if not isinstance(source, StackObject) and not g.is_selected(source, ctx.function):
        selected = _isel_value_now(ctx, source)
        assert selected is not None
        source = selected
    if destination_slot is not None:
        destination: Value | StackObject = destination_slot
        base = 0
    elif area_pointer is not None:
        destination = area_pointer
        base = location.offset
    else:
        destination = StackObject(
            location.size, location.align, outgoing_offset=location.offset
        )
        base = 0
    policy = memory_lowering_policy(ctx.policy)
    chunks = (
        plan_memory_accesses(
            location.size,
            source_alignment,
            location.align,
            policy,
            policy.max_copy_stores,
        )
        if location.size <= policy.max_bytes
        else None
    )
    offset = 0
    if chunks is None:
        offset = location.size & -8
        if offset:
            _repeat_move_quadwords(
                ctx,
                stack_access,
                _stack_pointer(ctx, source)
                if isinstance(source, StackObject)
                else source,
                destination,
                base,
                offset // 8,
            )
        chunks = plan_memory_accesses(
            location.size - offset,
            gcd(source_alignment, offset),
            gcd(location.align, offset),
            policy,
            location.size,
        )
        assert chunks is not None
    for at, access in chunks:
        load, store = _COPY_MOVES[access.size]
        value = stack_access.load(load, source, offset + at)
        stack_access.store(store, destination, base + offset + at, value)


def _va_pointer(value: Value) -> None:
    if g.pointer_address_space(value) != 0:
        raise ValueError("SysV varargs require pointers in address space zero")


def _isel_va_builtin(ctx: X86ISel, call: Operation, name: str) -> tuple[Value, None]:
    copy = name.startswith("llvm.va_copy")
    stem = "llvm.va_copy" if copy else "llvm.va_start"
    arguments = g.call_arguments(call)
    if (
        name not in (stem, stem + ".p0")
        or g.call_properties(call).function_type.return_type is not llvm_typ_void
        or g.call_properties(call).function_type.variable_arguments
        or (len(arguments) != (2 if copy else 1))
    ):
        raise ValueError(f"Invalid vararg intrinsic {name}")
    for argument in arguments:
        _va_pointer(argument)
    access = _MemoryAccess(ctx, call)
    destination = arguments[0]
    if copy:
        # Read the entire record before writing, including fp_offset and the
        # two pointers. The cursor copies must subsequently advance separately.
        words = [access.load(I_MOV64rm, arguments[1], offset) for offset in (0, 8, 16)]
        for offset, word in zip((0, 8, 16), words, strict=True):
            access.store(I_MOV64mr, destination, offset, word)
    else:
        info = ctx.varargs
        if not isinstance(info, VarArgs):
            raise ValueError("va_start requires a variadic function")
        access.store(
            I_MOV32mr, destination, 0, _isel_int_constant(ctx, info.gp_offset, 32)
        )
        access.store(
            I_MOV32mr, destination, 4, _isel_int_constant(ctx, info.fp_offset, 32)
        )
        access.store(I_MOV64mr, destination, 8, _stack_pointer(ctx, info.overflow_area))
        access.store(I_MOV64mr, destination, 16, _stack_pointer(ctx, info.save_area))
    return access.finish(), None


def _isel_va_arg(ctx: X86ISel, instruction: Operation) -> tuple[Value, Value]:
    pointer = instruction.operands[0].value
    _va_pointer(pointer)
    result_type = g.value_type(instruction.results[0])
    if result_type is typ_x86_fp80:
        access = _MemoryAccess(ctx, instruction)
        overflow = access.load(I_MOV64rm, pointer, 8)
        block = isel_parent(ctx, instruction)
        aligned = overflow
        for op, immediate in (
            (x86_instructions.I_ADD64ri32, 15),
            (x86_instructions.I_AND64ri32, -16),
        ):
            operation = new_mi_operation(op, block, op.properties_type(src2=immediate))
            add_reg_op(operation, op.OP_src1, aligned)
            aligned = add_reg_res(operation, op.RES_dst)
            add_reg_res(operation, op.RES_EFLAGS)
        result = access.load(_isel_fp80.opcodes.LOAD80, aligned, 0)
        advance = new_mi_operation(I_LEA64r, block)
        add_address_op(
            advance, I_LEA64r.OP_src, ConstantAddress(offset=16), aligned, None, 0
        )
        next_overflow = add_reg_res(advance, I_LEA64r.RES_dst)
        access.store(I_MOV64mr, pointer, 8, next_overflow)
        return access.finish(), result
    floating = result_type in (typ_float, typ_double)
    if floating:
        bits = 32 if result_type is typ_float else 64
    elif isinstance(result_type, LLVMIntegerType) and 0 < result_type.bits <= 64:
        bits = result_type.bits
    elif isinstance(instruction.results[0].type, LegalizedScalarType):
        _va_pointer(instruction.results[0])
        bits = instruction.results[0].type.carrier_bits
    else:
        raise ValueError(
            "va_arg currently supports only integers up to 64 bits, pointers, "
            "float and double"
        )
    access = _MemoryAccess(ctx, instruction)
    cursor_offset = 4 if floating else 0
    gp = access.load(I_MOV32rm, pointer, cursor_offset)
    overflow = access.load(I_MOV64rm, pointer, 8)
    saved = access.load(I_MOV64rm, pointer, 16)
    block = isel_parent(ctx, instruction)

    def address(base: Value, offset: int = 0, index: Value | None = None) -> Value:
        operation = new_mi_operation(I_LEA64r, block)
        add_address_op(
            operation, I_LEA64r.OP_src, ConstantAddress(offset=offset), base, index, 0
        )
        return add_reg_res(operation, I_LEA64r.RES_dst)

    register_pointer = address(saved, index=gp)
    next_gp = address(gp, 16 if floating else 8)
    next_overflow = address(overflow, 8)
    compare = new_mi_operation(
        I_CMP32ri, block, I_CMP32ri.properties_type(src2=176 if floating else 48)
    )
    add_reg_op(compare, I_CMP32ri.OP_src1, gp)
    flags = add_reg_res(compare, I_CMP32ri.RES_EFLAGS)

    def choose(op: MIOperationName, otherwise: Value, in_registers: Value) -> Value:
        operation = new_mi_operation(op, block, op.properties_type(cond=CCODE.BELOW))
        add_reg_op(operation, op.OP_EFLAGS, flags)
        add_reg_op(operation, op.OP_src1, otherwise)
        add_reg_op(operation, op.OP_src2, in_registers)
        return add_reg_res(operation, op.RES_dst)

    selected = choose(I_CMOV64rr, overflow, register_pointer)
    new_gp = choose(I_CMOV32rr, gp, next_gp)
    new_overflow = choose(I_CMOV64rr, next_overflow, overflow)
    op = (
        I_MOVSSrm
        if result_type is typ_float
        else I_MOVSDrm
        if result_type is typ_double
        else I_MOV64rm
        if bits > 32
        else I_MOV32rm
        if bits > 16
        else I_MOVZX32rm16
        if bits > 8
        else I_MOVZX32rm8
    )
    result = access.load(op, selected, 0)
    access.store(I_MOV32mr, pointer, cursor_offset, new_gp)
    access.store(I_MOV64mr, pointer, 8, new_overflow)
    isel_map_value(ctx, instruction, result)
    return access.finish(), result


def _isel_fma(ctx: X86ISel, source: Operation) -> Value:
    typ = g.value_type(source.results[0])
    properties = source.props(FMAProperties)
    a, b, c = source.operands
    operands = a.value, b.value, c.value
    assert X86Feature.FeatureFMA in ctx.policy.features
    vector = isinstance(typ, LLVMVectorType)
    width = _float_bits(typ.element_type if isinstance(typ, LLVMVectorType) else typ)
    register_form, addend_form, factor_form = FMA_FORMS[
        ("PS" if width == 32 else "PD") if vector else ("SS" if width == 32 else "SD"),
        properties.negate_product,
        properties.negate_addend,
    ]
    if vector:
        register_form = _isel_vectors.vector_form(ctx, register_form)
        addend_form = _isel_vectors.vector_form(ctx, addend_form)
        factor_form = _isel_vectors.vector_form(ctx, factor_form)
    block = isel_parent(ctx, source)
    if not isinstance(typ, LLVMVectorType):
        folded = _fold_fma_load(
            ctx,
            block,
            (addend_form, factor_form),
            operands,
            lambda value: _match_load_address_operand(
                ctx, value, hoist_consumer=source, hoist_inputs=operands
            ),
        )
    elif _isel_vectors.vector_bits(typ) >= 128:
        folded = _fold_fma_load(
            ctx,
            block,
            (addend_form, factor_form),
            operands,
            lambda value: _isel_vectors._foldable_load(
                ctx, value, hoist_consumer=source, hoist_inputs=operands
            ),
        )
    else:
        folded = None
    if folded is not None:
        return folded
    op = register_form
    operation = new_mi_operation(op, block)
    a, b, c = operands
    _isel_reg_op(ctx, operation, op.OP_src1, a)
    _isel_reg_op(ctx, operation, op.OP_src2, b)
    _isel_reg_op(ctx, operation, op.OP_src3, c)
    return add_reg_res(operation, op.RES_dst)


def _fold_fma_load(
    ctx: X86ISel,
    block: Block,
    forms: tuple[MIOperationName, MIOperationName],
    operands: tuple[Value, Value, Value],
    foldable: Callable[[Value], tuple[Operation, AddressMatch] | None],
) -> Value | None:
    """a * b + c with a loaded operand read from memory, if one folds.

    `forms` are the `213` form, whose memory operand is the addend, and the
    `132` form, which multiplies its tied first operand with memory and adds
    the second. Scalar and packed multiply-adds share this.
    """
    a, b, c = operands
    form213, form132 = forms
    match = foldable(c)
    if match is not None:
        op, second = form213, b
    else:
        match = foldable(b)
        if match is None:
            match = foldable(a)
            a, b = b, a
        if match is None:
            return None
        op, second = form132, c
    load, address = match
    operation = new_mi_operation(op, block)
    _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, load))
    _isel_reg_op(ctx, operation, op.OP_src1, a)
    _isel_reg_op(ctx, operation, op.OP_src2, second)
    _isel_address_op(ctx, operation, op.OP_src3, address)
    isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_dst)


def _isel_builtin(
    ctx: X86ISel, llvm_call: Operation
) -> tuple[Value | Forward, Value | None]:
    source_operands = g.data_inputs(llvm_call)
    target_name = llvm_call.props(BuiltinCallProperties).callee_name
    if (parts := compress_expand(llvm_call)) is not None:
        state, result = _isel_vectors.select_compress_expand(ctx, llvm_call, parts)
        if result is not None:
            isel_map_value(ctx, llvm_call, result)
        if state is None:
            state = _isel_builtin_state(ctx, llvm_call)
        return state, result
    if target_name in SCATTER_INTRINSICS:
        return _isel_gather.select_scatter_intrinsic(ctx, llvm_call), None
    if target_name in TRUNCATING_STORES:
        state = _isel_vectors.select_truncating_store(ctx, llvm_call, target_name)
        return state, None
    if masked_kind(llvm_call) in (MaskedKind.LOAD, MaskedKind.STORE):
        state, loaded = _isel_vectors.select_masked_memory(ctx, llvm_call)
        if loaded is not None:
            isel_map_value(ctx, llvm_call, loaded)
        return state, loaded
    if target_name.startswith("llvm.arithmetic.fence."):
        # Its work is done: no later pass regroups floating-point arithmetic.
        result = _isel_value_now(ctx, g.call_arguments(llvm_call)[0])
        assert result is not None
        isel_map_value(ctx, llvm_call, result)
        return _isel_builtin_state(ctx, llvm_call), result
    if target_name is not None:
        extended = _isel_fp80.intrinsic(ctx, llvm_call, target_name)
        if extended is not None:
            isel_map_value(ctx, llvm_call, extended)
            return _isel_builtin_state(ctx, llvm_call), extended
        if target_name in SIMD_INTRINSICS:
            vector_result = _isel_simd.select_simd_intrinsic(
                ctx, llvm_call, target_name
            )
        else:
            vector_result = _isel_vectors.select_intrinsic(ctx, llvm_call, target_name)
        if vector_result is not None:
            isel_map_value(ctx, llvm_call, vector_result)
            return _isel_builtin_state(ctx, llvm_call), vector_result
    if target_name in (
        "llvm.sqrt.f32",
        "llvm.sqrt.f64",
    ):
        expected = typ_float if target_name.endswith("f32") else typ_double
        if (
            g.call_properties(llvm_call).function_type.return_type is not expected
            or len(g.call_arguments(llvm_call)) != 1
            or g.value_type(g.call_arguments(llvm_call)[0]) is not expected
            or g.call_properties(llvm_call).function_type.variable_arguments
        ):
            raise ValueError(f"Invalid floating-point intrinsic {target_name}")
        value = g.call_arguments(llvm_call)[0]
        block = isel_parent(ctx, llvm_call)
        op = I_SQRTSSr if expected is typ_float else I_SQRTSDr
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_src1, value)
        result = add_reg_res(operation, op.RES_dst)
        isel_map_value(ctx, llvm_call, result)
        return _isel_builtin_state(ctx, llvm_call), result
    if (rounding := _rounding_intrinsic(ctx, target_name)) is not None:
        expected, immediate = rounding
        if (
            g.call_properties(llvm_call).function_type.return_type is not expected
            or len(g.call_arguments(llvm_call)) != 1
            or g.value_type(g.call_arguments(llvm_call)[0]) is not expected
            or g.call_properties(llvm_call).function_type.variable_arguments
        ):
            raise ValueError(f"Invalid floating-point intrinsic {target_name}")
        block = isel_parent(ctx, llvm_call)
        op = I_ROUNDSSri if expected is typ_float else I_ROUNDSDri
        operation = new_mi_operation(op, block, op.properties_type(src2=immediate))
        _isel_reg_op(ctx, operation, op.OP_src1, g.call_arguments(llvm_call)[0])
        result = add_reg_res(operation, op.RES_dst)
        isel_map_value(ctx, llvm_call, result)
        return _isel_builtin_state(ctx, llvm_call), result
    assert target_name is not None

    if target_name in ("llvm.va_start", "llvm.va_copy") or target_name.startswith(
        ("llvm.va_start.", "llvm.va_copy.")
    ):
        return _isel_va_builtin(ctx, llvm_call, target_name)

    if target_name == "llvm.va_end" or target_name.startswith("llvm.va_end."):
        arguments = g.call_arguments(llvm_call)
        if (
            g.call_properties(llvm_call).function_type.return_type is not llvm_typ_void
            or g.call_properties(llvm_call).function_type.variable_arguments
            or len(arguments) != 1
            or g.pointer_address_space(arguments[0]) is None
        ):
            raise ValueError(f"Invalid va_end intrinsic {target_name}")
        address_space = g.pointer_address_space(arguments[0])
        if target_name not in (
            "llvm.va_end",
            f"llvm.va_end.p{address_space}",
        ):
            raise ValueError(f"Invalid va_end intrinsic {target_name}")
        # X86 va_end needs no cleanup. This is an ABI-specific decision, not
        # a target-independent preparation rewrite. Forward state without
        # materializing the unused va_list pointer; its producer's side effects
        # remain in the incoming state chain.
        return _isel_builtin_state(ctx, llvm_call), None

    if (intrinsic := dynamic_stack.stack_intrinsic(llvm_call)) is not None:
        # Selected up front with the dynamic allocas (_select_function()).
        state = _isel_dynamic_stack.thread_stack_state(ctx, llvm_call)
        assert state is not None
        isel_map_state(ctx, llvm_call, state)
        if intrinsic == "stackrestore":
            return state, None
        saved = ctx.value_map[g.result_value(llvm_call)]
        assert isinstance(saved, Value)
        return state, saved

    if target_name in _isel_frame_intrinsics.FRAME_INTRINSICS:
        state, address = _isel_frame_intrinsics.select_intrinsic(
            ctx, llvm_call, target_name
        )
        isel_map_state(ctx, llvm_call, state)
        return state, address

    if is_lifetime_marker(target_name):
        pointer = source_operands[-1]
        # Old captures can contain transparent markers, with no ordering
        # against accesses. Those cannot authorize storage reuse.
        if optional_input_state(llvm_call) is not None and _is_static_alloca(
            ctx, pointer
        ):
            slot = _alloca_slot(ctx, g.operation(pointer))
            size = (
                g.int_constant(source_operands[0]) if len(source_operands) == 2 else -1
            )
            if size in (-1, slot.size_bytes):
                opcode = (
                    LIFETIME_START
                    if target_name.startswith("llvm.lifetime.start")
                    else LIFETIME_END
                )
                operation = new_mi_operation(opcode, isel_parent(ctx, llvm_call))
                _isel_state_op(
                    ctx, operation, opcode.OP_state, _state_input(ctx, llvm_call)
                )
                add_address_op(
                    operation, opcode.OP_address, _stack_address(slot), None, None, 0
                )
                state = add_state_res(operation, opcode.RES_state)
                isel_map_state(ctx, llvm_call, state)
                return state, None
        # Unknown pointers, partial extents and dynamic allocas stay opaque.
        # Do not materialize a pointer used only by these markers.
        return _isel_builtin_state(ctx, llvm_call), None

    if is_discarded_intrinsic(target_name):
        if g.call_properties(llvm_call).function_type.return_type is not llvm_typ_void:
            raise ValueError(f"Invalid intrinsic {target_name}")
        # Facts for the optimizer and markers without code, as LLVM's
        # SelectionDAGBuilder discards them: pass the state on, and do not
        # materialize an operand used only here.
        return _isel_builtin_state(ctx, llvm_call), None

    if target_name.startswith(("llvm.fshl.", "llvm.fshr.")):
        if len(source_operands) != 3:
            raise Exception(f"Invalid funnel shift intrinsic {target_name}")
        first, second, count = source_operands
        if (
            g.value_type(first)
            != g.call_properties(llvm_call).function_type.return_type
            or g.value_type(second)
            != g.call_properties(llvm_call).function_type.return_type
        ):
            raise Exception(f"Invalid funnel shift intrinsic {target_name}")
        left = target_name.startswith("llvm.fshl.")
        result = _isel_funnel_shift(ctx, llvm_call, first, second, count, left=left)
        isel_map_value(ctx, llvm_call, result)
        return _isel_builtin_state(ctx, llvm_call), result

    selected = _isel_intrinsics.select_intrinsic(ctx, llvm_call, target_name)
    if selected is not None:
        return selected
    # As AArch64 refuses them: an input we do not compile, such as the
    # fixed-point intrinsics, not a fault of the compiler.
    raise RefusedInputError(
        f"@{ctx.source.name}: unsupported x86 intrinsic {target_name}"
    )


def _constant_call_address(llvm_target: LLVMGlobalValue) -> ConstantAddress:
    # A call may only branch to the symbol directly when it cannot be preempted
    # by another definition at (dynamic) link time; everything else has to go
    # through the PLT. Note that being defined in this module does not imply
    # that: an external definition with default visibility stays interposable
    # unless the frontend ruled that out with `dso_local`.
    relocation = RelocationType.RIPREL if llvm_target.dso_local else RelocationType.PLT
    return ConstantAddress(
        offset=0,
        relocation=relocation,
        symbol_or_stackaddress=SymbolName(llvm_target.name),
    )


def _call_uses_got(
    ctx: X86ISel,
    call: Operation,
    target: LLVMGlobalValue,
    *,
    static_chain: bool,
) -> bool:
    """Whether an ELF preemptible callee needs an eager GOT entry."""
    if target.dso_local or ctx.policy.object_format is not ObjectFormat.ELF:
        return False
    if static_chain:
        # The lazy PLT resolver can overwrite the incoming R10 static chain.
        return True
    if ctx.policy.rtlib_use_got and g.call_properties(call).runtime_call:
        return True
    return isinstance(target, LLVMFunction) and any(
        not attribute.is_string and attribute.name == "nonlazybind"
        for attribute in (
            *target.attributes,
            *(a for group in target.attribute_groups for a in group.attributes),
        )
    )


def _unsupported_branch_call(_ctx: X86ISel, call: Operation) -> Never:
    name = call.props(BuiltinCallProperties).callee_name
    raise NotImplementedError(f"Unsupported intrinsic branch call {name}")


def _call_convention(
    ctx: X86ISel, llvm_call: Operation, *, tail: bool = False
) -> CallingConvention:
    # A variadic function type does not describe the variadic arguments, so the
    # actual operand types decide which registers they go in.
    abi_plan = ctx.source.abi_plan
    assert isinstance(abi_plan, ABIPlan)
    call_plan = abi_plan.calls.get(llvm_call)
    call_attributes = [
        call_argument_attributes(llvm_call, index)
        for index in range(len(g.call_arguments(llvm_call)))
    ]
    return (
        call_plan.convention
        if call_plan is not None
        else decide_calling_conv(
            g.call_properties(llvm_call).function_type,
            for_call=True,
            argument_types=call_argument_types(llvm_call),
            byval=memory_arguments(call_attributes, ctx.data_layout),
            # What a tail call forwarding our sret pointer returns in RAX.
            returns_sret=tail and sret_index(call_attributes) is not None,
            nest=nest_index(call_attributes),
            vector_bits=vector_register_bits(ctx.policy),
            convention=g.call_properties(llvm_call).calling_convention,
        )
    )


def _passed_in_place(
    ctx: X86ISel,
    llvm_call: Operation,
    argument_index: int | None,
    location: Register | int | StackBlock,
) -> bool:
    """Whether a tail call's stack argument is the caller's own incoming
    one at the same place, which needs no store or copy: a `byval`
    argument forwarded as such, or a scalar one."""
    if isinstance(location, Register) or argument_index is None:
        return False
    argument = g.call_arguments(llvm_call)[argument_index]
    if _isel_eh.abi_parts(g.value_type(argument)) is not None:
        return False
    return ctx.stack_arguments.get(argument) == location


def _tail_byval_sources(
    ctx: X86ISel,
    llvm_call: Operation,
    stack_access: _MemoryAccess,
    arguments: Sequence[
        tuple[Value, OperandConstraintType | None, LLVMType, int | None]
    ],
    convention: CallingConvention,
) -> dict[int, StackObject]:
    """Copy the memory of each `byval` argument a tail call does not pass on
    in place to a temporary in the frame, before anything overwrites the
    incoming arguments: the memory may be one of them, as when a call swaps
    two. By the argument's position in `arguments`."""
    temporaries: dict[int, StackObject] = {}
    for position, ((argument, _, typ, argument_index), location) in enumerate(
        zip(arguments, convention.argument_locations, strict=True)
    ):
        if (
            not isinstance(location, StackBlock)
            or typ is typ_x86_fp80
            or isinstance(typ, LLVMVectorType)
            or _passed_in_place(ctx, llvm_call, argument_index, location)
        ):
            continue
        assert argument_index is not None
        source = g.call_arguments(llvm_call)[argument_index]
        if g.matches(source, generic_ops.I_Alloca) or isinstance(
            g.payload(source), LLVMGlobalValue
        ):
            # An alloca or a global is no incoming argument: copied as is.
            continue
        memory = memory_arguments(
            (call_argument_attributes(llvm_call, argument_index),), ctx.data_layout
        )[0]
        assert memory is not None
        temporary = StackObject(location.size, min(location.align, STACK_ALIGNMENT))
        _copy_byval(
            ctx,
            stack_access,
            argument,
            location,
            None,
            memory.source_alignment,
            temporary,
        )
        temporaries[position] = temporary
    return temporaries


def _isel_call(
    ctx: X86ISel,
    llvm_call: Operation,
    *,
    tail: bool = False,
    invoke: bool = False,
) -> tuple[Value | Forward, Value | None]:
    """A call, a tail call, or with `invoke` the call as terminator of its
    block (`x86/isel/_isel_eh.py` adds the edges and maps the result)."""
    if llvm_call.name is generic_ops.I_BuiltinCall:
        if g.call_properties(llvm_call).bundles and not is_discarded_intrinsic(
            llvm_call.props(BuiltinCallProperties).callee_name
        ):
            raise Exception("TODO: Call with operand bundles")
        return _isel_builtin(ctx, llvm_call)
    if llvm_call.name is generic_ops.I_InlineAsmCall:
        if invoke or tail:
            raise _isel_inline_asm.InlineAsmError("inline asm as invoke or tail call")
        return _isel_inline_asm.select_inline_asm(ctx, llvm_call)
    if not tail and g.call_properties(llvm_call).tail_kind is TailCallKind.MUSTTAIL:
        # `_match_tail_call()` refuses with a reason what is in tail position.
        raise ValueError("Unsupported musttail call: it is not in tail position")
    anchor = llvm_call
    source_operands = g.data_inputs(llvm_call)
    llvm_target = source_operands[0]

    target_payload = g.payload(llvm_target)
    if g.call_properties(llvm_call).bundles and (
        not (
            isinstance(target_payload, LLVMGlobalValue)
            and is_discarded_intrinsic(target_payload.name)
        )
    ):
        # Their inputs are operands behind the arguments; taking them for
        # arguments would pass them to the callee.
        raise Exception("TODO: Call with operand bundles")

    if invoke and isinstance(target_payload, LLVMGlobalValue):
        target_name = target_payload.name
        if target_name.startswith("llvm."):
            raise Exception(f"TODO: invoke of the intrinsic {target_name}")

    llvm_function_type = g.call_properties(llvm_call).function_type
    calling_convention = _call_convention(ctx, llvm_call, tail=tail)
    block = isel_parent(ctx, llvm_call)
    state_input = _state_input(ctx, anchor)
    memory_target = (
        _match_load_address_operand(ctx, llvm_target)
        if not isinstance(g.payload(llvm_target), LLVMGlobalValue)
        # AL carries the vector-register count of a variadic call. With all
        # six integer arguments, only R11 remains for an indirect target;
        # materialize a complex address before the tail jump instead.
        and not (tail and llvm_function_type.variable_arguments)
        # Only calls, which push a return address, were seen to suffer.
        and (tail or ctx.policy.fold_call_target_loads)
        else None
    )
    if memory_target is not None:
        llvm_load, _address = memory_target
        contracted = contract_load_state(llvm_load, anchor)
        if contracted is None:
            memory_target = None
        else:
            state_input = contracted

    # Outbound stores and the call share the contracted input: retain sibling
    # loads, excluding the target-load output which CALL itself will define.
    stack_access = _MemoryAccess(ctx, anchor, optional_input_state=state_input)
    # With a dynamic stack, the arrays start at RSP, where the outgoing
    # argument area would be: each call allocates its own instead. A tail
    # call stores into the caller's incoming slots, addressed through the
    # frame pointer. An invoke cannot release its area behind it, being a
    # terminator: `save_stack_around_invokes()` saved RSP before it and
    # restores it on both edges.
    area_size = 0
    area_pointer: Value | None = None
    saved_area_pointer: Value | None = None
    stack_end = calling_convention.stack_end()
    if stack_end and ctx.function.has_property(DYNAMIC_STACK) and not tail:
        if invoke and not dynamic_stack.saves_stack_before(llvm_call):
            raise ValueError(
                "Stack arguments of an invoke in a function with a dynamic "
                "stack whose stack pointer is not saved around it"
            )
        area_size = (stack_end + 15) & -16
        area_pointer, stack_access.state, saved_area_pointer = (
            _isel_dynamic_stack.select_call_area(
                ctx,
                llvm_call,
                area_size,
                _isel_dynamic_stack.call_area_alignment(calling_convention),
                state_input,
            )
        )
    # Each argument, or each member of an i128, struct or array one, with
    # its constraint, LLVM type and original argument index. The last keeps
    # byval source promises distinct from the outgoing ABI alignment.
    arguments: list[
        tuple[Value, OperandConstraintType | None, LLVMType, int | None]
    ] = []
    result_slot = None
    if calling_convention.return_pointer:
        # A frame slot for the result, its address the hidden first argument.
        if tail:
            raise ValueError("A tail call returning in memory")
        return_type = g.call_properties(llvm_call).function_type.return_type
        result_slot, result_pointer = _allocate_result(ctx, return_type)
        arguments.append((result_pointer, None, LLVMPointerType(0), None))
    constraints = operand_constraints(llvm_call)
    for index, argument in enumerate(g.call_arguments(llvm_call), start=1):
        members = _isel_eh.abi_parts(g.value_type(argument))
        if members is not None:
            parts = _isel_eh.aggregate_parts(ctx, argument)[: len(members)]
            arguments.extend(
                (part, None, member, index - 1)
                for part, member in zip(parts, members, strict=True)
            )
        else:
            arguments.append(
                (
                    argument,
                    constraints[index] if constraints else None,
                    g.value_type(argument),
                    index - 1,
                )
            )
    # A tail call stores its stack arguments over the incoming ones, whose
    # values the entry loaded, and copies byval memory from where it might
    # itself be: from a temporary first (`_tail_byval_sources()`).
    byval_sources = (
        _tail_byval_sources(ctx, llvm_call, stack_access, arguments, calling_convention)
        if tail
        else {}
    )
    for position, ((argument, _, typ, argument_index), location) in enumerate(
        zip(arguments, calling_convention.argument_locations, strict=True)
    ):
        if tail and _passed_in_place(ctx, llvm_call, argument_index, location):
            continue
        if isinstance(location, StackBlock) and typ is typ_x86_fp80:
            slot = (
                _incoming_slot(ctx, location.offset, location.size, location.align)
                if tail
                else area_pointer
                if area_pointer is not None
                else StackObject(
                    location.size, location.align, outgoing_offset=location.offset
                )
            )
            stack_access.store(
                _isel_fp80.opcodes.STORE80,
                slot,
                location.offset if area_pointer is not None else 0,
                argument,
            )
            continue
        if isinstance(location, StackBlock) and isinstance(typ, LLVMVectorType):
            slot = (
                _incoming_slot(ctx, location.offset, 16, 16)
                if tail
                else area_pointer
                if area_pointer is not None
                else StackObject(16, 16, outgoing_offset=location.offset)
            )
            stack_access.store(
                I_MOVUPSmr,
                slot,
                location.offset if area_pointer is not None else 0,
                argument,
            )
            continue
        if isinstance(location, StackBlock) and tail:
            temporary = byval_sources.get(position)
            assert argument_index is not None
            memory = memory_arguments(
                (call_argument_attributes(llvm_call, argument_index),),
                ctx.data_layout,
            )[0]
            assert memory is not None
            _copy_byval(
                ctx,
                stack_access,
                argument if temporary is None else temporary,
                location,
                None,
                memory.source_alignment
                if temporary is None
                else min(location.align, STACK_ALIGNMENT),
                _incoming_slot(ctx, location.offset, location.size, location.align),
            )
            continue
        if isinstance(location, StackBlock):
            assert argument_index is not None
            memory = memory_arguments(
                (call_argument_attributes(llvm_call, argument_index),), ctx.data_layout
            )[0]
            assert memory is not None
            _copy_byval(
                ctx,
                stack_access,
                argument,
                location,
                area_pointer,
                memory.source_alignment,
            )
            continue
        if not isinstance(location, int):
            continue
        slot: Value | StackObject = (
            _incoming_slot(ctx, location, 8, 8)
            if tail
            else area_pointer
            if area_pointer is not None
            else StackObject(8, 8, outgoing_offset=location)
        )
        location = location if area_pointer is not None and not tail else 0
        if isinstance(typ, LLVMVectorType):
            typ = typ.element_type  # One lane, passed as the scalar.
        # A narrow argument's upper bits are unspecified by the ABI, and so are
        # those above a `half` in its XMM register.
        op = (
            I_MOVSSmr
            if typ is typ_float or typ in HALF_TYPES
            else I_MOVSDmr
            if typ is typ_double
            else I_MOV64mr
        )
        stack_access.store(op, slot, location, argument)

    got_target = None
    if isinstance(target := g.payload(llvm_target), LLVMGlobalValue) and _call_uses_got(
        ctx, llvm_call, target, static_chain=R_R10 in calling_convention.arguments
    ):
        got_target = ConstantAddress(
            offset=0,
            relocation=RelocationType.GOTPCREL,
            symbol_or_stackaddress=SymbolName(target.name),
        )
        op = I_TAILJMPm64 if tail else I_CALL64m_INVOKE if invoke else I_CALL64m
        properties = (
            op.properties_type()
            if tail
            else op.properties_type(clobbers=calling_convention.clobbers)
        )
    elif isinstance(target, LLVMGlobalValue):
        address = _constant_call_address(target)
        if tail:
            op = I_TAILJMPd64
            properties = op.properties_type(dst=address)
        else:
            op = I_CALL64pcrel32_INVOKE if invoke else I_CALL64pcrel32
            properties = op.properties_type(
                dst=address,
                clobbers=calling_convention.clobbers,
            )
    elif memory_target is not None:
        op = I_TAILJMPm64 if tail else I_CALL64m_INVOKE if invoke else I_CALL64m
        properties = (
            op.properties_type()
            if tail
            else op.properties_type(clobbers=calling_convention.clobbers)
        )
    else:
        op = I_TAILJMPr64 if tail else I_CALL64r_INVOKE if invoke else I_CALL64r
        properties = (
            op.properties_type()
            if tail
            else op.properties_type(clobbers=calling_convention.clobbers)
        )
    if invoke:
        # Normal destination, then landing pad: the generic invoke's order.
        copy_successor_probabilities(g.value_block(llvm_call), block)
    result_type = _isel_eh.call_result_type(llvm_call)
    returned_types = _isel_eh.abi_parts(result_type) or (result_type,)
    x87_results = tuple(
        (
            i,
            80
            if returned_types[i] is typ_x86_fp80
            else 32
            if returned_types[i] is typ_float
            else 64,
        )
        for i, register in enumerate(calling_convention.return_values)
        if register in (_isel_fp80.R_ST0, _isel_fp80.R_ST1)
    )
    if x87_results:
        required = (
            X86Feature.FeatureX87 | X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
        )
        if required not in ctx.policy.features:
            raise ValueError("The x87 result ABI requires x87 and SSE2")
        op = fp80_call.opcode(op, x87_results)
        properties = fp80_call.properties(op, properties)
    operation = new_mi_operation(op, block, properties)
    set_call_probe(operation, call_probe(llvm_call))
    if stack_access.first_state is not None and not tail and area_pointer is None:
        ctx.stack_argument_starts[operation] = stack_access.first_state
    if stack_access.state is not None:
        add_state_op(operation, op.OP_state, stack_access.state)
    else:
        _isel_state_op(ctx, operation, op.OP_state, state_input)
    if got_target is not None:
        add_address_op(operation, op.OP_dst, got_target, base=None, index=None, scale=0)
    elif memory_target is not None:
        llvm_load, address = memory_target
        _isel_address_op(
            ctx,
            operation,
            op.OP_dst,
            address,
            register_class=CLS_GR64_TC if tail else CLS_GR64,
        )
    elif not isinstance(g.payload(llvm_target), LLVMGlobalValue):
        if tail:
            add_reg_op(
                operation,
                op.OP_dst,
                _isel_constrained_register(ctx, block, llvm_target, CLS_GR64_TC),
            )
        else:
            _isel_reg_op(ctx, operation, op.OP_dst, llvm_target)
    for (argument, constraint, _, _), register in zip(
        arguments, calling_convention.argument_locations, strict=True
    ):
        if not isinstance(register, Register):
            continue
        operand_constraint = (
            replace(constraint)
            if isinstance(constraint, FixedRegisterOperand)
            else FixedRegisterOperand(register)
        )
        if g.is_selected(argument, ctx.function):
            add_mi_operand(operation, operand_constraint, argument)
        else:
            _isel_reg_op_direct(ctx, operation, operand_constraint, argument)

    if tail and g.call_properties(llvm_call).forwards_variadic_arguments:
        # The variadic arguments the function received stay where they are:
        # in the registers the named ones leave, and AL counts them all.
        named = set(calling_convention.arguments)
        for register in _VARIADIC_REGISTERS:
            if register not in named:
                add_mi_operand(
                    operation,
                    FixedRegisterOperand(register),
                    _received_register(ctx, register),
                )
    elif llvm_function_type.variable_arguments:
        # SysV AL counts vector registers used by all arguments, including
        # named parameters, not just the variadic part.
        count = sum(
            reg in VECTOR_PARAMETER_REGS for reg in calling_convention.arguments
        )
        # A 32-bit constant like any other, so that it can share a register
        # with another zero; the call reads only its low byte.
        vector_count = _isel_int_constant(ctx, count, 8)
        count_constraint = FixedRegisterOperand(R_RAX)
        count_constraint.subregister_index = X86SubReg.sub_8bit
        add_mi_operand(operation, count_constraint, vector_count)

    # Ordinary calls need the aligned body stack even without stack arguments.
    # Tail jumps use the caller's restored stack. Their argument stores and
    # stack-based targets carry any frame dependencies themselves; a readiness
    # operand here would unnecessarily pin the frame to a fast tail-call path.
    if not tail:
        add_mi_operand(operation, type_state, frame_setup(ctx.function))

    if x87_results:
        _isel_fp80._scratch_addresses(ctx, operation, op)
    result_state = add_state_res(operation, op.RES_state)
    if memory_target is not None:
        isel_map_state(ctx, llvm_load, result_state)
    if area_pointer is not None and not invoke:
        result_state = _isel_dynamic_stack.release_call_area(
            ctx, llvm_call, area_pointer, area_size, result_state, saved_area_pointer
        )
    if result_slot is not None and invoke:
        # Its normal destination loads it (`_isel_eh.select_invoke()`).
        ctx.invoke_result_slots[llvm_call] = result_slot
        isel_map_state(ctx, llvm_call, result_state)
        return result_state, None
    if result_slot is not None:
        parts, result_state = load_memory_result(
            ctx, llvm_call, result_slot, result_state
        )
    isel_map_state(ctx, llvm_call, result_state)

    result_constraints = [
        RegisterClassResult(CLS_VR128)
        if register in (_isel_fp80.R_ST0, _isel_fp80.R_ST1)
        else FixedRegisterResult(register)
        for register in calling_convention.return_values
    ]
    if len(result_constraints) == 1 and llvm_function_type.return_type is not (
        llvm_typ_void
    ):
        source_type = g.result_value(llvm_call).type
        if (
            isinstance(source_type, RegisterValueType)
            and source_type.register_constraint is not None
        ):
            result_constraints[0] = replace(source_type.register_constraint)
    results = tuple(
        add_reg_res_direct(operation, constraint) for constraint in result_constraints
    )
    if _isel_eh.scalar_parts(result_type) is not None:
        # One value per member; an invoke passes them on along its normal
        # edge (`x86/isel/_isel_eh.py`).
        ctx.aggregate_parts[g.result_value(llvm_call)] = _isel_eh.from_abi_parts(
            ctx,
            result_type,
            results if result_slot is None else parts,
            isel_parent(ctx, llvm_call),
        )
        return result_state, None
    result_value = None
    if results:
        (result_value,) = results
        if not invoke and llvm_function_type.return_type is not llvm_typ_void:
            isel_map_value(ctx, llvm_call, result_value)

    return result_state, result_value


def _allocate_result(ctx: X86ISel, typ: LLVMType) -> tuple[StackObject | Value, Value]:
    """Memory in the frame for a result of `typ`, as the base of accesses
    and as a pointer. LLVM's callees store a vector of 32 or 64 bytes as
    aligned as its type is: where that is more than the frame, the pointer is
    the aligned address in a slot with room for the difference."""
    size, align = ctx.data_layout.alloc_size(typ), ctx.data_layout.abi_alignment(typ)
    if align <= STACK_ALIGNMENT:
        slot = StackObject(size, align)
        return slot, _stack_pointer(ctx, slot)
    room = align - STACK_ALIGNMENT
    slot = StackObject(size + room, STACK_ALIGNMENT)
    op = I_AND64ri32
    aligned = new_mi_operation(op, ctx.entry, op.properties_type(src2=-align))
    add_reg_op(aligned, op.OP_src1, _stack_pointer(ctx, slot, room))
    pointer = add_reg_res(aligned, op.RES_dst)
    add_reg_res(aligned, op.RES_EFLAGS)
    return pointer, pointer


def load_memory_result(
    ctx: X86ISel,
    llvm_call: Operation,
    slot: StackObject | Value,
    state: Value,
    block: Block | None = None,
) -> tuple[tuple[Value, ...], Value]:
    """The pieces of the result of `llvm_call` that came back in the frame
    slot `slot` (`_allocate_result()`), loaded in `block`, by default the
    call's, from `state` on; and the state behind the loads."""
    access = _MemoryAccess(ctx, llvm_call, block=block)
    access.state = state
    parts = tuple(
        access.load(_member_moves(member)[0], slot, offset)
        for offset, member in memory_pieces(
            g.call_properties(llvm_call).function_type.return_type, ctx.data_layout
        )
    )
    assert access.state is not None
    return parts, access.state


def substitute_states(ctx: X86ISel) -> None:
    """Have the readers of each state of `ctx.state_substitutes` read its
    substitute, but for the operand defining the substitute."""
    for state, keep, substitute in ctx.state_substitutes:
        replace_uses_with(state, substitute)
        keep.set(state)


def _isel_call_state(ctx: X86ISel, llvm_call: Operation) -> Value | Forward:
    result_state, _result_value = _isel_call(ctx, llvm_call)
    return result_state


def _isel_call_value(ctx: X86ISel, llvm_call: Operation) -> Value:
    _result_state, result_value = _isel_call(ctx, llvm_call)
    assert result_value is not None
    return result_value


# The forms of `cmp` and `test`, by operand width. `rm` reads its second
# operand from memory, `mr` and `mi` their first: unlike an arithmetic
# instruction, whose memory-destination forms write back, a comparison only
# reads, so memory can be on either side and go with an immediate. `test` is
# commutative and has no `rm`; its `mr` serves either side.
_CMP_FORMS: dict[int, dict[str, MIOperationName]] = {
    8: {"rr": I_CMP8rr, "ri": I_CMP8ri, "rm": I_CMP8rm, "mr": I_CMP8mr, "mi": I_CMP8mi},
    16: {
        "rr": I_CMP16rr,
        "ri": I_CMP16ri,
        "rm": I_CMP16rm,
        "mr": I_CMP16mr,
        "mi": I_CMP16mi,
    },
    32: {
        "rr": I_CMP32rr,
        "ri": I_CMP32ri,
        "rm": I_CMP32rm,
        "mr": I_CMP32mr,
        "mi": I_CMP32mi,
    },
    64: {
        "rr": I_CMP64rr,
        "ri": I_CMP64ri32,
        "rm": I_CMP64rm,
        "mr": I_CMP64mr,
        "mi": I_CMP64mi32,
    },
}
_TEST_FORMS: dict[int, dict[str, MIOperationName]] = {
    8: {"rr": I_TEST8rr, "ri": I_TEST8ri, "mr": I_TEST8mr, "mi": I_TEST8mi},
    16: {"rr": I_TEST16rr, "ri": I_TEST16ri, "mr": I_TEST16mr, "mi": I_TEST16mi},
    32: {"rr": I_TEST32rr, "ri": I_TEST32ri, "mr": I_TEST32mr, "mi": I_TEST32mi},
    64: {"rr": I_TEST64rr, "ri": I_TEST64ri32, "mr": I_TEST64mr, "mi": I_TEST64mi32},
}


@dataclass(slots=True)
class _FlagOperands:
    """How the two inputs of a `cmp` or `test` are encoded.

    `form` names the operands in order, `r` a register, `m` memory, `i` an
    immediate. Registers come from `first`/`second`, memory from `load` at
    `address`, the immediate, an integer or a symbol's address, from
    `immediate`.
    """

    form: str
    first: Value | None = None
    second: Value | None = None
    immediate: int | ConstantAddress | None = None
    load: Operation | None = None
    address: AddressMatch | None = None


def _match_compare_immediate(source_value: Value, bits: int) -> int | None:
    """An immediate a `cmp` or `test` of `bits` can encode: of its own width
    for narrow operands, sign-extended from 32 bits for 64-bit ones."""
    if bits == 64:
        return _match_arithmetic_immediate(source_value)
    return _match_immediate(source_value, bits)


def _match_flag_operands(
    ctx: X86ISel,
    first: Value,
    second: Value,
    bits: int,
    *,
    fold_loads: bool,
    commutative: bool,
) -> _FlagOperands:
    """Choose the form for comparing `first` with `second`, in this order:

    1. An immediate second operand, with the first from memory if it can be
       folded (`mi`), or in a register (`ri`).
    2. A foldable load as the second operand (`rm`). For a commutative
       instruction, which has no `rm`, the operands trade places (`mr`).
    3. A foldable load as the first operand (`mr`).
    4. Both in registers (`rr`).

    LLVM puts constants on the right, so an immediate is only ever sought in
    `second`, and memory on either side needs no swap for `cmp` either.
    """

    def load_of(value: Value) -> tuple[Operation, AddressMatch] | None:
        return _match_load_address_operand(ctx, value) if fold_loads else None

    immediate: int | ConstantAddress | None = _match_compare_immediate(second, bits)
    if immediate is None and bits == 64:
        immediate = _match_symbol_immediate(ctx, second)
    if immediate is not None:
        if (match := load_of(first)) is not None:
            return _FlagOperands(
                "mi", immediate=immediate, load=match[0], address=match[1]
            )
        return _FlagOperands("ri", first=first, immediate=immediate)
    if (match := load_of(second)) is not None:
        if commutative:
            return _FlagOperands("mr", second=first, load=match[0], address=match[1])
        return _FlagOperands("rm", first=first, load=match[0], address=match[1])
    if (match := load_of(first)) is not None:
        return _FlagOperands("mr", second=second, load=match[0], address=match[1])
    return _FlagOperands("rr", first=first, second=second)


# The conditions that read SF, whose bit a narrower `test` moves.
_SIGN_CONDITIONS = frozenset(
    (
        CCODE.SIGN,
        CCODE.NOT_SIGN,
        CCODE.LESS,
        CCODE.GREATER_EQUAL,
        CCODE.LESS_EQUAL,
        CCODE.GREATER,
    )
)


def _narrow_test_keeps_sign(
    mask: int, bits: int, low: int, width: int, *, sign_used: bool
) -> bool:
    """Whether a `test` of bits `low` to `low + width` of a `bits` wide
    value with `mask` leaves SF as the full test would."""
    top = low + width - 1
    return not sign_used or top == bits - 1 or not mask & (1 << top | 1 << (bits - 1))


def _isel_narrow_test(
    ctx: X86ISel,
    block: Block,
    value: Value,
    mask: int,
    bits: int,
    ccode: CCODE,
    *,
    fold_loads: bool,
) -> Value | None:
    """The flags of `test value, mask` at `bits` from a narrower `test`
    that says the same, as LLVM's selection of X86ISD::CMP and its
    SimplifySetCC narrow them; None where none does.

    A mask of the low byte tests that byte, and on memory a mask within any
    one byte tests the byte it is in. Otherwise a 16-bit test becomes a
    32-bit one, avoiding the length-changing prefix of its 16-bit
    immediate, and a 64-bit one with a mask of 32 bits loses REX.W. ZF is
    the same for each; SF is the top bit of the narrow test, which only
    keeps its meaning where it is the top bit of `bits` too or the mask
    clears both. The other flags are clear or, PF, read by no integer
    condition. A zero extension's source of at least the mask's width is
    tested directly, so that its load folds as the extension's would.
    """
    mask &= (1 << bits) - 1
    if mask == 0:
        return None
    sign_used = ccode in _SIGN_CONDITIONS
    tested, tested_bits = value, bits
    # The extension's load folds where the extension is, so it has to be in
    # the block of the `and`, which is the comparison's.
    if (
        g.matches(value, generic_ops.I_ZExt)
        and len(users := g.data_uses(value)) == 1
        and isinstance(users[0], OpOperand)
        and g.value_block(value) is g.value_block(users[0].owner)
        and g.result_value(value) not in ctx.value_map
    ):
        source = g.input_value(value, 0)
        source_bits = _gpr_bits(source)
        # Bits the extension made zero leave SF clear in the wider test;
        # the source's own top bit must not be tested for it then.
        if (
            source_bits in _TEST_FORMS
            and mask >> source_bits == 0
            and not (sign_used and mask >> (source_bits - 1))
        ):
            tested, tested_bits = source, source_bits
    match = _match_load_address_operand(ctx, tested) if fold_loads else None
    low_byte = ((mask & -mask).bit_length() - 1) >> 3
    if mask >> 8 * low_byte < 1 << 8 and (low_byte == 0 or match is not None):
        width, low = 8, 8 * low_byte
    elif mask >> 32 == 0 and (
        tested_bits == 64 or (tested_bits == 16 and match is None)
    ):
        # Memory of 16 bits has no 32 to read, and loading it into a
        # register would cost an instruction for the prefix.
        width, low = 32, 0
    else:
        return None
    if (tested is value and width == bits) or not _narrow_test_keeps_sign(
        mask, tested_bits, low, width, sign_used=sign_used
    ):
        return None
    immediate = mask >> low
    if match is None and immediate == (1 << width) - 1:
        # The whole register: `test %dil, %dil` has no immediate.
        operands = _FlagOperands("rr", first=tested, second=tested)
    elif match is None:
        operands = _FlagOperands("ri", first=tested, immediate=immediate)
    else:
        load, address = match
        offset = low >> 3
        if offset:
            constant = address.address or ConstantAddress(0)
            address = replace(
                address, address=replace(constant, offset=constant.offset + offset)
            )
        operands = _FlagOperands("mi", immediate=immediate, load=load, address=address)
    return _emit_flag_operation(ctx, block, _TEST_FORMS, width, operands)


def _emit_flag_operation(
    ctx: X86ISel,
    block: Block,
    forms: dict[int, dict[str, MIOperationName]],
    bits: int,
    operands: _FlagOperands,
) -> Value:
    """Create the `cmp` or `test` of `operands` and return its flags."""
    op = forms[bits][operands.form]
    properties = (
        op.properties_type(src2=operands.immediate)
        if operands.immediate is not None
        else op.properties_type()
    )
    operation = new_mi_operation(op, block, properties)
    load = operands.load
    if load is not None:
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, load))
    # Register operands come first, in order, and the address after them.
    form = operands.form
    if operands.first is not None:
        _isel_reg_op(ctx, operation, op.OP_src1, operands.first)
    if operands.second is not None:
        _isel_reg_op(ctx, operation, op.OP_src2, operands.second)
    if operands.address is not None:
        spec = op.OP_src2 if form == "rm" else op.OP_src1
        _isel_address_op(ctx, operation, spec, operands.address)
    if load is not None:
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_EFLAGS)


def flag_producer_result(operation: Operation) -> Value:
    """The result of a `FLAG_PRODUCERS` instruction its flags describe; a
    memory form has its state result in front of it."""
    name = operation.name
    assert isinstance(name, MIOperationName)
    spec = name.RES_dst
    assert isinstance(spec, WriteRegister)
    return operation.results[spec.result_index]


# The conditions that read nothing but ZF and SF.
ZERO_SIGN_CONDITIONS = frozenset(
    (CCODE.EQUAL, CCODE.NOT_EQUAL, CCODE.SIGN, CCODE.NOT_SIGN)
)


# Whether a comparison against zero may use the flags of the instruction that
# computed its operand (`_reuse_flags()`). It saves the `test` and so code
# size; whether it also saves time is not settled (TODO.md).
REUSE_FLAGS: bool = True


def _isel_value_now(ctx: X86ISel, source_value: Value) -> Value | None:
    """Select immediately using the worklist's forwarding protocol.

    All source values already belong to legalized generic MIR.
    """
    while True:
        value = ctx.value_map.get(source_value)
        if value is None:
            value = _isel_value(ctx, source_value)
        if isinstance(value, Forward):
            source_value = value.source_value
            continue
        if value is None:
            return None
        assert isinstance(value, Value)
        isel_map_value(ctx, source_value, value)
        return value


def _lea_to_add(lea: Operation, bits: int) -> Operation | None:
    """An `add` for a LEA that adds two registers or a register and a
    displacement, so that its flags can be had. It takes the LEA's place;
    None where the LEA does more, scaling or adding three things."""
    op_width = 64 if lea.name is I_LEA64r else 32
    properties = cast(MemorySourceProperties, lea.properties).src
    address = properties.address
    if (
        # An operand still waiting on the worklist would be filled in on the
        # LEA after it is gone.
        any(operand.value is INVALID_VALUE for operand in lea.operands)
        or op_width != bits
        or properties.base < 0
        or address is None
        or address.relocation is not RelocationType.ABSOLUTE
        or address.symbol_or_stackaddress is not None
    ):
        return None
    base = lea.operands[properties.base].value
    if properties.index < 0:
        if address.offset == 0:
            return None
        op = I_ADD64ri32 if bits == 64 else I_ADD32ri
        add = new_mi_operation(op, lea.block, op.properties_type(src2=address.offset))
        add_reg_op(add, op.OP_src1, base)
    else:
        if properties.scale != 0 or address.offset != 0:
            return None
        op = I_ADD64rr if bits == 64 else I_ADD32rr
        add = new_mi_operation(op, lea.block)
        add_reg_op(add, op.OP_src1, base)
        add_reg_op(add, op.OP_src2, lea.operands[properties.index].value)
    result = add_reg_res(add, op.RES_dst)
    add_reg_res(add, op.RES_EFLAGS)
    replace_uses_with(lea.results[0], result)
    invalidate_operation(lea)
    return add


_ADDS = frozenset((I_ADD32rr, I_ADD32rm, I_ADD32ri, I_ADD64rr, I_ADD64rm, I_ADD64ri32))


def _reuse_flags(
    ctx: X86ISel,
    source_value: Value,
    bits: int,
    ccode: CCODE,
    *,
    carry: bool = False,
) -> Value | None:
    """The flags of the instruction computing `llvm_value`, if they can stand
    in for a `test` of it on `ccode`; with `carry`, those of the `add`
    computing it, whose carry flag `_add_carry_flags()` reads.

    The instruction is whatever `llvm_value` selects to; an `add` or `sub`
    not selected yet is selected as the instruction, not as a LEA, and a LEA
    selected before becomes the `add` it stands for where it can. The tie may
    cost a copy, which is no worse than the `test` it saves, since that fuses
    with the branch as the `add` does.
    """
    value = ctx.value_map.get(source_value)
    if value is None and (
        g.matches(source_value, generic_ops.I_Add)
        or g.matches(source_value, generic_ops.I_Sub)
    ):
        # Not selected yet: select the form that sets flags right away.
        value = _isel_add_sub(
            ctx,
            g.operation(source_value),
            subtract=g.matches(source_value, generic_ops.I_Sub),
            lea=False,
        )
        isel_map_value(ctx, source_value, value)
    else:
        value = _isel_value_now(ctx, source_value)
    if value is None or not isinstance(value.owner, Operation):
        return None
    producer = value.owner
    if producer.name in (I_LEA64r, I_LEA64_32r):
        converted = _lea_to_add(producer, bits)
        if converted is None:
            return None
        replaced = value
        producer = converted
        value = producer.results[0]
        # Uses selected later look the LLVM value up: they have to find the
        # `add`, not the LEA it replaced.
        for key, mapped in ctx.value_map.items():
            if mapped is replaced:
                ctx.value_map[key] = value
    kind = flag_producer_kind(producer)
    if kind is None or value is not flag_producer_result(producer):
        return None
    logic, width = kind
    if carry:
        return (
            producer.results[-1] if producer.name in _ADDS and width == bits else None
        )
    if width != bits or (not logic and ccode not in ZERO_SIGN_CONDITIONS):
        return None
    return producer.results[-1]


def _same_operand(value: Value, other: Value) -> bool:
    """The same value, or constants of the same bits."""
    if value is other:
        return True
    constant = _match_immediate_simple(value)
    return constant is not None and constant == _match_immediate_simple(other)


def _add_carry_flags(
    ctx: X86ISel, lhs: Value, rhs: Value, ccode: CCODE, bits: int
) -> tuple[CCODE, Value] | None:
    """The carry out of an addition, which C computes by comparing the sum
    with an operand: `a + b <u a` (or `<u b`), `a >u a + b`, and their
    negations `>=u` and `<=u`, as the carry flag of the `add` that computes
    the sum, as LLVM's DAG combiner makes such a comparison the overflow of
    an UADDO. The comparison then costs nothing, and an `x + zext(carry)`
    after it becomes `adc` on that flag (`_isel_carry_arithmetic()`)."""
    if ccode in (CCODE.BELOW, CCODE.ABOVE_EQUAL):
        total, operand = lhs, rhs
        carry_set = ccode is CCODE.BELOW
    elif ccode in (CCODE.ABOVE, CCODE.BELOW_EQUAL):
        total, operand = rhs, lhs
        carry_set = ccode is CCODE.ABOVE
    else:
        return None
    if not g.matches(total, generic_ops.I_Add):
        return None
    a, b = g.data_inputs(g.operation(total))
    if not (_same_operand(operand, a) or _same_operand(operand, b)):
        return None
    # A stored sum need not exist in a register when CF is its only other
    # observation. Claim its memory form before selecting the register ADD.
    flags = _read_modify_write_flags(ctx, total)
    if flags is None:
        flags = _reuse_flags(ctx, total, bits, ccode, carry=True)
    if flags is None:
        return None
    return (CCODE.BELOW if carry_set else CCODE.ABOVE_EQUAL), flags


def _is_zero(source_value: Value) -> bool:
    return _match_immediate_simple(source_value) == 0


def _is_all_ones(source_value: Value, bits: int) -> bool:
    value = _match_immediate_simple(source_value)
    return value is not None and value & ((1 << bits) - 1) == (1 << bits) - 1


def _strip_count_mask(count: Value, bits: int, register_bits: int) -> Value:
    """Drop count masks preserving all bits read by a full-width shift/BT.

    This is target selection, not a generic shift rewrite: the instruction
    masks the count itself, so a masked, defined LLVM shift stays defined.
    A zero extension may hide the mask, as in zext(and i32 n, 63) for i64.
    Bypass it only when its source defines every hardware count bit. Never
    apply this to BZHI, whose index does not wrap modulo the operand width.
    """
    if bits != register_bits:
        return count
    while True:
        if g.matches(count, generic_ops.I_ZExt):
            source = g.input_value(count, 0)
            if _gpr_bits(source) < (bits - 1).bit_length():
                break
            count = source
            continue
        if not g.matches(count, generic_ops.I_And):
            break
        first, second = g.data_inputs(g.operation(count))
        for value, mask in ((first, second), (second, first)):
            constant = _match_immediate_simple(mask)
            if constant is not None and constant & (bits - 1) == bits - 1:
                # Keep the existing one-mask boundary: a nested mask may
                # also feed a range test, and bypassing it extends the raw
                # count's live range without removing that computation.
                return value
        break
    return count


def _match_bit_test(llvm_and: Operation, bits: int) -> tuple[Value, Value | int] | None:
    """`(value, bit)` if `llvm_and` isolates one bit of `value`: `x & (1 << n)`,
    `(x >> n) & 1`, or, at 64 bits, `x & 2^k` with `k >= 31`, which `test`
    cannot encode since its immediate is sign-extended from 32 bits."""
    first, second = g.data_inputs(llvm_and)
    for value, other in ((first, second), (second, first)):
        if (
            g.matches(other, generic_ops.I_Shl)
            and _match_immediate_simple(g.input_value(other, 0)) == 1
        ):
            return (value, g.input_value(other, 1))
        if g.matches(value, generic_ops.I_LShr) and _match_immediate_simple(other) == 1:
            return (g.input_value(value, 0), g.input_value(value, 1))
    if bits == 64:
        for value, other in ((first, second), (second, first)):
            constant = _match_immediate_simple(other)
            if constant is not None:
                constant &= (1 << 64) - 1
                if is_power_of_two(constant) and constant >= 1 << 31:
                    return value, constant.bit_length() - 1
    return None


def _isel_bit_test(
    ctx: X86ISel,
    block: Block,
    value: Value,
    bit: Value | int,
    bits: int,
) -> Value:
    """`bt` of `bit` in `value`, which leaves the bit in CF. Always on a
    register: `bt` with a memory operand treats memory as a bit string and is
    slow, so a load stays a load."""
    register_bits = 32 if bits <= 32 else 64
    if isinstance(bit, int):
        op = I_BT64ri8 if register_bits == 64 else I_BT32ri8
        operation = new_mi_operation(op, block, op.properties_type(src2=bit))
        _isel_reg_op(ctx, operation, op.OP_src1, value)
    else:
        op = I_BT64rr if register_bits == 64 else I_BT32rr
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_src1, value)
        _isel_reg_op(
            ctx, operation, op.OP_src2, _strip_count_mask(bit, bits, register_bits)
        )
    return add_reg_res(operation, op.RES_EFLAGS)


def _private_extracted_bit(
    ctx: X86ISel, value: Value, consumer: Operation, bits: int
) -> tuple[Value, Value | int] | None:
    """An unselected private `(x >> n) & 1` with a proven in-range count.

    Do not duplicate a shared shift or extraction. A register BT wraps its
    index, so only remove a mask after proving the original count in range.
    Narrow values retain their existing low-register comparison path.
    """
    if (
        bits not in (32, 64)
        or not g.matches(value, generic_ops.I_And)
        or len(g.data_uses(value)) != 1
        or value in ctx.value_map
        or g.value_block(value) is not consumer.block
    ):
        return None
    first, second = g.data_inputs(g.operation(value))
    for shifted, mask in ((first, second), (second, first)):
        if (
            _match_immediate_simple(mask) != 1
            or not g.matches(shifted, generic_ops.I_LShr)
            or len(g.data_uses(shifted)) != 1
            or shifted in ctx.value_map
            or g.value_block(shifted) is not consumer.block
        ):
            continue
        source, count = g.data_inputs(g.operation(shifted))
        if unsigned_upper_bound(count) >= bits:
            continue
        immediate = _match_immediate_simple(count)
        return source, count if immediate is None else immediate
    return None


def _private_shifted_bit(condition: Value) -> tuple[Value, int] | None:
    """`(x, n)` where the i1 `condition` is a `trunc (x >> n)` of a 32- or
    64-bit x that nothing else reads, n a constant below the width: the
    shift and the test of its low bit are one `bt`. The pair may stand in
    a block before the branch, as the lane tests of a packed mask do, and
    be selected already: nothing reads that shift then, and placement
    removes it."""
    if (
        not g.matches(condition, generic_ops.I_Trunc)
        or len(g.data_uses(condition)) != 1
    ):
        return None
    shifted = g.input_value(condition, 0)
    if not g.matches(shifted, generic_ops.I_LShr) or len(g.data_uses(shifted)) != 1:
        return None
    source, count = g.data_inputs(g.operation(shifted))
    bit = _match_immediate_simple(count)
    if (
        bit is None
        or not isinstance(g.value_type(source), LLVMIntegerType)
        or g.integer_bits(source) not in (32, 64)
        or not 0 < bit < g.integer_bits(source)
    ):
        return None
    return source, bit


def _shifted_bit_by_count(condition: Value) -> tuple[Value, Value] | None:
    """`(x, n)` where the i1 `condition` is a `trunc (x >> n)` of an integer
    x of 8 to 64 bits, n not a constant, and nothing else reads the shift:
    bit n of x, one register `bt`. A count of the width or more makes the
    shift poison, so the index `bt` wraps modulo 32 or 64 may read any bit,
    and the bits of a narrow x's register above its width too."""
    if not g.matches(condition, generic_ops.I_Trunc):
        return None
    shifted = g.input_value(condition, 0)
    if not g.matches(shifted, generic_ops.I_LShr) or len(g.data_uses(shifted)) != 1:
        return None
    source, count = g.data_inputs(g.operation(shifted))
    if (
        _match_immediate_simple(count) is not None
        or not isinstance(g.value_type(source), LLVMIntegerType)
        or g.integer_bits(source) not in (8, 16, 32, 64)
    ):
        return None
    return source, count


def _bit_read_by_logic(ctx: X86ISel, value: Value) -> bool:
    """Whether the only reader of the i1 bit test `value` is an i1 AND, OR
    or XOR, and BMI2 shifts a 32- or 64-bit x: there `shrx`, which leaves
    bit n at bit 0, is one instruction where `bt; setb` are two, and the
    logic does not care about the bits above. A shift by CL needs the
    count in `ecx` and a narrow x its zero extension, as `bt` does not."""
    uses = g.data_uses(value)
    if (
        len(uses) != 1
        or X86Feature.FeatureBMI2 not in ctx.policy.features
        or g.integer_bits(g.input_value(value, 0)) not in (32, 64)
    ):
        return False
    use = uses[0]
    return (
        isinstance(use, OpOperand)
        and use.owner.name in _BOOLEAN_LOGIC
        and g.value_type(g.result_value(use.owner)) == LLVMIntegerType(1)
    )


def _isel_bit_equality(
    ctx: X86ISel, comparison: Operation, first: Value, second: Value, bits: int
) -> Value | None:
    """Equality flags for a word compared with an extracted bit: BT; SBB $0.

    BT puts the selected bit in CF. Subtracting that carry from the other
    word sets ZF exactly when they are equal, including words beyond 0/1.
    Its destructive result is dead; the ordinary tied operand models the
    needed copy when the original word remains live. Never use memory BT:
    its register index addresses a bit string rather than wrapping in a word.
    """
    for word, extracted in ((first, second), (second, first)):
        match = _private_extracted_bit(ctx, extracted, comparison, bits)
        if match is None:
            continue
        if not _flags_stay_in_block(comparison):
            return None
        source, bit = match
        block = isel_parent(ctx, comparison)
        carry = _isel_bit_test(ctx, block, source, bit, bits)
        op = x86_instructions.I_SBB32ri if bits == 32 else I_SBB64ri32
        subtract = new_mi_operation(op, block, op.properties_type(src2=0))
        add_reg_op(subtract, op.OP_EFLAGS, carry)
        _isel_reg_op(ctx, subtract, op.OP_src1, word)
        add_reg_res(subtract, op.RES_dst)
        return add_reg_res(subtract, op.RES_EFLAGS)
    return None


def _flags_stay_in_block(comparison: Operation) -> bool:
    """Whether every user of `comparison` is an instruction of its block,
    so that flags of it need not reach another block."""
    block = g.value_block(comparison)
    return all(
        isinstance(use, OpOperand) and g.value_block(use.owner) is block
        for use in g.data_uses(comparison)
    )


def _shares_flags(comparison: Operation) -> bool:
    """Whether several users in its block read `comparison`: they share one
    selection of it (`ctx.shared_flags`). Not where one of them adds or
    takes away its `zext` or `sext`, which `_isel_carry_arithmetic()`
    does with `adc`/`sbb` on a comparison of its own."""
    return (
        len(g.data_uses(comparison)) > 1
        and _flags_stay_in_block(comparison)
        and not any(_carry_term_use(use) for use in g.data_uses(comparison))
    )


_CARRY_ARITHMETIC = frozenset((generic_ops.I_Add, generic_ops.I_Sub, I_PtrAdd))


def _carry_term_use(use: Operand) -> bool:
    """Whether `use` is a `zext` or `sext` that an addition or subtraction
    alone reads (`_match_carry_term()`)."""
    if not isinstance(use, OpOperand) or use.owner.name not in (
        generic_ops.I_ZExt,
        generic_ops.I_SExt,
    ):
        return False
    term_uses = g.data_uses(use.owner)
    return (
        len(term_uses) == 1
        and isinstance(term_uses[0], OpOperand)
        and term_uses[0].owner.name in _CARRY_ARITHMETIC
    )


def _isel_icmp_flags(
    ctx: X86ISel, llvm_icmp: Operation, *, local_flags: bool = False
) -> tuple[CCODE, Value]:
    """The flags of an integer comparison and the condition to test them for.

    The users of a comparison select it each, a select or branch for its
    flags, a `setcc` for its value. Those of one block share the first
    selection, so that it can fold a load, which a selection for each user
    would read again, as LLVM selects the comparison once for its node's
    users. The flags are then read by several instructions; where their
    lifetimes overlap, the scheduler repeats the comparison and unfolds the
    load into a register first (x86/flags.py).
    """
    if not _shares_flags(llvm_icmp):
        return _select_icmp_flags(ctx, llvm_icmp, local_flags=local_flags)
    shared = ctx.shared_flags.get(llvm_icmp)
    if shared is None:
        shared = _select_icmp_flags(ctx, llvm_icmp, local_flags=True)
        ctx.shared_flags[llvm_icmp] = shared
    return shared


def _select_icmp_flags(
    ctx: X86ISel, llvm_icmp: Operation, *, local_flags: bool
) -> tuple[CCODE, Value]:
    """Select the flags of an integer comparison for `_isel_icmp_flags()`.

    The shape of the comparison decides the instruction, the first match
    winning; `_match_flag_operands()` then decides its operands:

    1. `(a & b) <pred> 0`, the `and` used nowhere else: `test a, b`.
    2. `x <pred> 0` where the instruction computing `x` sets flags that say
       what a `test` of it would: nothing more, reuse them (`_reuse_flags()`).
    3. `x <pred> 0`: `test x, x` for a register, `cmp $0, mem` for a load,
       since `test` cannot take memory twice.
    4. A word equal/not-equal to a private extracted bit: `bt` then `sbb $0`
       sets ZF without materializing the bit (`_isel_bit_equality()`).
    5. An unsigned branch on an aligned large threshold: shift the register
       and compare with the scaled immediate.
    6. Anything else: `cmp`.

    A load is folded only when the flags stay in the comparison's block:
    when a `setcc` right there turns them into a value (`local_flags`), or
    when the comparison's single user is an instruction of that block. Flags
    that reach another block would have the scheduler repeat the comparison
    there, which it cannot do for one that reads memory.
    """
    pred = llvm_icmp.props(CompareProperties).pred
    lhs, rhs = g.data_inputs(llvm_icmp)
    bits = _gpr_bits(lhs)
    if not 1 <= bits <= 64:
        raise ValueError("Comparison width not supported")
    block = isel_parent(ctx, llvm_icmp)
    if bits not in _CMP_FORMS:
        # Odd-width values may contain arbitrary high bits. Extend both
        # operands according to the predicate before comparing registers.
        comparison_bits = 32 if bits <= 32 else 64
        signed = pred in (
            LLVMPredicate.SLT,
            LLVMPredicate.SLE,
            LLVMPredicate.SGT,
            LLVMPredicate.SGE,
        )
        first = _isel_extended(ctx, block, lhs, bits, comparison_bits, signed=signed)
        second = _isel_extended(ctx, block, rhs, bits, comparison_bits, signed=signed)
        op = _CMP_FORMS[comparison_bits]["rr"]
        comparison = new_mi_operation(op, block)
        add_reg_op(comparison, op.OP_src1, first)
        add_reg_op(comparison, op.OP_src2, second)
        return LLVM_PREDICATE_TO_CCODE[pred], add_reg_res(comparison, op.RES_EFLAGS)

    # A constant on the left is not canonical LLVM, but legal: turn around.
    if (
        _match_immediate_simple(lhs) is not None
        and _match_immediate_simple(rhs) is None
    ):
        lhs, rhs = rhs, lhs
        ccode = CCODE_INVERTED[LLVM_PREDICATE_TO_CCODE[pred]]
    else:
        ccode = LLVM_PREDICATE_TO_CCODE[pred]
    compare_zero = _is_zero(rhs)
    # `x > -1` is how LLVM spells `x >= 0`, which is a sign test.
    if ccode is CCODE.GREATER and _is_all_ones(rhs, bits):
        ccode = CCODE.GREATER_EQUAL
        compare_zero = True

    users = g.data_uses(llvm_icmp)
    fold_loads = local_flags or (
        len(users) == 1
        and isinstance(users[0], OpOperand)
        and (g.value_block(users[0].owner) is g.value_block(llvm_icmp))
    )

    if compare_zero:
        # Against zero, `test` and `cmp` leave the same flags, with OF clear:
        # less and greater-or-equal are the sign flag alone.
        if ccode is CCODE.LESS:
            ccode = CCODE.SIGN
        elif ccode is CCODE.GREATER_EQUAL:
            ccode = CCODE.NOT_SIGN
        # A target intrinsic's boolean that is a SETcc of its flags, such as
        # an SSE4.2 string comparison's flag projection: those flags, with
        # its condition or the opposite one.
        if (
            ccode in (CCODE.EQUAL, CCODE.NOT_EQUAL)
            and g.matches(lhs, generic_ops.I_BuiltinCall)
            and (setcc := _setcc_source(_isel_value_now(ctx, lhs))) is not None
            and not _flags_pin_into_loop(ctx, lhs, block)
        ):
            condition, flags = setcc
            if ccode is CCODE.EQUAL:
                condition = negate_ccode(condition)
            return condition, flags
        # A vector's or-reduction against zero: `ptest` of the vector.
        if ccode in (CCODE.EQUAL, CCODE.NOT_EQUAL) and (
            (flags := _isel_vectors.zero_test_flags(ctx, block, lhs)) is not None
        ):
            return ccode, flags
        # A value computed in memory only has no register to test; the
        # instruction on memory leaves the flags (_match_read_modify_write()
        # checked that they say what this comparison asks).
        if (flags := _read_modify_write_flags(ctx, lhs)) is not None:
            return ccode, flags
        if (
            ccode in (CCODE.EQUAL, CCODE.NOT_EQUAL)
            and fold_loads
            and g.matches(lhs, generic_ops.I_Or)
            and (flags := _isel_halves_test(ctx, block, llvm_icmp, lhs, bits))
            is not None
        ):
            return ccode, flags
        if (
            REUSE_FLAGS
            and ccode in ZERO_SIGN_CONDITIONS
            and g.matches(lhs, generic_ops.I_And)
            and len(g.data_uses(lhs)) == 1
            and g.value_block(lhs) is g.value_block(llvm_icmp)
            and g.result_value(lhs) not in ctx.value_map
            and _bmi_and_idiom(ctx, g.operation(lhs), bits)
            and (flags := _reuse_flags(ctx, lhs, bits, ccode)) is not None
        ):
            # ANDN, BLSR or BLSI sets ZF and SF as the TEST of the AND's
            # operands would, in one instruction instead of two.
            return ccode, flags
        if (
            g.matches(lhs, generic_ops.I_And)
            and len(g.data_uses(lhs)) == 1
            and (g.value_block(lhs) is g.value_block(llvm_icmp))
            and (g.result_value(lhs) not in ctx.value_map)
        ):
            bit_test = (
                _match_bit_test(g.operation(lhs), bits)
                if ccode in (CCODE.EQUAL, CCODE.NOT_EQUAL)
                else None
            )
            if bit_test is not None:
                # The bit lands in CF: clear for equal to zero, set otherwise.
                value, bit = bit_test
                ccode = CCODE.ABOVE_EQUAL if ccode is CCODE.EQUAL else CCODE.BELOW
                return ccode, _isel_bit_test(ctx, block, value, bit, bits)
            first, second = g.data_inputs(g.operation(lhs))
            if _match_immediate_simple(first) is not None:
                first, second = second, first
            mask = _match_immediate_simple(second)
            if mask is not None and (
                flags := _isel_narrow_test(
                    ctx, block, first, mask, bits, ccode, fold_loads=fold_loads
                )
            ):
                return ccode, flags
            operands = _match_flag_operands(
                ctx, first, second, bits, fold_loads=fold_loads, commutative=True
            )
            return ccode, _emit_flag_operation(ctx, block, _TEST_FORMS, bits, operands)
        if (
            REUSE_FLAGS
            and bits in (32, 64)
            and (
                g.matches(lhs, generic_ops.I_Add)
                or g.matches(lhs, generic_ops.I_Sub)
                or g.matches(lhs, generic_ops.I_And)
                or g.matches(lhs, generic_ops.I_Or)
                or g.matches(lhs, generic_ops.I_Xor)
                or g.matches(lhs, generic_ops.I_Shl)
                or g.matches(lhs, generic_ops.I_LShr)
                or g.matches(lhs, generic_ops.I_AShr)
            )
        ):
            flags = _reuse_flags(ctx, lhs, bits, ccode)
            if flags is not None:
                return ccode, flags
        match = _match_load_address_operand(ctx, lhs) if fold_loads else None
        if match is not None:
            operands = _FlagOperands("mi", immediate=0, load=match[0], address=match[1])
            return ccode, _emit_flag_operation(ctx, block, _CMP_FORMS, bits, operands)
        operands = _FlagOperands("rr", first=lhs, second=lhs)
        return ccode, _emit_flag_operation(ctx, block, _TEST_FORMS, bits, operands)

    if (
        bits == 16
        and ctx.policy.promote_imm16_compares
        and (
            flags := _isel_promoted_compare(
                ctx, block, lhs, _match_immediate(rhs, 16), ccode, fold_loads
            )
        )
    ):
        return ccode, flags
    if (
        REUSE_FLAGS
        and bits in (32, 64)
        and (carried := _add_carry_flags(ctx, lhs, rhs, ccode, bits)) is not None
    ):
        return carried
    if (
        ccode in (CCODE.EQUAL, CCODE.NOT_EQUAL)
        and fold_loads
        and _is_all_ones(rhs, bits)
        and g.matches(lhs, generic_ops.I_And)
        and (flags := _isel_halves_test(ctx, block, llvm_icmp, lhs, bits)) is not None
    ):
        return ccode, flags
    if ccode in (CCODE.EQUAL, CCODE.NOT_EQUAL) and (
        flags := _isel_bit_equality(ctx, llvm_icmp, lhs, rhs, bits)
    ):
        return ccode, flags
    if ccode in (CCODE.EQUAL, CCODE.NOT_EQUAL) and (
        flags := _isel_subset_test(ctx, block, llvm_icmp, lhs, rhs, bits)
    ):
        return ccode, flags
    if (
        bits == 64
        and ccode in (CCODE.BELOW, CCODE.ABOVE_EQUAL)
        and len(users) == 1
        and isinstance(users[0], OpOperand)
        and users[0].owner.name is generic_ops.I_Br
        and users[0].owner.block is llvm_icmp.block
        and (flags := _isel_shifted_threshold(ctx, block, lhs, rhs)) is not None
    ):
        return ccode, flags
    operands = _match_flag_operands(
        ctx, lhs, rhs, bits, fold_loads=fold_loads, commutative=False
    )
    return ccode, _emit_flag_operation(ctx, block, _CMP_FORMS, bits, operands)


def _isel_shifted_threshold(
    ctx: X86ISel, block: Block, value: Value, threshold: Value
) -> Value | None:
    """For a strict unsigned threshold C divisible by 2**s, compare
    x >> s against C >> s. Bits below s cannot change which side of the
    threshold x is on. Keep the immediate form instead of materializing
    a large constant, as LLVM does for aligned radix thresholds.
    """
    constant = g.int_constant(threshold)
    if (
        constant is None
        or _match_compare_immediate(threshold, 64) is not None
        or len(threshold.uses) != 1
    ):
        return None
    unsigned = constant & ((1 << 64) - 1)
    shift = (unsigned & -unsigned).bit_length() - 1
    scaled = unsigned >> shift
    if scaled >= 1 << 31 or _match_load_address_operand(ctx, value) is not None:
        # A register shift would lose an otherwise folded memory compare.
        return None
    op = I_SHR64ri
    shr = new_mi_operation(op, block, op.properties_type(src2=shift))
    _isel_reg_op(ctx, shr, op.OP_src1, value)
    shifted = add_reg_res(shr, op.RES_dst)
    add_reg_res(shr, op.RES_EFLAGS)
    op = _CMP_FORMS[64]["ri"]
    compare = new_mi_operation(op, block, op.properties_type(src2=scaled))
    add_reg_op(compare, op.OP_src1, shifted)
    return add_reg_res(compare, op.RES_EFLAGS)


def _half_load(value: Value) -> Operation | None:
    """The plain load that `value` is, or a freeze of, read only there."""
    if g.matches(value, generic_ops.I_Freeze):
        if len(value.uses) != 1:
            return None
        value = g.data_inputs(g.operation(value))[0]
    if not g.matches(value, generic_ops.I_Load) or len(value.uses) != 1:
        return None
    load = g.operation(value)
    access = load.props(generic_ops.LoadProperties)
    if access.volatile or access.ordering is not None or access.extension is not None:
        return None
    return load


def _isel_halves_test(
    ctx: X86ISel, block: Block, comparison: Operation, value: Value, bits: int
) -> Value | None:
    """`(a | b) == 0` or `(a & b) == -1` where `a` and `b` are the two
    halves of a word in memory: `cmp $0` or `cmp $-1` of the word.

    Either half may be frozen, as `combine.icmp.merge-bit-tests` leaves the
    select form `a != 0 || b != 0`. Generic MIR cannot load the word for
    that: the word is poison where either half is, and the frozen form is
    defined when `a` is nonzero. The bits an instruction reads from memory
    are no poison, and for each half they are a value its load or freeze
    may give, so the word's test answers as the halves' does. Which half
    lies lower does not matter. Both loads read one state, and fold into
    the `cmp` as each would alone (`_match_load_address_operand()`).
    """
    ones = g.matches(value, generic_ops.I_And)
    if (
        bits not in (8, 16, 32)
        or not (ones or g.matches(value, generic_ops.I_Or))
        or len(g.data_uses(value)) != 1
        or g.value_block(value) is not g.value_block(comparison)
        or g.result_value(value) in ctx.value_map
    ):
        return None
    first, second = g.data_inputs(g.operation(value))
    first_load, second_load = _half_load(first), _half_load(second)
    if first_load is None or second_load is None:
        return None
    loads = first_load, second_load
    if optional_input_state(loads[0]) is not optional_input_state(loads[1]):
        return None
    policy = ctx.policy.disambiguation
    addresses = tuple(
        memory_address(load.operands[0].value, ctx.data_layout, policy)
        for load in loads
    )
    if addresses[0] is None or addresses[1] is None:
        return None
    if address_difference(addresses[0], addresses[1]) == bits // 8:
        low = 0
    elif address_difference(addresses[1], addresses[0]) == bits // 8:
        low = 1
    else:
        return None
    first_match = _match_load_address_operand(ctx, first)
    second_match = _match_load_address_operand(ctx, second)
    if (
        first_match is None
        or second_match is None
        # Folding may have moved a load to a later state.
        or _state_input(ctx, first_load) is not _state_input(ctx, second_load)
    ):
        return None
    word = 2 * bits
    immediate = (-1 if word == 64 else (1 << word) - 1) if ones else 0
    load, address = second_match if low else first_match
    operands = _FlagOperands("mi", immediate=immediate, load=load, address=address)
    flags = _emit_flag_operation(ctx, block, _CMP_FORMS, word, operands)
    isel_map_state(ctx, loads[1 - low], state_result(g.operation(flags)))
    return flags


def _isel_subset_test(
    ctx: X86ISel, block: Block, llvm_icmp: Operation, lhs: Value, rhs: Value, bits: int
) -> Value | None:
    """The flags of `(x & y) == y`, whether `y` has no bit outside `x`, as
    BMI's ANDN of `~x & y`, which is zero then: LLVM's combine of this
    comparison. The AND must have this comparison as its only user, in its
    block, as for a TEST of its operands."""
    if X86Feature.FeatureBMI not in ctx.policy.features or bits not in (32, 64):
        return None
    for masked, subset in ((lhs, rhs), (rhs, lhs)):
        if (
            not g.matches(masked, generic_ops.I_And)
            or len(g.data_uses(masked)) != 1
            or g.value_block(masked) is not g.value_block(llvm_icmp)
            or g.result_value(masked) in ctx.value_map
            or _gpr_bits(masked) != bits
        ):
            continue
        first, second = g.data_inputs(g.operation(masked))
        if second is subset:
            other = first
        elif first is subset:
            other = second
        else:
            continue
        op = I_ANDN64rr if bits == 64 else I_ANDN32rr
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_src1, other)
        _isel_reg_op(ctx, operation, op.OP_src2, subset)
        add_reg_res(operation, op.RES_dst)
        return add_reg_res(operation, op.RES_EFLAGS)
    return None


def _isel_promoted_compare(
    ctx: X86ISel,
    block: Block,
    lhs: Value,
    immediate: int | None,
    ccode: CCODE,
    fold_loads: bool,
) -> Value | None:
    """A 16-bit `cmp` of `lhs` with an immediate (its 16 bits) that needs all
    16 bits, as the 32-bit `cmp` of both extended, which has no
    length-changing prefix: LLVM's EmitCmp. Signed conditions sign-extend,
    the others zero-extend unless the register is sign-extended already.
    None for an immediate of a byte, and for a load the `cmp` can read
    itself."""
    if immediate is None:
        return None
    signed_immediate = immediate - (1 << 16) if immediate >> 15 else immediate
    if -128 <= signed_immediate < 128:
        return None
    if fold_loads and _match_load_address_operand(ctx, lhs) is not None:
        return None
    value = _isel_value_now(ctx, lhs)
    if value is None:
        return None
    signed = ccode in _SIGN_CONDITIONS or (
        ccode in (CCODE.EQUAL, CCODE.NOT_EQUAL)
        and ctx.extensions is not None
        and ctx.extensions.is_extended(value, 16, ExtensionKind.SIGN, 32)
    )
    extended = _isel_extended(ctx, block, lhs, 16, 32, signed=signed)
    op = I_CMP32ri
    operation = new_mi_operation(
        op,
        block,
        op.properties_type(
            src2=(signed_immediate if signed else immediate) & 0xFFFFFFFF
        ),
    )
    add_reg_op(operation, op.OP_src1, extended)
    return add_reg_res(operation, op.RES_EFLAGS)


def _isel_condition(
    ctx: X86ISel, llvm_conv: Value, block: Block
) -> tuple[CCODE, Value]:
    # A private freeze of a comparison needs no boolean materialization: the
    # machine comparison chooses concrete flags even for a poison input.
    # Do not bypass a shared freeze, whose other uses must see the same bits.
    # The comparison may have other users: they need not see the frozen bits.
    # A byte `and`/`or`/`xor` of booleans (the branch split's conditions)
    # likewise leaves concrete flags for the branch below.
    if (
        g.matches(llvm_conv, generic_ops.I_Freeze)
        and len(g.data_uses(llvm_conv)) == 1
        and (
            g.matches(g.input_value(llvm_conv, 0), generic_ops.I_ICmp)
            or g.matches(g.input_value(llvm_conv, 0), generic_ops.I_FCmp)
            or g.matches(g.input_value(llvm_conv, 0), *_BOOLEAN_LOGIC)
            or logical_parts(g.input_value(llvm_conv, 0)) is not None
            or _private_shifted_bit(g.input_value(llvm_conv, 0)) is not None
            or _shifted_bit_by_count(g.input_value(llvm_conv, 0)) is not None
        )
    ):
        llvm_conv = g.input_value(llvm_conv, 0)
    if (
        g.value_type(llvm_conv) == LLVMIntegerType(1)
        and (comparison := _complement(llvm_conv, 1)) is not None
        and g.matches(comparison, generic_ops.I_ICmp, generic_ops.I_FCmp)
        and g.value_block(comparison) is g.value_block(llvm_conv)
        and isel_parent(ctx, g.operation(comparison)) is block
    ):
        # Keep a private inverted comparison on flags. A split condition
        # can leave this XOR in front of a branch, even when the original
        # comparison alone would select directly to a Jcc.
        condition, flags = _isel_condition(ctx, comparison, block)
        return negate_ccode(condition), flags
    if g.matches(llvm_conv, I_BitTest):
        return CCODE.BELOW, _isel_switch.bit_test_flags(
            ctx, g.operation(llvm_conv), block
        )
    if g.matches(llvm_conv, I_WideCompare) and _isel_carry.wide_compare_reads_flags(
        g.operation(llvm_conv)
    ):
        return _isel_carry.wide_compare_flags(ctx, g.operation(llvm_conv), block)
    if g.matches(llvm_conv, generic_ops.I_ICmp):
        return _isel_icmp_flags(ctx, g.operation(llvm_conv))
    if (
        g.matches(llvm_conv, generic_ops.I_FCmp)
        and g.operation(llvm_conv).props(CompareProperties).pred in _FCMP_CONDITIONS
        and (g.value_type(g.input_value(llvm_conv, 0)) is not typ_x86_fp80)
    ):
        # Branch or move on the flags rather than on a byte made of them; a
        # condition that also needs the parity flag becomes two instructions
        # (_emit_conditional() in x86/emit.py, _isel_select()).
        return (
            _FCMP_CONDITIONS[g.operation(llvm_conv).props(CompareProperties).pred],
            _isel_fcmp_flags(ctx, g.operation(llvm_conv)),
        )
    if g.value_type(llvm_conv) != LLVMIntegerType(1):
        raise ValueError("Expected a scalar i1 condition")
    if g.matches(llvm_conv, generic_ops.I_ExtractValue):
        # The overflow bit of `with.overflow` arithmetic is a SETcc of its
        # flags: read those with its condition, `cmovo` on the `add` rather
        # than `seto`, `test` and `cmovne`.
        setcc = _setcc_source(_isel_value_now(ctx, llvm_conv))
        if setcc is not None and not _flags_pin_into_loop(ctx, llvm_conv, block):
            return setcc
    if len(g.data_uses(llvm_conv)) == 1 and (
        by_count := _shifted_bit_by_count(llvm_conv)
    ):
        # `trunc i1 (x >> n)` is bit n of x, in CF after `bt` as for the
        # spelling `(x >> n) & 1 != 0`, also where `trunc nuw` says the
        # shift is 0 or 1.
        source, count = by_count
        return CCODE.BELOW, _isel_bit_test(
            ctx, block, source, count, g.integer_bits(source)
        )
    if not _zero_or_one(ctx, llvm_conv):
        shifted = _private_shifted_bit(llvm_conv)
        if shifted is not None:
            # `trunc i1 (x >> n)` is bit n of x: a `test` of its mask where
            # an immediate holds that, which fuses with the branch, and
            # `bt` otherwise, which leaves the bit in CF (LowerAndToBT).
            source, bit = shifted
            bits = g.integer_bits(source)
            if bit < 32:
                flags = _isel_narrow_test(
                    ctx,
                    block,
                    source,
                    1 << bit,
                    bits,
                    CCODE.NOT_EQUAL,
                    fold_loads=False,
                )
                if flags is None and bits == 32:
                    operands = _FlagOperands("ri", first=source, immediate=1 << bit)
                    flags = _emit_flag_operation(
                        ctx, block, _TEST_FORMS, bits, operands
                    )
                if flags is not None:
                    return CCODE.NOT_EQUAL, flags
            return CCODE.BELOW, _isel_bit_test(ctx, block, source, bit, bits)
        # Only bit 0 holds the boolean: a `trunc` to i1 is free and leaves
        # the bits above, as LLVM's promoted booleans do until a branch or
        # select zero-extends them in-register.
        operands = _FlagOperands("ri", first=llvm_conv, immediate=1)
        return CCODE.NOT_EQUAL, _emit_flag_operation(
            ctx, block, _TEST_FORMS, 8, operands
        )
    if g.matches(llvm_conv, *_BOOLEAN_LOGIC) or logical_parts(llvm_conv):
        # A byte `and`/`or`/`xor` leaves the flags `test` would.
        value = _isel_value_now(ctx, llvm_conv)
        if (
            value is not None
            and isinstance(value.owner, Operation)
            and value.owner.name in _BYTE_FORMS
            and value is value.owner.results[0]
            and not _flags_pin_into_loop(ctx, llvm_conv, block)
        ):
            return CCODE.NOT_EQUAL, value.owner.results[-1]
    operation = new_mi_operation(I_TEST8rr, block)
    _isel_reg_op(ctx, operation, I_TEST8rr.OP_src1, llvm_conv)
    _isel_reg_op(ctx, operation, I_TEST8rr.OP_src2, llvm_conv)
    return CCODE.NOT_EQUAL, add_reg_res(operation, I_TEST8rr.RES_EFLAGS)


def _setcc_source(value: Value | None) -> tuple[CCODE, Value] | None:
    """The condition and flags of the SETcc that `value`, a selected
    boolean, zero-extends (`_setcc()`), or None."""
    if value is None or not isinstance(value.owner, Operation):
        return None
    extend = value.owner
    if extend.name is not I_MOVZX32rr8:
        return None
    byte = extend.operands[0].value
    setcc = byte.owner
    if not isinstance(setcc, Operation) or setcc.name is not I_SETCCr:
        return None
    condition = setcc.props(SETCCrProperties).cond
    return condition, setcc.operands[0].value


def _source_loops(ctx: X86ISel) -> LoopInfo[Block]:
    """The loops of the source function, computed on first use."""
    if ctx.source_loops is None:
        ctx.source_loops = compute_loopinfo(
            ctx.source.entry(), predecessor_blocks, successor_blocks
        )
    return ctx.source_loops


def _loop_calls(ctx: X86ISel, loop: Loop[Block]) -> bool:
    """Whether `loop` or a loop inside it calls a function: a value live
    across it then needs a callee-saved register or a stack slot."""
    calls = ctx.loop_calls.get(loop)
    if calls is None:
        calls = any(
            _loop_calls(ctx, member)
            if isinstance(member, Loop)
            else any(
                operation.name is generic_ops.I_Call
                or operation.name is generic_ops.I_Invoke
                for operation in member.operations
            )
            for member in loop.members
        )
        ctx.loop_calls[loop] = calls
    return calls


def _flags_pin_into_loop(ctx: X86ISel, llvm_value: Value, block: Block) -> bool:
    """Whether a reader in `block` of the flags of the instruction computing
    `llvm_value` would pin that instruction into a loop it is computed in
    front of: placement puts it with the reader of its flags
    (doc/placement.md), and every iteration would repeat it."""
    source_block = g.value_block(llvm_value)
    if ctx.value_map.get(source_block) is block:
        return False
    reader = next(
        (
            use.owner.block
            for use in llvm_value.uses
            if isinstance(use, OpOperand)
            and ctx.value_map.get(use.owner.block) is block
        ),
        None,
    )
    if reader is None:
        return False
    loops = _source_loops(ctx).node2loop
    reader_loop = loops.get(reader)
    loop = loops.get(source_block)
    # Unless some loop holds the reader and not the definition, the reader's
    # loop is the definition's or one around it.
    while loop is not None and loop is not reader_loop:
        loop = loop.parent
    return reader_loop is not None and loop is None


def _zero_or_one(ctx: X86ISel, value: Value, depth: int = 0) -> bool:
    """Whether the register of the i1 `value` holds 0 or 1 in its low byte:
    a compare's `setcc`, a constant, a load (memory holds booleans as 0 or
    1), and logic and selects of such values."""
    if g.int_constant(value) is not None:
        return True
    if not isinstance(value.owner, Operation) or depth > 4:
        return False
    owner = value.owner
    if owner.name in (generic_ops.I_ICmp, generic_ops.I_FCmp, generic_ops.I_Load):
        return True
    if owner.name is generic_ops.I_Trunc:
        # `trunc nuw` promises a source of 0 or 1, and a source known to be
        # one (a bool loaded with range [0,2), a zext of i1) keeps the bits
        # above bit 0 clear too: `test r, r` as LLVM, not `test $1`. Only
        # for a source of a byte or more: the carrier of a narrower one may
        # hold other bits in the rest of its low byte.
        source = g.input_value(value, 0)
        if (
            g.value_type(value) == LLVMIntegerType(1)
            and _shifted_bit_by_count(value) is not None
            and not _bit_read_by_logic(ctx, value)
        ):
            return True  # `bt; setb` (`_isel_trunc()`)
        return g.integer_bits(source) >= 8 and (
            owner.props(generic_ops.CastProperties).flags & FLAG_NUW != 0
            or _integer_zero_or_one(ctx, source, depth + 1)
        )
    if owner.name is generic_ops.I_And:
        # One clean operand clears the bits above bit 0.
        return any(_zero_or_one(ctx, v, depth + 1) for v in g.data_inputs(owner))
    if owner.name is generic_ops.I_Freeze or owner.name in _BOOLEAN_LOGIC:
        inputs = g.data_inputs(owner)
    elif owner.name is generic_ops.I_Select:
        if (parts := logical_parts(value)) is not None:
            # Logical selects become AND/OR, so bits above bit 0 also come
            # from the condition. A trunc condition can leave them set even
            # when both select arms are canonical zero/one booleans.
            inputs = parts[1:]
        else:
            inputs = g.data_inputs(owner)[1:]
    else:
        return False
    return all(_zero_or_one(ctx, v, depth + 1) for v in inputs)


def _integer_zero_or_one(ctx: X86ISel, value: Value, depth: int) -> bool:
    """Whether the integer `value` is 0 or 1: a load or result with range
    metadata within [0,2), a zext of such a value or of a 0/1 boolean, or
    an integer whose bounds say so."""
    if not isinstance(value.owner, Operation) or depth > 4:
        return False
    owner = value.owner
    ranges = g.range_bounds(owner)
    if ranges and all(
        0 <= low < high <= 2
        for low, high in zip(ranges[::2], ranges[1::2], strict=True)
    ):
        return True
    if owner.name is generic_ops.I_ZExt:
        source = g.input_value(value, 0)
        if g.value_type(source) == LLVMIntegerType(1):
            return _zero_or_one(ctx, source, depth + 1)
        return _integer_zero_or_one(ctx, source, depth + 1)
    return unsigned_upper_bound(value) <= 1


def _isel_loop_infinite(ctx: X86ISel, source: Operation) -> None:
    """A generic LOOP_INFINITE stays one, with both its edges: the loop goes
    on along the first, the second leads to the trap (doc/infinite_loops.md)."""
    source_block = g.value_block(source)
    assert source_block is not INVALID_BLOCK
    block = isel_block(ctx, source_block)
    for edge in source_block.outs:
        _isel_jumptarget(ctx, source_block, edge.dest)
    properties = MIOperationProperties()
    copy_successor_probabilities(source_block, block)
    new_mi_operation(LOOP_INFINITE, block, properties)


def _isel_abnormal_dispatch(ctx: X86ISel, source: Operation) -> None:
    """The dispatch block of abnormal edges stays one, with an edge to each
    arrival (doc/returns_twice.md)."""
    source_block = g.value_block(source)
    assert source_block is not INVALID_BLOCK
    block = isel_block(ctx, source_block)
    for edge in source_block.outs:
        # The jump sets the result, in the registers the arrival takes it in.
        result = tuple(
            _isel_eh._undef_value(ctx, part, block)
            for part in _isel_eh.arrival_parts(edge.dest)
        )
        values = _isel_eh.arrival_edge_values(ctx, source_block, edge.dest, result)
        _isel_jumptarget(ctx, source_block, edge.dest, values=values)
    copy_successor_probabilities(source_block, block)
    new_mi_operation(ABNORMAL_DISPATCH, block, MIOperationProperties())


def _isel_br(ctx: X86ISel, llvm_br: Operation) -> None:
    source_block = g.value_block(llvm_br)
    assert source_block is not INVALID_BLOCK
    block = isel_block(ctx, source_block)

    edges = source_block.outs
    if len(edges) == 1:
        assert not g.data_inputs(llvm_br)
        _isel_jumptarget(ctx, source_block, edges[0].dest)
        new_mi_operation(I_JMP_1, block)
    else:
        assert len(edges) == 2 and len(g.data_inputs(llvm_br)) == 1
        llvm_cond = llvm_br.operands[0].value
        ccode, eflags = _isel_condition(ctx, llvm_cond, block)

        # Keep the taken edge first and the fallthrough edge second. Both
        # may lead to one block with different values: each passes its own.
        for edge in edges:
            values = _isel_eh.edge_operand_values(ctx, edge)
            _isel_jumptarget(ctx, source_block, edge.dest, values=values)
        properties = I_JCC_1.properties_type(cond=ccode)
        # The edges are in the generic branch's order.
        copy_successor_probabilities(source_block, block)
        operation = new_mi_operation(I_JCC_1, block, properties)
        add_reg_op(operation, I_JCC_1.OP_EFLAGS, eflags)


def _isel_indirect_br(ctx: X86ISel, llvm_indirect_br: Operation) -> None:
    """Jump to a `blockaddress`, retaining every possible landing edge.

    A sole target read can be the jump's memory operand if no effect is
    crossed and its output state goes to the successors, directly or
    through a state join with other reads only, as an interpreter's
    dispatch joins the opcode's read with the table's
    (`_dispatch_state_join()`). Other readers of that state would need a
    definition before the terminator; keep those loads separate.
    """
    source_block = g.value_block(llvm_indirect_br)
    assert source_block is not INVALID_BLOCK
    block = isel_block(ctx, source_block)
    assert len(g.data_inputs(llvm_indirect_br)) == 1
    target = llvm_indirect_br.operands[0].value
    match = _match_load_address_operand(ctx, target)
    join = None
    if match is not None:
        load, _ = match
        edge_states = {edge.operands[0] for edge in source_block.outs}
        if any(
            use not in edge_states
            for result in load.results
            if result.type is type_state
            for use in result.uses
        ):
            join = _dispatch_state_join(load, edge_states)
            if join is None:
                match = None
    if match is not None:
        load, address = match
        jump = new_mi_operation(I_JMP64m, block)
        if join is None:
            _isel_state_op(ctx, jump, I_JMP64m.OP_state, _state_input(ctx, load))
        else:
            # The read waits for the join's other reads too, which nothing
            # orders against it; the jump's state is then the join's. The
            # mapping has to stand before the edges ask for the join.
            inputs = [
                operand.value
                for operand in join.operands
                if operand.value.owner is not load
            ]
            if (own := optional_input_state(load)) is not None and own not in inputs:
                inputs.append(own)
            selected = new_mi_operation(STATE_JOIN, block)
            for state in inputs:
                _set_or_enqueue_state(ctx, add_mi_operand(selected, type_state), state)
            add_mi_operand(jump, type_state).set(selected.add_result(type_state))
        _isel_address_op(ctx, jump, I_JMP64m.OP_dst, address)
        state = add_state_res(jump, I_JMP64m.RES_state)
        isel_map_state(ctx, load, state)
        if join is not None:
            ctx.state_joins[join.results[0]] = state
    for edge in source_block.outs:
        _isel_jumptarget(ctx, source_block, edge.dest)
    copy_successor_probabilities(source_block, block)
    if match is None:
        jump = new_mi_operation(I_JMP64r, block)
        _isel_reg_op(ctx, jump, I_JMP64r.OP_dst, target)


def _dispatch_state_join(
    load: Operation, edge_states: set[BlockEdgeOperand]
) -> Operation | None:
    """The state join through which a computed goto's target read reaches
    the edges: the read's state has no other reader, the join's result goes
    to the edges alone, and the join's other inputs are reads, the block's
    incoming state or the read's own input. Ordering the target read after
    them changes nothing it reads, so the jump can read it and stand for
    the join. None for any other shape."""
    states = [result for result in load.results if result.type is type_state]
    if len(states) != 1 or len(states[0].uses) != 1:
        return None
    use = states[0].uses[0]
    join = use.owner if isinstance(use, OpOperand) else None
    if (
        not isinstance(join, Operation)
        or join.name is not STATE_JOIN
        or join.block is not load.block
        or any(use not in edge_states for use in join.results[0].uses)
    ):
        return None
    own = optional_input_state(load)
    for operand in join.operands:
        value = operand.value
        owner = value.owner
        if value is states[0] or value is own or isinstance(owner, Block):
            continue
        if not (isinstance(owner, Operation) and unordered_load(owner)):
            return None
    return join


def _match_tail_call(ctx: X86ISel, llvm_return: Operation) -> Operation | None:
    """Recognize the return relationship before scheduling can obscure it.

    The block's last state must come from a call, or a call nothing waits
    for must compute the returned value (`last_call()`). Pure
    instructions may stand anywhere, but a load, store, or trapping
    operation after the call keeps an ordinary call/return. A call that
    cannot jump stays one (`_tail_call_obstacle()`), except a `musttail`
    call: that is an error, with the reason.
    """
    block = g.value_block(llvm_return)
    call = last_call(block)
    if call is None:
        return None
    obstacle = tail_call_obstacle(
        ctx.source,
        block,
        call,
        enabled=ctx.policy.tail_calls,
        sret_argument=ctx.sret_argument,
        checked_extension_bits=1,
    ) or _tail_call_obstacle(ctx, llvm_return, call)
    if obstacle is None:
        return call
    if is_musttail(call):
        raise musttail_error(obstacle)
    return None


def _tail_call_obstacle(
    ctx: X86ISel, llvm_return: Operation, call: Operation
) -> str | None:
    """Why `call`, the last call before `llvm_return`, cannot be a tail jump
    on x86 beyond the shared reasons (`tail_call_obstacle()`); None if it
    can.

    The result must come back where the function returns it, not in memory
    or on the x87 stack. The callee must keep the registers the caller's
    caller expects kept. Arguments must be in registers, except for a
    `musttail` call whose prototype matches the caller's. Its stack
    arguments reuse the incoming slots via `_isel_call()`, and a byval
    copy is made before the epilogue.
    """
    properties = g.call_properties(call)
    musttail = properties.tail_kind is TailCallKind.MUSTTAIL
    if ctx.calling_convention.return_pointer:
        return "the result is returned in memory"
    if any(
        register in (_isel_fp80.R_ST0, _isel_fp80.R_ST1)
        for register in ctx.calling_convention.return_values
    ):
        return "the result is returned on the x87 stack"
    if not musttail and any(
        _isel_eh.scalar_parts(g.value_type(arg)) is not None
        or g.value_type(arg) is typ_x86_fp80
        for arg in g.call_arguments(call)
    ):
        # An i128, struct or array passes as several parts; only a musttail
        # call, whose prototype is the caller's, has them placed checked.
        return "an argument passes in several parts"
    if g.value_block(llvm_return).outs[0].operands[1:]:
        result_type = g.result_value(call).type
        result_constraint = (
            result_type.register_constraint
            if isinstance(result_type, RegisterValueType)
            else None
        )
        if result_constraint is None:
            result_constraint = FixedRegisterResult(
                ctx.calling_convention.return_values[0]
            )
        return_constraint = ctx.return_values[0].type
        assert isinstance(return_constraint, FixedRegisterResult)
        if (
            result_constraint.register is not return_constraint.register
            or result_constraint.subregister_index
            is not return_constraint.subregister_index
        ):
            # A tail jump cannot move the callee's result after it returns.
            return "the callee returns the result elsewhere"
    convention = _call_convention(ctx, call, tail=True)
    if convention.return_pointer:
        return "the callee returns its result in memory"
    if convention.clobbers & _callee_saved_units(ctx):
        # A C function's caller expects RBX and R12 to R15 back, which a
        # preserve_none callee need not keep.
        return "the callee does not keep the registers the caller keeps"
    indirect = not isinstance(g.payload(call.operands[0].value), LLVMGlobalValue)
    stack_end = convention.stack_end()
    if stack_end:
        if not musttail:
            # Reusing the caller's incoming argument slots needs separate
            # lowering; the ordinary outgoing area dies in the epilogue.
            return "arguments are passed on the stack"
        if stack_end > ctx.calling_convention.stack_end():
            return "the callee takes more stack arguments than the caller"
        if _isel_dynamic_stack.call_area_alignment(convention) > (
            _isel_dynamic_stack.call_area_alignment(ctx.calling_convention)
        ):
            return "the callee requires stricter stack alignment than the caller"
    taken = set(convention.arguments)
    if properties.forwards_variadic_arguments:
        taken.update(_VARIADIC_REGISTERS)
    if indirect and set(_TAIL_TARGET_REGISTERS) <= taken:
        # The target needs a register no argument takes and no epilogue
        # restores; llc runs out of registers here.
        return "the arguments leave no register for an indirect target"
    return None


# The registers of GR64_TC an indirect tail jump's target can be in.
_TAIL_TARGET_REGISTERS = tuple(
    register for register in CLS_GR64_TC.members if register not in (R_RIP, R_RSP)
)


def _callee_saved_units(ctx: X86ISel) -> int:
    units = 0
    for callee_saved in ctx.callee_saves:
        register = assigned_register(callee_saved.entry)
        if register is not None and register is not R_RSP:
            units |= register.register_units
    return units


def _isel_return(ctx: X86ISel, llvm_return: Operation) -> None:
    source_block = g.value_block(llvm_return)
    assert source_block is not INVALID_BLOCK
    block = isel_block(ctx, source_block)
    if (call := _match_tail_call(ctx, llvm_return)) is not None:
        state, value = _isel_call(ctx, call, tail=True)
        assert isinstance(state, Value)
        assert isinstance(state.owner, Operation)
        # This is an ABI restoration edge, not a branch to emitted code. Its
        # operands make callee-save restoration visible to allocation and the
        # independent verifier. Call arguments remain operation operands.
        edge = block.add_successor(ctx.exit, [state])
        # The callee produces the results after the jump. Forwarding an
        # operation's own result on its successor edge is an output use,
        # not a register that must be available before the instruction.
        if ctx.return_values:
            members = _isel_eh.abi_parts(_isel_eh.call_result_type(call))
            if members is not None:
                returned: tuple[Value, ...] = ctx.aggregate_parts[g.result_value(call)][
                    : len(members)
                ]
            else:
                returned = () if value is None else (value,)
            for result in returned:
                assert isinstance(result.type, FixedRegisterResult)
                edge.add_operand(result)
        isel_add_callee_save_return_operands(ctx, edge)
        return

    new_mi_operation(I_RET64, block)
    edge = block.add_successor(ctx.exit)

    assert ctx.exit_state.number == 0
    operand = edge.add_operand()

    returned: list[Value] = []
    for source_value in [
        operand.value for operand in g.value_block(llvm_return).outs[0].operands[1:]
    ]:
        members = _isel_eh.abi_parts(g.value_type(source_value))
        if members is None:
            returned.append(source_value)
        else:
            returned.extend(_isel_eh.aggregate_parts(ctx, source_value)[: len(members)])
    if ctx.sret_argument is not None:
        returned.append(ctx.sret_argument)
    if ctx.return_pointer is not None:
        # Store the members where the caller's pointer says, then return it.
        source_block = g.value_block(llvm_return)
        if source_block.outs:
            block_end = source_block.outs[0].operands[0].value
        else:
            block_end = _state_input(ctx, llvm_return)
        access = _MemoryAccess(ctx, llvm_return, optional_input_state=block_end)
        (source_value,) = [
            operand.value for operand in g.value_block(llvm_return).outs[0].operands[1:]
        ]
        return_type = cast(
            LLVMFunctionType, g.function_declaration(ctx.source).value_type
        ).return_type
        for (offset, member), value in zip(
            memory_pieces(return_type, ctx.data_layout),
            returned,
            strict=True,
        ):
            if not is_arbitrary_instance(value):  # Poison members are left alone.
                access.store(
                    _member_moves(member)[1], ctx.return_pointer, offset, value
                )
        if access.state is None:
            _set_or_enqueue_block_end(ctx, operand, source_block)
        else:
            operand.set(access.state)
        edge.add_operand(ctx.return_pointer)
        isel_add_callee_save_return_operands(ctx, edge)
        return
    assert len(ctx.return_values) == len(returned)
    bridged = any(
        register in (_isel_fp80.R_ST0, _isel_fp80.R_ST1)
        for register in ctx.calling_convention.return_values
    )
    if bridged:
        returned_type = g.value_type(
            g.value_block(llvm_return).outs[0].operands[1].value
        )
        returned_types = _isel_eh.scalar_parts(returned_type) or (returned_type,)
        state, converted = _isel_fp80.bridge_abi(
            ctx,
            llvm_return,
            returned,
            returned_types,
            ctx.calling_convention.return_values,
            source_block.outs[0].operands[0].value,
            returning=True,
        )
        returned = list(converted)
        operand.set(state)
    for value in returned:
        byte = (
            _returned_condition_byte(ctx, block, value) if len(returned) == 1 else None
        )
        if byte is not None:
            edge.add_operand(byte)
        elif g.is_selected(value, ctx.function):
            edge.add_operand(value)
        else:
            isel_set_or_enqueue(ctx, edge.add_operand(), value)

    isel_add_callee_save_return_operands(ctx, edge)

    if not bridged:
        _set_or_enqueue_block_end(ctx, operand, source_block)


def _returned_condition_byte(
    ctx: X86ISel, block: Block, source_value: Value
) -> Value | None:
    """The `setcc` byte alone for a returned `i1` or `i8` that a comparison
    computes, integer or floating-point with a single test, or a bit test
    of `trunc (x >> n)` (`_shifted_bit_by_count()`), zero-extended
    or, negated, sign-extended: what the caller reads
    of such a result is AL, as llc returns it. The ABI does not extend an
    `i8` result, and an `i1` one to 8 bits only (`_return_extension()` in
    x86/isel/abi_phases.py); a caller extends what it reads wider. None for
    anything else, which keeps its register value."""
    function_type = g.function_declaration(ctx.source).value_type
    assert isinstance(function_type, LLVMFunctionType)
    return_type = function_type.return_type
    if not isinstance(return_type, LLVMIntegerType) or return_type.bits not in (1, 8):
        return None
    condition = source_value
    negate = False
    by_count = None
    if g.matches(source_value, generic_ops.I_ZExt, generic_ops.I_SExt):
        extended = g.value_type(source_value)
        if not isinstance(extended, LLVMIntegerType) or extended.bits > 8:
            return None
        condition = g.input_value(source_value, 0)
        negate = g.matches(source_value, generic_ops.I_SExt)
    if g.value_type(condition) != LLVMIntegerType(1):
        return None
    if g.matches(condition, generic_ops.I_FCmp):
        # One `setcc` for the conditions a single test decides, not those
        # that also look at the parity flag, nor x87 comparisons.
        predicate = g.operation(condition).props(CompareProperties).pred
        if (
            predicate not in _FCMP_CONDITIONS
            or ccode_needs_parity(_FCMP_CONDITIONS[predicate])
            or g.value_type(g.input_value(condition, 0)) is typ_x86_fp80
        ):
            return None
    elif (by_count := _shifted_bit_by_count(condition)) is not None:
        # Bit n of x by `trunc (x >> n)`, as `(x >> n) & 1 != 0` is.
        source, count = by_count
        ccode = CCODE.BELOW
        flags = _isel_bit_test(ctx, block, source, count, g.integer_bits(source))
    elif not g.matches(condition, generic_ops.I_ICmp):
        return None
    if by_count is None and g.matches(condition, generic_ops.I_ICmp):
        # Read in the comparison's own block, its flags may fold a load, as
        # the `setcc` of its value does (`_value_icmp()`).
        local = ctx.value_map.get(g.value_block(condition)) is block
        ccode, flags = _isel_icmp_flags(ctx, g.operation(condition), local_flags=local)
    elif by_count is None:
        ccode, flags = _isel_condition(ctx, condition, block)
    byte = _setcc_byte(block, flags, ccode)
    if not negate:
        return byte
    negation = new_mi_operation(I_NEG8r, block)
    add_reg_op(negation, I_NEG8r.OP_src1, byte)
    negated = add_reg_res(negation, I_NEG8r.RES_dst)
    add_reg_res(negation, I_NEG8r.RES_EFLAGS)
    return negated


def _isel_unreachable(ctx: X86ISel, llvm_unreachable: Operation) -> Value:
    """The end of a block that control never leaves, one of the terminators of
    x86/trap.py: `ud2` behind `llvm.trap` and where the policy asks for one,
    on Mach-O also unless it follows a call that does not return, otherwise no
    instruction. The block gets no edge, so nothing has to
    survive up to here, but in a function with unwind tables the caller's
    values of the callee-saved registers do: the terminator keeps them."""
    source_block = g.value_block(llvm_unreachable)
    block = isel_block(ctx, source_block)
    state_input = _state_input(ctx, llvm_unreachable)
    trap = (
        ctx.policy.trap_unreachable
        or _is_trap(state_input)
        or (
            ctx.policy.object_format is ObjectFormat.MACHO
            and not _is_after_noreturn_call(state_input)
        )
    )
    if ctx.policy.unwind_table:
        name = I_TRAP_KEEP if trap else I_UNREACHABLE_KEEP
        operation = new_mi_operation(name, block)
        _isel_state_op(ctx, operation, name.OP_state, state_input)
        _keep_callee_saves(ctx, operation)
        return add_state_res(operation, name.RES_state)
    name = I_TRAP if trap else I_UNREACHABLE
    operation = new_mi_operation(name, block)
    _isel_state_op(ctx, operation, name.OP_state, state_input)
    return add_state_res(operation, name.RES_state)


def _is_trap(state: Value) -> bool:
    """Whether `state` is that of a call of `llvm.trap`, which has no
    instruction of its own: the `unreachable` behind it provides the trap."""
    call = state.owner
    return isinstance(call, Operation) and callee_name(call) == "llvm.trap"


def _is_after_noreturn_call(state: Value) -> bool:
    call = state.owner
    return isinstance(call, Operation) and generic_ops.is_noreturn_call(call)


def _keep_callee_saves(ctx: X86ISel, trap: Operation) -> None:
    """Give a KEEPING terminator the caller's values of the callee-saved registers.
    A register the convention does not save (preserve_none's RBX and R12 to
    R15) reads an uncommitted ARBITRARY, which takes no register."""
    entries = {
        assigned_register(callee_saved.entry): callee_saved.entry
        for callee_saved in ctx.callee_saves
    }
    for register in PUSH_ORDER:
        value = entries.get(register)
        if value is None:
            value = new_arbitrary(trap.block, CLS_GR64)
        add_mi_operand(trap, RegisterClassOperand(CLS_GR64), value)


def _isel_int_constant(ctx: X86ISel, value: int, bits: int) -> Value:
    if not 0 < bits <= 64:
        raise Exception("Integer constant width not supported")
    value &= (1 << bits) - 1
    if value < 1 << 32:
        # A 32-bit register write zero-extends to the full physical register.
        op = I_MOV32ri
    elif value >= (1 << 64) - (1 << 31):
        op = I_MOV64ri32
        value -= 1 << 64
    else:
        op = I_MOV64ri
    operation = new_mi_operation(op, ctx.entry, op.properties_type(src=value))
    return add_reg_res(operation, op.RES_dst)


def _float_bits(source_type: LLVMType) -> int:
    if source_type is typ_float:
        return 32
    if source_type is typ_double:
        return 64
    raise ValueError("Only scalar float and double are supported")


def _known_float_bits(ctx: X86ISel, value: Value) -> int | None:
    """The encoding of a floating-point constant, or of a whole load of a
    constant-pool entry, which scalar legalization made of a nonzero one."""
    bits = g.float_constant_bits(value)
    if bits is not None or not g.matches(value, generic_ops.I_Load):
        return bits
    load = g.operation(value)
    access = load.props(MemoryAccessProperties)
    entry = g.payload(load.operands[0].value)
    if (
        access.volatile
        or access.ordering is not None
        or not isinstance(entry, LLVMGlobalVariable)
        or not entry.constant
        or not entry.name.startswith(pool_name_prefix(ctx.function.name))
        or not isinstance(entry.initializer, LLVMConstantFP)
        or entry.initializer.type is not g.value_type(value)
    ):
        return None
    return entry.initializer.bits


def _float_in_gpr(
    ctx: X86ISel, block: Block, op: MIOperationName, value: Value, bits: int
) -> Value:
    """The bits of a float in a general register: an immediate for a known
    constant, which needs no memory and which allocation rematerializes
    where a register moved from XMM would be spilled; else the move `op`."""
    known = _known_float_bits(ctx, value)
    if known is not None:
        return _isel_int_constant(ctx, known, bits)
    return _register_move(ctx, block, op, value)


def _register_move(
    ctx: X86ISel, block: Block, op: MIOperationName, value: Value
) -> Value:
    operation = new_mi_operation(op, block)
    if g.is_selected(value, ctx.function):
        add_reg_op(operation, op.OP_src, value)
    else:
        _isel_reg_op(ctx, operation, op.OP_src, value)
    return add_reg_res(operation, op.RES_dst)


def _isel_fp_binary(ctx: X86ISel, instruction: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, instruction)) is not None:
        assert isinstance(result, Value)
        return result
    width = _float_bits(g.value_type(instruction.results[0]))
    choices: dict[OperationName, tuple[MIOperationName, ...]] = {
        generic_ops.I_FAdd: (I_ADDSSrr, I_ADDSDrr, I_ADDSSrm, I_ADDSDrm),
        generic_ops.I_FSub: (I_SUBSSrr, I_SUBSDrr, I_SUBSSrm, I_SUBSDrm),
        generic_ops.I_FMul: (I_MULSSrr, I_MULSDrr, I_MULSSrm, I_MULSDrm),
        generic_ops.I_FDiv: (I_DIVSSrr, I_DIVSDrr, I_DIVSSrm, I_DIVSDrm),
    }
    inputs = g.data_inputs(instruction)
    lhs, rhs = inputs
    # Only the second operand can be in memory; commute add/mul when useful.
    lhs, memory = _match_binary_load(
        ctx,
        lhs,
        rhs,
        commutative=instruction.name in (generic_ops.I_FAdd, generic_ops.I_FMul),
    )
    if instruction.name is generic_ops.I_FAdd and (
        memory is None or _is_independent_load(ctx, memory[0])
    ):
        # The add is pure in LLVM's default FP environment. Move it to the
        # volatile read's state, rather than moving or contracting that read.
        # Prefer it to an independent constant-pool operand, as for ordinary
        # ordered loads. Other instruction families retain their restrictions.
        for source, other in ((inputs[1], inputs[0]), (inputs[0], inputs[1])):
            candidate_load = source.owner
            if (
                not isinstance(candidate_load, Operation)
                or candidate_load.name is not generic_ops.I_Load
                or not candidate_load.props(MemoryAccessProperties).volatile
            ):
                continue
            folded = _match_load_address_operand(
                ctx, source, hoist_consumer=instruction, preserve_volatile=True
            )
            if folded is not None:
                lhs, memory = other, folded
                break
    op = choices[instruction.name][(width == 64) + (2 if memory is not None else 0)]
    operation = new_mi_operation(op, isel_parent(ctx, instruction))
    if memory is not None:
        load, address = memory
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, load))
    _isel_reg_op(ctx, operation, op.OP_src1, lhs)
    if memory is None:
        _isel_reg_op(ctx, operation, op.OP_src2, rhs)
    else:
        _isel_address_op(ctx, operation, op.OP_src2, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    return add_reg_res(operation, op.RES_dst)


def _isel_fp_sign(ctx: X86ISel, instruction: Operation) -> Value:
    value, mask = g.data_inputs(instruction)
    opcodes: dict[OperationName, MIOperationName] = {
        I_FloatAbs: I_ANDPSrr,
        I_FloatAnd: I_ANDPSrr,
        I_FloatSign: I_ANDPSrr,
        I_FloatNeg: I_XORPSrr,
        I_FloatOr: I_ORPSrr,
    }
    op = opcodes[instruction.name]
    operation = new_mi_operation(op, isel_parent(ctx, instruction))
    _isel_reg_op(ctx, operation, op.OP_src1, value)
    _isel_reg_op(ctx, operation, op.OP_src2, mask)
    return add_reg_res(operation, op.RES_dst)


def _isel_bitcast(ctx: X86ISel, instruction: Operation) -> Value | Forward:
    if (result := _isel_specialized_value(ctx, instruction)) is not None:
        return result
    source = instruction.operands[0].value
    source_type, dest_type = (
        g.value_type(source),
        g.value_type(instruction.results[0]),
    )
    if source_type == dest_type:
        return Forward(source)
    if source_type in HALF_TYPES or dest_type in HALF_TYPES:
        # A `half` or `bfloat` argument or result is the low 16 bits of an
        # XMM register (x86/calling_convention.py), its bits the low 16 of
        # a general register, above which neither defines anything.
        if LLVMIntegerType(16) not in (source_type, dest_type):
            raise ValueError("Unsupported half-precision bitcast")
        if (
            dest_type in HALF_TYPES
            and (lane := _isel_vectors.low_word(source)) is not None
        ):
            return Forward(lane)
        op = I_MOVPDI2DIrr if source_type in HALF_TYPES else I_MOVDI2PDIrr
        return _register_move(ctx, isel_parent(ctx, instruction), op, source)
    if source_type in (typ_float, typ_double):
        width = _float_bits(source_type)
        if dest_type != LLVMIntegerType(width):
            raise ValueError("Unsupported floating-point bitcast")
        op = I_MOVPDI2DIrr if width == 32 else I_MOVPQIto64rr
    elif dest_type in (typ_float, typ_double):
        width = _float_bits(dest_type)
        if source_type != LLVMIntegerType(width):
            raise ValueError("Unsupported floating-point bitcast")
        op = I_MOVDI2PDIrr if width == 32 else I_MOV64toPQIrr
    else:
        raise ValueError("Unsupported bitcast")
    return _register_move(ctx, isel_parent(ctx, instruction), op, source)


def _isel_addrspacecast(_ctx: X86ISel, instruction: Operation) -> Value | Forward:
    """A cast between address space zero and a segment's keeps the 64-bit
    value: only how a memory access uses it changes (`%gs:` and the like)."""
    source = instruction.operands[0].value
    spaces = []
    for typ in (g.value_type(source), g.value_type(instruction.results[0])):
        if not isinstance(typ, LLVMPointerType):
            raise ValueError("Unsupported addrspacecast of a pointer vector")
        spaces.append(typ.address_space_id)
    for space in spaces:
        if space != 0 and space not in SEGMENT_ADDRESS_SPACES:
            raise ValueError(f"Unsupported addrspacecast with address space {space}")
    return Forward(source)


def _cmov_value(
    block: Block,
    bits: int,
    condition: CCODE,
    flags: Value,
    otherwise: Value,
    selected: Value,
) -> Value:
    op = I_CMOV32rr if bits == 32 else I_CMOV64rr
    operation = new_mi_operation(op, block, op.properties_type(cond=condition))
    add_reg_op(operation, op.OP_EFLAGS, flags)
    add_reg_op(operation, op.OP_src1, otherwise)
    add_reg_op(operation, op.OP_src2, selected)
    return add_reg_res(operation, op.RES_dst)


def _isel_u64_to_double(ctx: X86ISel, block: Block, source: Value) -> Value:
    """u64 to double as LLVM's x86 lowering does without AVX-512: put the
    low and high 32-bit halves into the mantissas of 2**52 and 2**84
    (`punpckldq` with their exponent words), subtract those exactly, and
    add the two parts with a single rounding. Five instructions where the
    halving sequence of `_isel_u64_to_fp()` takes thirteen (miniAMR's
    `allocate`)."""
    vector = _register_move(ctx, block, I_MOV64toPQIrr, source)
    exponents = _isel_vectors.constant_bits(ctx, 0x45300000 << 32 | 0x43300000, 128)
    unpack = new_mi_operation(x86_instructions.I_PUNPCKLDQrr, block)
    add_reg_op(unpack, x86_instructions.I_PUNPCKLDQrr.OP_src1, vector)
    add_reg_op(unpack, x86_instructions.I_PUNPCKLDQrr.OP_src2, exponents)
    parts = add_reg_res(unpack, x86_instructions.I_PUNPCKLDQrr.RES_dst)
    biases = _isel_vectors.constant_bits(
        ctx, 0x4530000000000000 << 64 | 0x4330000000000000, 128
    )
    subtract = new_mi_operation(x86_instructions.I_SUBPDrr, block)
    add_reg_op(subtract, x86_instructions.I_SUBPDrr.OP_src1, parts)
    add_reg_op(subtract, x86_instructions.I_SUBPDrr.OP_src2, biases)
    values = add_reg_res(subtract, x86_instructions.I_SUBPDrr.RES_dst)
    upper = _isel_vectors._binary(
        ctx, block, x86_instructions.I_SHUFPDrri, values, values, 1
    )
    add = new_mi_operation(I_ADDSDrr, block)
    add_reg_op(add, I_ADDSDrr.OP_src1, upper)
    add_reg_op(add, I_ADDSDrr.OP_src2, values)
    return add_reg_res(add, I_ADDSDrr.RES_dst)


def _isel_u64_to_fp(ctx: X86ISel, instruction: Operation) -> Value:
    block = isel_parent(ctx, instruction)
    source = instruction.operands[0].value
    width = _float_bits(g.value_type(instruction.results[0]))
    if width == 64:
        return _isel_u64_to_double(ctx, block, source)
    # For the upper half of u64, convert ((x >> 1) | (x & 1)) and double.
    # The sticky low bit preserves round-to-nearest-even, including values
    # just above a halfway point. Merely shifting loses that information.
    shift = new_mi_operation(I_SHR64ri, block, I_SHR64ri.properties_type(src2=1))
    _isel_reg_op(ctx, shift, I_SHR64ri.OP_src1, source)
    half = add_reg_res(shift, I_SHR64ri.RES_dst)
    add_reg_res(shift, I_SHR64ri.RES_EFLAGS)
    low = new_mi_operation(I_AND64ri32, block, I_AND64ri32.properties_type(src2=1))
    _isel_reg_op(ctx, low, I_AND64ri32.OP_src1, source)
    sticky = add_reg_res(low, I_AND64ri32.RES_dst)
    add_reg_res(low, I_AND64ri32.RES_EFLAGS)
    merge = new_mi_operation(I_OR64rr, block)
    add_reg_op(merge, I_OR64rr.OP_src1, half)
    add_reg_op(merge, I_OR64rr.OP_src2, sticky)
    rounded_half = add_reg_res(merge, I_OR64rr.RES_dst)
    add_reg_res(merge, I_OR64rr.RES_EFLAGS)
    convert = I_CVTSI642SSrr if width == 32 else I_CVTSI642SDrr
    small = _register_move(ctx, block, convert, source)
    large_half = _register_move(ctx, block, convert, rounded_half)
    op = I_ADDSSrr if width == 32 else I_ADDSDrr
    double = new_mi_operation(op, block)
    add_reg_op(double, op.OP_src1, large_half)
    add_reg_op(double, op.OP_src2, large_half)
    large = add_reg_res(double, op.RES_dst)
    to_int = I_MOVPDI2DIrr if width == 32 else I_MOVPQIto64rr
    small_bits = _register_move(ctx, block, to_int, small)
    large_bits = _register_move(ctx, block, to_int, large)
    test = new_mi_operation(I_TEST64rr, block)
    _isel_reg_op(ctx, test, I_TEST64rr.OP_src1, source)
    _isel_reg_op(ctx, test, I_TEST64rr.OP_src2, source)
    flags = add_reg_res(test, I_TEST64rr.RES_EFLAGS)
    bits = _cmov_value(block, width, CCODE.SIGN, flags, small_bits, large_bits)
    to_fp = I_MOVDI2PDIrr if width == 32 else I_MOV64toPQIrr
    return _register_move(ctx, block, to_fp, bits)


def _isel_fp_to_u64(ctx: X86ISel, instruction: Operation) -> Value:
    block = isel_parent(ctx, instruction)
    source = instruction.operands[0].value
    width = _float_bits(g.value_type(source))
    # Above 2^63, subtract that exactly representable offset, truncate using
    # the signed instruction, then restore the high bit. Out-of-range inputs
    # are LLVM poison; these ordinary conversions assume masked FP exceptions.
    threshold = instruction.operands[1].value
    op = I_SUBSSrr if width == 32 else I_SUBSDrr
    subtract = new_mi_operation(op, block)
    _isel_reg_op(ctx, subtract, op.OP_src1, source)
    _isel_reg_op(ctx, subtract, op.OP_src2, threshold)
    shifted = add_reg_res(subtract, op.RES_dst)
    convert = I_CVTTSS2SI64rr if width == 32 else I_CVTTSD2SI64rr
    small = _register_move(ctx, block, convert, source)
    large_low = _register_move(ctx, block, convert, shifted)
    restore = new_mi_operation(I_XOR64rr, block)
    add_reg_op(restore, I_XOR64rr.OP_src1, large_low)
    add_reg_op(restore, I_XOR64rr.OP_src2, _isel_int_constant(ctx, -(1 << 63), 64))
    large = add_reg_res(restore, I_XOR64rr.RES_dst)
    add_reg_res(restore, I_XOR64rr.RES_EFLAGS)
    op = I_UCOMISSrr if width == 32 else I_UCOMISDrr
    compare = new_mi_operation(op, block)
    _isel_reg_op(ctx, compare, op.OP_src1, source)
    _isel_reg_op(ctx, compare, op.OP_src2, threshold)
    flags = add_reg_res(compare, op.RES_EFLAGS)
    return _cmov_value(block, 64, CCODE.ABOVE_EQUAL, flags, small, large)


# The packed conversions of a scalar round trip through an integer, keyed by
# floating-point bits, integer bits and whether the conversion is signed.
# Only the signed i32 ones are SSE2; the others need AVX-512DQ with VL.
_LANES_TO_INTEGER = {
    (32, 32, True): x86_instructions.I_CVTTPS2DQrr,
    (64, 32, True): x86_instructions.I_CVTTPD2DQrr,
    (32, 64, True): x86_instructions.I_VCVTTPS2QQZ128rr,
    (64, 64, True): x86_instructions.I_VCVTTPD2QQZ128rr,
    (32, 32, False): x86_instructions.I_VCVTTPS2UDQZ128rr,
    (64, 32, False): x86_instructions.I_VCVTTPD2UDQZ128rr,
    (32, 64, False): x86_instructions.I_VCVTTPS2UQQZ128rr,
    (64, 64, False): x86_instructions.I_VCVTTPD2UQQZ128rr,
}
_LANES_FROM_INTEGER = {
    (32, 32, True): x86_instructions.I_CVTDQ2PSrr,
    (64, 32, True): x86_instructions.I_CVTDQ2PDrr,
    (32, 64, True): x86_instructions.I_VCVTQQ2PSZ128rr,
    (64, 64, True): x86_instructions.I_VCVTQQ2PDZ128rr,
    (32, 32, False): x86_instructions.I_VCVTUDQ2PSZ128rr,
    (64, 32, False): x86_instructions.I_VCVTUDQ2PDZ128rr,
    (32, 64, False): x86_instructions.I_VCVTUQQ2PSZ128rr,
    (64, 64, False): x86_instructions.I_VCVTUQQ2PDZ128rr,
}


def _isel_fp_round_trip(ctx: X86ISel, instruction: Operation) -> Value | None:
    """`sitofp`/`uitofp` of an `fptosi`/`fptoui` of a float or double, as
    two packed conversions of the low lane in the `sitofp`'s block, or None.

    The value stays in its XMM register instead of going to a GPR and back,
    which costs latency: on Zen 4 a `cvttss2si`/`cvtsi2ss` pair takes several
    cycles more than `vcvttps2qq`/`vcvtqq2ps`, and the packed forms write the
    whole register, so they have no false dependency either. The other lanes
    convert whatever the register holds, unread; this assumes masked
    floating-point exceptions, like every ordinary conversion. LLVM's
    `lowerFPToIntToFP()` does the same, also without asking whether the
    integer has other readers, which keep their own scalar conversion, but
    only within one block's DAG; placement decides where both go here."""
    integer = instruction.operands[0].value
    if not (
        g.matches(integer, generic_ops.I_FPToSI)
        or g.matches(integer, generic_ops.I_FPToUI)
    ):
        return None
    to_integer = g.operation(integer)
    source = to_integer.operands[0].value
    source_type = g.value_type(source)
    dest_type = g.value_type(instruction.results[0])
    integer_type = g.value_type(integer)
    if (
        source_type not in (typ_float, typ_double)
        or dest_type not in (typ_float, typ_double)
        or not isinstance(integer_type, LLVMIntegerType)
        or integer_type.bits not in (32, 64)
    ):
        return None
    signed_to = to_integer.name is generic_ops.I_FPToSI
    signed_from = instruction.name is generic_ops.I_SIToFP or bool(
        instruction.props(generic_ops.CastProperties).flags & FLAG_NNEG
    )
    features = ctx.policy.features
    if not (
        X86Feature.FeatureAVX512 in features
        and X86Feature.FeatureDQI in features
        and X86Feature.FeatureVLX in features
    ) and (integer_type.bits != 32 or not signed_to or not signed_from):
        return None
    bits = integer_type.bits
    to_op = _LANES_TO_INTEGER[_float_bits(source_type), bits, signed_to]
    from_op = _LANES_FROM_INTEGER[_float_bits(dest_type), bits, signed_from]
    block = isel_parent(ctx, instruction)
    lanes = _register_move(ctx, block, to_op, source)
    return _register_move(ctx, block, from_op, lanes)


_EVEX_UNSIGNED_TO_FP = {
    (32, 32): (x86_instructions.I_VCVTUSI2SSZrr, x86_instructions.I_VCVTUSI2SSZrm),
    (32, 64): (x86_instructions.I_VCVTUSI2SDZrr, x86_instructions.I_VCVTUSI2SDZrm),
    (64, 32): (x86_instructions.I_VCVTUSI642SSZrr, x86_instructions.I_VCVTUSI642SSZrm),
    (64, 64): (x86_instructions.I_VCVTUSI642SDZrr, x86_instructions.I_VCVTUSI642SDZrm),
}


def _isel_native_unsigned_to_fp(
    ctx: X86ISel, instruction: Operation, source: Value, bits: int, width: int
) -> Value:
    """AVX-512F scalar unsigned conversion, with an unused SIMD merge source."""
    register, memory = _EVEX_UNSIGNED_TO_FP[bits, width]
    block = isel_parent(ctx, instruction)
    match = _match_load_address_operand(ctx, source, hoist_consumer=instruction)
    if (
        match is not None
        and (match[0].props(MemoryAccessProperties).memory_bits or bits) == bits
    ):
        load, address = match
        conversion = new_mi_operation(memory, block)
        _isel_state_op(ctx, conversion, memory.OP_state, _state_input(ctx, load))
        add_reg_op(conversion, memory.OP_src1, isel_undef_value(CLS_VR128X, block))
        _isel_address_op(ctx, conversion, memory.OP_src, address)
        isel_map_state(ctx, load, add_state_res(conversion, memory.RES_state))
        result = add_reg_res(conversion, memory.RES_dst)
    else:
        conversion = new_mi_operation(register, block)
        add_reg_op(conversion, register.OP_src1, isel_undef_value(CLS_VR128X, block))
        _isel_reg_op(ctx, conversion, register.OP_src, source)
        result = add_reg_res(conversion, register.RES_dst)
    if X86Feature.FeatureVLX not in ctx.policy.features:
        # Saving the whole XMM value above xmm15 needs EVEX moves with VL.
        constraint = result.type
        assert isinstance(constraint, RegisterClassResult)
        constraint.register_class = CLS_VR128
    return result


def _isel_fp_conversion(ctx: X86ISel, instruction: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, instruction)) is not None:
        assert isinstance(result, Value)
        return result
    if (
        instruction.name in (generic_ops.I_SIToFP, generic_ops.I_UIToFP)
        and (result := _isel_fp_round_trip(ctx, instruction)) is not None
    ):
        return result
    source = instruction.operands[0].value
    source_type, dest_type = (
        g.value_type(source),
        g.value_type(instruction.results[0]),
    )
    block = isel_parent(ctx, instruction)
    operand: Value = source
    if (
        instruction.name is generic_ops.I_FPExt
        and source_type is typ_float
        and (dest_type is typ_double)
    ):
        op = I_CVTSS2SDrr
    elif (
        instruction.name is generic_ops.I_FPTrunc
        and source_type is typ_double
        and (dest_type is typ_float)
    ):
        op = I_CVTSD2SSrr
    elif instruction.name in (generic_ops.I_SIToFP, generic_ops.I_UIToFP):
        width = _float_bits(dest_type)
        if not isinstance(source_type, LLVMIntegerType) or source_type.bits > 64:
            raise ValueError("Integer/FP conversion requires at most i64")
        if source_type.bits < 32:
            # Extended to 32 bits, a narrow integer converts as a signed i32,
            # whichever way it is to be read.
            operand = _isel_extended(
                ctx,
                block,
                source,
                source_type.bits,
                32,
                signed=instruction.name is generic_ops.I_SIToFP,
            )
            op = I_CVTSI2SDrr if width == 64 else I_CVTSI2SSrr
            return _register_move(ctx, block, op, operand)
        if source_type.bits != 32 and source_type.bits != 64:
            raise ValueError("Integer/FP conversion requires i32 or i64")
        wide = source_type == LLVMIntegerType(64)
        if instruction.name is generic_ops.I_UIToFP and (
            not (
                instruction.props(generic_ops.CastProperties).flags & FLAG_NNEG
                or _already_extended(
                    ctx,
                    source,
                    source_type.bits - 1,
                    source_type.bits,
                    ExtensionKind.ZERO,
                    instruction,
                )
            )
        ):
            # nneg makes a negative input poison. Otherwise, known zero bits
            # (for example a zext source) can prove the signed conversion safe.
            if X86Feature.FeatureAVX512 in ctx.policy.features:
                return _isel_native_unsigned_to_fp(
                    ctx, instruction, source, source_type.bits, width
                )
            if wide:
                return _isel_u64_to_fp(ctx, instruction)
            # A 32-bit copy zeroes the upper half, making u32 a positive i64.
            operand = _register_move(ctx, block, I_MOV32rr, source)
            wide = True
        op = ((I_CVTSI2SSrr, I_CVTSI2SDrr), (I_CVTSI642SSrr, I_CVTSI642SDrr))[wide][
            width == 64
        ]
    elif instruction.name in (generic_ops.I_FPToSI, generic_ops.I_FPToUI):
        width = _float_bits(source_type)
        if not isinstance(dest_type, LLVMIntegerType) or dest_type.bits > 64:
            raise ValueError("FP/integer conversion requires at most i64")
        if dest_type.bits < 32:
            # Every value a narrow result can take, unsigned too, is an i32;
            # anything else is poison. The result is the low bits.
            op = I_CVTTSD2SIrr if width == 64 else I_CVTTSS2SIrr
            return _register_move(ctx, block, op, operand)
        if dest_type.bits != 32 and dest_type.bits != 64:
            raise ValueError("FP/integer conversion requires i32 or i64")
        wide = dest_type == LLVMIntegerType(64)
        if instruction.name is generic_ops.I_FPToUI:
            if wide:
                raise ValueError("FPToUI i64 must be lowered before selection")
            # Valid u32 results fit signed i64; only the low 32 bits are used.
            wide = True
        op = ((I_CVTTSS2SIrr, I_CVTTSD2SIrr), (I_CVTTSS2SI64rr, I_CVTTSD2SI64rr))[wide][
            width == 64
        ]
    else:
        raise ValueError("Unsupported floating-point conversion")
    if operand is source and (memory := INT_TO_FP_MEMORY_FORMS.get(op)) is not None:
        match = _match_load_address_operand(ctx, source, hoist_consumer=instruction)
        if match is not None:
            load, address = match
            assert isinstance(source_type, LLVMIntegerType)
            if (
                load.props(MemoryAccessProperties).memory_bits or source_type.bits
            ) == source_type.bits:
                avx = X86Feature.FeatureAVX in ctx.policy.features
                if avx:
                    memory = VEX_INT_MEMORY_CONVERSIONS[memory]
                operation = new_mi_operation(memory, block)
                _isel_state_op(ctx, operation, memory.OP_state, _state_input(ctx, load))
                if avx:
                    add_reg_op(
                        operation, memory.OP_src1, isel_undef_value(CLS_VR128, block)
                    )
                _isel_address_op(ctx, operation, memory.OP_src, address)
                isel_map_state(ctx, load, add_state_res(operation, memory.RES_state))
                return add_reg_res(operation, memory.RES_dst)
    return _register_move(ctx, block, op, operand)


def _parity_parts(condition: CCODE) -> tuple[CCODE, CCODE, bool]:
    """A CCODE.FLOAT_PARITY condition as a test of the other flags, a test of
    the parity flag, and whether both have to hold (or either)."""
    rest = CCODE(condition.value & ~CCODE.FLOAT_PARITY.value)
    negated = bool(condition.value & CCODE.NEGATED.value)
    parity = CCODE.FLOAT_UNORDERED if negated else CCODE.FLOAT_ORDERED
    return rest, parity, not negated


def _setcc(ctx: X86ISel, block: Block, flags: Value, condition: CCODE) -> Value:
    if ccode_needs_parity(condition):
        rest, parity, both = _parity_parts(condition)
        first = _setcc(ctx, block, flags, rest)
        second = _setcc(ctx, block, flags, parity)
        op = I_AND32rr if both else I_OR32rr
        combine = new_mi_operation(op, block)
        add_reg_op(combine, op.OP_src1, first)
        add_reg_op(combine, op.OP_src2, second)
        result = add_reg_res(combine, op.RES_dst)
        add_reg_res(combine, op.RES_EFLAGS)
        return result
    byte = _setcc_byte(block, flags, condition)
    return _register_move(ctx, block, I_MOVZX32rr8, byte)


def _setcc_byte(block: Block, flags: Value, condition: CCODE) -> Value:
    """The `setcc` alone, 0 or 1 in the low byte, the rest unspecified."""
    operation = new_mi_operation(
        I_SETCCr, block, I_SETCCr.properties_type(cond=condition)
    )
    add_reg_op(operation, I_SETCCr.OP_EFLAGS, flags)
    return add_reg_res(operation, I_SETCCr.RES_dst)


# The condition after `ucomiss`/`ucomisd` for each predicate, the operands
# swapped for those in _FCMP_SWAPPED: that makes every one a single test but
# `oeq` and `une`, which also look at the parity flag (CCODE.FLOAT_PARITY).
_FCMP_CONDITIONS = {
    LLVMPredicate.OEQ: CCODE.FLOAT_EQUAL,
    LLVMPredicate.UEQ: CCODE.FLOAT_UNORDERED_EQUAL,
    LLVMPredicate.ONE: CCODE.FLOAT_ORDERED_NOT_EQUAL,
    LLVMPredicate.UNE: CCODE.FLOAT_NOT_EQUAL,
    LLVMPredicate.OGT: CCODE.FLOAT_ABOVE,
    LLVMPredicate.OLT: CCODE.FLOAT_ABOVE,
    LLVMPredicate.OGE: CCODE.FLOAT_ABOVE_EQUAL,
    LLVMPredicate.OLE: CCODE.FLOAT_ABOVE_EQUAL,
    LLVMPredicate.ULT: CCODE.FLOAT_UNORDERED_BELOW,
    LLVMPredicate.UGT: CCODE.FLOAT_UNORDERED_BELOW,
    LLVMPredicate.ULE: CCODE.FLOAT_UNORDERED_BELOW_EQUAL,
    LLVMPredicate.UGE: CCODE.FLOAT_UNORDERED_BELOW_EQUAL,
    LLVMPredicate.ORD: CCODE.FLOAT_ORDERED,
    LLVMPredicate.UNO: CCODE.FLOAT_UNORDERED,
}
_FCMP_SWAPPED = frozenset(
    (LLVMPredicate.OLT, LLVMPredicate.OLE, LLVMPredicate.UGT, LLVMPredicate.UGE)
)


def _isel_fcmp_flags(ctx: X86ISel, instruction: Operation) -> Value:
    """The flags of `ucomiss`/`ucomisd` for `instruction`; _FCMP_CONDITIONS
    has the condition to test. Users in its block share them, as those of an
    integer comparison do (`_isel_icmp_flags()`): the first one's `ucomis`
    may have folded a load, which the others would load again."""
    if not _shares_flags(instruction):
        return _select_fcmp_flags(ctx, instruction)
    flags = ctx.shared_fcmp_flags.get(instruction)
    if flags is None:
        flags = _select_fcmp_flags(ctx, instruction)
        ctx.shared_fcmp_flags[instruction] = flags
    return flags


def _select_fcmp_flags(ctx: X86ISel, instruction: Operation) -> Value:
    """Select `ucomiss`/`ucomisd` for `_isel_fcmp_flags()`."""
    width = _float_bits(g.value_type(instruction.operands[0].value))
    block = isel_parent(ctx, instruction)
    lhs, rhs = g.data_inputs(instruction)
    if instruction.props(CompareProperties).pred in (
        LLVMPredicate.ORD,
        LLVMPredicate.UNO,
    ):
        # Parity only tests whether either input is NaN. A known non-NaN
        # constant contributes nothing: compare the other input with itself
        # rather than materializing the constant (including either infinity).
        for constant, other in ((lhs, rhs), (rhs, lhs)):
            bits = g.float_constant_bits(constant)
            if (
                bits is not None
                and decode(FORMATS[g.value_type(constant)], bits).float_class
                is not FloatClass.NAN
            ):
                lhs = rhs = other
                break
    if instruction.props(CompareProperties).pred in _FCMP_SWAPPED:
        lhs, rhs = rhs, lhs
    # A self-compare needs one register value, never a second memory access.
    memory = None if lhs is rhs else _match_load_address_operand(ctx, rhs)
    if memory is not None:
        # Only the second operand can be in memory, and the predicate fixes
        # which one that is.
        op = I_UCOMISSrm if width == 32 else I_UCOMISDrm
        operation = new_mi_operation(op, block)
        load, address = memory
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, load))
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        _isel_address_op(ctx, operation, op.OP_src2, address)
        isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
        return add_reg_res(operation, op.RES_EFLAGS)
    op = I_UCOMISSrr if width == 32 else I_UCOMISDrr
    operation = new_mi_operation(op, block)
    _isel_reg_op(ctx, operation, op.OP_src1, lhs)
    _isel_reg_op(ctx, operation, op.OP_src2, rhs)
    return add_reg_res(operation, op.RES_EFLAGS)


def _isel_fcmp(ctx: X86ISel, instruction: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, instruction)) is not None:
        assert isinstance(result, Value)
        return result
    pred = instruction.props(CompareProperties).pred
    if pred in (LLVMPredicate.FCMP_FALSE, LLVMPredicate.FCMP_TRUE):
        return _isel_int_constant(ctx, int(pred is LLVMPredicate.FCMP_TRUE), 32)
    block = isel_parent(ctx, instruction)
    flags = _isel_fcmp_flags(ctx, instruction)
    condition = _FCMP_CONDITIONS[pred]
    if not ccode_needs_parity(condition) and _byte_boolean(instruction.results[0]):
        return _setcc_byte(block, flags, condition)
    return _setcc(ctx, block, flags, condition)


def _carry_flags(ctx: X86ISel, llvm_icmp: Operation) -> tuple[Value, bool] | None:
    """Flags whose carry says the outcome of `llvm_icmp`, and whether it is
    set when the comparison holds (or when it does not); None for a
    comparison the carry cannot say.

    After `cmp a, b` the carry is `a <u b`. `>u` and `<=u` swap the operands,
    or against a constant compare with the next one, as LLVM does:
    `a >u c` is `a >=u c + 1`. Equality with zero is `a <u 1`.
    """
    pred = llvm_icmp.props(CompareProperties).pred
    if llvm_icmp.name is generic_ops.I_FCmp:
        return _fcmp_carry_flags(ctx, llvm_icmp)
    lhs, rhs = g.data_inputs(llvm_icmp)
    bits = _gpr_bits(lhs)
    constant = _match_immediate_simple(rhs)
    unsigned = pred in (LLVMPredicate.ULT, LLVMPredicate.UGE)
    if _match_immediate_simple(lhs) is not None or (unsigned and constant == 0):
        # Not canonical, or constant, in which case LLVM folds it.
        return None
    if unsigned:
        ccode, flags = _isel_icmp_flags(ctx, llvm_icmp)
        assert ccode in (CCODE.BELOW, CCODE.ABOVE_EQUAL), ccode
        return flags, ccode is CCODE.BELOW
    if bits not in _CMP_FORMS:
        return None
    users = g.data_uses(llvm_icmp)
    fold_loads = (
        len(users) == 1
        and isinstance(users[0], OpOperand)
        and (g.value_block(users[0].owner) is g.value_block(llvm_icmp))
    )
    block = isel_parent(ctx, llvm_icmp)
    mask = (1 << bits) - 1
    if pred in (LLVMPredicate.UGT, LLVMPredicate.ULE) and constant is None:
        operands = _match_flag_operands(
            ctx, rhs, lhs, bits, fold_loads=fold_loads, commutative=False
        )
        flags = _emit_flag_operation(ctx, block, _CMP_FORMS, bits, operands)
        return flags, pred is LLVMPredicate.UGT
    if pred in (LLVMPredicate.UGT, LLVMPredicate.ULE):
        assert constant is not None
        if constant & mask == mask:
            return None
        next_constant = (constant & mask) + 1
        carry = pred is LLVMPredicate.ULE
    elif pred in (LLVMPredicate.EQ, LLVMPredicate.NE) and constant == 0:
        next_constant = 1
        carry = pred is LLVMPredicate.EQ
    else:
        return None
    if bits == 64:
        if next_constant >= 1 << 63:
            next_constant -= 1 << 64
        if not -(1 << 31) <= next_constant < 1 << 31:
            # Compare against a register when the shifted bound needs one.
            # A shared comparison can keep its original flags and use SETcc
            # rather than materialize a second bound and compare again.
            if len(users) != 1:
                return None
            op = _CMP_FORMS[64]["rr"]
            compare = new_mi_operation(op, block)
            _isel_reg_op(ctx, compare, op.OP_src1, lhs)
            bound = _isel_int_constant(ctx, next_constant, 64)
            add_reg_op(compare, op.OP_src2, bound)
            return add_reg_res(compare, op.RES_EFLAGS), carry
    if (
        bits == 16
        and ctx.policy.promote_imm16_compares
        and (
            flags := _isel_promoted_compare(
                ctx, block, lhs, next_constant, CCODE.BELOW, fold_loads
            )
        )
    ):
        return flags, carry
    match = _match_load_address_operand(ctx, lhs) if fold_loads else None
    if match is not None:
        operands = _FlagOperands(
            "mi", immediate=next_constant, load=match[0], address=match[1]
        )
    else:
        operands = _FlagOperands("ri", first=lhs, immediate=next_constant)
    return _emit_flag_operation(ctx, block, _CMP_FORMS, bits, operands), carry


def _fcmp_carry_flags(ctx: X86ISel, fcmp: Operation) -> tuple[Value, bool] | None:
    """The flags of `ucomiss`/`ucomisd` for `fcmp` where the carry alone
    says its outcome, and whether it is set when the comparison holds.

    `ucomis` sets CF for less and for unordered, so a NaN takes the side of
    the carry: `oge`, and `ole` with the operands swapped, hold exactly when
    CF is clear (FLOAT_ABOVE_EQUAL); `ult`, and `ugt` swapped, exactly when
    it is set (FLOAT_UNORDERED_BELOW). Misc/pi counts `x <= 1.0` this way.
    The other predicates read ZF or PF as well.
    """
    condition = _FCMP_CONDITIONS.get(fcmp.props(CompareProperties).pred)
    if condition is CCODE.FLOAT_ABOVE_EQUAL:
        carry = False
    elif condition is CCODE.FLOAT_UNORDERED_BELOW:
        carry = True
    else:
        return None
    return _isel_fcmp_flags(ctx, fcmp), carry


def _match_carry_term(value: Value) -> tuple[Operation, int] | None:
    """`(comparison, sign)` for a `zext` (sign 1) or `sext` (sign -1) of an
    integer comparison, or one of floats or doubles, that nothing else
    reads."""
    if g.matches(value, generic_ops.I_ZExt):
        sign = 1
    elif g.matches(value, generic_ops.I_SExt):
        sign = -1
    else:
        return None
    if len(g.data_uses(value)) != 1:
        return None
    condition = g.input_value(value, 0)
    if g.value_type(condition) != LLVMIntegerType(1):
        return None
    if g.matches(condition, generic_ops.I_FCmp):
        if g.value_type(g.input_value(condition, 0)) not in (typ_float, typ_double):
            return None
    elif not g.matches(condition, generic_ops.I_ICmp):
        return None
    return g.operation(condition), sign


def _schedulable_carry_term(lhs: Value, rhs: Value) -> tuple[Operation, int] | None:
    """`_match_carry_term(rhs)`, unless its carry is that of a sum (an
    `add`'s flags, `_add_carry_flags()`) that `lhs` is computed from.

    The `adc` reads the flags of that `add`, which cannot be computed again,
    and `lhs` would have to be computed in between, as in `zext(s + b <u s)
    + zext(s <u c)` matched the wrong way round: the carry out of `s` read
    after the `add` of `s + b` set the flags anew. The sum itself is fine.
    """
    term = _match_carry_term(rhs)
    if term is None:
        return None
    total = _carry_sum(term[0])
    if total is None or lhs is total:
        return term
    return None if _computed_from(lhs, total) else term


def _carry_sum(icmp: Operation) -> Value | None:
    """The sum `icmp` compares with one of its operands, unsigned, whose
    carry it is (`_add_carry_flags()`), or None."""
    if icmp.name is not generic_ops.I_ICmp:
        return None
    lhs, rhs = g.data_inputs(icmp)
    pred = icmp.props(CompareProperties).pred
    if pred in (LLVMPredicate.ULT, LLVMPredicate.UGE):
        total, operand = lhs, rhs
    elif pred in (LLVMPredicate.UGT, LLVMPredicate.ULE):
        total, operand = rhs, lhs
    else:
        return None
    if not g.matches(total, generic_ops.I_Add):
        return None
    if not any(_same_operand(operand, o) for o in g.data_inputs(g.operation(total))):
        return None
    return total


# Values `_computed_from()` visits before it gives up and says yes.
_COMPUTED_FROM_LIMIT = 4096


def _computed_from(value: Value, source: Value) -> bool:
    """Whether `value` reads `source`, through data or state, within the
    block of `source`; true as well where that takes too long to say."""
    block = g.value_block(source)
    pending = [value]
    seen: set[Value] = set()
    while pending:
        current = pending.pop()
        if current is source:
            return True
        if current in seen or not isinstance(current.owner, Operation):
            continue
        if g.value_block(current) is not block:
            continue
        seen.add(current)
        if len(seen) > _COMPUTED_FROM_LIMIT:
            return True
        pending.extend(operand.value for operand in current.owner.operands)
    return False


def _isel_carry_arithmetic(
    ctx: X86ISel, operation: Operation, *, subtract: bool
) -> Value | None:
    """`a + zext(cmp)` and its relatives as `adc`/`sbb` of an immediate on the
    flags of the comparison, rather than `setcc`, `movzx` and `add`.

    A `sext`, or subtracting, takes the condition away instead. With the
    carry set when the condition holds, adding it is `adc $0` and taking it
    away `sbb $0`; with the carry set when it does not, `sbb $-1` adds one
    less the carry and `adc $-1` takes one away and gives the carry back.
    Where `a` is a sum `x + y` (a difference `x - y`) that nothing else
    reads, the `adc` (`sbb`) computes it: `adc y, x`, as LLVM's DAG combiner
    folds an addition into the ADDCARRY of its carry.
    """
    properties = operation.properties
    bits = (
        properties.operation_bits
        if isinstance(properties, generic_ops.BinOpProperties)
        else None
    ) or _gpr_bits(operation.results[0])
    if bits not in (32, 64):
        return None
    lhs, rhs = g.data_inputs(operation)
    term = _schedulable_carry_term(lhs, rhs)
    if term is None and not subtract:
        lhs, rhs = rhs, lhs
        term = _schedulable_carry_term(lhs, rhs)
    if term is None:
        return None
    icmp, sign = term
    carry_flags = _carry_flags(ctx, icmp)
    if carry_flags is None:
        return None
    flags, carry = carry_flags
    adds = (sign < 0) == subtract
    if carry:
        immediate = 0
        add_carry = adds
    else:
        immediate = -1
        add_carry = not adds
    block = isel_parent(ctx, operation)
    if (
        carry
        and sign > 0
        and (fused := _fused_carry_operands(ctx, lhs, subtract, bits))
    ):
        x, y = fused
        forms = (
            (
                x86_instructions.I_SBB64rr,
                I_SBB64ri32,
                x86_instructions.I_SBB32rr,
                x86_instructions.I_SBB32ri,
            )
            if subtract
            else (
                x86_instructions.I_ADC64rr,
                x86_instructions.I_ADC64ri32,
                x86_instructions.I_ADC32rr,
                x86_instructions.I_ADC32ri,
            )
        )
        register, immediate_form = forms[:2] if bits == 64 else forms[2:]
        imm = _match_arithmetic_immediate(y)
        op = register if imm is None else immediate_form
        arithmetic = new_mi_operation(
            op, block, None if imm is None else op.properties_type(src2=imm)
        )
        add_reg_op(arithmetic, op.OP_EFLAGS, flags)
        _isel_reg_op(ctx, arithmetic, op.OP_src1, x)
        if imm is None:
            _isel_reg_op(ctx, arithmetic, op.OP_src2, y)
        result = add_reg_res(arithmetic, op.RES_dst)
        add_reg_res(arithmetic, op.RES_EFLAGS)
        return result
    if bits == 64:
        op = x86_instructions.I_ADC64ri32 if add_carry else I_SBB64ri32
    else:
        op = x86_instructions.I_ADC32ri if add_carry else x86_instructions.I_SBB32ri
    arithmetic = new_mi_operation(op, block, op.properties_type(src2=immediate))
    add_reg_op(arithmetic, op.OP_EFLAGS, flags)
    _isel_reg_op(ctx, arithmetic, op.OP_src1, lhs)
    result = add_reg_res(arithmetic, op.RES_dst)
    add_reg_res(arithmetic, op.RES_EFLAGS)
    return result


def _fused_carry_operands(
    ctx: X86ISel, value: Value, subtract: bool, bits: int
) -> tuple[Value, Value] | None:
    """The operands of the sum (difference) `value` for an `adc` (`sbb`) to
    compute with the carry it adds (takes away): one nothing else reads, of
    its block and width, not selected yet, whose operands are no carry terms
    themselves, which `adc $0` folds better. A constant goes second."""
    name = generic_ops.I_Sub if subtract else generic_ops.I_Add
    if not g.matches(value, name) or len(g.data_uses(value)) != 1:
        return None
    inner = g.operation(value)
    if (
        value in ctx.value_map
        or (inner.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(value))
        != bits
    ):
        return None
    x, y = g.data_inputs(inner)
    if _match_carry_term(x) is not None or _match_carry_term(y) is not None:
        return None
    if _match_arithmetic_immediate(x) is not None:
        if subtract:
            return None
        x, y = y, x
    return x, y


def _isel_add(ctx: X86ISel, llvm_add: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, llvm_add)) is not None:
        assert isinstance(result, Value)
        return result
    if (result := _isel_carry_arithmetic(ctx, llvm_add, subtract=False)) is not None:
        return result
    if (result := _isel_low_bit_mask_alone(ctx, llvm_add)) is not None:
        return result
    # A sum whose carry a comparison reads is an `add`, not a LEA, so that
    # the comparison can take its flags (`_add_carry_flags()`).
    return _isel_add_sub(
        ctx, llvm_add, subtract=False, lea=not _carry_compared(llvm_add)
    )


def _carry_compared(llvm_add: Operation) -> bool:
    """Whether a comparison reads the carry out of `llvm_add`: compares the
    sum with one of its operands, unsigned (`_add_carry_flags()`)."""
    total = llvm_add.results[0]
    operands = g.data_inputs(llvm_add)
    for use in g.data_uses(total):
        if not isinstance(use, OpOperand):
            continue
        user = use.owner
        if user.name is not generic_ops.I_ICmp:
            continue
        lhs, rhs = g.data_inputs(user)
        pred = user.props(CompareProperties).pred
        if pred in (LLVMPredicate.ULT, LLVMPredicate.UGE):
            other = rhs if lhs is total else None
        elif pred in (LLVMPredicate.UGT, LLVMPredicate.ULE):
            other = lhs if rhs is total else None
        else:
            continue
        if other is not None and any(_same_operand(other, o) for o in operands):
            return True
    return False


def _isel_sub(ctx: X86ISel, llvm_sub: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, llvm_sub)) is not None:
        assert isinstance(result, Value)
        return result
    if (result := _isel_carry_arithmetic(ctx, llvm_sub, subtract=True)) is not None:
        return result
    if (result := _isel_negation(ctx, llvm_sub)) is not None:
        return result
    return _isel_add_sub(ctx, llvm_sub, subtract=True)


def _isel_negation(ctx: X86ISel, llvm_sub: Operation) -> Value | None:
    """`0 - x` is `neg`, rather than a zeroed register and `sub`."""
    lhs, rhs = g.data_inputs(llvm_sub)
    bits = llvm_sub.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(
        llvm_sub.results[0]
    )
    if g.int_constant(lhs) != 0 or bits not in (32, 64):
        return None
    op = I_NEG64r if bits == 64 else I_NEG32r
    operation = new_mi_operation(op, isel_parent(ctx, llvm_sub))
    _isel_reg_op(ctx, operation, op.OP_src1, rhs)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


_NARROW_MEMORY_BINOPS: dict[OperationName, tuple[MIOperationName, MIOperationName]] = {
    generic_ops.I_Add: (x86_instructions.I_ADD8rm, x86_instructions.I_ADD16rm),
    generic_ops.I_Sub: (x86_instructions.I_SUB8rm, x86_instructions.I_SUB16rm),
    generic_ops.I_And: (x86_instructions.I_AND8rm, x86_instructions.I_AND16rm),
    generic_ops.I_Or: (x86_instructions.I_OR8rm, x86_instructions.I_OR16rm),
    generic_ops.I_Xor: (x86_instructions.I_XOR8rm, x86_instructions.I_XOR16rm),
}


def _isel_narrow_memory_binop(ctx: X86ISel, instruction: Operation) -> Value | None:
    """Fold a byte/word load using arithmetic of the same logical width.

    Legalization widens these operations only as a register policy: their
    upper result bits remain unspecified. Native byte/word arithmetic is
    therefore valid for every use, including multiple uses; consumers that
    need defined upper bits still extend explicitly. There is no r32,m8 or
    r32,m16 arithmetic form with an implicit zero-extension.
    """
    bits = _gpr_bits(instruction.results[0])
    if bits not in (8, 16):
        return None
    lhs, rhs = g.data_inputs(instruction)
    if _match_arithmetic_immediate(rhs) is not None:
        return None
    match = _match_load_address_operand(ctx, rhs)
    if match is None and instruction.name is not generic_ops.I_Sub:
        match = _match_load_address_operand(ctx, lhs)
        if match is not None:
            lhs, rhs = rhs, lhs
    if match is None or _gpr_bits(rhs) != bits:
        return None
    load, address = match
    op = _NARROW_MEMORY_BINOPS[instruction.name][bits == 16]
    operation = new_mi_operation(op, isel_parent(ctx, instruction))
    _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, load))
    _isel_reg_op(ctx, operation, op.OP_src1, lhs)
    _isel_address_op(ctx, operation, op.OP_src2, address)
    isel_map_state(ctx, load, add_state_res(operation, op.RES_state))
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


# The 8-bit forms of and/or/xor on booleans that are only read as bytes.
_BYTE_LOGIC = {
    I_AND32rr: (x86_instructions.I_AND8rr, x86_instructions.I_AND8ri),
    I_OR32rr: (x86_instructions.I_OR8rr, x86_instructions.I_OR8ri),
    I_XOR32rr: (x86_instructions.I_XOR8rr, x86_instructions.I_XOR8ri),
}
_BOOLEAN_LOGIC = (generic_ops.I_And, generic_ops.I_Or, generic_ops.I_Xor)
_BYTE_FORMS = frozenset(op for forms in _BYTE_LOGIC.values() for op in forms)


def _byte_boolean(value: Value, depth: int = 8) -> bool:
    """Whether every reader of boolean `value` looks at its low byte only:
    branches and selects on it, which test that byte, and `and`, `or` and
    `xor` of booleans read the same way, and their logical forms of
    `select`, which are then done on bytes (`_isel_byte_logic()`,
    `_isel_select()`). Such a comparison needs no `movzx` after its
    `setcc`: PathFinder's `findNextLabel` combines four null tests with
    `and` and branches on the result."""
    if g.value_type(value) != LLVMIntegerType(1):
        return False
    for use in value.uses:
        if not isinstance(use, OpOperand):
            return False
        user = use.owner
        if user.name is generic_ops.I_Br or (
            # A select of booleans is a logical and/or, below.
            user.name is generic_ops.I_Select
            and use.number == 0
            and g.value_type(user.results[0]) != LLVMIntegerType(1)
        ):
            continue
        if (
            (
                user.name in _BOOLEAN_LOGIC
                # A freeze selects to its operand, so its readers are this
                # value's: the branch split freezes each condition it tests.
                or user.name is generic_ops.I_Freeze
                or (
                    user.name is generic_ops.I_Select
                    and logical_parts(user.results[0]) is not None
                )
            )
            and depth > 0
            and _byte_boolean(user.results[0], depth - 1)
        ):
            continue
        return False
    return bool(value.uses)


def _isel_byte_logic(
    ctx: X86ISel, llvm_binop: Operation, op32_r: MIOperationName
) -> Value | None:
    """`and`/`or`/`xor` of booleans that are only read as bytes, on bytes;
    the operands' low bytes are theirs."""
    forms = _BYTE_LOGIC.get(op32_r)
    if forms is None or not _byte_boolean(llvm_binop.results[0]):
        return None
    register_op, immediate_op = forms
    lhs, rhs = g.data_inputs(llvm_binop)
    if _match_immediate_simple(lhs) is not None:
        lhs, rhs = rhs, lhs
    block = isel_parent(ctx, llvm_binop)
    imm = _match_immediate_simple(rhs)
    if imm is not None:
        op = immediate_op
        operation = new_mi_operation(op, block, op.properties_type(src2=imm & 1))
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
    else:
        op = register_op
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        _isel_reg_op(ctx, operation, op.OP_src2, rhs)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _isel_bitwise(
    ctx: X86ISel,
    llvm_binop: Operation,
    op32_i: MIOperationName,
    op32_m: MIOperationName,
    op32_r: MIOperationName,
    op64_i: MIOperationName,
    op64_m: MIOperationName,
    op64_r: MIOperationName,
) -> Value:
    if (result := _isel_narrow_memory_binop(ctx, llvm_binop)) is not None:
        return result
    if (result := _isel_byte_logic(ctx, llvm_binop, op32_r)) is not None:
        return result
    lhs, rhs = g.data_inputs(llvm_binop)
    block = isel_parent(ctx, llvm_binop)
    bits = llvm_binop.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(
        llvm_binop.results[0]
    )
    if bits <= 32:
        # Narrower values use the 32-bit forms: the low bits of the result
        # depend only on the low bits of the operands (doc/x86_isel.md).
        immediate, memory, register = op32_i, op32_m, op32_r
    elif bits <= 64:
        immediate, memory, register = op64_i, op64_m, op64_r
    else:
        raise Exception("Bitwise operation width not supported")

    imm = _match_arithmetic_immediate(rhs)
    # A memory operand would be read at the instruction's width, past the end
    # of a narrow value.
    fold = imm is None and _gpr_bits(llvm_binop.results[0]) in (32, 64)
    match = _match_load_address_operand(ctx, rhs) if fold else None
    if match is None and fold:
        # These commute: either operand may be the one read from memory.
        match = _match_load_address_operand(ctx, lhs)
        if match is not None:
            lhs, rhs = rhs, lhs
    if imm is not None:
        op = immediate
        operation = new_mi_operation(op, block, op.properties_type(src2=imm))
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
    elif match is not None:
        llvm_load, address = match
        op = memory
        operation = new_mi_operation(op, block)
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        _isel_address_op(ctx, operation, op.OP_src2, address)
        result_state = add_state_res(operation, op.RES_state)
        isel_map_state(ctx, llvm_load, result_state)
    else:
        op = register
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        _isel_reg_op(ctx, operation, op.OP_src2, rhs)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _complement(value: Value, bits: int) -> Value | None:
    """`y` if `value` is `xor y, -1` at `bits` and nothing else reads it."""
    if not g.matches(value, generic_ops.I_Xor) or len(g.data_uses(value)) != 1:
        return None
    first, second = g.data_inputs(g.operation(value))
    mask = (1 << bits) - 1
    for operand, other in ((second, first), (first, second)):
        constant = _match_immediate_simple(operand)
        if constant is not None and constant & mask == mask:
            return other
    return None


def _isel_and_not(ctx: X86ISel, llvm_and: Operation) -> Value | None:
    """`x & ~y` as BMI's `andn`: untied, and no `not` of its own. `x` may
    be a load of the full width, which folds into the memory form."""
    if X86Feature.FeatureBMI not in ctx.policy.features:
        return None
    bits = llvm_and.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(
        llvm_and.results[0]
    )
    if bits not in (32, 64):
        return None
    lhs, rhs = g.data_inputs(llvm_and)
    for value, other in ((rhs, lhs), (lhs, rhs)):
        complemented = _complement(value, bits)
        if complemented is None:
            continue
        block = isel_parent(ctx, llvm_and)
        # A narrower load keeps its width: the memory form would read more.
        type = g.value_type(other)
        match = (
            _match_load_address_operand(ctx, other)
            if isinstance(type, LLVMIntegerType) and type.bits == bits
            else None
        )
        if match is not None:
            llvm_load, address = match
            op = I_ANDN64rm if bits == 64 else I_ANDN32rm
            operation = new_mi_operation(op, block)
            _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
            _isel_reg_op(ctx, operation, op.OP_src1, complemented)
            _isel_address_op(ctx, operation, op.OP_src2, address)
            isel_map_state(ctx, llvm_load, add_state_res(operation, op.RES_state))
        else:
            op = I_ANDN64rr if bits == 64 else I_ANDN32rr
            operation = new_mi_operation(op, block)
            _isel_reg_op(ctx, operation, op.OP_src1, complemented)
            _isel_reg_op(ctx, operation, op.OP_src2, other)
        result = add_reg_res(operation, op.RES_dst)
        add_reg_res(operation, op.RES_EFLAGS)
        return result
    return None


def _bmi_and_idiom(ctx: X86ISel, llvm_and: Operation, bits: int) -> bool:
    """Whether `_isel_and()` selects `llvm_and` as BMI's ANDN, BLSR or BLSI,
    or BMI2's BZHI, whose flags a zero or sign test can read instead of a
    TEST of the AND's operands: `x & ~y`, `x & (x - 1)` or `x & -x` of a
    full width, or an AND with a mask of low bits (`_isel_low_bit_mask()`).
    Should selection choose another instruction, the test reads the AND's
    result."""
    if bits not in (32, 64) or _gpr_bits(llvm_and.results[0]) != bits:
        return False
    lhs, rhs = g.data_inputs(llvm_and)
    if X86Feature.FeatureBMI2 in ctx.policy.features and any(
        (
            _match_low_bit_mask(mask, bits) is not None
            or _wide_constant_low_bit_mask(mask, bits) is not None
        )
        and _low_bit_mask_dies(mask, bits)
        for mask in (lhs, rhs)
    ):
        return True
    if X86Feature.FeatureBMI not in ctx.policy.features:
        return False
    for inner, source in ((rhs, lhs), (lhs, rhs)):
        if _complement(inner, bits) is not None:
            return True
        if len(g.data_uses(inner)) != 1 or not g.matches(
            inner, generic_ops.I_Add, generic_ops.I_Sub
        ):
            continue
        first, second = g.data_inputs(g.operation(inner))
        if g.matches(inner, generic_ops.I_Add):
            if (first is source and _is_all_ones(second, bits)) or (
                second is source and _is_all_ones(first, bits)
            ):
                return True
        elif (first is source and _match_immediate_simple(second) == 1) or (
            second is source and _match_immediate_simple(first) == 0
        ):
            return True
    return False


def _bzhi_index(count: Value) -> Value:
    """`count` without the zero extensions BZHI need not see: it reads the
    low 8 bits of its index, which a zero extension of at least 8 bits
    keeps as they are."""
    while g.matches(count, generic_ops.I_ZExt):
        source = g.input_value(count, 0)
        if _gpr_bits(source) < 8:
            break
        count = source
    return count


def _wide_constant_low_bit_mask(mask: Value, bits: int) -> int | None:
    """The count of a qword low-bit mask that needs a register constant.

    Dword masks fit AND's immediate; the qword mask of 32 low bits is a
    zero-extending move. BZHI makes larger masks untied and replaces their
    movabs constant with a small, shareable index.
    """
    if bits != 64 or (constant := _match_immediate_simple(mask)) is None:
        return None
    constant &= (1 << 64) - 1
    count = constant.bit_length()
    return count if 32 < count < 64 and constant & (constant + 1) == 0 else None


def _bzhi_index_operand(
    ctx: X86ISel,
    operation: MIOperation,
    spec: MIOperandSpec,
    count: Value | int,
) -> None:
    if isinstance(count, int):
        add_reg_op(operation, spec, _isel_int_constant(ctx, count, 32))
    else:
        _isel_reg_op(ctx, operation, spec, _bzhi_index(count))


def _match_low_bit_mask(mask: Value, bits: int) -> Value | None:
    """`n` if `mask` keeps the `n` low bits of `bits`, LLVM's patterns of
    matchBitExtract(): `(1 << n) - 1`, `~(-1 << n)` or `-1 >> (bits - n)`.
    On every defined execution `n` is at most `bits` (below it for the
    first two), and BZHI with index `n` keeps exactly those bits. The shift
    building the mask must have no other reader; the mask itself may
    (`_low_bit_mask_dies()`)."""
    if _gpr_bits(mask) != bits:
        return None
    if g.matches(mask, generic_ops.I_Add, generic_ops.I_Xor):
        one = 1 if g.matches(mask, generic_ops.I_Add) else -1
        first, second = g.data_inputs(g.operation(mask))
        for shifted, constant in ((first, second), (second, first)):
            if (
                _is_all_ones(constant, bits)
                and g.matches(shifted, generic_ops.I_Shl)
                and len(g.data_uses(shifted)) == 1
            ):
                base, count = g.data_inputs(g.operation(shifted))
                if (one == 1 and _match_immediate_simple(base) == 1) or (
                    one == -1 and _is_all_ones(base, bits)
                ):
                    return count
        return None
    if g.matches(mask, generic_ops.I_LShr):
        ones, amount = g.data_inputs(g.operation(mask))
        if _is_all_ones(ones, bits) and len(g.data_uses(amount)) == 1:
            return _match_width_less(amount, bits)
    return None


def _match_width_less(amount: Value, bits: int) -> Value | None:
    """`n` if `amount` is `bits - n`. LLVM also takes another amount and
    subtracts it from the width itself; that costs a `sub` and a constant
    more than the shifts it saves, and llc's code is longer for it."""
    if not g.matches(amount, generic_ops.I_Sub):
        return None
    width, count = g.data_inputs(g.operation(amount))
    return count if _match_immediate_simple(width) == bits else None


def _low_bit_mask_dies(mask: Value, bits: int) -> bool:
    """Whether every reader of `mask` is a full-width AND, which BZHI then
    replaces, so that the mask is computed for nobody. LLVM lets BZHI take
    a mask with other readers under BMI2; leaving it to them does not
    shorten the code."""
    uses = g.data_uses(mask)
    return all(
        isinstance(use, OpOperand)
        and use.owner.name is generic_ops.I_And
        and _gpr_bits(use.owner.results[0]) == bits
        for use in uses
    )


def _bzhi(
    ctx: X86ISel,
    consumer: Operation,
    source: Value,
    count: Value | int,
    bits: int,
    *,
    absorbed: tuple[Operation, ...] = (),
) -> Value:
    """BZHI of `source` for `consumer`, keeping the `count` low bits; a
    full-width load of `source` that only `consumer` and the operations it
    `absorbed` read is the memory operand, volatile too since BZHI reads it
    once at its width, the BZHI moving to the load's state as other pure
    readers of a folded load do."""
    block = isel_parent(ctx, consumer)
    index = _bzhi_index(count) if isinstance(count, Value) else None
    match = (
        _match_load_address_operand(
            ctx,
            source,
            hoist_consumer=consumer,
            hoist_inputs=(source, index) if index is not None else (source,),
            preserve_volatile=True,
            absorbed=absorbed,
        )
        if _gpr_bits(source) == bits
        else None
    )
    if (
        match is not None
        and (match[0].props(MemoryAccessProperties).memory_bits or bits) == bits
    ):
        llvm_load, address = match
        op = x86_instructions.I_BZHI64rm if bits == 64 else x86_instructions.I_BZHI32rm
        operation = new_mi_operation(op, block)
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
        _bzhi_index_operand(ctx, operation, op.OP_src2, count)
        _isel_address_op(ctx, operation, op.OP_src1, address)
        isel_map_state(ctx, llvm_load, add_state_res(operation, op.RES_state))
    else:
        op = x86_instructions.I_BZHI64rr if bits == 64 else x86_instructions.I_BZHI32rr
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_src1, source)
        _bzhi_index_operand(ctx, operation, op.OP_src2, count)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _isel_low_bit_mask(ctx: X86ISel, llvm_and: Operation) -> Value | None:
    """`x & mask` as BZHI for a full-width scalar integer, where `mask` keeps
    the `n` low bits and dies with the ANDs. This includes qword constants
    too large for an immediate AND, except a free zero extension.

    BZHI saturates rather than wrapping at the width and reads the low byte
    of its index: unlike SHLX, it must tell `n == width` from `n == 0`, so
    the original count stays, explicit masks included. Larger counts
    poison the LLVM shift already, so its concrete result cannot change a
    defined one.
    """
    if X86Feature.FeatureBMI2 not in ctx.policy.features:
        return None
    bits = _gpr_bits(llvm_and.results[0])
    if bits not in (32, 64):
        return None
    lhs, rhs = g.data_inputs(llvm_and)
    for mask, source in ((rhs, lhs), (lhs, rhs)):
        constant = _wide_constant_low_bit_mask(mask, bits)
        if constant is not None and _low_bit_mask_dies(mask, bits):
            return _bzhi(ctx, llvm_and, source, constant, bits)
        count = _match_low_bit_mask(mask, bits)
        if count is not None and _low_bit_mask_dies(mask, bits):
            return _bzhi(ctx, llvm_and, source, count, bits)
    return None


def _isel_low_bits_by_shifts(ctx: X86ISel, llvm_lshr: Operation) -> Value | None:
    """`(x << (bits - n)) >> (bits - n)`, the `n` low bits of `x`, as BZHI,
    LLVM's pattern d of matchBitExtract(): one instruction for two, and the
    subtraction goes too where nothing else reads it. `n` is 1 to `bits` on
    defined executions; BZHI keeps all of `x` for `bits`."""
    if X86Feature.FeatureBMI2 not in ctx.policy.features:
        return None
    bits = _gpr_bits(llvm_lshr.results[0])
    if bits not in (32, 64):
        return None
    shifted, amount = g.data_inputs(llvm_lshr)
    if not g.matches(shifted, generic_ops.I_Shl) or len(g.data_uses(shifted)) != 1:
        return None
    source, inner_amount = g.data_inputs(g.operation(shifted))
    if inner_amount is not amount:
        return None
    count = _match_width_less(amount, bits)
    if count is None:
        return None
    return _bzhi(ctx, llvm_lshr, source, count, bits, absorbed=(g.operation(shifted),))


def _isel_low_bit_mask_alone(ctx: X86ISel, llvm_add: Operation) -> Value | None:
    """`(1 << n) - 1` with readers other than ANDs as BZHI of all ones,
    LLVM's pattern e of matchBitExtract(): the constant is free to hoist,
    and no decrement follows the shift."""
    if X86Feature.FeatureBMI2 not in ctx.policy.features:
        return None
    bits = _gpr_bits(llvm_add.results[0])
    if bits not in (32, 64):
        return None
    mask = llvm_add.results[0]
    count = _match_low_bit_mask(mask, bits)
    if count is None or not g.matches(mask, generic_ops.I_Add):
        return None
    op = x86_instructions.I_BZHI64rr if bits == 64 else x86_instructions.I_BZHI32rr
    operation = new_mi_operation(op, isel_parent(ctx, llvm_add))
    add_reg_op(operation, op.OP_src1, _isel_int_constant(ctx, -1, bits))
    _isel_reg_op(ctx, operation, op.OP_src2, _bzhi_index(count))
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _isel_bit_extract(ctx: X86ISel, llvm_and: Operation) -> Value | None:
    """`(x >> shift) & (2^n - 1)` as BMI's `bextr`, where the CPU has a fast
    one (`TuningFastBEXTR`), after LLVM's matchBEXTRFromAndImm(). The
    control word `shift | n << 8` is a constant in a register, which
    placement hoists out of loops; `bextr` leaves `x` alone, so neither the
    copy nor the `and` of `shr; and` remains. A full-width load of `x` folds
    into the memory form.

    The shift may be arithmetic: the field ends below the sign, which
    `shift + n <= width` guarantees. Like LLVM, this keeps `(x >> 8) & 255`
    for the high-byte register, and a shift with other users, which would
    stay live beside the `bextr`. TBM's immediate form and BMI2's
    `bzhi`/`shr` for wide fields on CPUs with a slow `bextr` are not done.

    Require a loop without calls to amortize the control register. An
    enclosing loop may call: the control can be restored on entry to the
    inner loop, outside the repeated extracts.
    """
    features = ctx.policy.features
    if (
        X86Feature.FeatureBMI not in features
        or X86Feature.TuningFastBEXTR not in features
    ):
        return None
    loop = _source_loops(ctx).node2loop.get(g.value_block(llvm_and))
    if loop is None or loop.depth == 0:
        return None
    if _loop_calls(ctx, loop):
        return None
    bits = _gpr_bits(llvm_and.results[0])
    if bits not in (32, 64):
        return None
    lhs, rhs = g.data_inputs(llvm_and)
    for mask_value, shifted in ((rhs, lhs), (lhs, rhs)):
        mask = _match_immediate_simple(mask_value)
        if (
            mask is None
            or not g.matches(shifted, generic_ops.I_LShr, generic_ops.I_AShr)
            or _gpr_bits(shifted) != bits
            or len(g.data_uses(shifted)) != 1
        ):
            continue
        mask &= (1 << bits) - 1
        if mask == 0 or mask & (mask + 1):
            continue
        source, count_value = g.data_inputs(g.operation(shifted))
        shift = _match_immediate_simple(count_value)
        width = mask.bit_length()
        if (
            shift is None
            or not 0 < shift < bits
            or shift + width > bits
            or (shift == 8 and width == 8)
        ):
            continue
        block = isel_parent(ctx, llvm_and)
        control = _isel_int_constant(ctx, shift | width << 8, bits)
        type = g.value_type(source)
        match = (
            _match_load_address_operand(ctx, source)
            if isinstance(type, LLVMIntegerType) and type.bits == bits
            else None
        )
        if match is not None:
            llvm_load, address = match
            op = (
                x86_instructions.I_BEXTR64rm
                if bits == 64
                else x86_instructions.I_BEXTR32rm
            )
            operation = new_mi_operation(op, block)
            _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
            add_reg_op(operation, op.OP_src2, control)
            _isel_address_op(ctx, operation, op.OP_src1, address)
            isel_map_state(ctx, llvm_load, add_state_res(operation, op.RES_state))
        else:
            op = (
                x86_instructions.I_BEXTR64rr
                if bits == 64
                else x86_instructions.I_BEXTR32rr
            )
            operation = new_mi_operation(op, block)
            _isel_reg_op(ctx, operation, op.OP_src1, source)
            add_reg_op(operation, op.OP_src2, control)
        result = add_reg_res(operation, op.RES_dst)
        add_reg_res(operation, op.RES_EFLAGS)
        return result
    return None


def _isel_lowest_bit_idiom(
    ctx: X86ISel,
    outer: Operation,
    inner: Operation,
    source: Value,
    bits: int,
    forms: tuple[MIOperationName, MIOperationName, MIOperationName, MIOperationName],
) -> Value:
    """BLSR, BLSI or BLSMSK of `source` for `outer`, which absorbs `inner`,
    the decrement or negation of `source`. `forms` are the 32- and 64-bit
    register forms, then the memory forms; a full-width load of `source`
    that only these two read folds into the memory form, as llc folds it."""
    register32, register64, memory32, memory64 = forms
    block = isel_parent(ctx, outer)
    type = g.value_type(source)
    match = (
        _match_load_address_operand(
            ctx,
            source,
            hoist_consumer=outer,
            hoist_inputs=(source,),
            absorbed=(inner,),
        )
        if isinstance(type, LLVMIntegerType) and type.bits == bits
        else None
    )
    if match is not None:
        llvm_load, address = match
        op = memory64 if bits == 64 else memory32
        operation = new_mi_operation(op, block)
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
        _isel_address_op(ctx, operation, op.OP_src1, address)
        isel_map_state(ctx, llvm_load, add_state_res(operation, op.RES_state))
    else:
        op = register64 if bits == 64 else register32
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_src1, source)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _isel_clear_lowest_bit(ctx: X86ISel, llvm_and: Operation) -> Value | None:
    """BMI's BLSR for full-width x & (x - 1), with a private decrement.

    Zero wraps to all ones before the AND and still gives zero. Poison from
    a flagged decrement permits the same refinement. Only ZF/SF of BLSR
    describe its result like TEST; FLAG_PRODUCERS restricts flag reuse.
    """
    if X86Feature.FeatureBMI not in ctx.policy.features:
        return None
    bits = _gpr_bits(llvm_and.results[0])
    if bits not in (32, 64):
        return None
    lhs, rhs = g.data_inputs(llvm_and)
    for decremented, source in ((rhs, lhs), (lhs, rhs)):
        if (
            not g.matches(decremented, generic_ops.I_Add, generic_ops.I_Sub)
            or _gpr_bits(decremented) != bits
            or len(g.data_uses(decremented)) != 1
        ):
            continue
        first, second = g.data_inputs(g.operation(decremented))
        if g.matches(decremented, generic_ops.I_Add):
            matches = (first is source and _is_all_ones(second, bits)) or (
                second is source and _is_all_ones(first, bits)
            )
        else:
            matches = first is source and _match_immediate_simple(second) == 1
        if not matches:
            continue
        return _isel_lowest_bit_idiom(
            ctx,
            llvm_and,
            g.operation(decremented),
            source,
            bits,
            (
                x86_instructions.I_BLSR32rr,
                x86_instructions.I_BLSR64rr,
                x86_instructions.I_BLSR32rm,
                x86_instructions.I_BLSR64rm,
            ),
        )
    return None


def _isel_lowest_bit(ctx: X86ISel, llvm_and: Operation) -> Value | None:
    """BMI's BLSI for full-width x & -x, with a private negation.

    Zero gives zero, and the most negative value itself, as the AND does.
    BLSI's ZF and SF describe the result as TEST's would; its CF says
    whether the input was nonzero (FLAG_PRODUCERS).
    """
    if X86Feature.FeatureBMI not in ctx.policy.features:
        return None
    bits = _gpr_bits(llvm_and.results[0])
    if bits not in (32, 64):
        return None
    lhs, rhs = g.data_inputs(llvm_and)
    for negated, source in ((rhs, lhs), (lhs, rhs)):
        if (
            not g.matches(negated, generic_ops.I_Sub)
            or _gpr_bits(negated) != bits
            or len(g.data_uses(negated)) != 1
        ):
            continue
        zero, subtrahend = g.data_inputs(g.operation(negated))
        if subtrahend is not source or _match_immediate_simple(zero) != 0:
            continue
        return _isel_lowest_bit_idiom(
            ctx,
            llvm_and,
            g.operation(negated),
            source,
            bits,
            (
                x86_instructions.I_BLSI32rr,
                x86_instructions.I_BLSI64rr,
                x86_instructions.I_BLSI32rm,
                x86_instructions.I_BLSI64rm,
            ),
        )
    return None


def _isel_mask_to_lowest_bit(ctx: X86ISel, llvm_xor: Operation) -> Value | None:
    """BMI's BLSMSK for full-width x ^ (x - 1), with a private decrement:
    the bits up to and including the lowest set one, all ones for zero.

    BLSMSK clears ZF, which is right for a result that is never zero, and
    sets SF from it as TEST would; its CF says whether the input was zero
    (FLAG_PRODUCERS).
    """
    if X86Feature.FeatureBMI not in ctx.policy.features:
        return None
    bits = _gpr_bits(llvm_xor.results[0])
    if bits not in (32, 64):
        return None
    lhs, rhs = g.data_inputs(llvm_xor)
    for decremented, source in ((rhs, lhs), (lhs, rhs)):
        if (
            not g.matches(decremented, generic_ops.I_Add, generic_ops.I_Sub)
            or _gpr_bits(decremented) != bits
            or len(g.data_uses(decremented)) != 1
        ):
            continue
        first, second = g.data_inputs(g.operation(decremented))
        if g.matches(decremented, generic_ops.I_Add):
            matches = (first is source and _is_all_ones(second, bits)) or (
                second is source and _is_all_ones(first, bits)
            )
        else:
            matches = first is source and _match_immediate_simple(second) == 1
        if not matches:
            continue
        return _isel_lowest_bit_idiom(
            ctx,
            llvm_xor,
            g.operation(decremented),
            source,
            bits,
            (
                x86_instructions.I_BLSMSK32rr,
                x86_instructions.I_BLSMSK64rr,
                x86_instructions.I_BLSMSK32rm,
                x86_instructions.I_BLSMSK64rm,
            ),
        )
    return None


def _isel_and(ctx: X86ISel, llvm_and: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, llvm_and)) is not None:
        assert isinstance(result, Value)
        return result
    if (result := _isel_low_bit_mask(ctx, llvm_and)) is not None:
        return result
    if (result := _isel_bit_extract(ctx, llvm_and)) is not None:
        return result
    bits = llvm_and.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(
        llvm_and.results[0]
    )
    lhs, rhs = g.data_inputs(llvm_and)
    for mask, source in ((rhs, lhs), (lhs, rhs)):
        if bits == 64 and _match_immediate_simple(mask) == 0xFFFFFFFF:
            # The low half: a 32-bit move, which clears the rest, as LLVM's
            # zero extension of the low 32 bits.
            return _register_move(ctx, isel_parent(ctx, llvm_and), I_MOV32rr, source)
    if (result := _isel_clear_lowest_bit(ctx, llvm_and)) is not None:
        return result
    if (result := _isel_lowest_bit(ctx, llvm_and)) is not None:
        return result
    if (result := _isel_and_not(ctx, llvm_and)) is not None:
        return result
    return _isel_bitwise(
        ctx,
        llvm_and,
        I_AND32ri,
        I_AND32rm,
        I_AND32rr,
        I_AND64ri32,
        I_AND64rm,
        I_AND64rr,
    )


def _isel_parallel_and_or(ctx: X86ISel, root: Operation) -> Value | None:
    """Select the canonical parallel AND/ANDN/OR group in dependency order.

    R_XOR_PARALLEL_BIT_CHOICE owns the XOR-tree normalization and its cost
    gates. Group selection keeps the untied ANDN ahead of the tied AND/OR,
    preserving the register choices of the direct three-instruction form.
    """
    if X86Feature.FeatureBMI not in ctx.policy.features:
        return None
    bits = root.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(
        root.results[0]
    )
    if bits not in (32, 64):
        return None
    positive, negative = g.data_inputs(root)
    if any(
        not g.matches(value, generic_ops.I_And)
        or len(g.data_uses(value)) != 1
        or value in ctx.value_map
        for value in (positive, negative)
    ):
        return None
    complement, base = g.data_inputs(g.operation(negative))
    mask = _complement(complement, bits)
    if mask is None:
        return None
    other, positive_mask = g.data_inputs(g.operation(positive))
    if positive_mask is not mask or any(
        _match_immediate_simple(value) is not None for value in (base, other, mask)
    ):
        return None
    block = isel_parent(ctx, root)
    andn = I_ANDN64rr if bits == 64 else I_ANDN32rr
    inverted = new_mi_operation(andn, block)
    # ANDN complements src1. Both mask reads use the same value-map
    # entry: a forwarded frozen ARBITRARY becomes one committed
    # instance, not two independent undef observations.
    _isel_reg_op(ctx, inverted, andn.OP_src1, mask)
    _isel_reg_op(ctx, inverted, andn.OP_src2, base)
    negative = add_reg_res(inverted, andn.RES_dst)
    add_reg_res(inverted, andn.RES_EFLAGS)
    and_op = I_AND64rr if bits == 64 else I_AND32rr
    positive = new_mi_operation(and_op, block)
    _isel_reg_op(ctx, positive, and_op.OP_src1, other)
    _isel_reg_op(ctx, positive, and_op.OP_src2, mask)
    selected = add_reg_res(positive, and_op.RES_dst)
    add_reg_res(positive, and_op.RES_EFLAGS)
    or_op = I_OR64rr if bits == 64 else I_OR32rr
    joined = new_mi_operation(or_op, block)
    add_reg_op(joined, or_op.OP_src1, selected)
    add_reg_op(joined, or_op.OP_src2, negative)
    result = add_reg_res(joined, or_op.RES_dst)
    add_reg_res(joined, or_op.RES_EFLAGS)
    return result


def _isel_or(ctx: X86ISel, llvm_or: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, llvm_or)) is not None:
        assert isinstance(result, Value)
        return result
    if (result := _isel_parallel_and_or(ctx, llvm_or)) is not None:
        return result
    if (match := _match_or_funnel_shift(llvm_or)) is not None:
        left, first, second, count = match
        return _isel_funnel_shift(ctx, llvm_or, first, second, count, left=left)
    if llvm_or.props(
        generic_ops.BinOpProperties
    ).flags & FLAG_DISJOINT and not _byte_boolean(llvm_or.results[0]):
        # Without common bits it adds, which an address can do untied, with
        # a shifted operand scaled; late combining makes it ADD again. The
        # flags agree with OR's: no carry, no overflow.
        return _isel_add_sub(ctx, llvm_or, subtract=False)
    return _isel_bitwise(
        ctx,
        llvm_or,
        I_OR32ri,
        I_OR32rm,
        I_OR32rr,
        I_OR64ri32,
        I_OR64rm,
        I_OR64rr,
    )


def _isel_xor(ctx: X86ISel, llvm_xor: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, llvm_xor)) is not None:
        assert isinstance(result, Value)
        return result
    if (result := _isel_intrinsics.select_bit_scan_index(ctx, llvm_xor)) is not None:
        return result
    if (result := _isel_mask_to_lowest_bit(ctx, llvm_xor)) is not None:
        return result
    bits = llvm_xor.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(
        llvm_xor.results[0]
    )
    lhs, rhs = g.data_inputs(llvm_xor)
    constant = _match_immediate_simple(rhs)
    if (
        bits in (32, 64)
        and constant is not None
        and constant & (1 << bits) - 1 == (1 << bits) - 1
    ):
        # `not`, which leaves the flags alone and takes no immediate.
        op = I_NOT64r if bits == 64 else I_NOT32r
        operation = new_mi_operation(op, isel_parent(ctx, llvm_xor))
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        return add_reg_res(operation, op.RES_dst)
    return _isel_bitwise(
        ctx,
        llvm_xor,
        I_XOR32ri,
        I_XOR32rm,
        I_XOR32rr,
        I_XOR64ri32,
        I_XOR64rm,
        I_XOR64rr,
    )


def _isel_umul_high(ctx: X86ISel, source: Operation) -> Value:
    """`mul`, whose low half in RAX a `g.mul` of the same factors takes
    (`_full_product_low()`); BMI2's `mulx` where the CPU has it."""
    lhs, rhs = g.data_inputs(source)
    assert g.value_type(lhs) == g.value_type(rhs) == LLVMIntegerType(64)
    if X86Feature.FeatureBMI2 in ctx.policy.features:
        return _isel_mulx(ctx, source, lhs, rhs)
    operation = new_mi_operation(I_MUL64r, isel_parent(ctx, source))
    _isel_reg_op(ctx, operation, I_MUL64r.OP_RAX, lhs)
    _isel_reg_op(ctx, operation, I_MUL64r.OP_src1, rhs)
    low = add_reg_res(operation, I_MUL64r.RES_RAX)
    high = add_reg_res(operation, I_MUL64r.RES_RDX)
    add_reg_res(operation, I_MUL64r.RES_EFLAGS)
    ctx.full_products[source] = low
    return high


def _isel_mulx(ctx: X86ISel, source: Operation, lhs: Value, rhs: Value) -> Value:
    """MULX, as LLVM selects UMUL_LOHI and MULHU under BMI2: one factor in
    RDX, the other in any register or memory, both halves in any registers
    and the flags untouched. Where no `g.mul` of the same factors takes the
    low half (`_low_product()`), the high-only form leaves no dead register.
    A 64-bit load of either factor that only the product reads folds,
    preferring an ordered load to an independent one, as for other
    commutative operations (`_match_binary_load()`). Of two register
    factors, one that arrives in RDX goes there."""
    block = isel_parent(ctx, source)
    low = _low_product(source)
    match, in_rdx = None, lhs
    if lhs is not rhs:
        match = _mulx_memory_factor(ctx, source, low, rhs)
        if match is None or _is_independent_load(ctx, match[0]):
            other = _mulx_memory_factor(ctx, source, low, lhs)
            if other is not None and (
                match is None or not _is_independent_load(ctx, other[0])
            ):
                match, in_rdx = other, rhs
    if match is None:
        if _arrives_in_rdx(ctx, rhs) and not _arrives_in_rdx(ctx, lhs):
            lhs, rhs = rhs, lhs
        op = x86_instructions.I_MULX64rr if low else x86_instructions.I_MULX64Hrr
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_RDX, lhs)
        _isel_reg_op(ctx, operation, op.OP_src, rhs)
    else:
        llvm_load, address = match
        op = x86_instructions.I_MULX64rm if low else x86_instructions.I_MULX64Hrm
        operation = new_mi_operation(op, block)
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
        _isel_reg_op(ctx, operation, op.OP_RDX, in_rdx)
        _isel_address_op(ctx, operation, op.OP_src, address)
        isel_map_state(ctx, llvm_load, add_state_res(operation, op.RES_state))
    if not low:
        return add_reg_res(operation, op.RES_dst)
    high = add_reg_res(operation, op.RES_dst1)
    ctx.full_products[source] = add_reg_res(operation, op.RES_dst2)
    return high


def _arrives_in_rdx(ctx: X86ISel, source_value: Value) -> bool:
    """Whether `source_value` is defined in RDX, an argument for one, where
    MULX reads a factor: LLVM's orderRegForMul() puts it there."""
    selected = source_value
    if not g.is_selected(source_value, ctx.function):
        value = _isel_value_now(ctx, source_value)
        if value is None:
            return False
        selected = value
    constraint = selected.type
    return isinstance(constraint, FixedRegisterResult) and constraint.register is R_RDX


def _low_product(source: Operation) -> Operation | None:
    """The `g.mul` of the factors of the `g.umul_high` `source` in its block,
    whose result `_full_product_low()` takes from the same instruction."""
    lhs, rhs = g.data_inputs(source)
    for use in g.data_uses(lhs):
        if not isinstance(use, OpOperand):
            continue
        user = use.owner
        if (
            user.name is generic_ops.I_Mul
            and user.block is source.block
            and _gpr_bits(user.results[0]) == 64
            and {*g.data_inputs(user)} == {lhs, rhs}
        ):
            return user
    return None


def _mulx_memory_factor(
    ctx: X86ISel, source: Operation, low: Operation | None, factor: Value
) -> tuple[Operation, AddressMatch] | None:
    """A 64-bit load of `factor` that MULX can read from memory, read by
    nothing but `source` and its `low` half."""
    if low is None:
        match = _match_load_address_operand(ctx, factor)
    else:
        match = _match_load_address_operand(
            ctx, factor, hoist_consumer=source, absorbed=(low,)
        )
    if (
        match is None
        or (match[0].props(MemoryAccessProperties).memory_bits or 64) != 64
    ):
        return None
    return match


def _full_product_low(ctx: X86ISel, llvm_mul: Operation) -> Value | None:
    """The low half of a 64-bit product whose high half a `g.umul_high` of
    the same factors in the same block computes, as wide multiplication
    makes them: the `mul` that computes the high half has it in RAX, as
    LLVM's UMUL_LOHI gives both halves."""
    lhs, rhs = g.data_inputs(llvm_mul)
    if _gpr_bits(llvm_mul.results[0]) != 64:
        return None
    for use in g.data_uses(lhs):
        if not isinstance(use, OpOperand):
            continue
        user = use.owner
        if (
            user.name is I_UMulHigh
            and user.block is llvm_mul.block
            and {*g.data_inputs(user)} == {lhs, rhs}
        ):
            if user not in ctx.full_products:
                _isel_value_now(ctx, user.results[0])
            return ctx.full_products.get(user)
    return None


def _serial_multiply_shift(
    ctx: X86ISel, operation: Operation, bits: int, factor: int
) -> int | None:
    """The shift in (x << s) + x for a multiply on a serial mixing chain."""
    if (
        not ctx.policy.split_serial_multiply
        or bits != 32
        or not 16 < factor < 1 << 31
        or not is_power_of_two(factor - 1)
    ):
        return None
    product = operation.results[0]
    uses = product.uses
    if len(uses) != 2:
        return None
    first, second = uses
    if not isinstance(first, OpOperand) or not isinstance(second, OpOperand):
        return None
    shift, mixed = first.owner, second.owner
    if shift.name is generic_ops.I_Xor:
        shift, mixed = mixed, shift
    if (
        shift.name not in (generic_ops.I_Shl, generic_ops.I_LShr)
        or mixed.name is not generic_ops.I_Xor
        or shift.block is not operation.block
        or mixed.block is not operation.block
        or shift.operands[0].value is not product
        or g.int_constant(shift.operands[1].value) is None
        or not any(arg.value is shift.results[0] for arg in mixed.operands)
        or len(shift.results[0].uses) != 1
    ):
        return None
    next_uses = mixed.results[0].uses
    if len(next_uses) != 1:
        return None
    use = next_uses[0]
    if (
        not isinstance(use, OpOperand)
        or use.owner.name is not generic_ops.I_Mul
        or use.owner.block is not operation.block
    ):
        return None
    loop = _source_loops(ctx).node2loop.get(operation.block)
    return (factor - 1).bit_length() - 1 if loop is not None and loop.depth else None


def _isel_mul(ctx: X86ISel, llvm_mul: Operation) -> Value:
    """`imul`, which has a three-address form for a constant factor. A small
    factor is cheaper as an address computation or a shift.

    The low bits of a product depend on the low bits of the factors only, so a
    narrow multiply runs as a 32-bit one like the other narrow operations.
    """
    if (result := _isel_specialized_value(ctx, llvm_mul)) is not None:
        assert isinstance(result, Value)
        return result
    if (low := _full_product_low(ctx, llvm_mul)) is not None:
        return low
    lhs, rhs = g.data_inputs(llvm_mul)
    if _match_immediate_simple(lhs) is not None:
        lhs, rhs = rhs, lhs
    block = isel_parent(ctx, llvm_mul)
    bits = llvm_mul.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(
        llvm_mul.results[0]
    )
    if bits > 64:
        raise Exception("Multiply width not supported")
    wide = bits > 32
    # A memory operand reads as many bytes as the instruction is wide.
    fold_loads = _gpr_bits(llvm_mul.results[0]) == bits and bits in (32, 64)

    factor = _match_immediate_simple(rhs)
    if factor is not None:
        factor &= (1 << bits) - 1
        # Two dependent ALU ops can beat one multiply on a serial chain.
        # Keep the compact multiply for independent work and for size.
        mix_shift = _serial_multiply_shift(ctx, llvm_mul, bits, factor)
        if (
            mix_shift is not None
            and (source := _isel_value_now(ctx, lhs)) is not None
            and not is_arbitrary(source)
        ):
            shift_op = I_SHL32ri
            shift = new_mi_operation(
                shift_op, block, shift_op.properties_type(src2=mix_shift)
            )
            add_reg_op(shift, shift_op.OP_src1, source)
            scaled = add_reg_res(shift, shift_op.RES_dst)
            add_reg_res(shift, shift_op.RES_EFLAGS)
            add_op = I_ADD32rr
            combine = new_mi_operation(add_op, block)
            add_reg_op(combine, add_op.OP_src1, scaled)
            add_reg_op(combine, add_op.OP_src2, source)
            result = add_reg_res(combine, add_op.RES_dst)
            add_reg_res(combine, add_op.RES_EFLAGS)
            return result
        if factor in (2, 3, 5, 9) and bits in (32, 64):
            # lea (%r,%r,{1,2,4,8}): no flags, no tie, short encoding.
            lea = _isel_arithmetic_lea(ctx, llvm_mul)
            if lea is not None:
                return lea
        if factor > 1 and factor & (factor - 1) == 0:
            op = I_SHL64ri if wide else I_SHL32ri
            shift = factor.bit_length() - 1
            operation = new_mi_operation(op, block, op.properties_type(src2=shift))
            _isel_reg_op(ctx, operation, op.OP_src1, lhs)
            result = add_reg_res(operation, op.RES_dst)
            add_reg_res(operation, op.RES_EFLAGS)
            return result

    imm = _match_arithmetic_immediate(rhs) if bits >= 32 else factor
    if imm is not None:
        match = _match_load_address_operand(ctx, lhs) if fold_loads else None
        if match is not None:
            llvm_load, address = match
            op = I_IMUL64rmi32 if wide else I_IMUL32rmi
            operation = new_mi_operation(op, block, op.properties_type(src2=imm))
            _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
            _isel_address_op(ctx, operation, op.OP_src1, address)
            isel_map_state(ctx, llvm_load, add_state_res(operation, op.RES_state))
        else:
            op = I_IMUL64rri32 if wide else I_IMUL32rri
            operation = new_mi_operation(op, block, op.properties_type(src2=imm))
            _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        result = add_reg_res(operation, op.RES_dst)
        add_reg_res(operation, op.RES_EFLAGS)
        return result

    match = None
    if fold_loads:
        # Either factor may come from memory.
        match = _match_load_address_operand(ctx, rhs)
        if (
            match is None
            and (match := _match_load_address_operand(ctx, lhs)) is not None
        ):
            lhs, rhs = rhs, lhs
    if match is not None:
        llvm_load, address = match
        op = I_IMUL64rm if wide else I_IMUL32rm
        operation = new_mi_operation(op, block)
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        _isel_address_op(ctx, operation, op.OP_src2, address)
        isel_map_state(ctx, llvm_load, add_state_res(operation, op.RES_state))
    else:
        op = I_IMUL64rr if wide else I_IMUL32rr
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        _isel_reg_op(ctx, operation, op.OP_src2, rhs)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _isel_arithmetic_lea(ctx: X86ISel, llvm_binop: Operation) -> Value | None:
    """A LEA computing `llvm_binop`, or None. An operation on a narrower
    integer computes in its 32-bit carrier, as legalization made it
    (doc/isel.md): the low bits of the LEA64_32r's sum are its result. One
    of 33 to 63 bits, such as a shift of an i35 that legalization gave no
    operation width, is asked for as 64-bit address arithmetic, whose terms
    are 64-bit integers and pointers: its own narrower value is none, so it
    is not folded and the caller selects the operation itself."""
    logical = llvm_binop.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(
        llvm_binop.results[0]
    )
    bits = 32 if logical <= 32 else 64
    source_value = g.result_value(llvm_binop)
    address = match_address(
        source_value,
        ctx.data_layout,
        bits=bits,
        fold_root=True,
        protected=ctx.protected_addresses,
        segment=False,
    )
    if address.base is source_value or address.index is source_value:
        return None
    if address.base is None and address.index is None:
        # Constant operands: an absolute `lea 1, %r` is a long `mov`.
        return None
    op = I_LEA64r if bits == 64 else I_LEA64_32r
    operation = new_mi_operation(op, isel_parent(ctx, llvm_binop))
    _isel_address_op(ctx, operation, op.OP_src, address)
    return add_reg_res(operation, op.RES_dst)


def _isel_add_sub(
    ctx: X86ISel, llvm_binop: Operation, *, subtract: bool, lea: bool = True
) -> Value:
    """`add`/`sub`, or a LEA where the address arithmetic covers it and
    `lea` allows: three-address, no flags, no tie."""
    if (result := _isel_narrow_memory_binop(ctx, llvm_binop)) is not None:
        return result
    lhs, rhs = g.data_inputs(llvm_binop)
    block = isel_parent(ctx, llvm_binop)
    bits = llvm_binop.props(generic_ops.BinOpProperties).operation_bits or _gpr_bits(
        llvm_binop.results[0]
    )
    if bits > 64 or 32 < bits < 64:
        raise Exception("Add/subtract width not supported")
    # Widened arithmetic preserves the low logical bits. Folding its source
    # load could read beyond the original access, so retain that width check.
    narrow = _gpr_bits(llvm_binop.results[0]) != bits
    if subtract:
        immediate, memory, register = (
            (I_SUB64ri32, I_SUB64rm, I_SUB64rr)
            if bits == 64
            else (I_SUB32ri, I_SUB32rm, I_SUB32rr)
        )
    else:
        immediate, memory, register = (
            (I_ADD64ri32, I_ADD64rm, I_ADD64rr)
            if bits == 64
            else (I_ADD32ri, I_ADD32rm, I_ADD32rr)
        )

    imm = _match_arithmetic_immediate(rhs)
    fold = imm is None and not narrow
    match = _match_load_address_operand(ctx, rhs) if fold else None
    if match is None and fold and not subtract:
        # An add reads either operand from memory; a LEA neither.
        match = _match_load_address_operand(ctx, lhs)
        if match is not None:
            lhs, rhs = rhs, lhs
    if match is None and lea:
        address = _isel_arithmetic_lea(ctx, llvm_binop)
        if address is not None:
            return address

    if imm is not None:
        op = immediate
        operation = new_mi_operation(op, block, op.properties_type(src2=imm))
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
    elif match is not None:
        llvm_load, address = match
        op = memory
        operation = new_mi_operation(op, block)
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        _isel_address_op(ctx, operation, op.OP_src2, address)
        result_state = add_state_res(operation, op.RES_state)
        isel_map_state(ctx, llvm_load, result_state)
    else:
        op = register
        operation = new_mi_operation(op, block)
        _isel_reg_op(ctx, operation, op.OP_src1, lhs)
        _isel_reg_op(ctx, operation, op.OP_src2, rhs)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _isel_extended(
    ctx: X86ISel,
    block: Block,
    source_value: Value,
    from_bits: int,
    to_bits: int,
    *,
    signed: bool,
) -> Value:
    """`llvm_value`, of `from_bits`, with the bits above it up to `to_bits`
    (32 or 64) made copies of its sign bit or zero.

    A narrow value is only defined in its own bits; whatever the register
    holds above them is unspecified. Anything that reads those bits -- a
    right shift, a comparison of the whole register, a sign test -- needs
    them made definite first.
    """
    assert from_bits < to_bits and to_bits in (32, 64)
    kind = ExtensionKind.SIGN if signed else ExtensionKind.ZERO
    value = _isel_value_now(ctx, source_value)
    if value is None:
        raise Exception(f"Cannot select {source_value} to extend it")
    if ctx.extensions is not None and ctx.extensions.is_extended(
        value, from_bits, kind, to_bits
    ):
        return value
    extensions = {
        (8, 32, False): I_MOVZX32rr8,
        (8, 64, False): I_MOVZX32rr8,
        (16, 32, False): I_MOVZX32rr16,
        (16, 64, False): I_MOVZX32rr16,
        (32, 64, False): I_MOV32rr,
        (8, 32, True): I_MOVSX32rr8,
        (16, 32, True): I_MOVSX32rr16,
        (8, 64, True): I_MOVSX64rr8,
        (16, 64, True): I_MOVSX64rr16,
        (32, 64, True): I_MOVSX64rr32,
    }
    op = extensions.get((from_bits, to_bits, signed))
    if op is not None:
        operation = new_mi_operation(op, block)
        add_reg_op(operation, op.OP_src, value)
        return add_reg_res(operation, op.RES_dst)
    if signed:
        # Shift the sign bit to the top of the register and back
        # arithmetically; SHL discards the unspecified high bits.
        left = I_SHL64ri if to_bits == 64 else I_SHL32ri
        right = I_SAR64ri if to_bits == 64 else I_SAR32ri
        shift = to_bits - from_bits
        operation = new_mi_operation(left, block, left.properties_type(src2=shift))
        add_reg_op(operation, left.OP_src1, value)
        shifted = add_reg_res(operation, left.RES_dst)
        add_reg_res(operation, left.RES_EFLAGS)
        operation = new_mi_operation(right, block, right.properties_type(src2=shift))
        add_reg_op(operation, right.OP_src1, shifted)
        result = add_reg_res(operation, right.RES_dst)
        add_reg_res(operation, right.RES_EFLAGS)
        return result
    mask = (1 << from_bits) - 1
    if from_bits < 32:
        # A 32-bit write clears the upper half as well.
        operation = new_mi_operation(
            I_AND32ri, block, I_AND32ri.properties_type(src2=mask)
        )
        add_reg_op(operation, I_AND32ri.OP_src1, value)
        result = add_reg_res(operation, I_AND32ri.RES_dst)
        add_reg_res(operation, I_AND32ri.RES_EFLAGS)
        return result
    operation = new_mi_operation(I_AND64rr, block)
    add_reg_op(operation, I_AND64rr.OP_src1, value)
    add_reg_op(operation, I_AND64rr.OP_src2, _isel_int_constant(ctx, mask, 64))
    result = add_reg_res(operation, I_AND64rr.RES_dst)
    add_reg_res(operation, I_AND64rr.RES_EFLAGS)
    return result


_BMI2_SHIFTS = {
    I_SHL32rCL: (x86_instructions.I_SHLX32rr, x86_instructions.I_SHLX32rm),
    I_SHL64rCL: (x86_instructions.I_SHLX64rr, x86_instructions.I_SHLX64rm),
    I_SHR32rCL: (x86_instructions.I_SHRX32rr, x86_instructions.I_SHRX32rm),
    I_SHR64rCL: (x86_instructions.I_SHRX64rr, x86_instructions.I_SHRX64rm),
    I_SAR32rCL: (x86_instructions.I_SARX32rr, x86_instructions.I_SARX32rm),
    I_SAR64rCL: (x86_instructions.I_SARX64rr, x86_instructions.I_SARX64rm),
}


def _isel_shift(
    ctx: X86ISel,
    llvm_binop: Operation,
    op32_r_i: MIOperationName,
    op32_r_cl: MIOperationName,
    op64_r_i: MIOperationName,
    op64_r_cl: MIOperationName,
    *,
    extend: bool | None = None,
) -> Value:
    """A shift, done in a 32 or 64-bit register. `extend` says how a right
    shift fills what it moves into the value from above: False for zeros,
    True for the sign. The operand of such a shift narrower than the register
    is extended accordingly first, since the register's bits above it are
    unspecified. A left shift moves them out of the value and needs nothing.
    BMI2 variable shifts use an untied destination and a general count register;
    their full-width memory forms may fold an adjacent single-use load.
    """
    if (result := _isel_specialized_value(ctx, llvm_binop)) is not None:
        assert isinstance(result, Value)
        return result
    lhs, rhs = g.data_inputs(llvm_binop)
    block = isel_parent(ctx, llvm_binop)
    type = g.value_type(llvm_binop.results[0])

    assert isinstance(type, LLVMIntegerType)
    size = type.bits
    if size > 64:
        raise Exception("Shift width not supported")
    register_bits = 32 if size <= 32 else 64
    if register_bits == 32:
        op_r_i = op32_r_i
        op_r_cl = op32_r_cl
    else:
        op_r_i = op64_r_i
        op_r_cl = op64_r_cl
    extended: Value | None = None
    if extend is not None and size < register_bits:
        extended = _isel_extended(ctx, block, lhs, size, register_bits, signed=extend)

    def source(operation: MIOperation, spec: MIOperandSpec) -> None:
        if extended is None:
            _isel_reg_op(ctx, operation, spec, lhs)
        else:
            add_reg_op(operation, spec, extended)

    if (imm := _match_immediate_simple(rhs)) is not None:
        imm = imm % size
        # A LEA scales without a tie to its source, as LLVM's
        # convertToThreeAddress does when the source stays live; late
        # combining makes it a shift again where the registers coalesce.
        if (
            op32_r_i is I_SHL32ri
            and 1 <= imm <= 3
            and (address := _isel_arithmetic_lea(ctx, llvm_binop)) is not None
        ):
            return address
        properties = op_r_i.properties_type(src2=imm)
        operation = new_mi_operation(op_r_i, block, properties)
        source(operation, op_r_i.OP_src1)
        result = add_reg_res(operation, op_r_i.RES_dst)
        add_reg_res(operation, op_r_i.RES_EFLAGS)
        return result

    count = _strip_count_mask(rhs, size, register_bits)
    # Both encodings read five count bits for a 32-bit shift. Truncating an
    # i1..i4 count is otherwise a no-op, leaving garbage among those bits.
    extended_count = (
        _isel_extended(ctx, block, count, size, 32, signed=False) if size < 5 else None
    )

    def count_source(operation: MIOperation, spec: MIOperandSpec) -> None:
        if extended_count is None:
            _isel_reg_op(ctx, operation, spec, count)
        else:
            add_reg_op(operation, spec, extended_count)

    if X86Feature.FeatureBMI2 in ctx.policy.features:
        op_rr, op_rm = _BMI2_SHIFTS[op_r_cl]
        # A narrow load must retain its original access width; widening it
        # could read outside the object. Right shifts also need extension.
        match = _match_load_address_operand(ctx, lhs) if size in (32, 64) else None
        if match is not None:
            llvm_load, address = match
            operation = new_mi_operation(op_rm, block)
            _isel_state_op(ctx, operation, op_rm.OP_state, _state_input(ctx, llvm_load))
            count_source(operation, op_rm.OP_src2)
            _isel_address_op(ctx, operation, op_rm.OP_src1, address)
            isel_map_state(ctx, llvm_load, add_state_res(operation, op_rm.RES_state))
            return add_reg_res(operation, op_rm.RES_dst)
        operation = new_mi_operation(op_rr, block)
        source(operation, op_rr.OP_src1)
        count_source(operation, op_rr.OP_src2)
        return add_reg_res(operation, op_rr.RES_dst)

    operation = new_mi_operation(op_r_cl, block)
    count_source(operation, op_r_cl.OP_CL)
    source(operation, op_r_cl.OP_src1)
    result = add_reg_res(operation, op_r_cl.RES_dst)
    add_reg_res(operation, op_r_cl.RES_EFLAGS)

    constraints = operand_constraints(operation)
    cl_constraint = constraints[cast(ReadRegister, op_r_cl.OP_CL).operand_index]
    assert isinstance(cl_constraint, FixedRegisterOperand)
    assert cl_constraint.expected_register is R_CL
    cl_constraint.expected_register = R_RCX
    cl_constraint.subregister_index = X86SubReg.sub_8bit

    return result


def _isel_shl(ctx: X86ISel, llvm_shl: Operation) -> Value:
    return _isel_shift(
        ctx,
        llvm_shl,
        I_SHL32ri,
        I_SHL32rCL,
        I_SHL64ri,
        I_SHL64rCL,
    )


def _isel_lshr(ctx: X86ISel, llvm_lshr: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, llvm_lshr)) is not None:
        assert isinstance(result, Value)
        return result
    if (result := _isel_low_bits_by_shifts(ctx, llvm_lshr)) is not None:
        return result
    return _isel_shift(
        ctx,
        llvm_lshr,
        I_SHR32ri,
        I_SHR32rCL,
        I_SHR64ri,
        I_SHR64rCL,
        extend=False,
    )


def _isel_ashr(ctx: X86ISel, llvm_ashr: Operation) -> Value:
    return _isel_shift(
        ctx,
        llvm_ashr,
        I_SAR32ri,
        I_SAR32rCL,
        I_SAR64ri,
        I_SAR64rCL,
        extend=True,
    )


def _isel_ext_impl(
    ctx: X86ISel,
    llvm_cast: Operation,
    op_r: MIOperationName,
    op_m: MIOperationName,
) -> Value:
    source_value = llvm_cast.operands[0].value
    block = isel_parent(ctx, llvm_cast)

    # The cast reads nothing but the load, so it can take the load's place
    # in front of a store that follows it.
    if (
        match := _match_load_address_operand(
            ctx, source_value, hoist_consumer=llvm_cast
        )
    ) is not None:
        llvm_load, address = match
        state_input = _state_input(ctx, llvm_load)
        operation = new_mi_operation(op_m, block)
        _isel_state_op(ctx, operation, op_m.OP_state, state_input)
        _isel_address_op(ctx, operation, op_m.OP_src, address)
        result_state = add_state_res(operation, op_m.RES_state)
        isel_map_state(ctx, llvm_load, result_state)
        result = add_reg_res(operation, op_m.RES_dst)
        return result

    operation = new_mi_operation(op_r, block)
    _isel_reg_op(ctx, operation, op_r.OP_src, source_value)
    result = add_reg_res(operation, op_r.RES_dst)
    return result


def _demanded_low_bits(value: Value) -> int:
    """`demanded_low_bits()`. An extension whose result is read no further
    than its source's width leaves the register as it is (`_isel_zext()`):
    CRC32's `(crc ^ zext(c)) & 255` needs no `mov %eax, %eax`."""
    return demanded_low_bits(value)


def _already_extended(
    ctx: X86ISel,
    source_value: Value,
    from_bits: int,
    to_bits: int,
    kind: ExtensionKind,
    consumer: Operation,
) -> bool:
    """Whether `llvm_value` selects to a value whose register is extended from
    `from_bits` up to `to_bits` already, so that extending it is free. A load
    that `consumer`, the extension, could read from memory is left to do so."""
    if ctx.extensions is None or _match_load_address_operand(
        ctx, source_value, hoist_consumer=consumer
    ):
        return False
    value = _isel_value_now(ctx, source_value)
    width = 64 if to_bits > 32 else 32
    return value is not None and ctx.extensions.is_extended(
        value, from_bits, kind, width
    )


def _isel_sext(ctx: X86ISel, llvm_sext: Operation) -> Value | Forward:
    if (result := _isel_specialized_value(ctx, llvm_sext)) is not None:
        return result
    source_value = llvm_sext.operands[0].value
    from_type = g.value_type(source_value)
    to_type = g.value_type(llvm_sext.results[0])
    assert isinstance(from_type, LLVMIntegerType)
    assert isinstance(to_type, LLVMIntegerType)
    from_bits = from_type.bits
    to_bits = to_type.bits
    assert from_bits < to_bits
    if (
        _already_extended(
            ctx, source_value, from_bits, to_bits, ExtensionKind.SIGN, llvm_sext
        )
        or _demanded_low_bits(g.result_value(llvm_sext)) <= from_bits
    ):
        return Forward(source_value)

    if (
        from_bits == 1
        and to_bits in (32, 64)
        and g.matches(source_value, generic_ops.I_ICmp)
        and g.value_block(source_value) is g.value_block(llvm_sext)
        and len(g.data_uses(source_value)) == 1
    ):
        comparison = g.operation(source_value)
        if (carry_flags := _carry_flags(ctx, comparison)) is not None:
            flags, carry = carry_flags
            block = isel_parent(ctx, llvm_sext)
            op = (
                x86_instructions.I_SETB_C64r
                if to_bits == 64
                else x86_instructions.I_SETB_C32r
            )
            operation = new_mi_operation(op, block)
            add_reg_op(operation, op.OP_EFLAGS, flags)
            result = add_reg_res(operation, op.RES_dst)
            add_reg_res(operation, op.RES_EFLAGS)
            return result if carry else _not_carry_mask(block, result, to_bits)
    if from_bits == 1 and to_bits in (32, 64):
        # Bit n of x as a mask, or its negation: BT; SBB r, r (and NOT).
        bit, carry = source_value, True
        if (
            g.matches(bit, generic_ops.I_Xor)
            and g.value_block(bit) is g.value_block(llvm_sext)
            and len(g.data_uses(bit)) == 1
            and (g.int_constant(g.input_value(bit, 1)) or 0) & 1
        ):
            bit, carry = g.input_value(bit, 0), False
        if (
            g.value_block(bit) is g.value_block(llvm_sext)
            and len(g.data_uses(bit)) == 1
            and (by_count := _shifted_bit_by_count(bit)) is not None
        ):
            source, count = by_count
            block = isel_parent(ctx, llvm_sext)
            flags = _isel_bit_test(ctx, block, source, count, g.integer_bits(source))
            op = (
                x86_instructions.I_SETB_C64r
                if to_bits == 64
                else x86_instructions.I_SETB_C32r
            )
            operation = new_mi_operation(op, block)
            add_reg_op(operation, op.OP_EFLAGS, flags)
            result = add_reg_res(operation, op.RES_dst)
            add_reg_res(operation, op.RES_EFLAGS)
            return result if carry else _not_carry_mask(block, result, to_bits)

    op_r: MIOperationName | None = None
    op_m: MIOperationName | None = None
    if from_bits == 32:
        if to_bits == 64:
            op_r = I_MOVSX64rr32
            op_m = I_MOVSX64rm32
    elif from_bits == 16:
        if to_bits == 64:
            op_r = I_MOVSX64rr16
            op_m = I_MOVSX64rm16
        elif to_bits == 32:
            op_r = I_MOVSX32rr16
            op_m = I_MOVSX32rm16
    elif from_bits == 8:
        if to_bits == 64:
            op_r = I_MOVSX64rr8
            op_m = I_MOVSX64rm8
        elif to_bits == 32 or to_bits == 16:
            op_r = I_MOVSX32rr8
            op_m = I_MOVSX32rm8
    if op_r is None:
        # GEP indices need not have a native integer width (notably i1).
        # Shift the sign bit to the top of a register, then shift it back
        # arithmetically. Any unspecified high bits are discarded by SHL.
        if not 0 < from_bits < to_bits <= 64:
            raise ValueError(f"No SEXT conversion from i{from_bits} to i{to_bits}")
        bits = 64 if to_bits > 32 else 32
        left = I_SHL64ri if bits == 64 else I_SHL32ri
        right = I_SAR64ri if bits == 64 else I_SAR32ri
        block = isel_parent(ctx, llvm_sext)
        shift = bits - from_bits
        operation = new_mi_operation(left, block, left.properties_type(src2=shift))
        _isel_reg_op(ctx, operation, left.OP_src1, source_value)
        shifted = add_reg_res(operation, left.RES_dst)
        add_reg_res(operation, left.RES_EFLAGS)
        operation = new_mi_operation(right, block, right.properties_type(src2=shift))
        add_reg_op(operation, right.OP_src1, shifted)
        result = add_reg_res(operation, right.RES_dst)
        add_reg_res(operation, right.RES_EFLAGS)
        return result
    assert op_m is not None

    return _isel_ext_impl(ctx, llvm_sext, op_r, op_m)


def _not_carry_mask(block: Block, value: Value, bits: int) -> Value:
    """Invert the zero/all-ones carry mask when CF has opposite polarity."""
    op = I_XOR64ri32 if bits == 64 else I_XOR32ri
    operation = new_mi_operation(op, block, op.properties_type(src2=-1))
    add_reg_op(operation, op.OP_src1, value)
    result = add_reg_res(operation, op.RES_dst)
    add_reg_res(operation, op.RES_EFLAGS)
    return result


def _range_fits(value: Value, bits: int) -> bool:
    """Whether the `range` metadata of the operation defining `value` keeps
    it below `1 << bits`, unsigned. The bounds are normalized signed values
    of its width: a pair that wraps or reaches the sign bit has a negative
    one and fails."""
    owner = value.owner
    pairs = g.range_bounds(owner) if isinstance(owner, Operation) else None
    if not pairs or len(pairs) % 2:
        return False
    return all(
        0 <= lower < upper <= 1 << bits
        for lower, upper in zip(pairs[::2], pairs[1::2], strict=True)
    )


def _zero_after_truncation(
    ctx: X86ISel, source_value: Value, from_bits: int, to_bits: int
) -> bool:
    """Whether `source_value` truncates a value that fits in `from_bits`, as
    the truncation's `nuw` flag or the range metadata of its source says,
    in a register that is zero up to `to_bits`: then its zero extension is
    that register. A `bool` loaded and truncated to `i1` for a `zeroext`
    argument is a `movzbl` alone, as llc's known bits of the load make it."""
    if not g.matches(source_value, generic_ops.I_Trunc):
        return False
    truncation = g.operation(source_value)
    inner = truncation.operands[0].value
    inner_type = g.value_type(inner)
    if not isinstance(inner_type, LLVMIntegerType) or not (
        truncation.props(generic_ops.CastProperties).flags & FLAG_NUW
        or _range_fits(inner, from_bits)
    ):
        return False
    if to_bits <= inner_type.bits or known_extended(inner, ExtensionKind.ZERO, to_bits):
        return True
    if ctx.extensions is None:
        return False
    value = _isel_value_now(ctx, inner)
    width = 64 if to_bits > 32 else 32
    return value is not None and ctx.extensions.is_extended(
        value, inner_type.bits, ExtensionKind.ZERO, width
    )


def _isel_zext(ctx: X86ISel, llvm_zext: Operation) -> Value | Forward:
    if (result := _isel_specialized_value(ctx, llvm_zext)) is not None:
        return result
    source_value = llvm_zext.operands[0].value
    from_type = g.value_type(source_value)
    to_type = g.value_type(llvm_zext.results[0])
    assert isinstance(from_type, LLVMIntegerType)
    assert isinstance(to_type, LLVMIntegerType)
    from_bits = from_type.bits
    to_bits = to_type.bits
    assert from_bits < to_bits
    if (
        _already_extended(
            ctx, source_value, from_bits, to_bits, ExtensionKind.ZERO, llvm_zext
        )
        or _zero_after_truncation(ctx, source_value, from_bits, to_bits)
        or _demanded_low_bits(g.result_value(llvm_zext)) <= from_bits
    ):
        return Forward(source_value)

    op_r: MIOperationName | None = None
    op_m: MIOperationName | None = None
    if from_bits == 32:
        if to_bits == 64:
            op_r = I_MOV32rr
            op_m = I_MOV32rm
    elif from_bits == 16:
        if to_bits == 64 or to_bits == 32:
            op_r = I_MOVZX32rr16
            op_m = I_MOVZX32rm16
    elif from_bits == 8 and to_bits in (64, 32, 16):
        op_r = I_MOVZX32rr8
        op_m = I_MOVZX32rm8
    if op_r is None:
        if not 0 < from_bits < to_bits <= 64:
            raise ValueError(f"No ZEXT conversion from i{from_bits} to i{to_bits}")
        register_bits = 32 if to_bits <= 32 else 64
        return _isel_extended(
            ctx,
            isel_parent(ctx, llvm_zext),
            source_value,
            from_bits,
            register_bits,
            signed=False,
        )
    assert op_m is not None

    return _isel_ext_impl(ctx, llvm_zext, op_r, op_m)


def _isel_address(
    ctx: X86ISel,
    block: Block,
    source_value: Value,
    *,
    open_shared: frozenset[Value] = frozenset(),
) -> Value:
    address = match_address(
        source_value,
        ctx.data_layout,
        fold_root=True,
        protected=ctx.protected_addresses,
        open_shared=open_shared,
        segment=False,
    )
    if address.base is source_value or address.index is source_value:
        raise Exception("Address expression cannot be represented by a supported LEA")

    if (
        ctx.policy.static_relocation
        and address.base is None
        and address.index is None
        and (constant := address.address) is not None
        and constant.relocation is RelocationType.RIPREL
        and isinstance(symbol := constant.symbol_or_stackaddress, str)
        and 0 <= constant.offset < _SMALL_SYMBOL_OFFSET
    ):
        return _isel_static_symbol(block, symbol, constant.offset)
    operation = new_mi_operation(I_LEA64r, block)
    _isel_address_op(ctx, operation, I_LEA64r.OP_src, address)
    result = add_reg_res(operation, I_LEA64r.RES_dst)
    return result


def _isel_ptradd(ctx: X86ISel, operation: Operation) -> Value:
    if (result := _isel_carry_arithmetic(ctx, operation, subtract=False)) is not None:
        return result
    if (result := _isel_tls.select_tls_add(ctx, operation)) is not None:
        return result
    return _isel_address(
        ctx,
        isel_parent(ctx, operation),
        g.result_value(operation),
        open_shared=selected_displacement_base(operation, ctx.latency_folds),
    )


def _alloca_slot(ctx: X86ISel, llvm_alloca: Operation) -> StackObject:
    """The frame slot of a static alloca."""
    slot = ctx.alloca_slots.get(llvm_alloca)
    if slot is not None:
        return slot
    if (
        llvm_alloca.props(AllocaProperties).inalloca
        or llvm_alloca.props(AllocaProperties).swifterror
    ):
        raise ValueError("inalloca and swifterror allocations are not supported")
    address_space = g.pointer_address_space(llvm_alloca.results[0])
    assert address_space is not None
    if address_space != 0:
        raise ValueError("Alloca in a nonzero address space is not supported")
    count = llvm_alloca.operands[0].value
    assert g.int_constant(count) is not None
    count_type = g.value_type(count)
    assert isinstance(count_type, LLVMIntegerType)
    # ConstantInt is signed-normalized; alloca interprets its count as unsigned.
    num_elements = (
        g.operation(count).props(generic_ops.IConstProperties).value
        & (1 << count_type.bits) - 1
    )
    layout = ctx.data_layout
    size = (
        layout.alloc_size(llvm_alloca.props(AllocaProperties).allocated_type)
        * num_elements
    )
    alignment = llvm_alloca.props(AllocaProperties).align or layout.abi_alignment(
        llvm_alloca.props(AllocaProperties).allocated_type
    )
    if alignment > STACK_ALIGNMENT:
        raise ValueError("Alloca alignment above 16 bytes requires stack realignment")
    if size >= 1 << 31:
        raise ValueError("Alloca size exceeds the supported signed 32-bit frame size")
    # Zero-size objects may have an address too. Reserve a byte so frame layout
    # still establishes the required alignment, including in leaf functions.
    value = llvm_alloca.results[0]
    # MIR retains named definitions after capture even without an opaque LLVM
    # instruction. Numbered definitions still use the default stack-slot name.
    name = (
        ctx.source.value_names.get(value)
        if value not in ctx.source.numbered_values
        else None
    )
    slot = StackObject(max(1, size), alignment, name=name)
    slot.lifetime_scoped, slot.does_not_escape = scoped_lifetime(
        ctx.source, value, size, partial(_source_states, ctx)
    )
    ctx.alloca_slots[llvm_alloca] = slot
    return slot


def _source_states(ctx: X86ISel) -> set[Value]:
    if ctx.source_states is None:
        ctx.source_states = reachable_states(ctx.source)
    return ctx.source_states


def _is_static_alloca(ctx: X86ISel, value: Value | None) -> bool:
    return (
        value is not None
        and g.matches(value, generic_ops.I_Alloca)
        and not dynamic_stack.is_dynamic_alloca(g.operation(value), ctx.source)
    )


def _isel_alloca(ctx: X86ISel, llvm_alloca: Operation) -> Value:
    if dynamic_stack.is_dynamic_alloca(llvm_alloca, ctx.source):
        # Selected up front, in program order (_select_function()).
        raise AssertionError("A dynamic alloca is selected before the rest")
    address = _stack_address(_alloca_slot(ctx, llvm_alloca))
    operation = new_mi_operation(I_LEA64r, ctx.entry)
    add_address_op(operation, I_LEA64r.OP_src, address, base=None, index=None, scale=0)
    return add_reg_res(operation, I_LEA64r.RES_dst)


def _isel_got_address(
    ctx: X86ISel, block: Block, llvm_global_value: LLVMGlobalValue
) -> Value:
    """Load the address of a preemptable symbol out of the GOT.

    Whichever module ends up providing the definition writes its address into
    our GOT entry, so this load is what makes every module agree on one address
    for the symbol. The entry is filled before the first instruction runs and
    never changes afterwards, hence no ordering against anything else: the
    load takes the ARBITRARY state, as a constant pool load, so placement
    moves it to its uses and the allocator recreates it rather than keeping
    or spilling it.
    """
    op = I_MOV64rm
    operation = new_mi_operation(op, block)
    add_state_op(operation, op.OP_state, isel_arbitrary_state(ctx))
    address = ConstantAddress(
        offset=0,
        relocation=RelocationType.GOTPCREL,
        symbol_or_stackaddress=SymbolName(llvm_global_value.name),
    )
    add_address_op(
        operation, op.OP_src, address=address, base=None, index=None, scale=0
    )
    _result_state = add_state_res(operation, op.RES_state)
    return add_reg_res(operation, op.RES_dst)


def _isel_static_symbol(block: Block, symbol: SymbolName, offset: int = 0) -> Value:
    """Materialize a positive small-model address with a zero-extending move."""
    immediate = ConstantAddress(offset, RelocationType.ABSOLUTE, symbol)
    operation = new_mi_operation(
        I_MOV32ri, block, I_MOV32ri.properties_type(src=immediate)
    )
    return add_reg_res(operation, I_MOV32ri.RES_dst)


def _isel_global_value(ctx: X86ISel, llvm_global_value: LLVMGlobalValue) -> Value:
    block = ctx.entry
    if not llvm_global_value.dso_local:
        return _isel_got_address(ctx, block, llvm_global_value)
    symbol = SymbolName(llvm_global_value.name)
    if ctx.policy.static_relocation:
        return _isel_static_symbol(block, symbol)
    operation = new_mi_operation(I_LEA64r, block)
    add_address_op(
        operation,
        I_LEA64r.OP_src,
        ConstantAddress(
            offset=0,
            relocation=RelocationType.RIPREL,
            symbol_or_stackaddress=symbol,
        ),
        None,
        None,
        0,
    )
    return add_reg_res(operation, I_LEA64r.RES_dst)


def _isel_inttoptr(ctx: X86ISel, llvm_inttoptr: Operation) -> Value | Forward:
    llvm_op = llvm_inttoptr.operands[0].value
    if isinstance(g.value_type(llvm_op), LLVMVectorType):
        # Vector legalization keeps only casts between qword lanes, which
        # are bitcasts (pointers are qwords).
        return Forward(llvm_op)
    bits = _gpr_bits(llvm_op)
    if bits == 64:
        return Forward(llvm_op)
    # Narrow integer-to-pointer conversions zero-extend. Merely forwarding a
    # truncated value can expose stale high register bits to an address operand.
    if bits == 32:
        register, memory = I_MOV32rr, I_MOV32rm
    elif bits == 16:
        register, memory = I_MOVZX32rr16, I_MOVZX32rm16
    elif bits == 8:
        register, memory = I_MOVZX32rr8, I_MOVZX32rm8
    else:
        raise Exception("Integer-to-pointer conversion width not supported")
    return _isel_ext_impl(ctx, llvm_inttoptr, register, memory)


def _isel_ptrtoint(_ctx: X86ISel, llvm_ptrtoint: Operation) -> Forward:
    llvm_op = llvm_ptrtoint.operands[0].value
    return Forward(llvm_op)


def _isel_trunc(ctx: X86ISel, llvm_trunc: Operation) -> Value | Forward:
    if (result := _isel_specialized_value(ctx, llvm_trunc)) is not None:
        return result
    result = g.result_value(llvm_trunc)
    if (
        g.value_type(result) == LLVMIntegerType(1)
        and (by_count := _shifted_bit_by_count(result))
        and not _bit_read_by_logic(ctx, result)
    ):
        # Bit n of x as a boolean: `bt; setb`, not a shift by CL and a mask
        # (`_zero_or_one()` knows the byte is 0 or 1). A shift alone where
        # AND, OR or XOR read it (`_bit_read_by_logic()`).
        source, count = by_count
        block = isel_parent(ctx, llvm_trunc)
        flags = _isel_bit_test(ctx, block, source, count, g.integer_bits(source))
        if _byte_boolean(result):
            return _setcc_byte(block, flags, CCODE.BELOW)
        return _setcc(ctx, block, flags, CCODE.BELOW)
    llvm_op = llvm_trunc.operands[0].value
    return Forward(llvm_op)


def _divide_by_constant(
    ctx: X86ISel,
    block: Block,
    x: Value,
    bits: int,
    divisor: int,
    *,
    signed: bool,
    remainder: bool,
    largest: int | None = None,
    demanded: int | None = None,
    exact: bool = False,
) -> Value:
    """`x / divisor` or `x % divisor` for a non-zero constant, without a
    division (`isel/magic_division.py`, `doc/x86_isel.md`). `largest`, where
    known, bounds an unsigned `x`: a magic number for dividends up to it may
    fit an immediate, and the product a 64-bit register. `exact` says that
    `divisor` divides `x` (a quotient only).

    `x` is extended to its register: 32 bits for `bits <= 32`, 64 above,
    zero or sign-extended as `signed` says, so that the quotient of the
    register is that of the value. Up to 32 bits a 64-bit `imul` gives the
    high half; at 64 bits `mul`/`imul` do, in `rdx`. BMI2 unsigned products
    use a high-only `mulx` with an unconstrained destination instead.
    """
    width = 32 if bits <= 32 else 64
    wide = width == 64

    def binary(
        op: MIOperationName, a: Value, b: Value | None = None, imm: int | None = None
    ) -> tuple[Value, Value]:
        properties = (
            op.properties_type(src2=imm) if imm is not None else op.properties_type()
        )
        operation = new_mi_operation(op, block, properties)
        add_reg_op(operation, op.OP_src1, a)
        if b is not None:
            add_reg_op(operation, op.OP_src2, b)
        return add_reg_res(operation, op.RES_dst), add_reg_res(operation, op.RES_EFLAGS)

    def shift_right(value: Value, count: int, *, arithmetic: bool, at: int) -> Value:
        if count == 0:
            return value
        op = (
            (I_SAR64ri if at == 64 else I_SAR32ri)
            if arithmetic
            else (I_SHR64ri if at == 64 else I_SHR32ri)
        )
        return binary(op, value, imm=count)[0]

    def add(a: Value, b: Value) -> Value:
        return binary(I_ADD64rr if wide else I_ADD32rr, a, b)[0]

    def sub(a: Value, b: Value) -> Value:
        return binary(I_SUB64rr if wide else I_SUB32rr, a, b)[0]

    def negate(value: Value) -> Value:
        return binary(I_NEG64r if wide else I_NEG32r, value)[0]

    def multiply_constant(value: Value, factor: int) -> Value:
        if not wide:
            return binary(I_IMUL32rri, value, imm=factor & 0xFFFFFFFF)[0]
        signed_factor = factor - (1 << 64) if factor >= 1 << 63 else factor
        if -(1 << 31) <= signed_factor < 1 << 31:
            return binary(I_IMUL64rri32, value, imm=signed_factor)[0]
        return binary(I_IMUL64rr, value, _isel_int_constant(ctx, factor, 64))[0]

    def and_constant(value: Value, mask: int) -> Value:
        mask &= (1 << width) - 1
        if not wide:
            return binary(I_AND32ri, value, imm=mask)[0]
        signed_mask = mask - (1 << 64) if mask >= 1 << 63 else mask
        if -(1 << 31) <= signed_mask < 1 << 31:
            return binary(I_AND64ri32, value, imm=signed_mask)[0]
        return binary(I_AND64rr, value, _isel_int_constant(ctx, mask, 64))[0]

    def high_multiply(value: Value, magic: int, *, signed_multiply: bool) -> Value:
        """The high 64 bits of the 128-bit product."""
        if not signed_multiply and X86Feature.FeatureBMI2 in ctx.policy.features:
            op = x86_instructions.I_MULX64Hrr
            operation = new_mi_operation(op, block)
            add_reg_op(operation, op.OP_RDX, value)
            add_reg_op(operation, op.OP_src, _isel_int_constant(ctx, magic, 64))
            return add_reg_res(operation, op.RES_dst)
        op = I_IMUL64r if signed_multiply else I_MUL64r
        operation = new_mi_operation(op, block)
        add_reg_op(operation, op.OP_RAX, value)
        add_reg_op(operation, op.OP_src1, _isel_int_constant(ctx, magic, 64))
        add_reg_res(operation, op.RES_RAX)
        high = add_reg_res(operation, op.RES_RDX)
        add_reg_res(operation, op.RES_EFLAGS)
        return high

    def extend_to_64(value: Value) -> Value:
        """A 32-bit register made a 64-bit one, for a 64-bit product."""
        kind = ExtensionKind.SIGN if signed else ExtensionKind.ZERO
        if ctx.extensions is not None and ctx.extensions.is_extended(
            value, 32, kind, 64
        ):
            return value
        return _register_move(ctx, block, I_MOVSX64rr32 if signed else I_MOV32rr, value)

    def finish(quotient: Value) -> Value:
        if not remainder:
            return quotient
        # Users that read only the low `demanded` bits see the divisor as
        # that many bits, signed: `x % 255` stored as a byte is `x + q`.
        factor = divisor
        # No bit demanded: whatever the remainder, keep the divisor.
        if demanded is not None and 0 < demanded < width:
            low = signed_low_bits(divisor, demanded)
            if abs(low) < abs(divisor):
                factor = low
        if factor == -1:
            return add(x, quotient)
        if factor == 1:
            return sub(x, quotient)
        return sub(x, multiply_constant(quotient, factor))

    if exact and not remainder:
        # The odd part's inverse undoes its multiplication modulo 2^width;
        # the shift drops the low zero bits that the divisor's factors of
        # two leave, sign-extending for a signed quotient.
        plan = exact_division(divisor, width)
        shifted = shift_right(x, plan.shift, arithmetic=signed, at=width)
        if plan.inverse == 1:
            return shifted
        if plan.inverse == (1 << width) - 1:
            return negate(shifted)
        return multiply_constant(shifted, plan.inverse)

    if signed:
        if divisor == 1:
            return finish(x)
        if divisor == -1:
            return finish(negate(x))
        magnitude = abs(divisor)
        if is_power_of_two(magnitude):
            k = magnitude.bit_length() - 1
            # Add 2^k - 1 to a negative dividend so the shift rounds towards
            # zero. For 2 that is the sign bit; above, a `cmov` of the biased
            # dividend on the sign of a `test`, as LLVM's
            # `buildSDIVPow2WithCMov`: two operations deep, where shifting
            # the sign bits down to k low ones takes three. A bias beyond a
            # LEA's displacement takes the shifts.
            if k == 1:
                bias = shift_right(x, width - 1, arithmetic=False, at=width)
                biased = add(x, bias)
            elif k >= 32:
                sign = shift_right(x, width - 1, arithmetic=True, at=width)
                bias = shift_right(sign, width - k, arithmetic=False, at=width)
                biased = add(x, bias)
            else:
                lea = I_LEA64r if wide else I_LEA64_32r
                operation = new_mi_operation(lea, block)
                add_address_op(
                    operation,
                    lea.OP_src,
                    ConstantAddress(offset=magnitude - 1),
                    x,
                    None,
                    0,
                )
                plus_bias = add_reg_res(operation, lea.RES_dst)
                test_op = I_TEST64rr if wide else I_TEST32rr
                test = new_mi_operation(test_op, block)
                add_reg_op(test, test_op.OP_src1, x)
                add_reg_op(test, test_op.OP_src2, x)
                flags = add_reg_res(test, test_op.RES_EFLAGS)
                biased = _cmov_value(block, width, CCODE.SIGN, flags, x, plus_bias)
            if remainder:
                return sub(x, and_constant(biased, -magnitude))
            quotient = shift_right(biased, k, arithmetic=True, at=width)
            return negate(quotient) if divisor < 0 else quotient
        if bits <= 16:
            # The magic number of the value's own width, as LLVM's BuildSDIV
            # gets after promotion: the product of a sign-extended value of at
            # most 16 bits with it fits a 32-bit `imul`, whose bits from
            # `bits` up are the high half `mulhs` would give.
            plan = signed_division(divisor, bits)
            fix_up = (divisor > 0 and plan.magic < 0) or (
                divisor < 0 and plan.magic > 0
            )
            # The quotient's sign is that of the value before its last
            # arithmetic shift, so the sign bit need not wait for the shift.
            product = binary(I_IMUL32rri, x, imm=plan.magic & 0xFFFFFFFF)[0]
            if fix_up:
                t = shift_right(product, bits, arithmetic=True, at=32)
                t = add(t, x) if divisor > 0 else sub(t, x)
                sign = shift_right(t, 31, arithmetic=False, at=32)
                t = shift_right(t, plan.shift, arithmetic=True, at=32)
            else:
                sign = shift_right(product, 31, arithmetic=False, at=32)
                t = shift_right(product, bits + plan.shift, arithmetic=True, at=32)
            return finish(add(t, sign))
        plan = signed_division(divisor, width)
        fix_up = (divisor > 0 and plan.magic < 0) or (divisor < 0 and plan.magic > 0)
        if wide:
            t = high_multiply(x, plan.magic, signed_multiply=True)
            if fix_up:
                t = add(t, x) if divisor > 0 else sub(t, x)
            sign = shift_right(t, 63, arithmetic=False, at=64)
            t = shift_right(t, plan.shift, arithmetic=True, at=64)
        else:
            product = binary(I_IMUL64rri32, extend_to_64(x), imm=plan.magic)[0]
            if fix_up:
                t = shift_right(product, 32, arithmetic=True, at=64)
                t = add(t, x) if divisor > 0 else sub(t, x)
                sign = shift_right(t, 31, arithmetic=False, at=32)
                t = shift_right(t, plan.shift, arithmetic=True, at=32)
            else:
                # Bit 63 of the 64-bit product is the sign of its high half.
                sign = shift_right(product, 63, arithmetic=False, at=64)
                t = shift_right(product, 32 + plan.shift, arithmetic=True, at=64)
        return finish(add(t, sign))

    if divisor == 1:
        return finish(x)
    if is_power_of_two(divisor):
        k = divisor.bit_length() - 1
        if remainder:
            return and_constant(x, divisor - 1)
        return shift_right(x, k, arithmetic=False, at=width)
    if largest is not None and largest < divisor:
        # Every dividend is below the divisor. No magic number either: for
        # such a bound nothing keeps its shift below the register's width.
        return x if remainder else _isel_int_constant(ctx, 0, width)
    if largest is not None and largest < (1 << width) - 1:
        bounded = bounded_unsigned_division(divisor, largest)
        if bounded.magic < 1 << 31 and largest * bounded.magic < 1 << 64:
            # largest >= divisor: 2^shift <= divisor * magic < 2^64.
            assert bounded.shift < 64, (divisor, largest)
            operand = x if wide else extend_to_64(x)
            product = binary(I_IMUL64rri32, operand, imm=bounded.magic)[0]
            return finish(shift_right(product, bounded.shift, arithmetic=False, at=64))
    plan = unsigned_division(divisor, width, largest)
    if wide:
        operand = shift_right(x, plan.pre_shift, arithmetic=False, at=64)
        if plan.increment:
            # x + 1, saturating at the top: the carry of the add taken back
            # by the sbb. The largest dividend keeps its quotient either way.
            incremented, carry = binary(I_ADD64ri32, x, imm=1)
            operation = new_mi_operation(
                I_SBB64ri32, block, I_SBB64ri32.properties_type(src2=0)
            )
            add_reg_op(operation, I_SBB64ri32.OP_EFLAGS, carry)
            add_reg_op(operation, I_SBB64ri32.OP_src1, incremented)
            operand = add_reg_res(operation, I_SBB64ri32.RES_dst)
            add_reg_res(operation, I_SBB64ri32.RES_EFLAGS)
        high = high_multiply(operand, plan.magic, signed_multiply=False)
        return finish(shift_right(high, plan.shift, arithmetic=False, at=64))
    if (plan.increment or plan.pre_shift) and ctx.policy.high_multiply_division:
        # The magic number of 33 bits that needs neither: at the top of a
        # 64-bit one, the high half of the product is the quotient, as
        # LLVM's. One `mulx` where the increment or shift, `imul` and shift
        # are three operations deep.
        wide_plan = bounded_unsigned_division(
            divisor, (1 << width) - 1 if largest is None else largest
        )
        assert wide_plan.shift <= 64 and wide_plan.magic < 1 << wide_plan.shift
        return finish(
            high_multiply(
                extend_to_64(x),
                wide_plan.magic << (64 - wide_plan.shift),
                signed_multiply=False,
            )
        )
    # A 32-bit shift zero-extends its result as any 32-bit write does.
    if plan.pre_shift:
        operand = shift_right(x, plan.pre_shift, arithmetic=False, at=32)
    else:
        operand = extend_to_64(x)
    if plan.increment:
        # No overflow: a 32-bit dividend plus one still fits 64 bits.
        increment = new_mi_operation(I_LEA64r, block)
        add_address_op(
            increment, I_LEA64r.OP_src, ConstantAddress(offset=1), operand, None, 0
        )
        operand = add_reg_res(increment, I_LEA64r.RES_dst)
    if plan.magic < 1 << 31:
        product = binary(I_IMUL64rri32, operand, imm=plan.magic)[0]
    else:
        product = binary(I_IMUL64rr, operand, _isel_int_constant(ctx, plan.magic, 64))[
            0
        ]
    return finish(shift_right(product, 32 + plan.shift, arithmetic=False, at=64))


def _likely_wide(value: Value, visited: set[Value]) -> bool:
    """Whether `value` looks like a hash, which seldom fits 32 bits: an XOR,
    a multiplication by a constant wider than 32 bits, or a block argument
    fed only by such values. A guarded divide would almost always take its
    wide path and only add the test; LLVM's BypassSlowDivision does not
    guard these (isHashLikeValue()), and it gives up after 16 arguments."""
    owner = value.owner
    if isinstance(owner, Block):
        # Without incoming edges, a parameter or what the unwinder passes.
        if not owner.ins or is_landing_pad(owner):
            return False
        if value in visited:
            return True
        if len(visited) >= 16:
            return False
        visited.add(value)
        return all(
            g.matches(incoming, generic_ops.I_UndefValue)
            or g.matches(incoming, generic_ops.I_PoisonValue)
            or _likely_wide(incoming, visited)
            for incoming in (edge.operands[value.number].value for edge in owner.ins)
        )
    if g.matches(value, generic_ops.I_Xor):
        return True
    if g.matches(value, generic_ops.I_Mul):
        assert isinstance(owner, Operation)
        for operand in owner.operands:
            constant = g.int_constant(operand.value)
            if constant is not None:
                return (constant if constant >= 0 else ~constant).bit_length() >= 32
    return False


def _isel_divrem(
    ctx: X86ISel,
    instruction: Operation,
) -> tuple[Value | Forward, Value]:
    pair = ctx.divrem_pairs.get(instruction)
    if pair is not None and instruction is pair.second:
        _isel_divrem(ctx, pair.first)
        state = ctx.state_map[instruction]
        value = ctx.value_map[instruction.results[0]]
        assert isinstance(state, (Value, Forward)) and isinstance(value, Value)
        return state, value
    typ = g.value_type(instruction.results[0])
    if isinstance(typ, LLVMVectorType):
        value = _isel_vectors.select_constant_divrem(ctx, instruction)
        state = _isel_builtin_state(ctx, instruction)
        isel_map_value(ctx, instruction, value)
        return state, value
    if not isinstance(typ, LLVMIntegerType) or not 1 <= typ.bits <= 64:
        raise ValueError("Integer division/remainder supports scalar widths 1 to 64")
    bits = typ.bits
    signed = instruction.name in (generic_ops.I_SDiv, generic_ops.I_SRem)
    block = isel_parent(ctx, instruction)

    def extend_operand(value: Value) -> Value:
        # Narrow values may have arbitrary high bits (notably after trunc).
        # Normalize to the actual LLVM width before using a native divide.
        if bits in (32, 64):
            return value
        if (
            bits in (8, 16)
            and (
                match := _match_load_address_operand(
                    ctx, value, hoist_consumer=instruction, hoist_inputs=(value,)
                )
            )
            is not None
        ):
            # The extension loads: `movsbl (mem)` rather than `movzbl` and
            # `movsbl` of the register. It is an instruction of its own that
            # reads nothing else, so it loads where the load stands. Moving
            # the load to the division would put it behind the divisor's
            # load, which the division may have taken in: a cycle.
            llvm_load, address = match
            if signed:
                op = I_MOVSX32rm8 if bits == 8 else I_MOVSX32rm16
            else:
                op = I_MOVZX32rm8 if bits == 8 else I_MOVZX32rm16
            operation = new_mi_operation(op, block)
            _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
            _isel_address_op(ctx, operation, op.OP_src, address)
            isel_map_state(ctx, llvm_load, add_state_res(operation, op.RES_state))
            return add_reg_res(operation, op.RES_dst)
        if signed:
            if bits in (8, 16):
                op = I_MOVSX32rr8 if bits == 8 else I_MOVSX32rr16
                return _register_move(ctx, block, op, value)
            # Discard unused bits, then replicate the narrow sign bit.
            shift = (32 if bits < 32 else 64) - bits
            left = I_SHL32ri if bits < 32 else I_SHL64ri
            right = I_SAR32ri if bits < 32 else I_SAR64ri
            operation = new_mi_operation(left, block, left.properties_type(src2=shift))
            _isel_reg_op(ctx, operation, left.OP_src1, value)
            shifted = add_reg_res(operation, left.RES_dst)
            add_reg_res(operation, left.RES_EFLAGS)
            operation = new_mi_operation(
                right, block, right.properties_type(src2=shift)
            )
            add_reg_op(operation, right.OP_src1, shifted)
            result = add_reg_res(operation, right.RES_dst)
            add_reg_res(operation, right.RES_EFLAGS)
            return result
        if bits in (8, 16):
            op = I_MOVZX32rr8 if bits == 8 else I_MOVZX32rr16
            return _register_move(ctx, block, op, value)
        mask = (1 << bits) - 1
        if bits < 32:
            op = I_AND32ri
            operation = new_mi_operation(op, block, op.properties_type(src2=mask))
            _isel_reg_op(ctx, operation, op.OP_src1, value)
        else:
            op = I_AND64rr
            operation = new_mi_operation(op, block)
            _isel_reg_op(ctx, operation, op.OP_src1, value)
            add_reg_op(operation, op.OP_src2, _isel_int_constant(ctx, mask, 64))
        result = add_reg_res(operation, op.RES_dst)
        add_reg_res(operation, op.RES_EFLAGS)
        return result

    constant = _match_immediate_simple(instruction.operands[1].value)
    if constant is not None and constant & ((1 << bits) - 1):
        mask = (1 << bits) - 1
        divisor = constant & mask
        if signed and divisor >> (bits - 1):
            divisor -= 1 << bits
        dividend = extend_operand(instruction.operands[0].value)
        if not g.is_selected(dividend, ctx.function):
            selected = _isel_value_now(ctx, dividend)
            if selected is None:
                raise Exception(f"Cannot select the dividend of {instruction}")
            dividend = selected
        assert isinstance(dividend, Value)
        value = _divide_by_constant(
            ctx,
            block,
            dividend,
            bits,
            divisor,
            signed=signed,
            remainder=instruction.name in (generic_ops.I_SRem, generic_ops.I_URem),
            demanded=_demanded_low_bits(g.result_value(instruction)),
            largest=None
            if signed
            else min(unsigned_upper_bound(instruction.operands[0].value), mask),
            exact=bool(
                instruction.props(generic_ops.BinOpProperties).flags & FLAG_EXACT
            ),
        )
        # Nothing traps any more: the division leaves the state as it was.
        constant_state = _isel_builtin_state(ctx, instruction)
        isel_map_value(ctx, instruction, value)
        return constant_state, value

    lhs, rhs = g.data_inputs(instruction)
    narrow = not signed and bits in (8, 16)
    guarded: MIOperationName | None = None
    dividend_fits = dominated_upper_bound(lhs, instruction.block) < 1 << 32
    if (
        bits == 64
        and not signed
        and dominated_upper_bound(rhs, instruction.block) < 1 << 32
    ):
        if dividend_fits:
            bits = 32
        else:
            guarded = I_DIV64r_FAST32
    elif (
        bits == 64
        and ctx.policy.guard_wide_divisions
        and not _likely_wide(lhs, set())
        and not _likely_wide(rhs, set())
    ):
        if signed:
            guarded = I_IDIV64r_GUARDED
        elif dividend_fits:
            guarded = I_DIV64r_SHORT_DIVIDEND
        else:
            guarded = I_DIV64r_GUARDED
    # Fold only an exact-width divisor load. Promoting an odd or signed
    # narrow divisor to the wider form would otherwise over-read its storage.
    # A guarded divide tests its divisor in a register.
    match = (
        _match_load_address_operand(ctx, rhs)
        if bits == typ.bits and (narrow or bits in (32, 64)) and guarded is None
        else None
    )
    state_input = _state_input(ctx, instruction)
    if match is not None:
        load, _address = match
        contracted = contract_load_state(load, instruction)
        if contracted is None:
            match = None
        else:
            state_input = contracted
    if not narrow or bits == 8:
        lhs = extend_operand(lhs)
    if match is None and not narrow:
        rhs = extend_operand(rhs)
    if signed and guarded is None:
        extend = I_CDQ if bits <= 32 else I_CQO
        operation = new_mi_operation(extend, block)
        operand = extend.OP_EAX if bits <= 32 else extend.OP_RAX
        if g.is_selected(lhs, ctx.function):
            add_reg_op(operation, operand, lhs)
        else:
            _isel_reg_op(ctx, operation, operand, lhs)
        lhs = add_reg_res(operation, extend.RES_EAX if bits <= 32 else extend.RES_RAX)
        high_value = add_reg_res(
            operation, extend.RES_EDX if bits <= 32 else extend.RES_RDX
        )
        op = I_IDIV32r if bits <= 32 else I_IDIV64r
    elif narrow:
        op = x86_instructions.I_DIV8r if bits == 8 else x86_instructions.I_DIV16r
        high_value = _isel_int_constant(ctx, 0, 32) if bits == 16 else None
    else:
        # MOV32 zeroes the whole register, including RDX's upper half for DIV64.
        high_value = (
            _isel_int_constant(ctx, 0, 32)
            if guarded is None or guarded is I_DIV64r_SHORT_DIVIDEND
            else None
        )
        op = I_DIV32r if bits <= 32 else guarded or I_DIV64r
    if match is not None:
        if narrow:
            op = x86_instructions.I_DIV8m if bits == 8 else x86_instructions.I_DIV16m
        elif bits == 32:
            op = x86_instructions.I_IDIV32m if signed else x86_instructions.I_DIV32m
        else:
            op = x86_instructions.I_IDIV64m if signed else x86_instructions.I_DIV64m
    if narrow:
        high = None if bits == 8 else op.OP_DX
    else:
        low = op.OP_EAX if bits <= 32 else op.OP_RAX
        high = (
            op.OP_EDX if bits <= 32 else op.OP_RDX if high_value is not None else None
        )
        quotient = op.RES_EAX if bits <= 32 else op.RES_RAX
        remainder = op.RES_EDX if bits <= 32 else op.RES_RDX
    operation = new_mi_operation(op, block)
    _isel_state_op(ctx, operation, op.OP_state, state_input)
    if narrow:
        fixed_low = FixedRegisterOperand(R_RAX, subregister_index=X86SubReg.sub_16bit)
        if g.is_selected(lhs, ctx.function):
            add_mi_operand(operation, fixed_low, lhs)
        else:
            _isel_reg_op_direct(ctx, operation, fixed_low, lhs)
    elif g.is_selected(lhs, ctx.function):
        add_reg_op(operation, low, lhs)
    else:
        _isel_reg_op(ctx, operation, low, lhs)
    if high is not None:
        assert high_value is not None
        if narrow:
            add_mi_operand(
                operation,
                FixedRegisterOperand(R_RDX, subregister_index=X86SubReg.sub_16bit),
                high_value,
            )
        else:
            add_reg_op(operation, high, high_value)
    if match is not None:
        load, address = match
        _isel_address_op(ctx, operation, op.OP_src1, address)
    elif g.is_selected(rhs, ctx.function):
        add_reg_op(operation, op.OP_src1, rhs)
    else:
        _isel_reg_op(ctx, operation, op.OP_src1, rhs)
    state = add_state_res(operation, op.RES_state)
    if match is not None:
        isel_map_state(ctx, match[0], state)
    if narrow:
        quotient_value = add_reg_res_direct(
            operation, FixedRegisterResult(R_RAX, subregister_index=X86SubReg.sub_16bit)
        )
        remainder_value = (
            quotient_value
            if bits == 8
            else add_reg_res_direct(
                operation,
                FixedRegisterResult(R_RDX, subregister_index=X86SubReg.sub_16bit),
            )
        )
    else:
        quotient_value = add_reg_res(operation, quotient)
        remainder_value = add_reg_res(operation, remainder)
    # DIV/IDIV leave flags undefined: model the clobber so a live comparison is
    # never scheduled across it.
    add_reg_res(operation, op.RES_EFLAGS)
    if narrow:
        quotient_value = _register_move(
            ctx, block, I_MOVZX32rr8 if bits == 8 else I_MOVZX32rr16, quotient_value
        )
        if bits == 8:
            extend_byte = x86_instructions.I_MOVZX32rr8_NOREX
            move = new_mi_operation(extend_byte, block)
            add_high_byte_op(move, extend_byte.OP_src, remainder_value)
            remainder_value = add_reg_res(move, extend_byte.RES_dst)
        else:
            remainder_value = _register_move(ctx, block, I_MOVZX32rr16, remainder_value)
    result = (
        remainder_value
        if instruction.name in (generic_ops.I_SRem, generic_ops.I_URem)
        else quotient_value
    )
    isel_map_state(ctx, instruction, state)
    isel_map_value(ctx, instruction, result)
    if pair is not None:
        assert instruction is pair.first
        other = pair.second
        other_result = (
            remainder_value
            if other.name in (generic_ops.I_SRem, generic_ops.I_URem)
            else quotient_value
        )
        if _state_input(ctx, other) is _state_input(ctx, instruction):
            isel_map_state(ctx, other, state)
        else:
            _isel_builtin_state(ctx, other)
        isel_map_value(ctx, other, other_result)
    return state, result


def _isel_parameter(ctx: X86ISel, llvm_phi: Value) -> Value:
    source_block = g.value_block(llvm_phi)
    assert source_block is not INVALID_BLOCK
    _add_block_arguments(ctx, source_block)
    value = ctx.value_map.get(g.result_value(llvm_phi))
    assert isinstance(value, Value)
    return value


def _loop_contains(loop: Loop[Block], other: Loop[Block] | None) -> bool:
    while other is not None:
        if other is loop:
            return True
        other = other.parent
    return False


def _loop_carried_address_index(
    index: Value, block: Block, loop: Loop[Block], loops: LoopInfo[Block]
) -> bool:
    """Find a genuinely updated loop argument in a small local index tree."""
    pending = [index]
    seen: set[Value] = set()
    while pending and len(seen) < 16:
        value = pending.pop()
        if value in seen:
            continue
        seen.add(value)
        owner = value.owner
        if owner is block:
            if any(
                _loop_contains(loop, loops.node2loop.get(edge.source))
                and edge.operands[value.number].value is not value
                for edge in block.ins
            ):
                return True
            continue
        if (
            not isinstance(owner, Operation)
            or owner.block is not block
            or owner.name
            not in (
                generic_ops.I_Add,
                generic_ops.I_Sub,
                generic_ops.I_Mul,
                generic_ops.I_And,
                generic_ops.I_Or,
                generic_ops.I_Xor,
                generic_ops.I_Shl,
                generic_ops.I_ZExt,
                generic_ops.I_SExt,
                generic_ops.I_Trunc,
            )
        ):
            continue
        pending.extend(g.data_inputs(owner))
    return False


def _fold_loop_exit_address(ctx: X86ISel, load: Operation, pointer: Value) -> bool:
    """Fold an indexed probe whose computed pointer only escapes at loop exits.

    The base already stays live across iterations. Opening the local load's
    root lets placement delay the otherwise materialized sum until an exit,
    without carrying an additional pointer through the backedge. Retain
    constant pointer updates, local register users and loop-carried sums.
    """
    if not g.matches(pointer, I_PtrAdd):
        return False
    addition = g.operation(pointer)
    block = load.block
    if addition.block is not block:
        return False
    base, offset = g.data_inputs(addition)
    if g.value_block(base) is block or g.int_constant(offset) is not None:
        return False
    loops = _source_loops(ctx)
    loop = loops.node2loop.get(block)
    if loop is None or loop.depth == 0:
        return False
    if _loop_contains(loop, loops.node2loop.get(g.value_block(base))):
        return False
    if not _loop_carried_address_index(offset, block, loop, loops):
        return False
    exits = False
    for use in pointer.uses:
        if isinstance(use, OpOperand):
            if (
                use.owner.name is not generic_ops.I_Load
                or use.number != 0
                or use.owner.block is not block
            ):
                return False
        elif isinstance(use, BlockEdgeOperand):
            if _loop_contains(loop, loops.node2loop.get(use.owner.dest)):
                return False
            exits = True
        else:
            return False
    return exits


def _isel_load(ctx: X86ISel, llvm_load: Operation) -> tuple[Value, Value]:
    """Select a load of its own for `llvm_load`: its state and its value.

    An instruction may have folded the load before. Its only reader was a
    comparison, say, whose flags a branch takes, and another reader of the
    comparison, in another block or as the mask of an FP select, reads the
    operands again. Both instructions then read the memory, and what comes
    after the load comes after both, also where it is selected already. A
    load without a place among the effects needs none of that; it folds
    across blocks."""
    folded = ctx.state_map.get(llvm_load)
    state, value = _select_load(ctx, llvm_load)
    if isinstance(folded, Value) and not _is_independent_load(ctx, llvm_load):
        owner = folded.owner
        assert isinstance(owner, Operation) and not owner.has_trait(MAY_STORE)
        ctx.folded_again.append(owner)
        readers = list(folded.uses)
        both = join_states(isel_parent(ctx, llvm_load), (folded, state))
        for reader in readers:
            reader.set(both)
        isel_map_state(ctx, llvm_load, both)
        state = both
    return state, value


def _drop_unread_folds(ctx: X86ISel) -> None:
    """Take the instructions of `ctx.folded_again` whose result nothing
    needs out of the state order, so that they go as dead code: a selection
    may try a comparison with the load folded and take another form in the
    end. The join of the states would keep them."""
    for operation in ctx.folded_again:
        if _result_unread(operation):
            replace_uses_with(state_result(operation), input_state(operation))


def _result_unread(operation: Operation) -> bool:
    """Whether the data results of `operation` reach no effect and no other
    block, directly or through operations without effects."""
    pending = [operation]
    seen = {operation}
    while pending:
        for result in pending.pop().results:
            if result.type is type_state:
                continue
            for use in result.uses:
                if not isinstance(use, OpOperand):
                    return False
                reader = use.owner
                # A call reads two states, of memory and of its frame setup.
                if reader.has_trait(TERMINATOR) or any(
                    isinstance(operand.value.type, StateType)
                    for operand in reader.operands
                ):
                    return False
                if reader not in seen:
                    seen.add(reader)
                    pending.append(reader)
    return True


def _select_load(ctx: X86ISel, llvm_load: Operation) -> tuple[Value, Value]:
    llvm_ptr = llvm_load.operands[0].value
    source_type = g.value_type(llvm_load.results[0])
    access = llvm_load.props(generic_ops.LoadProperties)
    address = match_address(
        llvm_ptr,
        ctx.data_layout,
        fold_root=_fold_loop_exit_address(ctx, llvm_load, llvm_ptr),
        protected=ctx.protected_addresses,
        open_shared=ctx.latency_folds.get(llvm_load, frozenset()),
    )

    if source_type is typ_x86_fp80:
        if llvm_load.props(MemoryAccessProperties).ordering is not None:
            raise ValueError("Atomic fp80 loads are not implemented")
        op = _isel_fp80.opcodes.LOAD80
        operation = new_mi_operation(op, isel_parent(ctx, llvm_load))
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_load))
        _isel_address_op(ctx, operation, op.OP_src, address)
        _isel_fp80._scratch_addresses(ctx, operation, op)
        state = add_state_res(operation, op.RES_state)
        value = add_reg_res(operation, op.RES_dst)
        isel_map_state(ctx, llvm_load, state)
        isel_map_value(ctx, llvm_load, value)
        return state, value

    if isinstance(source_type, LLVMVectorType):
        if (
            llvm_load.props(MemoryAccessProperties).ordering is not None
            or llvm_load.props(generic_ops.LoadProperties).elementwise
        ):
            raise ValueError("Atomic vector loads are not implemented")
        bits = vector_bits(source_type)
    elif source_type in (typ_float, typ_double):
        if llvm_load.props(MemoryAccessProperties).ordering is not None:
            raise ValueError("Atomic floating-point loads are not implemented")
        bits = _float_bits(source_type)
    elif isinstance(source_type, LLVMIntegerType):
        bits = llvm_load.props(MemoryAccessProperties).memory_bits or source_type.bits
    elif isinstance(llvm_load.results[0].type, LegalizedScalarType):
        bits = llvm_load.results[0].type.carrier_bits
    else:
        raise Exception("TODO: load non-integer type")

    if source_type in (typ_float, typ_double) or (
        isinstance(source_type, LLVMIntegerType)
        and access.extension is None
        and bits == source_type.bits
    ):
        splat = _isel_vectors.select_splat_load(ctx, llvm_load, address)
        if splat is not None:
            return splat

    if access.extension is not None:
        assert (
            isinstance(source_type, LLVMIntegerType) and access.memory_bits is not None
        )
        key = (access.extension, access.memory_bits, source_type.bits)
        extending = EXTENDING_LOAD_FORMS.get(key)
        if extending is None:
            raise ValueError(f"Unsupported x86 extending load {key}")
        op = extending
    elif isinstance(source_type, LLVMVectorType):
        op = {
            32: I_MOVSSrm,
            64: I_MOVSDrm,
            128: x86_instructions.I_MOVUPSrm,
            256: x86_instructions.I_VMOVUPSYrm,
            512: x86_instructions.I_VMOVUPSZrm,
        }[bits]
    elif source_type is typ_float:
        op = I_MOVSSrm
    elif source_type is typ_double:
        op = I_MOVSDrm
    elif bits == 64:
        op = I_MOV64rm
    elif bits == 32:
        op = I_MOV32rm
    elif bits == 16:
        # A narrow value only means something in its low bits, so the load is
        # free to zero the rest. Writing the whole register instead of ax or al
        # keeps it from depending on what the register held before. Where its
        # users sign-extend it, it sign-extends instead, and they need not.
        op = I_MOVSX32rm16 if _sign_extended_by_users(llvm_load) else I_MOVZX32rm16
    elif bits == 8:
        op = I_MOVSX32rm8 if _sign_extended_by_users(llvm_load) else I_MOVZX32rm8
    elif bits == 1:
        op = I_MOVZX32rm8
    else:
        raise Exception("TODO: Load other bit sizes")

    block = isel_parent(ctx, llvm_load)
    state_input = _state_input(ctx, llvm_load)
    operation = new_mi_operation(op, block)
    _isel_state_op(ctx, operation, op.OP_state, state_input)
    _isel_address_op(ctx, operation, op.OP_src, address)
    result_state = add_state_res(operation, op.RES_state)
    isel_map_state(ctx, llvm_load, result_state)
    result_value = add_reg_res(operation, op.RES_dst)
    isel_map_value(ctx, llvm_load, result_value)
    return (result_state, result_value)


def _sign_extended_by_users(llvm_load: Operation) -> bool:
    """Whether more users of a narrow load sign-extend it than zero-extend
    it, as LLVM's DAGCombiner makes the load extending for all its users
    (ExtendUsesToFormExtLoad): a comparison that legalization extends in a
    loop then reads the register as it is, every iteration. The other users
    read the low bits, which either extension leaves alone. Promoted narrow
    right shifts need the same extensions implicitly; their count operands
    do not demand an extension of the loaded value.
    """
    signed = 0
    for use in llvm_load.results[0].uses:
        if not isinstance(use, OpOperand):
            continue
        if use.owner.name is generic_ops.I_SExt or (
            use.owner.name is generic_ops.I_AShr and use.number == 0
        ):
            signed += 1
        elif use.owner.name is generic_ops.I_ZExt or (
            use.owner.name is generic_ops.I_LShr and use.number == 0
        ):
            signed -= 1
    return signed > 0


def _isel_load_state(ctx: X86ISel, llvm_load: Operation) -> Value:
    state, _value = _isel_load(ctx, llvm_load)
    return state


def _isel_load_value(ctx: X86ISel, llvm_load: Operation) -> Value:
    _state, value = _isel_load(ctx, llvm_load)
    return value


def _isel_gather_state(ctx: X86ISel, gather: Operation) -> Value:
    state, _value = _isel_gather.select_gather(ctx, gather)
    return state


def _isel_gather_value(ctx: X86ISel, gather: Operation) -> Value:
    _state, value = _isel_gather.select_gather(ctx, gather)
    return value


# The instructions that can update memory in place, by LLVM operation, and
# whether their flags are those of `test` (logic) or only ZF and SF describe
# the result (arithmetic); `sub` only with the loaded value on the left.
_READ_MODIFY_WRITE: dict[OperationName, tuple[MIOperationName, bool]] = {
    generic_ops.I_Add: (x86_instructions.I_ADD32rr, False),
    generic_ops.I_Sub: (x86_instructions.I_SUB32rr, False),
    generic_ops.I_And: (x86_instructions.I_AND32rr, True),
    generic_ops.I_Or: (x86_instructions.I_OR32rr, True),
    generic_ops.I_Xor: (x86_instructions.I_XOR32rr, True),
}


@dataclass(slots=True, frozen=True)
class _ReadModifyWrite:
    """`store (op (load p), other), p`, which one instruction can do."""

    store: Operation
    load: Operation
    value: Value
    family: MIOperationName
    other: Value
    optional_input_state: Value = field(repr=False)


def _zero_comparison(llvm_icmp: Operation, value: Value) -> CCODE | None:
    """The condition `llvm_icmp` tests on the flags of `value` against zero,
    as `_isel_icmp_flags()` turns it; None where it compares something else."""
    lhs, rhs = g.data_inputs(llvm_icmp)
    ccode = LLVM_PREDICATE_TO_CCODE[llvm_icmp.props(CompareProperties).pred]
    if rhs is value and lhs is not value:
        lhs, rhs = rhs, lhs
        ccode = CCODE_INVERTED[ccode]
    if lhs is not value:
        return None
    bits = _gpr_bits(value)
    if ccode is CCODE.GREATER and _is_all_ones(rhs, bits):
        return CCODE.NOT_SIGN
    if not _is_zero(rhs):
        return None
    if ccode is CCODE.LESS:
        return CCODE.SIGN
    if ccode is CCODE.GREATER_EQUAL:
        return CCODE.NOT_SIGN
    return ccode


def _same_address(ctx: X86ISel, first: Value, second: Value) -> bool:
    """Whether two pointers are the same address: the same value, or equal
    expressions, such as two copies of a constant `getelementptr`, which are
    not uniqued."""
    if first is second:
        return True
    layout = ctx.data_layout
    a = match_address(first, layout, fold_root=True)
    b = match_address(second, layout, fold_root=True)
    return (
        a.address == b.address
        and a.segment is b.segment
        and a.scale == b.scale
        and _same_address_term(a.base, b.base)
        and _same_address_term(a.index, b.index)
    )


def _same_address_term(first: Value | None, second: Value | None) -> bool:
    return first is second or (
        first is not None
        and second is not None
        and isinstance(g.payload(first), LLVMGlobalValue)
        and g.payload(first) is g.payload(second)
    )


def _match_read_modify_write(
    ctx: X86ISel, llvm_store: Operation
) -> _ReadModifyWrite | None:
    """Whether `llvm_store` stores an operation on a load from its own pointer
    that one instruction on memory can do: `add $1, (p)`. The store has to be
    its next ordered instruction, and neither may be atomic or volatile.
    State contraction retains any sibling loads in the store's input join. The
    loaded value has no other use except carry comparisons of an ADD; the
    computed one none but comparisons with zero or those carry comparisons
    in the store's block, which take the instruction's flags
    (`memory_flags`) where those say what they test. Memory operations use
    the logical width, so their ZF/SF are exact even for bytes and words;
    widened register arithmetic needs the separate `_reuse_flags()` checks."""
    value = llvm_store.operands[0].value
    llvm_ptr = llvm_store.operands[1].value
    operation = g.defining_op(value)
    if operation is None:
        return None
    kind = _READ_MODIFY_WRITE.get(operation.name)
    source_type = g.value_type(value)
    if (
        kind is None
        or (not isinstance(source_type, LLVMIntegerType))
        or (source_type.bits not in (8, 16, 32, 64))
        or (llvm_store.props(MemoryAccessProperties).ordering is not None)
        or llvm_store.props(MemoryAccessProperties).volatile
        or (value in ctx.value_map)
    ):
        return None
    family, logic = kind
    for use in value.uses:
        if not isinstance(use, OpOperand):
            return None
        user = use.owner
        if user is llvm_store and use.number == 0:
            continue
        if (
            not REUSE_FLAGS
            or user.name is not generic_ops.I_ICmp
            or (g.value_block(user) is not g.value_block(llvm_store))
        ):
            return None
        if (
            family is x86_instructions.I_ADD32rr
            and source_type.bits in (32, 64)
            and _carry_sum(user) is value
        ):
            continue
        ccode = _zero_comparison(user, value)
        if ccode is None or (not logic and ccode not in ZERO_SIGN_CONDITIONS):
            return None
    load = _rmw_read_before(ctx, llvm_store, llvm_ptr)
    # A load further back may read at the store's input instead, when the
    # effects in between do not write its bytes: it is moved there below.
    sink = load is None
    if sink:
        load = _rmw_sunk_load(ctx, operation, llvm_store, llvm_ptr)
    if load is None or (load in ctx.state_map and llvm_store not in ctx.state_map):
        return None
    lhs, rhs = g.data_inputs(operation)
    load_result = g.result_value(load)
    if rhs is load_result and family is not x86_instructions.I_SUB32rr:
        lhs, rhs = rhs, lhs
    if lhs is not load_result or rhs is load_result:
        return None
    for use in g.data_uses(load):
        if not isinstance(use, OpOperand):
            return None
        user = use.owner
        if user is operation:
            continue
        if (
            family is not x86_instructions.I_ADD32rr
            or source_type.bits not in (32, 64)
            or user.name is not generic_ops.I_ICmp
            or user.block is not llvm_store.block
            or _carry_sum(user) is not value
        ):
            return None
    if sink and not sink_load_state(
        load,
        input_state(llvm_store),
        ctx.data_layout,
        ctx.policy.disambiguation,
        ctx.state_map,
    ):
        return None
    incoming = contract_load_state(load, llvm_store)
    if incoming is None:
        return None
    return _ReadModifyWrite(llvm_store, load, value, family, rhs, incoming)


def _rmw_load(ctx: X86ISel, load: Operation, llvm_ptr: Value) -> bool:
    """Whether `load` is an ordinary read of the store's address that the
    instruction on memory can take over."""
    return (
        load.name is generic_ops.I_Load
        and load.props(generic_ops.LoadProperties).extension is None
        and _same_address(ctx, load.operands[0].value, llvm_ptr)
        and load.props(MemoryAccessProperties).ordering is None
        and not load.props(MemoryAccessProperties).volatile
        and g.result_value(load) not in ctx.value_map
    )


def _rmw_read_before(
    ctx: X86ISel, llvm_store: Operation, llvm_ptr: Value
) -> Operation | None:
    """The load of the store's address that the store comes right after: one
    of the reads whose states the store's input joins."""
    pending = [input_state(llvm_store)]
    while pending:
        owner = pending.pop().owner
        if not isinstance(owner, Operation) or owner.block is not llvm_store.block:
            continue
        if owner.name is STATE_JOIN:
            pending.extend(operand.value for operand in owner.operands)
        elif _rmw_load(ctx, owner, llvm_ptr):
            return owner
    return None


def _rmw_sunk_load(
    ctx: X86ISel, operation: Operation, llvm_store: Operation, llvm_ptr: Value
) -> Operation | None:
    """A load of the store's address among the operation's inputs that the
    store does not come right after, in the store's block and not yet
    selected: a candidate to read at the store's input instead."""
    for value in g.data_inputs(operation):
        load = g.defining_op(value)
        if (
            load is not None
            and load.block is llvm_store.block
            and load not in ctx.state_map
            and _rmw_load(ctx, load, llvm_ptr)
        ):
            return load
    return None


def _isel_read_modify_write(ctx: X86ISel, match: _ReadModifyWrite) -> Value:
    """The instruction on memory; its state, which stands for the states of
    load and store. Whichever of the store and a comparison of the value is
    selected first makes it."""
    known = ctx.state_map.get(match.store)
    if known is not None:
        assert isinstance(known, Value)
        return known
    load, llvm_store = match.load, match.store
    llvm_ptr = llvm_store.operands[1].value
    source_type = g.value_type(match.value)
    assert isinstance(source_type, LLVMIntegerType)
    bits = source_type.bits
    imm = (
        _match_arithmetic_immediate(match.other)
        if bits >= 32
        else _match_immediate(match.other, bits)
    )
    register_form, immediate_form = x86_instructions.MEMORY_RMW_FORMS[
        match.family, bits
    ]
    if imm is not None:
        op = immediate_form
        properties = op.properties_type(src2=imm)
    else:
        op = register_form
        properties = op.properties_type()
    block = isel_parent(ctx, llvm_store)
    operation = new_mi_operation(op, block, properties)
    _isel_state_op(ctx, operation, op.OP_state, match.optional_input_state)
    if imm is None:
        _isel_reg_op(ctx, operation, op.OP_src2, match.other)
    # An address the load and store alone use is computed for this one
    # instruction: open it, as for a single use.
    alone = all(
        isinstance(use, OpOperand) and use.owner in (load, llvm_store)
        for use in llvm_ptr.uses
    )
    address = match_address(
        llvm_ptr, ctx.data_layout, fold_root=alone, protected=ctx.protected_addresses
    )
    _isel_address_op(ctx, operation, op.OP_src1, address)
    state = add_state_res(operation, op.RES_state)
    ctx.memory_flags[match.value] = add_reg_res(operation, op.RES_EFLAGS)
    isel_map_state(ctx, load, state)
    isel_map_state(ctx, llvm_store, state)
    return state


def _read_modify_write_flags(ctx: X86ISel, value: Value) -> Value | None:
    """The flags of the instruction on memory that computes `value`, making
    it if a store of `value` allows; None if none does."""
    flags = ctx.memory_flags.get(value)
    if flags is not None:
        return flags
    for use in value.uses:
        if not isinstance(use, OpOperand):
            continue
        user = use.owner
        if user.name is generic_ops.I_Store and use.number == 0:
            match = _match_read_modify_write(ctx, user)
            if match is not None:
                _isel_read_modify_write(ctx, match)
                return ctx.memory_flags[value]
    return None


def _isel_store(ctx: X86ISel, llvm_store: Operation) -> Value:
    swapped = _isel_bswap.select_store(ctx, llvm_store)
    if swapped is not None:
        return swapped
    if (exchange := _isel_atomics.select_seq_cst_store(ctx, llvm_store)) is not None:
        return exchange
    read_modify_write = _match_read_modify_write(ctx, llvm_store)
    if read_modify_write is not None:
        return _isel_read_modify_write(ctx, read_modify_write)
    if (
        llvm_store.props(MemoryAccessProperties).ordering is None
        and not llvm_store.props(MemoryAccessProperties).volatile
    ):
        lane = _isel_vectors.select_lane_store(ctx, llvm_store)
        if lane is not None:
            return lane
    llvm_store_value = llvm_store.operands[0].value
    llvm_ptr = llvm_store.operands[1].value
    source_type = g.value_type(llvm_store_value)
    address = match_address(
        llvm_ptr, ctx.data_layout, protected=ctx.protected_addresses
    )

    if source_type is typ_x86_fp80:
        if llvm_store.props(MemoryAccessProperties).ordering is not None:
            raise ValueError("Atomic fp80 stores are not implemented")
        op = _isel_fp80.opcodes.STORE80
        operation = new_mi_operation(op, isel_parent(ctx, llvm_store))
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_store))
        _isel_reg_op(ctx, operation, op.OP_src, llvm_store_value)
        _isel_address_op(ctx, operation, op.OP_dst, address)
        _isel_fp80._scratch_addresses(ctx, operation, op)
        return add_state_res(operation, op.RES_state)

    floating = source_type in (typ_float, typ_double)
    vector = isinstance(source_type, LLVMVectorType)
    if (floating or vector) and llvm_store.props(
        MemoryAccessProperties
    ).ordering is not None:
        raise ValueError("Atomic floating-point/vector stores are not implemented")
    bits = (
        vector_bits(source_type)
        if vector
        else _float_bits(source_type)
        if floating
        else _gpr_bits(llvm_store_value)
    )
    mi = None if floating or vector else _match_arithmetic_immediate(llvm_store_value)
    # LLVM keeps the register of an atomic store.
    symbol = (
        _match_symbol_immediate(ctx, llvm_store_value)
        if bits == 64
        and not floating
        and not vector
        and llvm_store.props(MemoryAccessProperties).ordering is None
        else None
    )
    # An integer narrower than its store size is stored zero-extended to it,
    # as LLVM legalizes it: an i1 is a byte of 0 or 1.
    odd = not floating and not vector and bits not in (8, 16, 32, 64)
    if odd:
        if bits > 16:
            raise Exception(f"TODO: Store i{bits}")
        bits = 8 if bits < 8 else 16
    if symbol is not None:
        op = I_MOV64mi32
        operation = new_mi_operation(
            op, isel_parent(ctx, llvm_store), op.properties_type(src=symbol)
        )
        _isel_state_op(ctx, operation, op.OP_state, _state_input(ctx, llvm_store))
        _isel_address_op(ctx, operation, op.OP_dst, address)
        return add_state_res(operation, op.RES_state)
    if mi is not None:
        if odd:
            mi &= (1 << _gpr_bits(llvm_store_value)) - 1
        if bits < 32:
            # An immediate of the store's own width, not 32 bits of it.
            mi &= (1 << bits) - 1
        if bits == 64:
            op = I_MOV64mi32
        elif bits == 32:
            op = I_MOV32mi
        elif bits == 16:
            op = I_MOV16mi
        elif bits == 8:
            op = I_MOV8mi
        else:
            raise Exception("TODO: Store other bit sizes")
        properties = op.properties_type(src=mi)
        block = isel_parent(ctx, llvm_store)
        state_input = _state_input(ctx, llvm_store)
        operation = new_mi_operation(op, block, properties)
        _isel_state_op(ctx, operation, op.OP_state, state_input)
        _isel_address_op(ctx, operation, op.OP_dst, address)
        result_state = add_state_res(operation, op.RES_state)
        return result_state

    if vector:
        op = {
            32: I_MOVSSmr,
            64: I_MOVSDmr,
            128: x86_instructions.I_MOVUPSmr,
            256: x86_instructions.I_VMOVUPSYmr,
            512: x86_instructions.I_VMOVUPSZmr,
        }[bits]
    elif source_type is typ_float:
        op = I_MOVSSmr
    elif source_type is typ_double:
        op = I_MOVSDmr
    elif bits == 64:
        op = I_MOV64mr
    elif bits == 32:
        op = I_MOV32mr
    elif bits == 16:
        op = I_MOV16mr
    elif bits == 8:
        op = I_MOV8mr
    else:
        raise Exception("TODO: Store other bit sizes")
    properties = op.properties_type()

    block = isel_parent(ctx, llvm_store)
    extended = (
        _isel_zero_extended_to(
            ctx, block, llvm_store_value, _gpr_bits(llvm_store_value), bits
        )
        if odd
        else None
    )
    state_input = _state_input(ctx, llvm_store)
    operation = new_mi_operation(op, block, properties)
    _isel_state_op(ctx, operation, op.OP_state, state_input)
    if extended is not None:
        add_reg_op(operation, op.OP_src, extended)
    else:
        _isel_reg_op(ctx, operation, op.OP_src, llvm_store_value)
    _isel_address_op(ctx, operation, op.OP_dst, address)
    result_state = add_state_res(operation, op.RES_state)
    return result_state


def _isel_zero_extended_to(
    ctx: X86ISel, block: Block, source_value: Value, from_bits: int, width: int
) -> Value:
    """`llvm_value` with its register zero from `from_bits` up to `width`
    bits at least, as a narrow store of it needs: a `setcc` byte as it is."""
    value = _isel_value_now(ctx, source_value)
    if value is None:
        raise Exception(f"Cannot select {source_value} to extend it")
    if ctx.extensions is not None and ctx.extensions.is_extended(
        value, from_bits, ExtensionKind.ZERO, width
    ):
        return value
    return _isel_extended(ctx, block, source_value, from_bits, 32, signed=False)


def _cmov(
    op: MIOperationName,
    block: Block,
    flags: Value,
    condition: CCODE,
    otherwise: Value,
    value: Value,
) -> Value:
    """`value` where `condition` holds, `otherwise` elsewhere."""
    operation = new_mi_operation(op, block, op.properties_type(cond=condition))
    add_reg_op(operation, op.OP_EFLAGS, flags)
    add_reg_op(operation, op.OP_src1, otherwise)
    add_reg_op(operation, op.OP_src2, value)
    return add_reg_res(operation, op.RES_dst)


def _isel_select(ctx: X86ISel, llvm_select: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, llvm_select)) is not None:
        assert isinstance(result, Value)
        return result
    if (result := _isel_fp_select.select_fp(ctx, llvm_select)) is not None:
        return result
    if (parts := logical_parts(llvm_select.results[0])) is not None:
        # `select a, b, false` and `select a, true, b` differ from `and`/`or`
        # only where b is poison, which machine code does not have.
        is_and, first, second = parts
        op = I_AND32rr if is_and else I_OR32rr
        if _byte_boolean(llvm_select.results[0]):
            op = _BYTE_LOGIC[op][0]
        operation = new_mi_operation(op, isel_parent(ctx, llvm_select))
        _isel_reg_op(ctx, operation, op.OP_src1, first)
        _isel_reg_op(ctx, operation, op.OP_src2, second)
        result = add_reg_res(operation, op.RES_dst)
        add_reg_res(operation, op.RES_EFLAGS)
        return result
    source_operands = g.data_inputs(llvm_select)
    llvm_cond = source_operands[0]
    llvm_true = source_operands[1]
    llvm_false = source_operands[2]

    block = isel_parent(ctx, llvm_select)
    ccode, eflags = _isel_condition(ctx, llvm_cond, block)
    floating = g.value_type(llvm_select.results[0]) in (typ_float, typ_double)
    bits = (
        _float_bits(g.value_type(llvm_select.results[0]))
        if floating
        else _gpr_bits(llvm_select.results[0])
    )
    if bits > 64:
        raise ValueError("Unsupported select width")
    op = I_CMOV64rr if bits > 32 else I_CMOV32rr
    if floating:
        to_int = I_MOVPDI2DIrr if bits == 32 else I_MOVPQIto64rr
        # Each arm's bits; a constant's as an immediate (doc/x86_isel.md).
        false_bits = _float_in_gpr(ctx, block, to_int, llvm_false, bits)
        true_bits = _float_in_gpr(ctx, block, to_int, llvm_true, bits)
    if ccode_needs_parity(ccode):
        # Move on the other flags, then once more for an unordered pair: to
        # the false value where the condition wants PF=0, to the true one
        # where PF=1 is enough.
        if not floating:
            false_bits = _isel_value_now(ctx, llvm_false)
            true_bits = _isel_value_now(ctx, llvm_true)
            assert false_bits is not None and true_bits is not None
        rest, _parity, both = _parity_parts(ccode)
        first = _cmov(op, block, eflags, rest, false_bits, true_bits)
        unordered = false_bits if both else true_bits
        result = _cmov(op, block, eflags, CCODE.FLOAT_UNORDERED, first, unordered)
    else:
        # What the select knew of its condition goes with the move, for the
        # branch cmov conversion may make of it.
        hints = llvm_select.props(generic_ops.SelectProperties)
        properties = op.properties_type(
            cond=ccode,
            probabilities=hints.probabilities,
            profiled=hints.profiled and hints.probabilities is not None,
            unpredictable=hints.unpredictable,
        )
        operation = new_mi_operation(op, block, properties)
        add_reg_op(operation, op.OP_EFLAGS, eflags)
        if floating:
            add_reg_op(operation, op.OP_src1, false_bits)
            add_reg_op(operation, op.OP_src2, true_bits)
        else:
            _isel_reg_op(ctx, operation, op.OP_src1, llvm_false)
            _isel_reg_op(ctx, operation, op.OP_src2, llvm_true)
        result = add_reg_res(operation, op.RES_dst)
    if floating:
        to_fp = I_MOVDI2PDIrr if bits == 32 else I_MOV64toPQIrr
        return _register_move(ctx, block, to_fp, result)
    return result


def _state_divrem(ctx: X86ISel, value: Operation) -> Value | Forward:
    assert value.name in (
        generic_ops.I_SDiv,
        generic_ops.I_UDiv,
        generic_ops.I_SRem,
        generic_ops.I_URem,
    )
    state, _ = _isel_divrem(ctx, value)
    return state


def _state_vaarg(ctx: X86ISel, value: Operation) -> Value:
    state, _ = _isel_va_arg(ctx, value)
    return state


def _state_alloca(ctx: X86ISel, value: Operation) -> Value | Forward:
    if (state := _isel_dynamic_stack.thread_stack_state(ctx, value)) is not None:
        return state
    if g.result_value(value) not in ctx.value_map:
        isel_map_value(ctx, value, _isel_alloca(ctx, value))
    return _isel_builtin_state(ctx, value)


def _state_atomic_rmw(ctx: X86ISel, value: Operation) -> Value:
    state, _old = _isel_atomics.select_atomic_rmw(ctx, value)
    return state


def _value_atomic_rmw(ctx: X86ISel, value: Operation) -> Value:
    _state, old = _isel_atomics.select_atomic_rmw(ctx, value)
    return old


def _value_freeze(ctx: X86ISel, value: Operation) -> Value | Forward:
    if (result := _isel_specialized_value(ctx, value)) is not None:
        return result
    assert len(g.data_inputs(value)) == 1
    operand = value.operands[0].value
    if g.matches(operand, ARBITRARY):
        # freeze(undef): the freeze's readers all read the one instance made
        # for the undef, which only the freeze reads; it stays uncommitted
        # where they are one read in its block (doc/arbitrary_and_undef.md).
        return Forward(operand)
    if g.is_undef_or_poison(operand):
        if g.value_type(value.results[0]) in (typ_float, typ_double):
            return add_reg_res(
                new_mi_operation(x86_instructions.I_V_SET0, ctx.entry),
                x86_instructions.I_V_SET0.RES_dst,
            )
        return _isel_int_constant(ctx, 0, _gpr_bits(value.results[0]))
    return Forward(operand)


def _value_divrem(ctx: X86ISel, value: Operation) -> Value:
    assert value.name in (
        generic_ops.I_SDiv,
        generic_ops.I_UDiv,
        generic_ops.I_SRem,
        generic_ops.I_URem,
    )
    _state, result = _isel_divrem(ctx, value)
    return result


def _value_vaarg(ctx: X86ISel, value: Operation) -> Value:
    _state, result = _isel_va_arg(ctx, value)
    return result


def _value_fneg(ctx: X86ISel, value: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, value)) is not None:
        assert isinstance(result, Value)
        return result
    assert len(g.data_inputs(value)) == 1
    raise NotImplementedError("Scalar FNeg must be lowered before selection")


def _value_icmp(ctx: X86ISel, value: Operation) -> Value:
    if (result := _isel_specialized_value(ctx, value)) is not None:
        assert isinstance(result, Value)
        return result
    condition, flags = _isel_icmp_flags(ctx, value, local_flags=True)
    if _byte_boolean(value.results[0]):
        return _setcc_byte(isel_parent(ctx, value), flags, condition)
    return _setcc(ctx, isel_parent(ctx, value), flags, condition)


def _value_invoke(ctx: X86ISel, value: Operation) -> Value:
    _isel_eh.select_invoke(ctx, value)
    result = ctx.value_map[g.result_value(value)]
    assert isinstance(result, Value)
    return result


def _isel_specialized_value(
    ctx: X86ISel, operation: Operation
) -> Value | Forward | None:
    """Type-specific lowering shared by arithmetic, casts, and value patterns."""
    if (result := _isel_fp80.select_value(ctx, operation)) is not None:
        return result
    return _isel_vectors.select_value(ctx, operation)


def _isel_constant(ctx: X86ISel, operation: Operation) -> Value:
    """Select an opaque I_Constant payload, including constant expressions."""
    constant = g.payload(operation.results[0])
    assert isinstance(constant, LLVMConstant)
    assert not isinstance(constant, (LLVMGlobalValue, LLVMUndefValue))
    if isinstance(constant, LLVMBlockAddress):
        operation = new_mi_operation(I_LEA64r, ctx.entry)
        add_address_op(
            operation,
            I_LEA64r.OP_src,
            ConstantAddress(
                offset=0,
                relocation=RelocationType.RIPREL,
                symbol_or_stackaddress=constant_block_address_symbol(constant),
            ),
            None,
            None,
            0,
        )
        return add_reg_res(operation, I_LEA64r.RES_dst)
    if (result := _isel_vectors.select_constant(ctx, constant)) is not None:
        return result
    raise NotImplementedError(f"No x86 constant rewrite for {type(constant).__name__}")


def _isel_native_int_constant(ctx: X86ISel, operation: Operation) -> Value:
    assert isinstance(operation.properties, generic_ops.IConstProperties)
    value = operation.properties.value
    typ = operation.results[0].type
    # All bits of its carrier, which holds the value itself: what reads an
    # `i16` -5 may rely on its sign extension (`constant_extension()`), as
    # the callee of a `signext` argument does. Not more: a negative i32 fits
    # a MOV32ri, which is shorter than the MOV64ri32 of a 64-bit value.
    bits = (
        typ.carrier_bits
        if isinstance(typ, LegalizedScalarType)
        else _gpr_bits(operation.results[0])
    )
    return _isel_int_constant(ctx, value, bits)


def _isel_float_constant(ctx: X86ISel, operation: Operation) -> Value:
    assert isinstance(operation.properties, generic_ops.FConstProperties)
    typ = g.value_type(operation.results[0])
    if typ is typ_x86_fp80:
        bits = operation.properties.bits
        result = _isel_vectors._bits(ctx, bits)
        ctx.fp80_constants[result] = bits
        return result
    if typ in HALF_TYPES:
        # A `half` argument of a call: its bits in the low 16 of an XMM.
        return _isel_vectors._bits(ctx, operation.properties.bits)
    assert typ in (typ_float, typ_double)
    assert operation.properties.bits == 0, "Nonzero FP constant requires legalization"
    zero = new_mi_operation(x86_instructions.I_V_SET0, ctx.entry)
    return add_reg_res(zero, x86_instructions.I_V_SET0.RES_dst)


def _isel_undef_value(ctx: X86ISel, operation: Operation) -> Value:
    """Choose bits for undef/poison; vectors and fp80 use stable zero bits."""
    typ = g.value_type(operation.results[0])
    if isinstance(typ, LLVMVectorType):
        vector_bits(typ)
        return _isel_vectors._bits(ctx, 0)
    if typ is typ_x86_fp80:
        return _isel_vectors._bits(ctx, 0)
    return isel_undef_value(
        _register_class_for_type(operation.results[0].type),
        isel_block(ctx, operation.block),
    )


def _isel_global(ctx: X86ISel, operation: Operation) -> Value:
    value = g.payload(operation.results[0])
    assert isinstance(value, LLVMGlobalValue)
    return _isel_global_value(ctx, value)


# Rules receive the native defining operation after opcode dispatch.
# Operands and use lists belong to the current MIR graph.
type ValueRule = Callable[[X86ISel, Operation], Value | Forward | None]
# A terminator that hands on no state (a branch, a return) gives None.
type StateRule = Callable[[X86ISel, Operation], Value | Forward | None]

VALUE_RULES: dict[OperationName, ValueRule] = {
    ARBITRARY: _isel_undef_value,
    I_FloatAbs: _isel_fp_sign,
    I_FloatAnd: _isel_fp_sign,
    I_FloatNeg: _isel_fp_sign,
    I_FloatOr: _isel_fp_sign,
    I_FloatSign: _isel_fp_sign,
    I_FPToUI64: _isel_fp_to_u64,
    I_FP80FromBits: _isel_fp80.select_from_bits,
    I_FP80HighBits: _isel_fp80.select_high_bits,
    I_FP80LowBits: _isel_fp80.select_low_bits,
    I_ThreadPointer: _isel_tls.select_thread_pointer,
    I_TLSOffset: _isel_tls.select_tls_offset,
    I_TLSAddress: _isel_tls.select_tls_address,
    I_TLSModuleBase: _isel_tls.select_tls_module_base,
    I_TLSDescriptor: _isel_tls.select_tls_descriptor,
    I_TLVAddress: _isel_tls.select_tlv_address,
    generic_ops.I_Constant: _isel_constant,
    generic_ops.I_IConst: _isel_native_int_constant,
    generic_ops.I_FConst: _isel_float_constant,
    generic_ops.I_Global: _isel_global,
    generic_ops.I_UndefValue: _isel_undef_value,
    generic_ops.I_PoisonValue: _isel_undef_value,
    generic_ops.I_Freeze: _value_freeze,
    generic_ops.I_AtomicRMW: _value_atomic_rmw,
    generic_ops.I_BSwap: _isel_bswap.select_bswap,
    generic_ops.I_SDiv: _value_divrem,
    generic_ops.I_UDiv: _value_divrem,
    generic_ops.I_SRem: _value_divrem,
    generic_ops.I_URem: _value_divrem,
    generic_ops.I_FAdd: _isel_fp_binary,
    generic_ops.I_FSub: _isel_fp_binary,
    generic_ops.I_FMul: _isel_fp_binary,
    I_FMA: _isel_fma,
    generic_ops.I_FDiv: _isel_fp_binary,
    generic_ops.I_FNeg: _value_fneg,
    generic_ops.I_ICmp: _value_icmp,
    generic_ops.I_FCmp: _isel_fcmp,
    generic_ops.I_BitCast: _isel_bitcast,
    generic_ops.I_AddrSpaceCast: _isel_addrspacecast,
    generic_ops.I_FPExt: _isel_fp_conversion,
    generic_ops.I_FPTrunc: _isel_fp_conversion,
    generic_ops.I_SIToFP: _isel_fp_conversion,
    generic_ops.I_UIToFP: _isel_fp_conversion,
    generic_ops.I_FPToSI: _isel_fp_conversion,
    generic_ops.I_FPToUI: _isel_fp_conversion,
    generic_ops.I_VAArg: _value_vaarg,
    I_PtrAdd: _isel_ptradd,
    generic_ops.I_Alloca: _isel_alloca,
    generic_ops.I_Add: _isel_add,
    generic_ops.I_Sub: _isel_sub,
    generic_ops.I_And: _isel_and,
    generic_ops.I_Or: _isel_or,
    generic_ops.I_Xor: _isel_xor,
    generic_ops.I_Mul: _isel_mul,
    generic_ops.I_Load: _isel_load_value,
    I_Gather: _isel_gather_value,
    generic_ops.I_BuiltinCallBr: _unsupported_branch_call,
    generic_ops.I_InlineAsmCallBr: _isel_inline_asm.asm_goto_value,
    generic_ops.I_Call: _isel_call_value,
    generic_ops.I_BuiltinCall: _isel_call_value,
    generic_ops.I_InlineAsmCall: _isel_call_value,
    generic_ops.I_Invoke: _value_invoke,
    generic_ops.I_ExtractValue: _isel_eh.extract_value,
    I_ExtractInteger: _isel_eh.extract_value,
    I_UMulHigh: _isel_umul_high,
    generic_ops.I_Select: _isel_select,
    I_BitTest: _isel_switch.select_bit_test,
    I_WideCompare: _isel_carry.select_wide_compare,
    generic_ops.I_Shl: _isel_shl,
    generic_ops.I_LShr: _isel_lshr,
    generic_ops.I_AShr: _isel_ashr,
    generic_ops.I_SExt: _isel_sext,
    generic_ops.I_ZExt: _isel_zext,
    # Vector legalization's extensions in the register are vector values only.
    I_ZExtInReg: _isel_vectors.select_value,
    I_SExtInReg: _isel_vectors.select_value,
    generic_ops.I_IntToPtr: _isel_inttoptr,
    generic_ops.I_PtrToInt: _isel_ptrtoint,
    generic_ops.I_PtrToAddr: _isel_ptrtoint,
    generic_ops.I_Trunc: _isel_trunc,
    generic_ops.I_InsertElement: _isel_vectors.select_value,
    generic_ops.I_ExtractElement: _isel_vectors.select_value,
    generic_ops.I_ShuffleVector: _isel_vectors.select_value,
}

STATE_RULES: dict[OperationName, StateRule] = {
    generic_ops.I_SDiv: _state_divrem,
    generic_ops.I_UDiv: _state_divrem,
    generic_ops.I_SRem: _state_divrem,
    generic_ops.I_URem: _state_divrem,
    generic_ops.I_Alloca: _state_alloca,
    generic_ops.I_VAArg: _state_vaarg,
    generic_ops.I_BuiltinCallBr: _unsupported_branch_call,
    generic_ops.I_InlineAsmCallBr: _isel_inline_asm.select_asm_goto,
    generic_ops.I_Call: _isel_call_state,
    generic_ops.I_BuiltinCall: _isel_call_state,
    generic_ops.I_InlineAsmCall: _isel_call_state,
    generic_ops.I_Invoke: _isel_eh.select_invoke,
    generic_ops.I_Br: _isel_br,
    generic_ops.I_IndirectBr: _isel_indirect_br,
    generic_ops.I_Fence: _isel_atomics.select_fence,
    generic_ops.I_AtomicCmpXchg: _isel_atomics.select_cmpxchg,
    I_CmpXchgPair: _isel_atomics.select_cmpxchg_pair,
    generic_ops.I_AtomicRMW: _state_atomic_rmw,
    LOOP_INFINITE: _isel_loop_infinite,
    ABNORMAL_DISPATCH: _isel_abnormal_dispatch,
    I_JumpTable: _isel_switch.select_jump_table,
    generic_ops.I_Return: _isel_return,
    generic_ops.I_Unreachable: _isel_unreachable,
    generic_ops.I_Load: _isel_load_state,
    I_Gather: _isel_gather_state,
    I_Scatter: _isel_gather.select_scatter,
    generic_ops.I_Store: _isel_store,
}


def _isel_state(ctx: X86ISel, instruction: Operation) -> Value | Forward | None:
    rule = STATE_RULES.get(instruction.name)
    if rule is None:
        raise NotImplementedError(f"No x86 state rewrite for {instruction.name.name}")
    outer = ctx.ymm, ctx.zmm
    ctx.ymm = _isel_vectors.is_ymm_operation(instruction)
    ctx.zmm = _isel_vectors.is_zmm_operation(instruction)
    try:
        return rule(ctx, instruction)
    finally:
        ctx.ymm, ctx.zmm = outer


def _isel_value(ctx: X86ISel, value: Value) -> Value | Forward | None:
    if isinstance(value.owner, Block):
        return _isel_parameter(ctx, value)
    operation = g.operation(value)
    if operation.name in _isel_carry.CARRY_OPERATIONS:
        # Two data results; the rule picks this one.
        return _isel_carry.select_carry_value(ctx, value)
    rule = VALUE_RULES.get(operation.name)
    if rule is None:
        raise NotImplementedError(
            f"No x86 value rewrite for {format_operation_name(operation.name)}"
        )
    outer = ctx.ymm, ctx.zmm
    ctx.ymm = _isel_vectors.is_ymm_operation(operation)
    ctx.zmm = _isel_vectors.is_zmm_operation(operation)
    try:
        result = rule(ctx, operation)
    finally:
        ctx.ymm, ctx.zmm = outer
    if result is None:
        raise NotImplementedError(
            f"Unsupported x86 rewrite for {format_operation_name(operation.name)}"
        )
    return result


def x86_select_instructions(ir_function: MIFunction, policy: X86Policy) -> MIFunction:
    """Rewrite legalized generic MIR to constrained x86 MIR.

    The input CFG and explicit state operands are authoritative. The ABI plan
    carries only signature/module metadata; selection never walks LLVM SSA.
    """
    assert isinstance(ir_function, MIFunction)
    GenericPhase.SCALAR_CARRIERS.require(ir_function, "x86_select_instructions")
    plan = ir_function.abi_plan
    if not isinstance(plan, ABIPlan):
        raise ValueError("x86 selection requires an ABI plan")
    graph = ir_function
    declaration = g.function_declaration(graph)
    function_type = cast(LLVMFunctionType, declaration.value_type)
    data_layout = graph.data_layout
    parameter_attributes = [argument.attributes for argument in declaration.arguments]
    sret = sret_index(parameter_attributes)
    calling_convention = plan.function or decide_calling_conv(
        function_type,
        for_call=False,
        byval=memory_arguments(parameter_attributes, data_layout),
        returns_sret=sret is not None,
        nest=nest_index(parameter_attributes),
        vector_bits=vector_register_bits(policy),
        convention=declaration.calling_convention,
    )
    if not data_layout.little_endian or data_layout.pointer_size_bits() != 64:
        raise ValueError("X86 ISel requires little-endian data and 64-bit pointers")
    require_vector_features(graph, policy)
    _isel_fp80.require_features(graph, policy)
    _split_undefined_reads(graph)
    # Selection enters the blocks from their successors: the order of the edges
    # is that of the blocks it makes.
    sort_incoming_edges(graph.blocks)
    ctx = isel_begin_function(
        X86ISel, calling_convention=calling_convention, source=graph
    )
    ctx.policy = policy
    if sret is not None and function_type.return_type is llvm_typ_void:
        ctx.sret_argument = graph.entry().arguments[1 + sret]
    if policy.isel_am_protect:
        ctx.protected_addresses = protected_addresses(graph)
    if policy.isel_am_latency_folds:
        ctx.latency_folds = latency_address_folds(
            graph, protected=ctx.protected_addresses
        )
    ctx.standing = standing_states(graph)
    ctx.divrem_pairs = division_pairs(graph)
    function = _select_function(ctx)
    substitute_states(ctx)
    function.exceptions = function_exceptions(ir_function)
    remove_unused_block_arguments(function)
    function.constant_pool = list(graph.constant_pool)
    prune_constant_pool(function)
    vex.select_vex(function, policy)
    function.policy = decide_frame_pointer(function, policy)
    assert graph.module is not None
    graph.module.replace(graph, function)
    return function


_UNDEFINED = (ARBITRARY, generic_ops.I_UndefValue, generic_ops.I_PoisonValue)


def _reader_block(use: Operand) -> Block:
    if isinstance(use, BlockEdgeOperand):
        return use.owner.source
    assert isinstance(use, OpOperand)
    return use.owner.block


def _split_undefined_reads(function: MIFunction) -> None:
    """Give each read of an undef or poison its own definition, in the
    reader's block. Generic undef may differ at each read, so this changes
    nothing; selection then makes one ARBITRARY instance per read there,
    uncommitted and never live (doc/arbitrary_and_undef.md)."""
    for block in function.blocks:
        for operation in list(block.operations):
            if operation.name not in _UNDEFINED or len(operation.results) != 1:
                continue
            result = operation.results[0]
            uses = list(result.uses)
            if len(uses) == 1 and _reader_block(uses[0]) is block:
                continue
            for use in uses:
                reader = _reader_block(use)
                copy_operation = Operation(
                    operation.name, reader, copy(operation.properties)
                )
                copied = copy_operation.add_result(copy(result.type))
                reader.operations.insert(0, copy_operation)
                use.set(copied)
            invalidate_operation(operation)


def _select_function(ctx: X86ISel) -> MIFunction:
    # Selection builds edges lazily. A phi's current inputs may look extended
    # before an unextended backedge arrives; combine can infer these facts
    # once the whole CFG exists.
    ctx.extensions = KnownExtensions(x86_extension_rule, infer_block_arguments=False)
    _setup_function_arguments(ctx)

    for block in ctx.source.blocks[:-1]:
        for instruction in block:
            if instruction.name is generic_ops.I_BuiltinCall and is_discarded_intrinsic(
                instruction.props(BuiltinCallProperties).callee_name
            ):
                _isel_builtin(ctx, instruction)
            if instruction.name in (
                generic_ops.I_SDiv,
                generic_ops.I_UDiv,
                generic_ops.I_SRem,
                generic_ops.I_URem,
            ):
                typ = g.value_type(instruction.results[0])
                if isinstance(typ, LLVMIntegerType) and not 1 <= typ.bits <= 64:
                    raise ValueError(
                        "Integer division/remainder supports scalar widths 1 to 64"
                    )

    if _isel_dynamic_stack.has_overaligned_call(ctx.source):
        ctx.function.add_property(DYNAMIC_STACK)
    _isel_dynamic_stack.select_dynamic_allocas(ctx)
    blocks = tuple(ctx.source.blocks[:-1])
    covered: set[Block] = set()

    def enqueue_root(block: Block) -> None:
        isel_enqueue_terminator(ctx, block.terminator())
        pending = [block]
        while pending:
            predecessor = pending.pop()
            if predecessor in covered:
                continue
            covered.add(predecessor)
            pending.extend(edge.source for edge in predecessor.ins)

    for source_block in blocks:
        if all(edge.dest is ctx.source.exit() for edge in source_block.outs):
            enqueue_root(source_block)
    # Exit roots cannot reach a closed CFG cycle through predecessor walks.
    # Keep their existing selection order, then seed the remaining components.
    for source_block in reversed(blocks):
        if source_block not in covered:
            enqueue_root(source_block)

    worklist = ctx.worklist
    low_priority_worklist = ctx.low_priority_worklist
    value_map = ctx.value_map
    state_map = ctx.state_map
    while True:
        if worklist:
            item = worklist.popleft()
        elif low_priority_worklist:
            item = low_priority_worklist.popleft()
        else:
            break

        if isinstance(item, WorklistSSAValue):
            source_value = item.source_value
            while True:
                value: Value | Block | Forward | None = value_map.get(source_value)
                if value is None:
                    value = _isel_value(ctx, source_value)
                if isinstance(value, Forward):
                    source_value = value.source_value
                    continue
                if value is not None:
                    isel_map_value(ctx, source_value, value)
                    assert isinstance(value, Value)
                    operand = item.operand
                    isel_set(ctx, operand, source_value, value)
                break
            continue

        assert isinstance(item, WorklistStateValue)
        instruction = item.instruction
        while True:
            # A terminator is enqueued once per edge into its successors;
            # the map records one that hands on no state as None.
            if instruction in state_map:
                state_value = state_map[instruction]
            else:
                state_value = _isel_state(ctx, instruction)
            if isinstance(state_value, Forward):
                assert isinstance(state_value.source_value.owner, Operation)
                assert state_value.source_value.type is type_state
                instruction = state_value.source_value.owner
                continue
            isel_map_state(ctx, instruction, state_value)
            state_operand = item.operand
            if state_operand is not None:
                assert state_value is not None, "state read from a terminator"
                state_operand.set(state_value)
            break

    _drop_unread_folds(ctx)
    _isel_inline_asm.pass_asm_goto_results(ctx)
    dynamic_stack.thread_stack_pointer(ctx, ctx.stack_accesses, R_RSP)
    _order_outgoing_stack_arguments(ctx.stack_argument_starts)
    _isel_fp80.fold_direct_inputs(ctx)
    discard_unused_lifetimes(stack_addresses(ctx.function))
    return ctx.function


def _order_outgoing_stack_arguments(starts: dict[Operation, OpOperand]) -> None:
    """Serialize calls using the fixed outgoing argument area.

    Even a call with no source-level effects reads that area. Its stores
    and the call are already a state chain; the next call's chain must
    start after it. Definition order respects calls used as arguments to
    other calls even when their memory states are independent.
    """
    if len(starts) < 2:
        return
    counts: dict[Block, int] = {}
    for call in starts:
        counts[call.block] = counts.get(call.block, 0) + 1
    blocks = [block for block, count in counts.items() if count > 1]
    for block, operations in definition_order(blocks).items():
        completed: dict[Value, int] = {}
        previous: Value | None = None
        calls = 0
        for operation in operations:
            # A state inherits the latest call it already waits for, if any.
            rank = max(
                (completed.get(o.value, 0) for o in operation.operands), default=0
            )
            incoming = starts.get(operation)
            if incoming is not None:
                if previous is not None and completed.get(incoming.value, 0) < calls:
                    states = (
                        (previous,)
                        if is_arbitrary(incoming.value)
                        else (incoming.value, previous)
                    )
                    incoming.set(join_states(block, states))
                calls += 1
                previous = state_result(operation)
                completed[previous] = calls
            elif rank:
                for result in operation.results:
                    if result.type is type_state:
                        completed[result] = rank
