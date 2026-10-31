"""Operation names, value types, and properties for generic MIR.

The first frontend happens to map most LLVM instructions to these names.
Register constraints and target instructions arrive in later phases. Semantic
types and source records retain LLVM information required by those phases;
SSA operands and control flow belong to MIR.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field, replace
from typing import Any

from ir.ir import KEEP, TERMINATOR, Operation, OperationName, Trait
from llvm_ir import instructions as llvm_instructions
from llvm_ir.attributes import Attribute
from llvm_ir.constants import Constant, ConstantFP, ConstantInt, PoisonValue, UndefValue
from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    AtomicOrdering,
    LandingPadClause,
    OperandBundle,
    Predicate,
    TailCallKind,
)
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, IntegerType, PointerType
from llvm_ir.types import Type as LLVMType
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.values import Value as LLVMValue
from llvm_ir.visibility import Visibility
from mir.block_address import BLOCK_ADDRESS_BRANCH
from mir.jump_table import JUMP_TABLE_DISPATCH
from mir.mioperation import MIOperationName, MIOperationProperties, RegisterValueType
from mir.module_data import constant_globals
from mir.symbol import SymbolName

from .abi_extensions import ABIExtension


@dataclass(slots=True, unsafe_hash=True)
class IConstProperties(MIOperationProperties):
    """Signed integer value to materialize in the result's carrier type.

    Narrow iN constants retain their signed source value (i1 stays 0 or 1),
    making their carrier extension explicit without an LLVM constant payload.
    """

    value: int


@dataclass(slots=True, unsafe_hash=True)
class FConstProperties(MIOperationProperties):
    """Exact encoding; the result type identifies the floating-point format."""

    bits: int


@dataclass(slots=True)
class LLVMSourceProperties(MIOperationProperties):
    """Information not represented by MIR's SSA operands and CFG edges."""

    value: LLVMValue = field(repr=False)

    def symbol_references(
        self, _kind: OperationName
    ) -> Iterable[GlobalValue | SymbolName]:
        """The globals of a payload."""
        if isinstance(self.value, Constant):
            yield from constant_globals(self.value)


@dataclass(slots=True)
class GenericAttributes(MIOperationProperties):
    attributes: dict[str, Any] = field(default_factory=dict)
    source: object = field(default=None, repr=False)
    #: The operation the attributes were parsed for. Like an LLVM
    #: instruction's fields, they say nothing about an operation of another
    #: kind that a pass builds on them.
    kind: OperationName | None = field(default=None, repr=False)

    def symbol_references(
        self, kind: OperationName
    ) -> Iterable[GlobalValue | SymbolName]:
        """The globals that the attributes of an operation of `kind` name,
        as the printer writes them: those kept for that kind or for any,
        objects in constants and names in `symbol`."""
        attributes: GenericAttributes | object = self
        while isinstance(attributes, GenericAttributes):
            if attributes.kind is None or attributes.kind is kind:
                for key, value in attributes.attributes.items():
                    if key == "symbol" and isinstance(value, str):
                        yield SymbolName(value)
                    else:
                        yield from constant_globals(value)
            attributes = attributes.source


@dataclass(slots=True)
class CastProperties(MIOperationProperties):
    """Cast promises and the optional width chosen during scalar legalization.

    The SSA operand and result carry the source and destination types. Flags
    use LLVM's instruction flag bits (fast math, nneg, nsw/nuw); value facts
    retain the metadata already carried by generic MIR. No origin chain or
    attribute dictionary is needed.
    """

    flags: int = 0
    operation_bits: int | None = None
    nonnull: bool = False
    range: tuple[int, ...] | None = None
    unpredictable: bool = False


@dataclass(slots=True)
class BinOpProperties(MIOperationProperties):
    """Arithmetic, bitwise and shift flags, width and retained value facts.

    The opcode determines which LLVM flag bits are valid. Integer operations
    may also record their legalized computation width; operand/result types
    carry the semantic types. Properties contain no provenance or dictionary.
    """

    flags: int = 0
    operation_bits: int | None = None
    nonnull: bool = False
    range: tuple[int, ...] | None = None
    unpredictable: bool = False


