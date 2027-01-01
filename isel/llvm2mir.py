"""Transfer LLVM SSA into unscheduled MIR with generic operations.

This phase copies blocks, values, operations, and phi inputs without selecting
machine instructions. A leading state argument on every block and planned
state dependencies preserve LLVM's observable order for later selection and
scheduling. Optional policies detach provably independent loads and calls.
Instruction fields are copied into MIR properties: typed records for casts,
binary operations, comparisons, calls, memory accesses, allocations and GEPs;
attribute dictionaries for operations not yet given a schema.
No property record retains the original LLVM instruction.
Lifetime intrinsic signatures are checked before state policies can make
their calls unobservable to later passes. Each block with several
successors gets LLVM's static probabilities of its edges
(doc/branch_probability.md). Before returning, infinite-loop normalization
adds never-taken exits so every reachable block has a path to an end
(doc/infinite_loops.md).
"""

from __future__ import annotations

import copy
from collections.abc import Callable, Container, Iterator, Mapping, Sequence
from dataclasses import dataclass, fields
from typing import Any

from graph.dominance import DominatorTree, compute_dominator_tree
from ir.ir import (
    Block,
    BlockEdgeOperand,
    Operation,
    OperationName,
    OpOperand,
    Type,
    Value,
    predecessor_blocks,
    successor_blocks,
    value_block,
)
from ir.mutate import invalidate_operation, remove_edge, replace_uses_with
from ir.ssa_construction import (
    SSAConstruct,
    ssa_read,
    ssa_seal_predecessors,
    ssa_values,
    ssa_write,
)
from isel.calls import build_call_properties, call_kind, callee_properties
from isel.debug_records import function_debug
from isel.generic_ext_ops import I_PtrAdd
from isel.generic_ops import CallProperties
from isel.generic_simplify import simplify_transferred
from isel.infinite_loops import end_infinite_loops
from isel.phases import GenericPhase
from isel.returns_twice import add_abnormal_edges
from llvm_analysis.branch_probability import (
    branch_weights,
    function_entry_count,
    irr_loop_header_weight,
    llvm_branch_probabilities,
    profile_hot_count,
    select_probabilities,
)
from llvm_analysis.profile_summary import profile_thresholds, sampled_calls
from llvm_ir import instructions as llvm_instructions
from llvm_ir.alias_metadata import AliasFactPool
from llvm_ir.attributes import Attribute, AttributeGroup
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constant_bytes import constant_global_address
from llvm_ir.constants import (
    BlockAddress,
    Constant,
    ConstantAggregateZero,
    ConstantArray,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantVector,
    GetElementPtrConstantExpr,
    PoisonValue,
    PtrAddConstantExpr,
    UndefValue,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import (
    Alloca,
    CallBase,
    IndirectBr,
    InlineAsm,
    Invoke,
    LandingPad,
    Load,
    MetadataAsValue,
    Phi,
    Return,
    Select,
)
from llvm_ir.instructions import LandingPadClause as LLVMLandingPadClause
from llvm_ir.intrinsics import function_attributes
from llvm_ir.metadata import MDTuple, ValueAsMetadata
from llvm_ir.metadata_kinds import (
    MD_ALIAS_SCOPE,
    MD_NOALIAS,
    MD_NONNULL,
    MD_RANGE,
    MD_TBAA,
    MD_UNPREDICTABLE,
)
from llvm_ir.module import Module
from llvm_ir.transform import block_address_labels, is_debug_instruction
from llvm_ir.types import FunctionType, IntegerType, PointerType, VectorType, typ_void
from llvm_ir.values import Value as LLVMValue
from llvm_transform.returns_twice import lower_builtin_sjlj
from mir.arbitrary import ARBITRARY, ARBITRARY_STATE, ArbitraryProperties
from mir.cold_blocks import cold_blocks
from mir.critical_edges import split_edge
from mir.exceptions import ClauseKind, LandingPadActions, LandingPadClause
from mir.invoke_results import invoke_result_reaches, is_invoke_result
from mir.mifunction import (
    COLD,
    HOT_ENTRY,
    NEVER_ENTERED,
    PROFILED,
    MIFunction,
    ProfileCounts,
    get_value_name,
    has_profiled_probabilities,
    set_block_address,
    set_irr_loop_weight,
    set_landing_pad,
    set_successor_probabilities,
    set_value_name,
    successor_probabilities,
)
from mir.mimodule import MIModule
from mir.mioperation import MIOperationName, MIOperationProperties
from mir.mistate import STATE_JOIN, StateType, join_states, type_state
from mir.pseudo_probe import (
    PseudoProbe,
    has_call_probe,
    set_block_probes,
    set_call_probe,
)
from mir.unreachable import remove_unreachable_blocks

from . import generic_ops as ops
from .call_state import CallOrder, call_order
from .generic_build import build, build_constant, build_undef, build_values
from .generic_ops import LLVMSourceProperties, LLVMValueType
from .generic_print import OMIT_FIELDS, is_default_attribute
from .pseudo_probes import CallProbes, detach_pseudo_probes, has_pseudo_probes
from .state import (
    StateJoinRef,
    StatePlan,
    StateRef,
    compute_state_plan,
    is_parallel_load,
    llvm_instruction_needs_state,
)
from .unread_loads import unordered_load

LLVM_TO_GENERIC: dict[type[LLVMValue], OperationName] = {
    llvm_instructions.Alloca: ops.I_Alloca,
    llvm_instructions.Return: ops.I_Return,
    llvm_instructions.Unreachable: ops.I_Unreachable,
    llvm_instructions.Br: ops.I_Br,
    llvm_instructions.Switch: ops.I_Switch,
    llvm_instructions.Load: ops.I_Load,
    llvm_instructions.Store: ops.I_Store,
    llvm_instructions.AtomicCmpXchg: ops.I_AtomicCmpXchg,
    llvm_instructions.AtomicRMW: ops.I_AtomicRMW,
    llvm_instructions.Fence: ops.I_Fence,
    llvm_instructions.DbgRecord: ops.I_DbgRecord,
    llvm_instructions.Call: ops.I_Call,
    llvm_instructions.Invoke: ops.I_Invoke,
    llvm_instructions.Resume: ops.I_Resume,
    llvm_instructions.IndirectBr: ops.I_IndirectBr,
    llvm_instructions.CatchSwitch: ops.I_CatchSwitch,
    llvm_instructions.CatchPad: ops.I_CatchPad,
    llvm_instructions.CleanupPad: ops.I_CleanupPad,
    llvm_instructions.CatchRet: ops.I_CatchRet,
    llvm_instructions.CleanupRet: ops.I_CleanupRet,
    llvm_instructions.GetElementPtr: ops.I_GetElementPtr,
    llvm_instructions.PtrAdd: I_PtrAdd,
    llvm_instructions.ExtractElement: ops.I_ExtractElement,
    llvm_instructions.InsertElement: ops.I_InsertElement,
    llvm_instructions.ShuffleVector: ops.I_ShuffleVector,
    llvm_instructions.Select: ops.I_Select,
    llvm_instructions.ICmp: ops.I_ICmp,
    llvm_instructions.FCmp: ops.I_FCmp,
    llvm_instructions.FNeg: ops.I_FNeg,
    llvm_instructions.Freeze: ops.I_Freeze,
    llvm_instructions.VAArg: ops.I_VAArg,
    llvm_instructions.ExtractValue: ops.I_ExtractValue,
    llvm_instructions.InsertValue: ops.I_InsertValue,
    llvm_instructions.Trunc: ops.I_Trunc,
    llvm_instructions.SExt: ops.I_SExt,
    llvm_instructions.ZExt: ops.I_ZExt,
    llvm_instructions.FPTrunc: ops.I_FPTrunc,
    llvm_instructions.FPExt: ops.I_FPExt,
    llvm_instructions.UIToFP: ops.I_UIToFP,
    llvm_instructions.SIToFP: ops.I_SIToFP,
    llvm_instructions.FPToUI: ops.I_FPToUI,
    llvm_instructions.FPToSI: ops.I_FPToSI,
    llvm_instructions.IntToPtr: ops.I_IntToPtr,
    llvm_instructions.PtrToInt: ops.I_PtrToInt,
    llvm_instructions.PtrToAddr: ops.I_PtrToAddr,
    llvm_instructions.BitCast: ops.I_BitCast,
    llvm_instructions.AddrSpaceCast: ops.I_AddrSpaceCast,
    llvm_instructions.Add: ops.I_Add,
    llvm_instructions.Sub: ops.I_Sub,
    llvm_instructions.FAdd: ops.I_FAdd,
    llvm_instructions.FSub: ops.I_FSub,
    llvm_instructions.Mul: ops.I_Mul,
    llvm_instructions.FMul: ops.I_FMul,
    llvm_instructions.UDiv: ops.I_UDiv,
    llvm_instructions.SDiv: ops.I_SDiv,
    llvm_instructions.FDiv: ops.I_FDiv,
    llvm_instructions.URem: ops.I_URem,
    llvm_instructions.SRem: ops.I_SRem,
    llvm_instructions.FRem: ops.I_FRem,
    llvm_instructions.Shl: ops.I_Shl,
    llvm_instructions.LShr: ops.I_LShr,
    llvm_instructions.AShr: ops.I_AShr,
    llvm_instructions.And: ops.I_And,
    llvm_instructions.Or: ops.I_Or,
    llvm_instructions.Xor: ops.I_Xor,
    UndefValue: ops.I_UndefValue,
    PoisonValue: ops.I_PoisonValue,
    Constant: ops.I_Constant,
    GlobalValue: ops.I_Global,
    llvm_instructions.MetadataAsValue: ops.I_MetadataAsValue,
}


def _operation_name(value: LLVMValue) -> OperationName:
    if isinstance(value, (llvm_instructions.Call, llvm_instructions.CallBr)):
        kind = call_kind(
            value.operands[0], branching=isinstance(value, llvm_instructions.CallBr)
        )
        if kind is not None:
            return kind
        if isinstance(value, llvm_instructions.CallBr):
            raise ValueError("callbr requires inline assembly or a supported intrinsic")
    if isinstance(value, InlineAsm):
        raise ValueError("inline assembly invoke is not supported")
    name = LLVM_TO_GENERIC.get(type(value))
    if name is None:
        raise NotImplementedError(f"LLVM-to-MIR transfer of {type(value).__name__}")
    return name


def _effectful(instruction: Instruction) -> bool:
    return isinstance(instruction, Alloca) or llvm_instruction_needs_state(instruction)


def _constant_global_load(instruction: Instruction, layout: DataLayout) -> bool:
    if not is_parallel_load(instruction):
        return False
    assert isinstance(instruction, Load)
    address = constant_global_address(instruction.operands[Load.OP_ptr], layout)
    if address is None:
        return False
    global_value, offset = address
    if not _immutable_global(global_value):
        return False
    try:
        size = layout.store_size(instruction.type)
        available = layout.alloc_size(global_value.value_type)
        required_align = instruction.align or layout.abi_alignment(instruction.type)
        base_align = global_value.alignment or layout.abi_alignment(
            global_value.value_type
        )
    except LayoutError:
        return False
    return (
        offset >= 0
        and offset + size <= available
        and base_align >= required_align
        and offset % required_align == 0
    )


def _immutable_global(global_value: GlobalVariable) -> bool:
    """A global whose bytes nothing in the program writes."""
    return (
        global_value.constant
        and global_value.has_local_linkage()
        and global_value.initializer is not None
        and not global_value.externally_initialized
        and global_value.thread_local_mode is None
    )


def _constant_global_based_load(instruction: Instruction) -> bool:
    """An ordinary load through a pointer based on an immutable global,
    whatever its offset, such as `@kp[i][j]` of almabench's tables. The
    pointer may address only that global's bytes, as LLVM's
    `pointsToConstantMemory()` reasons from the underlying object, so
    stores and calls never change what it reads. Unlike
    `_constant_global_load()`, the offset may be out of bounds on a path
    that does not execute the load, so it must not be speculated.

    A load read by an ordered effect, one that is not a pure call such as
    `llvm.fmuladd`, stays in the chain: selection folds a load into an
    effect it precedes, such as the jump through a computed
    goto's table (`jmpq *table(,%rax,8)`), only along the chain."""
    if not is_parallel_load(instruction):
        return False
    assert isinstance(instruction, Load)
    if any(
        isinstance(use.user, Instruction)
        and (
            use.user.is_terminator
            or (
                llvm_instruction_needs_state(use.user)
                and not _state_free_call(use.user)
            )
        )
        for use in instruction.uses
    ):
        return False
    pointer = instruction.operands[Load.OP_ptr]
    for _ in range(8):
        if isinstance(pointer, GlobalVariable):
            return _immutable_global(pointer)
        if not isinstance(
            pointer,
            (
                llvm_instructions.GetElementPtr,
                llvm_instructions.PtrAdd,
                GetElementPtrConstantExpr,
                PtrAddConstantExpr,
            ),
        ):
            return False
        pointer = pointer.operands[0]
    return False


def _attribute_names(
    attributes: tuple[Attribute, ...], groups: list[AttributeGroup]
) -> set[tuple[str, object]]:
    return {
        (attribute.name, attribute.argument)
        for attribute in (
            *attributes,
            *(attribute for group in groups for attribute in group.attributes),
        )
        if not attribute.is_string
    }


def _direct_call_attributes(instruction: Instruction) -> set[tuple[str, object]] | None:
    """The attributes of a direct call without operand bundles, its own and
    its callee's, for an intrinsic declared without any those LLVM gives it
    by its name (llvm_ir/intrinsics.py); None for other instructions."""
    if not isinstance(instruction, llvm_instructions.Call) or instruction.bundles:
        return None
    target = instruction.operands[CallBase.OP_target]
    if not isinstance(target, Function):
        return None
    return _attribute_names(function_attributes(target), []) | _attribute_names(
        instruction.attributes, instruction.attribute_groups
    )


def _call_order(instruction: Instruction) -> CallOrder | None:
    """What `call_order()` says of a call, or None for other instructions;
    the verifier asks the same of the call it becomes."""
    if not isinstance(instruction, llvm_instructions.Call):
        return None
    target = instruction.operands[CallBase.OP_target]
    if not isinstance(target, Function):
        return CallOrder.ORDERED
    return call_order(
        target.name,
        (
            *function_attributes(target),
            *instruction.attributes,
            *(a for group in instruction.attribute_groups for a in group.attributes),
        ),
        bundles=bool(instruction.bundles),
        void=instruction.type is typ_void,
    )


def _state_free_call(instruction: Instruction) -> bool:
    return _call_order(instruction) is CallOrder.UNORDERED


def _parallel_read_call(
    instruction: Instruction, memory_free_intrinsics: Container[str] = ()
) -> bool:
    attrs = _direct_call_attributes(instruction)
    if attrs is None:
        return False
    readonly = ("speculatable", None) in attrs and (
        ("memory", "read") in attrs or ("readonly", None) in attrs
    )
    if not readonly:
        # A target may recognize a register-only instruction even when LLVM
        # omits speculatable. Keep real state within the block and group it
        # with neighboring reads.
        if not memory_free_intrinsics or ("memory", "none") not in attrs:
            return False
        assert isinstance(instruction, llvm_instructions.Call)
        target = instruction.operands[CallBase.OP_target]
        assert isinstance(target, Function)
        if target.name not in memory_free_intrinsics:
            return False
    return (
        ("willreturn", None) in attrs
        and ("nounwind", None) in attrs
        and ("nosync", None) in attrs
    )


# The floating-point operations that assume the default environment: a
# `strictfp` function uses the constrained intrinsics instead, which say
# what they may assume.
_DEFAULT_ENVIRONMENT_FP = (
    llvm_instructions.FAdd,
    llvm_instructions.FSub,
    llvm_instructions.FMul,
    llvm_instructions.FDiv,
    llvm_instructions.FRem,
    llvm_instructions.FNeg,
    llvm_instructions.FCmp,
    llvm_instructions.FPExt,
    llvm_instructions.FPTrunc,
    llvm_instructions.SIToFP,
    llvm_instructions.UIToFP,
    llvm_instructions.FPToSI,
    llvm_instructions.FPToUI,
)


def _module_hot_count(module: Module) -> int | None:
    """The hot count of the module's `ProfileSummary` flag, or None."""
    for named in module.named_metadata:
        if named.name == "llvm.module.flags":
            return profile_hot_count(named.operands)
    return None


def _record_profile_counts(function: MIFunction, llvm_function: Function) -> None:
    """Keep what tells the function's cold blocks, and mark it `COLD` if all
    of them are. A sampled function that makes calls more often than cold
    code does has counts its blocks' frequencies miss: it gets none."""
    entry = function_entry_count(llvm_function.metadata)
    thresholds = profile_thresholds(llvm_function.parent)
    if entry is None or thresholds is None or thresholds.cold_code is None:
        return
    if thresholds.sample and sampled_calls(llvm_function) > thresholds.cold_code:
        return
    function.profile_counts = ProfileCounts(entry, thresholds.cold_code)
    exit_block = function.exit()
    cold = cold_blocks(function)
    if all(block in cold for block in function.blocks if block is not exit_block):
        function.add_property(COLD)


def _strictfp(function: Function) -> bool:
    return any(
        attribute.name == "strictfp" and not attribute.is_string
        for attribute in (
            *(a for group in function.attribute_groups for a in group.attributes),
            *function.attributes,
        )
    )


def _validate_strictfp(function: Function, instruction: Instruction) -> None:
    """A `strictfp` function may change the floating-point environment, so
    it cannot use the operations that assume the default one, which MIR
    folds, moves and shares freely."""
    if isinstance(instruction, _DEFAULT_ENVIRONMENT_FP):
        raise ValueError(
            f"@{function.name}: {type(instruction).__name__} in a strictfp "
            "function; constrained floating point is not supported"
        )


def _validate_lifetime_intrinsic(instruction: Instruction) -> None:
    if not isinstance(instruction, CallBase):
        return
    target = instruction.operands[CallBase.OP_target]
    if not isinstance(target, Function):
        return
    name = target.name
    stems = ("llvm.lifetime.start", "llvm.lifetime.end")
    if not name.startswith(stems):
        return
    arguments = instruction.arguments
    if (
        instruction.type is not typ_void
        or instruction.function_type.variable_arguments
        or len(arguments) not in (1, 2)
    ):
        raise ValueError(f"Invalid lifetime intrinsic {name}")
    pointer_type = arguments[-1].type
    if not isinstance(pointer_type, PointerType):
        raise ValueError(f"Invalid lifetime pointer in {name}")
    if name not in stems and name not in (
        f"{stem}.p{pointer_type.address_space_id}" for stem in stems
    ):
        raise ValueError(f"Invalid lifetime intrinsic {name}")
    if len(arguments) == 2:
        # The older signature carries an immediate i64 byte count.
        size = arguments[0]
        if not isinstance(size, ConstantInt) or size.type != IntegerType(64):
            raise ValueError(f"Invalid lifetime size in {name}")


def _no_code_intrinsic(instruction: Instruction) -> bool:
    return _call_order(instruction) is CallOrder.NONE


def _threadlocal_address(instruction: Instruction) -> bool:
    """`llvm.threadlocal.address(@var)`: the address of the thread-local
    variable `@var` in this thread, which is what `@var` itself transfers to
    (I_ThreadLocal). The call is no operation of its own."""
    if not isinstance(instruction, llvm_instructions.Call):
        return False
    target = instruction.operands[CallBase.OP_target]
    if not isinstance(target, Function) or not target.name.startswith(
        "llvm.threadlocal.address."
    ):
        return False
    arguments = instruction.arguments
    if (
        instruction.bundles
        or len(arguments) != 1
        or getattr(arguments[0], "thread_local_mode", None) is None
    ):
        raise ValueError(f"Invalid {target.name}: needs a thread-local variable")
    return True


def _fixed_entry_alloca(
    instruction: Instruction, entry: BasicBlock, layout: DataLayout
) -> bool:
    """A constant-size alloca of the entry block that a frame slot can hold:
    aligned no more than the stack, or 16 bytes, which most 64-bit ABIs
    keep, where the layout does not say. One aligned beyond it moves the
    stack pointer, which it has to be ordered against."""
    if (
        not isinstance(instruction, Alloca)
        or instruction.parent is not entry
        or instruction.inalloca
        or instruction.swifterror
        or not isinstance(instruction.type, PointerType)
        or instruction.type.address_space_id != 0
    ):
        return False
    alignment = instruction.align or layout.abi_alignment(instruction.allocated_type)
    if alignment > (layout.stack_alignment or 16):
        return False
    count = instruction.operands[Alloca.OP_num_elements]
    return isinstance(count, ConstantInt) and count.value >= 0


def _safe_division(instruction: Instruction) -> bool:
    if not isinstance(
        instruction,
        (
            llvm_instructions.UDiv,
            llvm_instructions.URem,
            llvm_instructions.SDiv,
            llvm_instructions.SRem,
        ),
    ):
        return False
    divisor = instruction.operands[llvm_instructions.BinOp.OP_rhs]
    typ = instruction.type
    if isinstance(typ, VectorType) and isinstance(typ.element_type, IntegerType):
        # Every lane a constant that cannot trap, as LLVM's
        # isSafeToSpeculativelyExecute() takes a vector divisor: nonzero,
        # and for a signed division not -1, whatever the dividend's lanes.
        width = typ.element_type.bits
        mask = (1 << width) - 1
        unsigned = isinstance(
            instruction, (llvm_instructions.UDiv, llvm_instructions.URem)
        )
        return (
            isinstance(divisor, ConstantVector)
            and len(divisor.operands) > 0
            and all(
                isinstance(lane, ConstantInt)
                and lane.value & mask != 0
                and (unsigned or lane.value & mask != mask)
                for lane in divisor.operands
            )
        )
    if not isinstance(typ, IntegerType):
        return False
    width = typ.bits
    if isinstance(divisor, ConstantInt):
        bits = divisor.value & ((1 << width) - 1)
        if bits == 0:
            return False
        if isinstance(instruction, (llvm_instructions.UDiv, llvm_instructions.URem)):
            return True
        if bits != (1 << width) - 1:
            return True
        dividend = instruction.operands[llvm_instructions.BinOp.OP_lhs]
        return isinstance(dividend, ConstantInt) and (
            dividend.value & ((1 << width) - 1)
        ) != 1 << (width - 1)
    # An OR with a nonzero constant bit mask cannot produce zero, regardless
    # of the other input. Keep signed division ordered: it could still see -1.
    if isinstance(
        instruction, (llvm_instructions.UDiv, llvm_instructions.URem)
    ) and isinstance(divisor, llvm_instructions.Or):
        return any(
            isinstance(operand, ConstantInt) and operand.value != 0
            for operand in divisor.operands
        )
    return False


@dataclass(slots=True)
class _Transfer:
    llvm_function: Function
    function: MIFunction
    blocks: dict[BasicBlock, Block]
    values: dict[LLVMValue, Value]
    operations: dict[Instruction, Operation]
    state_out: dict[BasicBlock, Value]
    plan: StatePlan
    joins: dict[StateJoinRef, Value]
    arbitrary_state: Value | None

    def state(self, reference: StateRef) -> Value:
        if isinstance(reference, BasicBlock):
            return self.blocks[reference].arguments[0]
        if isinstance(reference, StateJoinRef):
            known = self.joins.get(reference)
            if known is None:
                known = join_states(
                    self.blocks[reference.block],
                    (self.state(item) for item in reference.inputs),
                )
                self.joins[reference] = known
            return known
        return self.operations[reference].results[-1]

    def value(self, source: LLVMValue) -> Value:
        # Native scalar constants have MIR CSE keys. Other LLVM literals do
        # not choose MIR graph sharing: keep their occurrences explicit for
        # vector lowering and other consumers, independent of LLVM allocation.
        literal = isinstance(source, Constant) and not isinstance(
            source, (ConstantInt, ConstantFP, GlobalValue)
        )
        if not literal:
            known = self.values.get(source)
            if known is not None:
                return known
        if isinstance(source, BasicBlock):
            raise ValueError("block labels are CFG edges, not SSA values")
        if not isinstance(source, (Constant, InlineAsm, MetadataAsValue)):
            raise ValueError(f"No MIR value for {type(source).__name__}")
        operation = None
        if isinstance(source, Constant):
            result = build_constant(self.function, source)
        else:
            entry = self.function.entry()
            operation = Operation(
                _operation_name(source), entry, LLVMSourceProperties(source)
            )
            entry.operations.insert(0, operation)
            result = operation.add_result(LLVMValueType(source.type))
        if not literal:
            self.values[source] = result
        if source.name:
            set_value_name(result, source.name)
        if operation is not None:
            for operand in getattr(source, "operands", ()):
                if not isinstance(operand, BasicBlock):
                    operation.add_operand(self.value(operand))
        return result


def _type_info(value: LLVMValue) -> str | None:
    """The symbol of a type info a clause names; None for null, which
    catches everything."""
    if isinstance(value, ConstantPointerNull):
        return None
    if not isinstance(value, GlobalValue):
        raise ValueError(f"A landingpad clause names {type(value).__name__}")
    return value.name


def _landing_pad_actions(landing_pad: LandingPad) -> LandingPadActions:
    """What a `landingpad` catches, with its type infos by their symbols."""
    clauses: list[LandingPadClause] = []
    for kind, value in zip(landing_pad.clauses, landing_pad.operands, strict=True):
        if kind is LLVMLandingPadClause.CATCH:
            clauses.append(LandingPadClause(ClauseKind.CATCH, (_type_info(value),)))
        elif isinstance(value, ConstantAggregateZero):
            length = getattr(value.type, "num_elements", 0)
            clauses.append(LandingPadClause(ClauseKind.FILTER, (None,) * length))
        elif isinstance(value, ConstantArray):
            clauses.append(
                LandingPadClause(
                    ClauseKind.FILTER, tuple(_type_info(v) for v in value.operands)
                )
            )
        else:
            raise ValueError(f"A landingpad filters {type(value).__name__}")
    return LandingPadActions(landing_pad.cleanup, tuple(clauses))


def _add_landing_pad(
    function: MIFunction,
    block: Block,
    landing: Block,
    landing_pad: LandingPad,
    edge_values: list[Value],
) -> Block:
    """The unwind edge of the invoke ending `block`, into a landing pad of
    its own: where the unwinder lands, with the block's state and the
    exception value as its arguments. The invoke's edge feeds the latter an
    ARBITRARY value, which stands for nothing the invoke computes. The pad
    jumps on to `landing`, the block of the `landingpad`, which several
    invokes may unwind to, with `edge_values`, the state excepted, and the
    exception value behind them."""
    pad = Block(parent=function)
    set_value_name(pad, f"{get_value_name(landing)}.pad")
    set_landing_pad(pad, _landing_pad_actions(landing_pad))
    state = pad.add_argument(type_state)
    typ = LLVMValueType(landing_pad.type)
    exception = pad.add_argument(typ)
    (arbitrary,) = build_values(block, ARBITRARY, (typ,), (), ArbitraryProperties())
    block.add_successor(pad, [edge_values[0], arbitrary])
    build(pad, ops.I_Br, (), ops.BranchProperties())
    pad.add_successor(landing, [state, *edge_values[1:], exception])
    return pad


def _destinations(terminator: Instruction) -> list[BasicBlock]:
    """The successors of `terminator`, in order, an edge each. An
    `indirectbr` that lists a block twice still has one edge to it: the
    address it jumps to is the same."""
    destinations = [
        operand for operand in terminator.operands if isinstance(operand, BasicBlock)
    ]
    if isinstance(terminator, IndirectBr):
        destinations = list(dict.fromkeys(destinations))
    return destinations


def _merged_probabilities(
    terminator: IndirectBr, probabilities: tuple[int, ...] | None
) -> tuple[int, ...] | None:
    """The probabilities of an `indirectbr`'s successors, those of a block
    it lists several times added up, as `_destinations()` gives them."""
    if probabilities is None:
        return None
    merged: dict[BasicBlock, int] = {}
    targets = [
        operand for operand in terminator.operands if isinstance(operand, BasicBlock)
    ]
    for target, probability in zip(targets, probabilities, strict=True):
        merged[target] = merged.get(target, 0) + probability
    return tuple(merged.values())


def _transfer_block_addresses(
    llvm_function: Function, function: MIFunction, blocks: dict[BasicBlock, Block]
) -> None:
    """Record the labels a `blockaddress` names, and mark the blocks an
    `indirectbr` lands in with theirs (mir/block_address.py)."""
    taken = [
        source
        for source in llvm_function.basic_blocks
        if any(isinstance(use.user, BlockAddress) for use in source.uses)
    ]
    if not taken:
        return
    labels = block_address_labels(llvm_function)
    function.block_addresses = tuple(labels[source] for source in taken)
    for source in llvm_function.basic_blocks:
        terminator = source.terminator()
        if not isinstance(terminator, IndirectBr):
            continue
        for destination in _destinations(terminator):
            if destination in taken:
                set_block_address(blocks[destination], labels[destination])


def _merge_indirect_branches(function: MIFunction, sources: list[Block]) -> None:
    """Make every block that `indirectbr`s enter the target of one only.

    An indirect edge cannot be split: the branch lands on its target's
    label, so the moves into the target's arguments happen in the target,
    and two indirect branches entering it would have to leave its arguments
    in the same places. Clang's code never has that shape, as it routes all
    computed gotos of a function through one `indirectbr`; other optimizers
    duplicate them, as interpreters want. The `indirectbr`s of `sources`
    that share a target, directly or through others, are merged into one in
    a dispatch block of their own, as clang emits them: each
    source jumps there with its address and, for every argument of every
    target of the group, the value it passes, or an undefined value for a
    target it does not reach (it cannot jump there). The dispatch block
    jumps indirectly, with the group's targets as its successors, in the
    order they first appear. Post-allocation tail duplication copies the
    dispatch back into the sources (doc/tail_duplication.md)."""
    group_of: dict[Block, int] = {}
    groups: list[list[Block]] = []
    for source in sources:
        joined = sorted(
            {group_of[edge.dest] for edge in source.outs if edge.dest in group_of}
        )
        if not joined:
            group = len(groups)
            groups.append([])
        else:
            group = joined[0]
            for other in joined[1:]:
                groups[group].extend(groups[other])
                groups[other] = []
        groups[group].append(source)
        for member in groups[group]:
            for edge in member.outs:
                group_of[edge.dest] = group
    merged = False
    for members in groups:
        if len(members) > 1:
            _merge_indirect_group(function, sorted(members, key=function.blocks.index))
            merged = True
    if merged:
        _repair_dominance(function)


def _repair_dominance(function: MIFunction) -> None:
    """Give the values whose definitions no longer dominate their uses block
    arguments where the paths meet again (ir/ssa_construction.py).

    A target that one `indirectbr` entered could use what its source's
    dominators define without a phi. Behind the dispatch block, which the
    other sources reach too, that definition may no longer dominate it.
    Every such value is defined again, as undefined, at the start of the
    entry block: a path that did not pass its definition is one the
    program never took to that use. An invoke's result is available only
    behind its normal edge (`_defining_block()`)."""
    tree = compute_dominator_tree(
        function.blocks[0], predecessor_blocks, successor_blocks
    )
    uses: dict[Value, list[tuple[Block, OpOperand | BlockEdgeOperand]]] = {}
    for block in function.blocks:
        operands: list[OpOperand | BlockEdgeOperand] = [
            operand for operation in block.operations for operand in operation.operands
        ]
        operands.extend(operand for edge in block.outs for operand in edge.operands)
        for operand in operands:
            value = operand.value
            if not isinstance(value.type, StateType) and not _dominates_use(
                tree, value, block
            ):
                uses.setdefault(value, []).append((block, operand))
    if not uses:
        return
    construct = SSAConstruct()
    entry = function.blocks[0]
    for index, value in enumerate(uses):
        ssa_write(ssa_values(construct, entry), index, _undefined(function, value.type))
        ssa_write(ssa_values(construct, _defining_block(function, value)), index, value)
    for block in function.blocks:
        ssa_seal_predecessors(ssa_values(construct, block))
    for index, (value, places) in enumerate(uses.items()):
        for block, operand in places:
            operand.set(ssa_read(ssa_values(construct, block), index, value.type))


def _defining_block(function: MIFunction, value: Value) -> Block:
    """The block at whose end `value` exists: its definition's, or for an
    invoke's result the normal destination, which gets a block of its own
    on the normal edge where other edges enter it: the result does not
    exist on the unwind edge (mir/invoke_results.py)."""
    block = value_block(value)
    if not is_invoke_result(value):
        return block
    edge = block.outs[0]
    if len(edge.dest.ins) == 1:
        return edge.dest
    normal = split_edge(function, edge)
    # The state goes through the new block's argument, as in every block.
    state = normal.add_argument(type_state)
    (operand,) = (o for o in edge.operands if isinstance(o.value.type, StateType))
    block.outs[0].add_operand(operand.value)
    operand.set(state)
    build(normal, ops.I_Br, (), ops.BranchProperties())
    return normal


def _undefined(function: MIFunction, typ: Type) -> Value:
    """An undefined value of the MIR type `typ` of an LLVM value."""
    assert isinstance(typ, LLVMValueType)
    return build_undef(function, typ.llvm_type)


def _dominates_use(tree: DominatorTree[Block], value: Value, block: Block) -> bool:
    """Whether `value` is available in `block`: defined there or in a block
    that dominates it. Unreachable code is left alone."""
    defining = value_block(value)
    if defining is block or defining not in tree.nodes or block not in tree.nodes:
        return True
    if is_invoke_result(value):
        return invoke_result_reaches(tree, defining, block)
    return tree.dominates(defining, block)


def _merge_indirect_group(function: MIFunction, members: list[Block]) -> None:
    """One dispatch block for the `indirectbr`s ending `members`.

    Where every member reads its target from memory as its last effect, the
    read moves into the dispatch, and with it the pure operations that only
    compute its address, as far as all members compute it alike: what
    differs between them (the opcode) goes on the edges, what they share
    (the table) is used in place. The dispatch then has the read next to
    its jump, which selection makes the jump's memory operand."""
    targets: list[Block] = []
    for member in members:
        for edge in member.outs:
            if edge.dest not in targets:
                targets.append(edge.dest)
    dispatch = Block(parent=function)
    set_value_name(dispatch, "indirectbr.dispatch")
    function.blocks.insert(function.blocks.index(members[-1]) + 1, dispatch)
    state = dispatch.add_argument(type_state)
    loads = [_sinkable_target_load(member) for member in members]
    first = loads[0]
    read: _Sunk | None = None
    if first is not None and all(
        load is not None and load.properties == first.properties for load in loads
    ):
        read = _unify_sunk(
            [load.results[0] for load in loads if load is not None], root=True
        )
    if read is None:
        leaves = [[member.terminator().operands[0].value for member in members]]
    else:
        leaves = _sunk_leaves(read)
    # A leaf all members share is used as it is; any other is an argument.
    leaf_values: list[Value] = [
        values[0]
        if all(value is values[0] for value in values)
        else dispatch.add_argument(values[0].type)
        for values in leaves
    ]
    slots: dict[Block, list[Value]] = {
        target: [
            dispatch.add_argument(argument.type) for argument in target.arguments[1:]
        ]
        for target in targets
    }
    sums = [0] * len(targets)
    known = profiled = True
    for position, member in enumerate(members):
        terminator = member.terminator()
        edges = {edge.dest: edge for edge in member.outs}
        probabilities = successor_probabilities(member)
        if probabilities is None:
            known = False
        else:
            for edge, probability in zip(member.outs, probabilities, strict=True):
                sums[targets.index(edge.dest)] += probability
        profiled = profiled and has_profiled_probabilities(member)
        values = [member.outs[0].operands[0].value]
        values.extend(
            values_of[position]
            for values_of, leaf in zip(leaves, leaf_values, strict=True)
            if leaf.owner is dispatch
        )
        for target in targets:
            edge = edges.get(target)
            for number, argument in enumerate(target.arguments[1:], start=1):
                values.append(
                    edge.operands[number].value
                    if edge is not None
                    else _undefined(function, argument.type)
                )
        for edge in list(member.outs):
            remove_edge(edge)
        invalidate_operation(terminator)
        load = loads[position]
        if read is not None and load is not None:
            # Nothing after the read writes: it may as well happen in the
            # dispatch, after all of the member's effects.
            read_state, before = load.results[1], load.operands[1].value
            replace_uses_with(read_state, before)
            values = [before if value is read_state else value for value in values]
            _remove_sunk(read, position)
        build(member, ops.I_Br, (), ops.BranchProperties())
        member.add_successor(dispatch, values)
        set_successor_probabilities(member, None)
    if read is None:
        target_address = leaf_values[0]
    else:
        # The target's read, after the members' effects.
        target_address, state = _build_sunk(dispatch, read, iter(leaf_values), state)
    build(dispatch, ops.I_IndirectBr, (target_address,), MIOperationProperties())
    for target in targets:
        dispatch.add_successor(target, [state, *slots[target]])
    if known:
        # The sources' odds, each source counted alike.
        merged = [total // len(members) for total in sums]
        merged[merged.index(max(merged))] += (1 << 31) - sum(merged)
        set_successor_probabilities(dispatch, tuple(merged), profiled=profiled)


@dataclass(slots=True)
class _Sunk:
    """A position of the target's computation that every member has: the
    operation of each member there (the load at the root, pure operations
    below it), or the member values that become leaves (`operations` empty)."""

    operations: list[Operation]
    values: list[Value]
    children: list[_Sunk]
    # What the dispatch's copy is, kept apart from the members' operations,
    # which are gone by the time it is built.
    name: MIOperationName | None = None
    properties: MIOperationProperties | None = None
    type: Type | None = None


def _unify_sunk(values: list[Value], *, root: bool = False) -> _Sunk:
    """The computation of `values`, one per member, as far as the members
    agree (`_sinks()`). The `root` is the members' target loads."""
    owners = [value.owner for value in values]
    first = owners[0]
    if not isinstance(first, Operation) or not all(
        _sinks(owner, value, first, root)
        for owner, value in zip(owners, values, strict=True)
    ):
        return _Sunk([], values, [])
    assert isinstance(first.name, MIOperationName)
    operations = [owner for owner in owners if isinstance(owner, Operation)]
    arity = len(first.operands) - 1 if root else len(first.operands)
    children = [
        _unify_sunk([operation.operands[number].value for operation in operations])
        for number in range(arity)
    ]
    return _Sunk(
        operations,
        values,
        children,
        first.name,
        copy.copy(first.props(MIOperationProperties)),
        first.results[0].type,
    )


def _sinks(owner: object, value: Value, first: Operation, root: bool) -> bool:
    """Whether a member's operation joins the dispatch's copy of `first`:
    the same operation, properties, operand count and result type, and its
    value the operation's result. Below the root, only a pure operation
    (without state) whose result only the position above reads, and none
    that reads a load, which stays next to the load to be folded into it
    (`movslq (%r9), %rax`)."""
    if not (
        isinstance(owner, Operation)
        and (owner.name is ops.I_Load) is root
        and owner.name is first.name
        and owner.properties == first.properties
        and len(owner.operands) == len(first.operands)
        and owner.results[0].type == first.results[0].type
        and value is owner.results[0]
    ):
        return False
    if root:
        return True
    return (
        len(owner.results) == 1
        and len(value.uses) == 1
        and not any(
            isinstance(operand.value.type, StateType)
            or (
                isinstance(operand.value.owner, Operation)
                and operand.value.owner.name is ops.I_Load
            )
            for operand in owner.operands
        )
    )


def _sunk_leaves(node: _Sunk) -> list[list[Value]]:
    """The member values the sunk computation reads, in building order."""
    if not node.operations:
        return [node.values]
    return [leaf for child in node.children for leaf in _sunk_leaves(child)]


def _build_sunk(
    dispatch: Block, node: _Sunk, leaves: Iterator[Value], state: Value
) -> tuple[Value, Value]:
    """The computation of `node` in `dispatch`; for the root, the load, also
    its state, else `state` unchanged."""
    if not node.operations:
        return next(leaves), state
    assert node.name is not None and node.type is not None
    assert node.properties is not None
    operation = build(
        dispatch,
        node.name,
        (_build_sunk(dispatch, child, leaves, state)[0] for child in node.children),
        copy.copy(node.properties),
    )
    result = operation.add_result(node.type)
    if node.name is ops.I_Load:
        operation.add_operand(state)
        state = operation.add_result(type_state)
    return result, state


def _remove_sunk(node: _Sunk, member: int) -> None:
    """Remove the operations of `member` that the dispatch now performs."""
    if not node.operations:
        return
    invalidate_operation(node.operations[member])
    for child in node.children:
        _remove_sunk(child, member)


def _sinkable_target_load(member: Block) -> Operation | None:
    """The read of the address the `indirectbr` ending `member` jumps to, if
    it can move into a dispatch block: a plain load in `member` whose value
    only the jump reads, after which nothing in `member` writes (its state
    goes to the edges, directly or through a state join only they read)."""
    target = member.terminator().operands[0].value
    load = target.owner
    if (
        not isinstance(load, Operation)
        or load.block is not member
        or not unordered_load(load)
        or len(target.uses) != 1
        or len(load.results) != 2
        or len(load.operands) != 2
        or load.results[1].type is not type_state
    ):
        return None
    edge_states = {edge.operands[0] for edge in member.outs}
    for use in load.results[1].uses:
        if use in edge_states:
            continue
        join = use.owner if isinstance(use, OpOperand) else None
        if (
            not isinstance(join, Operation)
            or join.name is not STATE_JOIN
            or join.block is not member
            or any(other not in edge_states for other in join.results[0].uses)
        ):
            return None
    return load


def _index_phi_inputs(phi: Phi) -> dict[LLVMValue, list[LLVMValue]]:
    """Index each predecessor's inputs in LLVM operand order."""
    incoming: dict[LLVMValue, list[LLVMValue]] = {}
    for i in range(0, len(phi.operands), 2):
        incoming.setdefault(phi.operands[i + 1], []).append(phi.operands[i])
    return incoming


def _phi_input(phi: Phi, matches: Sequence[LLVMValue], occurrence: int) -> LLVMValue:
    if len(matches) == 1:
        return matches[0]
    if occurrence >= len(matches):
        # Some parsed test inputs contain a dead, malformed phi with no input
        # on a real predecessor.  An unspecified incoming value is undefined.
        if phi.uses:
            raise ValueError("Missing incoming value for live phi")
        return phi.parent.parent.parent.constants.undef(phi.type)
    return matches[occurrence]


def instruction_attributes(
    operation: Operation, instruction: Instruction, alias_facts: AliasFactPool
) -> dict[str, Any]:
    """What MIR keeps of the fields of `instruction`, which llvm2mir made
    `operation` from: what the parser reads back from their printed form.

    An operation made from an instruction of another kind, such as an `add`
    lowered from an intrinsic call, keeps none of its fields. Of the
    metadata, what passes interpret becomes attributes: `unpredictable`,
    `nonnull`, and the pairs of `!range` as `range`.
    """
    result: dict[str, Any] = {}
    if LLVM_TO_GENERIC.get(type(instruction)) is operation.name or (
        isinstance(instruction, CallBase) and operation.name in ops.SPECIAL_CALLS
    ):
        result = {
            f.name: getattr(instruction, f.name)
            for f in fields(instruction)
            if f.name not in OMIT_FIELDS
        }
        groups: list[AttributeGroup] = getattr(instruction, "attribute_groups", [])
        if groups:
            result["attributes"] = tuple(result.get("attributes", ())) + tuple(
                a for group in groups for a in group.attributes
            )
    memory_access = isinstance(operation.name, MIOperationName) and issubclass(
        operation.name.properties_type, ops.MemoryAccessProperties
    )
    for kind, node in instruction.metadata:
        if kind == MD_UNPREDICTABLE:
            result["unpredictable"] = True
        elif kind == MD_NONNULL:
            result["nonnull"] = True
        elif kind == MD_RANGE and (pairs := _range_pairs(node)) is not None:
            result["range"] = pairs
        elif memory_access and kind == MD_TBAA:
            result["tbaa"] = alias_facts.tag_from_node(node)
        elif memory_access and kind == MD_ALIAS_SCOPE:
            result["alias_scopes"] = alias_facts.scopes_from_node(node)
        elif memory_access and kind == MD_NOALIAS:
            result["noalias_scopes"] = alias_facts.scopes_from_node(node)
    if (
        isinstance(operation.name, MIOperationName)
        and issubclass(operation.name.properties_type, CallProperties)
        and not any(result.get("argument_attributes", ()))
    ):
        result.pop("argument_attributes", None)
    return {
        key: value
        for key, value in result.items()
        if not is_default_attribute(key, value)
    }


def _range_pairs(node: object) -> tuple[int, ...] | None:
    """The bounds of `!range !{iN lower, iN upper, ...}`, in order."""
    if not isinstance(node, MDTuple):
        return None
    bounds = []
    for operand in node.operands:
        if not isinstance(operand, ValueAsMetadata) or not isinstance(
            operand.value, ConstantInt
        ):
            return None
        bounds.append(operand.value.value)
    return tuple(bounds)


def llvm2mir(
    llvm_function: Function,
    *,
    parallel_loads: bool = True,
    constant_load_state: bool = True,
    pure_call_state: bool = True,
    safe_div_state: bool = True,
    fixed_alloca_state: bool = True,
    no_code_intrinsic_state: bool = True,
    parallel_read_calls: bool = True,
    parallel_memory_free_intrinsics: Container[str] = (),
    module: MIModule | None = None,
    kept_attribute: Callable[[str], bool] | None = None,
    section_prefix: Callable[[Function, MIFunction], str | None] | None = None,
    simplify: bool = False,
    probes: Mapping[BasicBlock, tuple[PseudoProbe, ...]] | None = None,
) -> MIFunction:
    """Copy a defined LLVM function into unscheduled MIR with planned state,
    added to `module` if one is given. Of the function attributes, MIR keeps
    those whose name `kept_attribute` accepts, by default all. Infinite loops
    receive never-taken exits before the completed MIR is returned. With
    `simplify`, which the pipeline sets, what InstSimplify's rules replace
    is not left in the MIR (`simplify_transferred()`); without it the MIR
    keeps the LLVM function's shape, as tests that build their inputs
    with the transfer need. `probes` are the blocks' pseudo probes if they
    were taken off the function already (isel/pseudo_probes.py)."""
    if not llvm_function.basic_blocks:
        raise ValueError("Cannot transfer a function declaration")
    if probes is None:
        probes = detach_pseudo_probes(llvm_function)
    call_probes = CallProbes() if has_pseudo_probes(llvm_function.parent) else None
    receivers = lower_builtin_sjlj(llvm_function)
    strictfp = _strictfp(llvm_function)
    for block in llvm_function.basic_blocks:
        for instruction in block:
            _validate_lifetime_intrinsic(instruction)
            if strictfp:
                _validate_strictfp(llvm_function, instruction)
    layout = llvm_function.parent.data_layout
    plan = compute_state_plan(
        llvm_function,
        parallel_loads=parallel_loads,
        independent=lambda instruction: (
            (constant_load_state and _constant_global_load(instruction, layout))
            or (pure_call_state and _state_free_call(instruction))
            or (safe_div_state and _safe_division(instruction))
        ),
        unordered=lambda instruction: (
            constant_load_state and _constant_global_based_load(instruction)
        ),
        transparent=lambda instruction: (
            (
                fixed_alloca_state
                and _fixed_entry_alloca(
                    instruction,
                    llvm_function.basic_blocks[0],
                    layout,
                )
            )
            or (no_code_intrinsic_state and _no_code_intrinsic(instruction))
            or is_debug_instruction(instruction)
            or _threadlocal_address(instruction)
        ),
        parallel_read=lambda instruction: (
            parallel_read_calls
            and _parallel_read_call(instruction, parallel_memory_free_intrinsics)
        ),
        extra_ordered=lambda instruction: isinstance(instruction, Alloca),
    )
    function = MIFunction(None)
    function.name = llvm_function.name
    function.declaration = llvm_function
    function.attributes = tuple(
        attribute
        for attribute in (
            *(a for group in llvm_function.attribute_groups for a in group.attributes),
            *llvm_function.attributes,
        )
        if kept_attribute is None or kept_attribute(attribute.name)
    )
    function.debug = function_debug(llvm_function)
    personality = llvm_function.personality
    assert personality is None or isinstance(personality, Constant)
    function.personality = personality
    # A count of 0 means training never entered the function: its branches
    # carry no profile weights, only the static estimate.
    entry_count = function_entry_count(llvm_function.metadata)
    if entry_count == 0:
        function.add_property(NEVER_ENTERED)
    elif entry_count is not None:
        function.add_property(PROFILED)
        hot_count = _module_hot_count(llvm_function.parent)
        if hot_count is not None and entry_count >= hot_count:
            function.add_property(HOT_ENTRY)
    if module is not None:
        module.add(function)
    blocks: dict[BasicBlock, Block] = {}
    for index, source in enumerate(llvm_function.basic_blocks):
        block = Block(parent=function)
        set_value_name(block, source.name or ("entry" if index == 0 else f"bb{index}"))
        set_block_probes(block, probes.get(source, ()))
        function.blocks.append(block)
        blocks[source] = block
    exit_block = Block(parent=function)
    set_value_name(
        exit_block,
        "exit" if "exit" not in function.block_names else "abi_exit",
    )
    function.blocks.append(exit_block)

    values: dict[LLVMValue, Value] = {}
    operations: dict[Instruction, Operation] = {}
    transfer = _Transfer(
        llvm_function, function, blocks, values, operations, {}, plan, {}, None
    )
    phi_inputs: dict[
        BasicBlock, list[tuple[Phi, dict[LLVMValue, list[LLVMValue]]]]
    ] = {}
    landing_pads: dict[BasicBlock, LandingPad] = {}
    for source in llvm_function.basic_blocks:
        block = blocks[source]
        block.add_argument(type_state)
        # A landingpad is an input of its block as its phis are: the pad
        # of each invoke that unwinds here passes on what the unwinder set.
        for instruction in source:
            if not isinstance(instruction, (Phi, LandingPad)):
                continue
            if isinstance(instruction, Phi):
                phi_inputs.setdefault(source, []).append(
                    (instruction, _index_phi_inputs(instruction))
                )
            else:
                landing_pads.setdefault(source, instruction)
            argument = block.add_argument(LLVMValueType(instruction.type))
            values[instruction] = argument
            if instruction.name:
                set_value_name(argument, instruction.name)
    entry = function.entry()
    for source in llvm_function.arguments:
        argument = entry.add_argument(LLVMValueType(source.type))
        values[source] = argument
        if source.name:
            set_value_name(argument, source.name)
    exit_block.add_argument(type_state)
    function_type = llvm_function.value_type
    assert isinstance(function_type, FunctionType)
    if function_type.return_type is not typ_void:
        exit_block.add_argument(LLVMValueType(function_type.return_type))

    if plan.independent:
        (transfer.arbitrary_state,) = build_values(
            entry, ARBITRARY_STATE, (type_state,), (), MIOperationProperties()
        )

    # Make all definitions first so forward references and loops can be wired.
    # The source payload is temporary until operands and typed properties exist.
    for source in llvm_function.basic_blocks:
        block = blocks[source]
        for instruction in source:
            if isinstance(instruction, (Phi, LandingPad)) or is_debug_instruction(
                instruction
            ):
                continue
            if _threadlocal_address(instruction):
                assert isinstance(instruction, CallBase)
                values[instruction] = transfer.value(instruction.arguments[0])
                continue
            operation = Operation(
                _operation_name(instruction), block, LLVMSourceProperties(instruction)
            )
            block.operations.append(operation)
            operations[instruction] = operation
            if instruction.type is not typ_void:
                result = operation.add_result(LLVMValueType(instruction.type))
                values[instruction] = result
                if instruction.name:
                    set_value_name(result, instruction.name)
            if (
                _effectful(instruction)
                and instruction not in plan.transparent
                and not (
                    instruction in plan.independent and _safe_division(instruction)
                )
            ):
                operation.add_result(type_state)

    # Copy data dependencies, then resolve planned state references. The list
    # order is only storage order: SCHEDULED is deliberately absent.
    for source in llvm_function.basic_blocks:
        for instruction in source:
            if isinstance(instruction, Phi) or instruction not in operations:
                continue
            operation = operations[instruction]
            # Returns carry their data on the ABI exit edge only.
            for operand_number, operand in enumerate(
                () if isinstance(instruction, Return) else instruction.operands
            ):
                if not isinstance(operand, BasicBlock) and not (
                    operation.name in ops.SPECIAL_CALLS and operand_number == 0
                ):
                    operation.add_operand(transfer.value(operand))
            if _effectful(instruction) and instruction not in plan.transparent:
                if instruction in plan.independent:
                    assert transfer.arbitrary_state is not None
                    operation.add_operand(transfer.arbitrary_state)
                else:
                    operation.add_operand(transfer.state(plan.inputs[instruction]))
            elif (
                instruction.is_terminator
                and not any(
                    isinstance(operand, BasicBlock) for operand in instruction.operands
                )
                and not isinstance(instruction, Return)
            ):
                # Edge-less exits must keep all preceding effects live.
                operation.add_operand(transfer.state(plan.inputs[instruction]))
        terminator = source.terminator()
        transfer.state_out[source] = (
            operations[terminator].results[-1]
            if _effectful(terminator)
            else transfer.state(plan.ends[source])
        )

    _transfer_block_addresses(llvm_function, function, blocks)
    unwind_pads: dict[Block, list[Block]] = {}
    for source in llvm_function.basic_blocks:
        block = blocks[source]
        terminator = source.terminator()
        destinations = _destinations(terminator)
        if isinstance(terminator, Return):
            values_on_edge = [transfer.state_out[source]]
            if terminator.operands:
                values_on_edge.append(transfer.value(terminator.operands[0]))
            block.add_successor(exit_block, values_on_edge)
        occurrences: dict[BasicBlock, int] = {}
        for destination in destinations:
            occurrence = occurrences.get(destination, 0)
            occurrences[destination] = occurrence + 1
            edge_values = [transfer.state_out[source]]
            for phi, incoming in phi_inputs.get(destination, ()):
                edge_values.append(
                    transfer.value(
                        _phi_input(phi, incoming.get(source, ()), occurrence)
                    )
                )
            landing_pad = landing_pads.get(destination)
            if landing_pad is None:
                block.add_successor(blocks[destination], edge_values)
            else:
                assert isinstance(terminator, Invoke)
                landing = blocks[destination]
                pad = _add_landing_pad(
                    function, block, landing, landing_pad, edge_values
                )
                unwind_pads.setdefault(landing, []).append(pad)
    if unwind_pads:
        # As with successive insertions before the destination, keep each
        # destination's pads in the order its invokes were transferred.
        ordered = []
        for block in function.blocks:
            ordered.extend(unwind_pads.get(block, ()))
            ordered.append(block)
        function.blocks[:] = ordered
    # The successors in the order of the IR's, which the edges keep.
    weighted: set[BasicBlock] = set()
    for source, probabilities in llvm_branch_probabilities(
        llvm_function, weighted
    ).items():
        terminator = source.terminator()
        if isinstance(terminator, IndirectBr):
            probabilities = _merged_probabilities(terminator, probabilities)
        set_successor_probabilities(
            blocks[source], probabilities, profiled=source in weighted
        )
    for source, block in blocks.items():
        set_irr_loop_weight(block, irr_loop_header_weight(source.terminator().metadata))
    # What MIR keeps of each instruction is a copy of its fields, never the
    # instruction itself: the attributes the parser reads back from their
    # printed form (doc/mir_self_contained.md).
    alias_facts = (
        module.alias_fact_pool
        if module is not None
        else llvm_function.parent.alias_fact_pool
    )
    for instruction, operation in operations.items():
        source = operation.properties
        assert isinstance(source, LLVMSourceProperties)
        attributes = instruction_attributes(operation, instruction, alias_facts)
        properties = (
            build_call_properties(operation.name, attributes)
            if isinstance(operation.name, MIOperationName)
            and issubclass(operation.name.properties_type, CallProperties)
            else ops.generic_properties(operation.name, attributes)
        )
        if isinstance(instruction, Select):
            # For the branch a select may become, while its LLVM condition is
            # at hand.
            assert isinstance(properties, ops.SelectProperties)
            properties.probabilities = select_probabilities(instruction)
            weights = branch_weights(instruction.metadata)
            properties.profiled = weights is not None and len(weights) == 2
        if operation.name in ops.SPECIAL_CALLS:
            target = instruction.operands[0]
            assert isinstance(target, (Function, InlineAsm))
            assert isinstance(properties, CallProperties)
            properties = callee_properties(target, properties)
        operation.properties = properties
        if call_probes is not None and has_call_probe(operation):
            set_call_probe(operation, call_probes.probe(instruction))
    if receivers:
        # A `__builtin_longjmp` jumps to the address of its receiver.
        labels = block_address_labels(llvm_function)
        for receiver in receivers:
            set_block_address(blocks[receiver], labels[receiver])
    add_abnormal_edges(function, [blocks[receiver] for receiver in receivers])
    # After the instructions' properties: the merged indirectbrs are gone.
    _merge_indirect_branches(
        function,
        [
            blocks[source]
            for source in llvm_function.basic_blocks
            if isinstance(source.terminator(), IndirectBr)
        ],
    )
    # LLVM IR may hold blocks nothing reaches; MIR has none
    # (mir/unreachable.py). After the abnormal edges and the merged
    # indirect branches, which reach blocks too.
    remove_unreachable_blocks(function)
    end_infinite_loops(function)
    if simplify:
        simplify_transferred(function, llvm_function)
    function.generic_phase = GenericPhase.TRANSFERRED
    _record_profile_counts(function, llvm_function)
    if section_prefix is not None:
        function.section_prefix = section_prefix(llvm_function, function)
    return function