@dataclass(slots=True)
class CompareProperties(MIOperationProperties):
    """A required LLVM predicate with comparison flags and an optional width.

    Integer and floating-point comparisons share the existing Predicate enum;
    their opcodes determine which predicates and flags apply. SSA operands
    carry the compared types. No dictionary or origin chain is retained.
    """

    pred: Predicate
    flags: int = 0
    operation_bits: int | None = None
    nonnull: bool = False
    range: tuple[int, ...] | None = None
    unpredictable: bool = False


@dataclass(slots=True)
class SelectProperties(MIOperationProperties):
    """Fast-math flags and hints for a branch on the condition, true first."""

    flags: int = 0
    probabilities: tuple[int, ...] | None = None
    unpredictable: bool = False


@dataclass(slots=True)
class FNegProperties(MIOperationProperties):
    """LLVM fast-math promises on an exact floating-point sign flip."""

    flags: int = 0


@dataclass(slots=True)
class BranchProperties(MIOperationProperties):
    """Branch hints; conditions, cases and successors live in operands/edges.

    Edge probabilities belong to MIBlockProperties rather than this record.
    """

    unpredictable: bool = False


@dataclass(slots=True)
class IndicesProperties(MIOperationProperties):
    """A constant aggregate index path, or one index selecting an integer limb."""

    indices: tuple[int, ...]


@dataclass(slots=True)
class LandingPadProperties(MIOperationProperties):
    """LLVM clause kinds paired with SSA operands, and the cleanup marker."""

    clauses: tuple[LandingPadClause, ...]
    cleanup: bool = False


@dataclass(slots=True)
class CatchSwitchProperties(MIOperationProperties):
    """Whether all outgoing edges are handlers, with no local unwind edge."""

    unwinds_to_caller: bool = False


@dataclass(slots=True)
class GetElementPtrProperties(MIOperationProperties):
    """The LLVM source element type and GEP-specific wrap promises."""

    source_element_type: LLVMType
    inbounds: bool = False
    nusw: bool = False
    nuw: bool = False


@dataclass(slots=True)
class AllocaProperties(MIOperationProperties):
    """Allocated element type, alignment and stack-allocation promises."""

    allocated_type: LLVMType
    align: int = 0
    inalloca: bool = False
    swifterror: bool = False
    dynamic_size_lowered: bool = False


@dataclass(slots=True)
class MemoryAccessProperties(MIOperationProperties):
    """Load/store access attributes and an optional legalized memory width."""

    align: int = 0
    volatile: bool = False
    ordering: AtomicOrdering | None = None
    sync_scope: bytes | None = None
    memory_bits: int | None = None


@dataclass(slots=True)
class LoadProperties(MemoryAccessProperties):
    elementwise: bool = False
    nonnull: bool = False
    range: tuple[int, ...] | None = None
    unpredictable: bool = False


@dataclass(slots=True)
class StoreProperties(MemoryAccessProperties):
    pass


@dataclass(slots=True)
class GatherProperties(MIOperationProperties):
    """Lane address scale and alignment of the selected masked accesses."""

    scale: int
    align: int = 0


@dataclass(slots=True, kw_only=True)
class AtomicAccessProperties(MIOperationProperties):
    """The alignment, volatility and synchronization scope of an atomic access."""

    align: int = 0
    volatile: bool = False
    sync_scope: bytes | None = None


@dataclass(slots=True)
class AtomicCmpXchgProperties(AtomicAccessProperties):
    """Required LLVM success/failure orderings and the weak-exchange marker."""

    success_ordering: AtomicOrdering
    failure_ordering: AtomicOrdering
    weak: bool = False


@dataclass(slots=True)
class AtomicRMWProperties(AtomicAccessProperties):
    """An LLVM RMW operation spelling, ordering, and per-element atomicity."""

    operation: str
    ordering: AtomicOrdering
    elementwise: bool = False


@dataclass(slots=True)
class FenceProperties(MIOperationProperties):
    """The LLVM ordering and synchronization scope of a memory barrier."""

    ordering: AtomicOrdering
    sync_scope: bytes | None = None


@dataclass(slots=True)
class CallProperties(MIOperationProperties):
    """Shared call metadata, materialized without a dictionary or origin chain."""

    function_type: FunctionType = field(kw_only=True)
    # Builders and parsing fill an omitted count once the operands exist.
    num_arguments: int = -1
    calling_convention: int = 0
    tail_kind: TailCallKind = TailCallKind.NONE
    flags: int = 0
    attributes: tuple[Attribute, ...] = ()
    argument_attributes: tuple[tuple[Attribute, ...], ...] = ()
    return_attributes: tuple[Attribute, ...] = ()
    callee_return_attributes: tuple[Attribute, ...] = ()
    callee_argument_attributes: tuple[tuple[Attribute, ...], ...] = ()
    bundles: tuple[OperandBundle, ...] = ()
    forwards_variadic_arguments: bool = False
    runtime_call: bool = False
    nonnull: bool = False
    range: tuple[int, ...] | None = None
    unpredictable: bool = False


@dataclass(slots=True)
class BuiltinCallProperties(CallProperties):
    callee_name: str = field(kw_only=True)


@dataclass(slots=True)
class InlineAsmCallProperties(CallProperties):
    asm_string: bytes = field(kw_only=True)
    constraints: bytes = field(kw_only=True)
    side_effects: bool = False
    align_stack: bool = False
    intel_dialect: bool = False
    can_unwind: bool = False


def _name(
    name: str,
    traits: Sequence[Trait] = (),
    *,
    properties_type: type = MIOperationProperties,
) -> MIOperationName:
    # Generic operands use semantic types rather than fixed register specs.
    result = MIOperationName(name, None, properties_type, [], namespace="generic")
    result.traits.update(traits)
    return result


# Use the frontend's flag table as the single definition of legal promises.
BINOP_ALLOWED_FLAGS: dict[OperationName, int] = {}


def _binop(name: str, llvm_kind: type[llvm_instructions.BinOp]) -> MIOperationName:
    opcode = _name(name, properties_type=BinOpProperties)
    BINOP_ALLOWED_FLAGS[opcode] = llvm_instructions.ALLOWED_FLAGS.get(llvm_kind, 0)
    return opcode


I_Alloca = _name("alloca", properties_type=AllocaProperties)
I_Return = _name("return", (TERMINATOR,))
I_Unreachable = _name("unreachable", (TERMINATOR,))
I_Br = _name("br", (TERMINATOR,), properties_type=BranchProperties)
I_Switch = _name("switch", (TERMINATOR,), properties_type=BranchProperties)
# The index is in range; entries in the block's MIJumpTable name successor slots.
I_JumpTable = _name("jump_table", (TERMINATOR, JUMP_TABLE_DISPATCH))
# Integer bit test, returning i1. The index is taken modulo the word width.
I_BitTest = _name("bit_test")
# Reverse bytes within the logical integer width, independently of its carrier.
I_BSwap = _name("bswap")
I_Load = _name("load", properties_type=LoadProperties)
# A masked gather the target selects as it is (isel/gather.py): lane i loads
# from `base + sext(index[i]) * scale` where the mask is set.
I_Gather = _name("gather", properties_type=GatherProperties)
I_Store = _name("store", properties_type=StoreProperties)
MEMORY_OPERATIONS = frozenset((I_Load, I_Store))
I_AtomicCmpXchg = _name("atomic_cmp_xchg", properties_type=AtomicCmpXchgProperties)
I_AtomicRMW = _name("atomic_rmw", properties_type=AtomicRMWProperties)
I_Fence = _name("fence", properties_type=FenceProperties)
ATOMIC_ACCESS_OPERATIONS = frozenset((I_AtomicCmpXchg, I_AtomicRMW))
I_DbgRecord = _name("dbg_record", properties_type=GenericAttributes)
I_Call = _name("call", properties_type=CallProperties)
I_BuiltinCall = _name("builtin_call", properties_type=BuiltinCallProperties)
I_InlineAsmCall = _name("inline_asm_call", properties_type=InlineAsmCallProperties)
I_BuiltinCallBr = _name(
    "builtin_call_br", (TERMINATOR,), properties_type=BuiltinCallProperties
)
I_InlineAsmCallBr = _name(
    "inline_asm_call_br", (TERMINATOR,), properties_type=InlineAsmCallProperties
)
I_Invoke = _name("invoke", (TERMINATOR,), properties_type=CallProperties)
# The pads describe their block to the unwinder, read or not; they take no
# state, so dead code removal (mir/dead_code.py) needs to be told.
I_LandingPad = _name("landing_pad", (KEEP,), properties_type=LandingPadProperties)
I_Resume = _name("resume", (TERMINATOR,))
I_IndirectBr = _name("indirect_br", (TERMINATOR, BLOCK_ADDRESS_BRANCH))
I_CatchSwitch = _name(
    "catch_switch", (TERMINATOR,), properties_type=CatchSwitchProperties
)
I_CatchPad = _name("catch_pad", (KEEP,))
I_CleanupPad = _name("cleanup_pad", (KEEP,))
I_CatchRet = _name("catch_ret", (TERMINATOR,))
I_CleanupRet = _name("cleanup_ret", (TERMINATOR,))
I_GetElementPtr = _name("gep", properties_type=GetElementPtrProperties)
I_PtrAdd = _name("ptr_add")
I_ExtractElement = _name("extract_element")
I_InsertElement = _name("insert_element")
I_ShuffleVector = _name("shuffle_vector")
I_Select = _name("select", properties_type=SelectProperties)
SELECT_ALLOWED_FLAGS = llvm_instructions.ALLOWED_FLAGS[llvm_instructions.Select]
I_ICmp = _name("icmp", properties_type=CompareProperties)
I_FCmp = _name("fcmp", properties_type=CompareProperties)
COMPARE_PREDICATES: dict[OperationName, frozenset[Predicate]] = {
    I_ICmp: llvm_instructions.ICMP_PREDICATES,
    I_FCmp: llvm_instructions.FCMP_PREDICATES,
}
COMPARE_ALLOWED_FLAGS: dict[OperationName, int] = {
    I_ICmp: llvm_instructions.ALLOWED_FLAGS[llvm_instructions.ICmp],
    I_FCmp: llvm_instructions.ALLOWED_FLAGS[llvm_instructions.FCmp],
}
COMPARE_OPERATIONS = frozenset(COMPARE_PREDICATES)
BRANCH_OPERATIONS = frozenset((I_Br, I_Switch))
I_FNeg = _name("fneg", properties_type=FNegProperties)
FNEG_ALLOWED_FLAGS = llvm_instructions.ALLOWED_FLAGS[llvm_instructions.FNeg]
I_Freeze = _name("freeze")
I_VAArg = _name("va_arg")
I_ExtractValue = _name("extract_value", properties_type=IndicesProperties)
I_InsertValue = _name("insert_value", properties_type=IndicesProperties)
# Little-endian integer parts, retained at CFG and calling-convention boundaries.
I_JoinIntegers = _name("join_integers")
I_ExtractInteger = _name("extract_integer", properties_type=IndicesProperties)
INDICES_OPERATIONS = frozenset((I_ExtractValue, I_InsertValue, I_ExtractInteger))
# Upper half of the unsigned product of two equal-width integer operands.
I_UMulHigh = _name("umul_high")
# A link of a carry chain, LLVM's UADDO_CARRY and USUBO_CARRY: `a + b +
# carry` and `a - b - borrow` of equal-width integers, with an i1 carry or
# borrow in as the third operand and out as the second result. Only a target
# that selects them gets them (isel/wide_integers.py, WideIntegerPolicy).
I_AddCarry = _name("add_carry")
I_SubBorrow = _name("sub_borrow")
I_Trunc = _name("trunc", properties_type=CastProperties)
I_SExt = _name("sext", properties_type=CastProperties)
I_ZExt = _name("zext", properties_type=CastProperties)
# The low lanes of an integer vector extended to as many lanes of the
# result's wider type, where the source has more lanes than the result:
# LLVM's ZERO_EXTEND_VECTOR_INREG and SIGN_EXTEND_VECTOR_INREG, which vector
# legalization makes of an extension whose source chunk would be narrower
# than a register (isel/vector_legalize.py).
I_ZExtInReg = _name("zext_in_reg", properties_type=CastProperties)
I_SExtInReg = _name("sext_in_reg", properties_type=CastProperties)
I_FPTrunc = _name("fptrunc", properties_type=CastProperties)
I_FPExt = _name("fpext", properties_type=CastProperties)
I_UIToFP = _name("uitofp", properties_type=CastProperties)
I_SIToFP = _name("sitofp", properties_type=CastProperties)
I_FPToUI = _name("fptoui", properties_type=CastProperties)
I_FPToSI = _name("fptosi", properties_type=CastProperties)
I_IntToPtr = _name("inttoptr", properties_type=CastProperties)
I_PtrToInt = _name("ptrtoint", properties_type=CastProperties)
I_PtrToAddr = _name("ptrtoaddr", properties_type=CastProperties)
I_BitCast = _name("bitcast", properties_type=CastProperties)
I_AddrSpaceCast = _name("addr_space_cast", properties_type=CastProperties)
CAST_OPERATIONS = frozenset(
    (
        I_Trunc,
        I_SExt,
        I_ZExt,
        I_ZExtInReg,
        I_SExtInReg,
        I_FPTrunc,
        I_FPExt,
        I_UIToFP,
        I_SIToFP,
        I_FPToUI,
        I_FPToSI,
        I_IntToPtr,
        I_PtrToInt,
        I_PtrToAddr,
        I_BitCast,
        I_AddrSpaceCast,
    )
)

I_Add = _binop("add", llvm_instructions.Add)
I_Sub = _binop("sub", llvm_instructions.Sub)
I_FAdd = _binop("fadd", llvm_instructions.FAdd)
I_FSub = _binop("fsub", llvm_instructions.FSub)
I_Mul = _binop("mul", llvm_instructions.Mul)
I_FMul = _binop("fmul", llvm_instructions.FMul)
I_UDiv = _binop("udiv", llvm_instructions.UDiv)
I_SDiv = _binop("sdiv", llvm_instructions.SDiv)
I_FDiv = _binop("fdiv", llvm_instructions.FDiv)
I_URem = _binop("urem", llvm_instructions.URem)
I_SRem = _binop("srem", llvm_instructions.SRem)
I_FRem = _binop("frem", llvm_instructions.FRem)
I_Shl = _binop("shl", llvm_instructions.Shl)
I_LShr = _binop("lshr", llvm_instructions.LShr)
I_AShr = _binop("ashr", llvm_instructions.AShr)
I_And = _binop("and", llvm_instructions.And)
I_Or = _binop("or", llvm_instructions.Or)
I_Xor = _binop("xor", llvm_instructions.Xor)

BINOP_OPERATIONS = frozenset(BINOP_ALLOWED_FLAGS)

# Undef and poison have no payload; their result carries their type.
I_UndefValue = _name("undef", properties_type=MIOperationProperties)
I_PoisonValue = _name("poison", properties_type=MIOperationProperties)
I_IConst = _name("iconst", properties_type=IConstProperties)
I_FConst = _name("fconst", properties_type=FConstProperties)


# Other constants and globals remain opaque definitions in the entry block.
I_Constant = _name("constant", properties_type=LLVMSourceProperties)
I_Global = _name("global", properties_type=LLVMSourceProperties)
# The address of a thread-local variable in the running thread, its payload
# the variable as for I_Global. Unlike a global's, this is no link-time
# constant, and targets expand it into their TLS access sequences before
# selection. It is pure: a thread's variables stay where they are while a
# function runs (LLVM's llvm.threadlocal.address is the same value).
I_ThreadLocal = _name("thread_local", properties_type=LLVMSourceProperties)
I_MetadataAsValue = _name("metadata_as_value", properties_type=LLVMSourceProperties)


def generic_operation_spelling(operation: OperationName) -> str:
    """The stable textual spelling of an operation in the generic dialect."""
    return operation.name


GENERIC_OPERATION_NAMES = {
    generic_operation_spelling(value): value
    for value in vars().values()
    if isinstance(value, OperationName) and value.namespace == "generic"
}


@dataclass(slots=True, frozen=True)
class LLVMValueType(RegisterValueType):
    """A logical type, optionally constrained to an ABI register."""

    llvm_type: LLVMType
    abi_extension: ABIExtension | None = field(
        default=None, kw_only=True, compare=False
    )


@dataclass(slots=True, frozen=True)
class LegalizedScalarType(RegisterValueType):
    """An integer register carrier retaining its logical integer/pointer type.

    Integer carriers define the low source-width bits; other bits may be
    unspecified. Pointer address spaces remain part of source_type, with
    pointer and index widths determined independently by the data layout.
    """

    source_type: IntegerType | PointerType
    carrier_bits: int
    abi_extension: ABIExtension | None = field(
        default=None, kw_only=True, compare=False
    )


# What an attribute reads as where an operation does not have it. The MIR
# printer leaves out a value equal to it, so parsing gets the same back; an
# empty list counts as the empty tuple.
DEFAULT_ATTRIBUTES = {
    "flags": 0,
    "metadata": (),
    "attributes": (),
    "attribute_groups": (),
    # Unknown, as in LLVM.
    "align": 0,
    "volatile": False,
    "ordering": None,
    "argument_attributes": (),
    "callee_return_attributes": (),
    "callee_argument_attributes": (),
    "return_attributes": (),
    "bundles": (),
    "calling_convention": 0,
    "tail_kind": TailCallKind.NONE,
    # A library call introduced by lowering rather than by the source program.
    "runtime_call": False,
}

SPECIAL_CALLS = frozenset(
    (I_BuiltinCall, I_InlineAsmCall, I_BuiltinCallBr, I_InlineAsmCallBr)
)
NONTERMINATING_CALLS = frozenset((I_Call, I_BuiltinCall, I_InlineAsmCall))
CALL_OPERATIONS = frozenset((I_Call, I_Invoke, *SPECIAL_CALLS))


DEFAULT_GLOBAL_ATTRIBUTES = {
    "linkage": Linkage.EXTERNAL,
    "visibility": Visibility.DEFAULT,
    "dll_storage_class": DLLStorageClass.DEFAULT,
    "dso_local": False,
    "unnamed_addr": UnnamedAddr.NONE,
}


def constant_operation_name(value: Constant) -> OperationName:
    """The opcode that defines `value`: integers are I_IConst, floating-point
    values I_FConst, undef and poison I_UndefValue and I_PoisonValue, and
    globals I_Global or I_ThreadLocal. I_Constant holds the rest, vectors,
    aggregates, null pointers and constant expressions, as its payload."""
    if isinstance(value, PoisonValue):
        return I_PoisonValue
    if isinstance(value, UndefValue):
        return I_UndefValue
    if isinstance(value, GlobalValue):
        if getattr(value, "thread_local_mode", None) is not None:
            return I_ThreadLocal
        return I_Global
    if isinstance(value, ConstantInt):
        return I_IConst
    if isinstance(value, ConstantFP):
        return I_FConst
    return I_Constant


def constant_properties(value: Constant) -> MIOperationProperties:
    """The properties of the definition of `value` by the opcode
    `constant_operation_name()` gives: empty for undef and poison, the value
    or encoding for an integer or floating-point value, else the payload."""
    if isinstance(value, UndefValue):
        return MIOperationProperties()
    if isinstance(value, ConstantInt):
        return IConstProperties(value.value)
    if isinstance(value, ConstantFP):
        return FConstProperties(value.bits)
    return LLVMSourceProperties(value)


def generic_properties(
    name: OperationName,
    attributes: dict[str, Any],
    source: object = None,
) -> MIOperationProperties:
    """Build non-call instruction properties from builder/parser attributes.

    An operation passed as source supplies provenance for dynamic properties.
    Typed instruction records copy fields only when rebuilding the same
    opcode; other new operations require their own fields, with explicit
    attributes overriding defaults or copied values. No typed instruction
    record retains an operation or source chain. Operations declared with
    plain MIOperationProperties reject semantic attributes and drop origins.
    """
    if (
        isinstance(name, MIOperationName)
        and name.properties_type is MIOperationProperties
    ):
        return MIOperationProperties(**attributes)
    origin = source if isinstance(source, Operation) else None
    source = origin.properties if origin is not None else source
    if name is I_Gather:
        if origin is not None and origin.name is name:
            return replace(origin.props(GatherProperties), **attributes)
        return GatherProperties(**attributes)
    if name is I_AtomicCmpXchg:
        if origin is not None and origin.name is name:
            return replace(origin.props(AtomicCmpXchgProperties), **attributes)
        return AtomicCmpXchgProperties(**attributes)
    if name is I_AtomicRMW:
        if origin is not None and origin.name is name:
            return replace(origin.props(AtomicRMWProperties), **attributes)
        return AtomicRMWProperties(**attributes)
    if name is I_Fence:
        if origin is not None and origin.name is name:
            return replace(origin.props(FenceProperties), **attributes)
        return FenceProperties(**attributes)
    if name is I_Select:
        if origin is not None and origin.name is name:
            return replace(origin.props(SelectProperties), **attributes)
        return SelectProperties(**attributes)
    if name is I_FNeg:
        if origin is not None and origin.name is name:
            return replace(origin.props(FNegProperties), **attributes)
        return FNegProperties(**attributes)
    if name in BRANCH_OPERATIONS:
        if origin is not None and origin.name is name:
            return replace(origin.props(BranchProperties), **attributes)
        return BranchProperties(**attributes)
    if name in INDICES_OPERATIONS:
        if origin is not None and origin.name is name:
            return replace(origin.props(IndicesProperties), **attributes)
        return IndicesProperties(**attributes)
    if name is I_LandingPad:
        if origin is not None and origin.name is name:
            return replace(origin.props(LandingPadProperties), **attributes)
        return LandingPadProperties(**attributes)
    if name is I_CatchSwitch:
        if origin is not None and origin.name is name:
            return replace(origin.props(CatchSwitchProperties), **attributes)
        return CatchSwitchProperties(**attributes)
    if name is I_GetElementPtr:
        if origin is not None and origin.name is name:
            return replace(origin.props(GetElementPtrProperties), **attributes)
        return GetElementPtrProperties(**attributes)
    if name is I_Alloca:
        if origin is not None and origin.name is name:
            return replace(origin.props(AllocaProperties), **attributes)
        return AllocaProperties(**attributes)
    if name is I_Load:
        if origin is not None and origin.name is name:
            return replace(origin.props(LoadProperties), **attributes)
        return LoadProperties(**attributes)
    if name is I_Store:
        if origin is not None and origin.name is name:
            return replace(origin.props(StoreProperties), **attributes)
        return StoreProperties(**attributes)
    if name in COMPARE_OPERATIONS:
        if origin is not None and origin.name is name:
            return replace(origin.props(CompareProperties), **attributes)
        return CompareProperties(**attributes)
    if name in BINOP_OPERATIONS:
        if origin is not None and origin.name is name:
            return replace(origin.props(BinOpProperties), **attributes)
        return BinOpProperties(**attributes)
    if name in CAST_OPERATIONS:
        if origin is not None and origin.name is name:
            return replace(origin.props(CastProperties), **attributes)
        return CastProperties(**attributes)
    return GenericAttributes(attributes=attributes, source=source)
