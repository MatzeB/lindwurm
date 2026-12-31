"""LLVM-style operation names, value types, and properties for generic MIR.

Frontend instructions, intrinsics, constants and globals map to these names.
Target-independent lowering operations without an LLVM IR counterpart live in
isel/generic_ext_ops.py and use the same generic dialect and shared properties.
Register constraints and target instructions arrive in later phases. Semantic
types and source records retain LLVM information required by those phases;
SSA operands and control flow belong to MIR.

Properties are typed. `Operation.properties` is `object`, so read it with
`op.props(PropertiesType)`, which checks the class and returns the existing
properties with the requested static type, instead of repeating a read and a
narrowing assertion. Every generic opcode names its properties class where it
is defined below (`properties_type=`); there are no dynamic property
dictionaries and no origin chains. The classes reuse the LLVM model where it
has one: `AtomicOrdering`, `Predicate`, the fast-math flag table, the names
of RMW operations. An operation that its operands, result types and edges
describe fully has plain `MIOperationProperties`, which rejects semantic
attributes. Where opcode or trait dispatch establishes a field contract
shared across generated property classes, cast to the narrow protocol in
x86/operands.py or mir/mioperation.py, never to `Any`.
"""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field, replace
from typing import Any, cast

from ir.ir import KEEP, TERMINATOR, Operation, OperationName, Trait, Value
from isel.call_state import CallOrder, call_order
from llvm_ir import instructions as llvm_instructions
from llvm_ir.alias_metadata import Scopes, TBAATag
from llvm_ir.attributes import Attribute
from llvm_ir.constants import Constant, ConstantFP, ConstantInt, PoisonValue, UndefValue
from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.instructions import (
    AtomicOrdering,
    OperandBundle,
    Predicate,
    TailCallKind,
)
from llvm_ir.intrinsics import function_attributes, intrinsic_attributes
from llvm_ir.linkage import Linkage
from llvm_ir.types import FunctionType, IntegerType, PointerType
from llvm_ir.types import Type as LLVMType
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.values import Value as LLVMValue
from llvm_ir.visibility import Visibility
from mir.block_address import BLOCK_ADDRESS_BRANCH
from mir.mioperation import (
    ControlFlowShape,
    MIOperandSpec,
    MIOperationName,
    MIOperationProperties,
    ReadState,
    RegisterValueType,
    TrailingState,
    WriteState,
)
from mir.mistate import StateType
from mir.module_data import constant_globals
from mir.pseudo_probe import PseudoProbe
from mir.symbol import SymbolName

from .extensions import Extension, ExtensionKind, constant_extension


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
class DbgRecordProperties(MIOperationProperties):
    """The frontend debug-record name; metadata arguments remain SSA operands."""

    kind: str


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
    """Fast-math flags and hints for a branch on the condition, true first.

    `profiled` says the probabilities are the select's own `!prof` weights
    rather than what the static heuristics make of its condition.
    """

    flags: int = 0
    probabilities: tuple[int, ...] | None = None
    unpredictable: bool = False
    profiled: bool = False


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
    """Load/store access attributes and an optional legalized memory width.

    Passes may form an extending load or truncating store only for a form
    supported by the target or handled by its core instruction selector.

    `min_object_offset` is a lower bound on the byte offset in the object.
    `tbaa`, `alias_scopes` and `noalias_scopes` are LLVM's alias metadata
    (llvm_ir/alias_metadata.py), shared within their module. A copy through
    piece_properties() leaves
    them out unless given: a merged access may not keep one part's facts.
    """

    align: int = 0
    volatile: bool = False
    ordering: AtomicOrdering | None = None
    sync_scope: bytes | None = None
    memory_bits: int | None = None
    min_object_offset: int = 0
    tbaa: TBAATag | None = None
    alias_scopes: Scopes | None = None
    noalias_scopes: Scopes | None = None

    def piece_offset(self, offset: int) -> int:
        """A piece at a known displacement from this access."""
        return max(0, self.min_object_offset + offset) if self.min_object_offset else 0


@dataclass(slots=True)
class LoadProperties(MemoryAccessProperties):
    """A load, optionally extending from its explicit memory width."""

    elementwise: bool = False
    nonnull: bool = False
    range: tuple[int, ...] | None = None
    unpredictable: bool = False
    extension: ExtensionKind | None = None
    # A piece of a copy from constant data that the target reads rather
    # than store as an immediate (MemoryLoweringPolicy.immediate): the
    # load is not folded into its constant.
    keep_constant: bool = False


@dataclass(slots=True)
class StoreProperties(MemoryAccessProperties):
    pass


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
    # The completion of `function_type`, which knows only the named
    # parameters: the LLVM types of the unnamed arguments of a variadic
    # call once a target has split them into parts, so that its operands
    # no longer show them. AArch64's boundary split sets it
    # (aarch64/isel/boundary.py), its call locations read it
    # (`_call_types()` in aarch64/isel/leaf.py). Empty means that the
    # operands beyond the named parts are the unnamed arguments, one each,
    # not that nothing is variadic. A rewrite that clones a call keeps it
    # with the operands; one that changes the unnamed operands must set or
    # drop it.
    variadic_types: tuple[LLVMType, ...] = ()
    runtime_call: bool = False
    nonnull: bool = False
    range: tuple[int, ...] | None = None
    unpredictable: bool = False
    pseudo_probe: PseudoProbe | None = field(default=None, compare=False)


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


def generic_call_order(call: Operation) -> CallOrder:
    """`call_order()` of a generic call: its call site's attributes with its
    callee's, those LLVM gives an intrinsic by its name, or those of the
    function its `g.global` callee names. Inline assembly and an unknown
    callee are ordered."""
    properties = call.properties
    if isinstance(properties, InlineAsmCallProperties) or not isinstance(
        properties, CallProperties
    ):
        return CallOrder.ORDERED
    callee, attributes = _callee_attributes(call, properties)
    return call_order(
        callee,
        (*properties.attributes, *attributes),
        bundles=bool(properties.bundles),
        void=all(isinstance(result.type, StateType) for result in call.results),
    )


def _callee_attributes(
    call: Operation, properties: CallProperties
) -> tuple[str | None, tuple[Attribute, ...]]:
    """The name and the function attributes of the callee, as far as known."""
    if isinstance(properties, BuiltinCallProperties):
        callee = properties.callee_name
        return callee, intrinsic_attributes(callee) or ()
    if not isinstance(properties, InlineAsmCallProperties) and call.operands:
        owner = call.operands[0].value.owner
        target = owner.properties if isinstance(owner, Operation) else None
        function = target.value if isinstance(target, LLVMSourceProperties) else None
        if isinstance(function, Function):
            return function.name, function_attributes(function)
    return None, ()


def is_noreturn_call(operation: Operation) -> bool:
    """Whether `operation` is a generic call that its own attributes or its
    callee's declare `noreturn`."""
    properties = operation.properties
    if not isinstance(properties, CallProperties):
        return False
    _, attributes = _callee_attributes(operation, properties)
    return any(
        attribute.name == "noreturn"
        for attribute in (*properties.attributes, *attributes)
    )


def _unordered_call(call: Operation) -> bool:
    return generic_call_order(call) is not CallOrder.ORDERED


def _name(
    name: str,
    traits: Sequence[Trait] = (),
    *,
    properties_type: type = MIOperationProperties,
    state: tuple[int, int] | TrailingState | None = None,
    control_flow: ControlFlowShape = ControlFlowShape.NONE,
) -> MIOperationName:
    # Generic data has semantic types. A fixed state pair is described by
    # its operand and result indices, respectively; an opcode with a
    # variable operand list has its state last (TrailingState). The
    # verifier holds every generic operation to what its opcode declares,
    # and one that declares nothing to no state at all.
    specs: list[MIOperandSpec] = []
    if isinstance(state, TrailingState):
        specs.append(state)
    elif state is not None:
        operand, result_index = state
        specs.extend((ReadState(None, operand), WriteState(None, result_index)))
    # A terminator whose edges are always of one shape declares it, and the
    # verifier checks them (mir/verify.py); `br` and `switch` take as many
    # as their operands say.
    result = MIOperationName(
        name,
        None,
        properties_type,
        specs,
        control_flow=control_flow,
        namespace="generic",
    )
    result.traits.update(traits)
    return result


# Use the frontend's flag table as the single definition of legal promises.
BINOP_ALLOWED_FLAGS: dict[OperationName, int] = {}


def _binop(
    name: str,
    llvm_kind: type[llvm_instructions.BinOp],
    state: TrailingState | None = None,
) -> MIOperationName:
    opcode = _name(name, properties_type=BinOpProperties, state=state)
    BINOP_ALLOWED_FLAGS[opcode] = llvm_instructions.ALLOWED_FLAGS.get(llvm_kind, 0)
    return opcode


# What the state forms below are for: an effect is ordered through the
# state it reads and writes (doc/state_dag.md). A call has it last, unless
# its attributes leave nothing to order (`generic_call_order()`): then it
# may read the arbitrary state or have none, as an intrinsic that makes no
# code does. An entry alloca of fixed size needs none either. A division
# may trap, so it reads the state of its place, unless it cannot, when it
# reads the arbitrary state and writes none. A terminator without edges
# reads the state that all preceding effects lead to, so that they stay.
_CALL_STATE = TrailingState(None, unordered=_unordered_call)
_ORDERED_STATE = TrailingState(None)
_OPTIONAL_STATE = TrailingState(None, optional=True)
_EXIT_STATE = TrailingState(None, writes=False)
I_Alloca = _name("alloca", properties_type=AllocaProperties, state=_OPTIONAL_STATE)
I_Return = _name("return", (TERMINATOR,), control_flow=ControlFlowShape.EXIT)
I_Unreachable = _name(
    "unreachable",
    (TERMINATOR,),
    state=_EXIT_STATE,
    control_flow=ControlFlowShape.NORETURN,
)
I_Br = _name("br", (TERMINATOR,), properties_type=BranchProperties)
I_Switch = _name("switch", (TERMINATOR,), properties_type=BranchProperties)
# Reverse bytes within the logical integer width, independently of its carrier.
I_BSwap = _name("bswap")
I_Load = _name("load", properties_type=LoadProperties, state=(1, 1))
I_Store = _name("store", properties_type=StoreProperties, state=(2, 0))
I_AtomicCmpXchg = _name(
    "atomic_cmp_xchg", properties_type=AtomicCmpXchgProperties, state=(3, 1)
)
I_AtomicRMW = _name("atomic_rmw", properties_type=AtomicRMWProperties, state=(2, 1))
I_Fence = _name("fence", properties_type=FenceProperties, state=(0, 0))
I_DbgRecord = _name("dbg_record", properties_type=DbgRecordProperties)
I_Call = _name("call", properties_type=CallProperties, state=_CALL_STATE)
I_BuiltinCall = _name(
    "builtin_call", properties_type=BuiltinCallProperties, state=_CALL_STATE
)
I_InlineAsmCall = _name(
    "inline_asm_call", properties_type=InlineAsmCallProperties, state=_CALL_STATE
)
I_BuiltinCallBr = _name(
    "builtin_call_br",
    (TERMINATOR,),
    properties_type=BuiltinCallProperties,
    state=_CALL_STATE,
)
I_InlineAsmCallBr = _name(
    "inline_asm_call_br",
    (TERMINATOR,),
    properties_type=InlineAsmCallProperties,
    state=_CALL_STATE,
)
I_Invoke = _name(
    "invoke",
    (TERMINATOR,),
    properties_type=CallProperties,
    state=_CALL_STATE,
)
I_Resume = _name(
    "resume",
    (TERMINATOR,),
    state=_EXIT_STATE,
    control_flow=ControlFlowShape.NORETURN,
)
# `indirectbr` may name no destination; without an edge it reads a state as
# other edge-less terminators do, so it declares no shape.
I_IndirectBr = _name(
    "indirect_br",
    (TERMINATOR, BLOCK_ADDRESS_BRANCH),
    state=TrailingState(None, writes=False, optional=True),
)
I_CatchSwitch = _name(
    "catch_switch", (TERMINATOR,), properties_type=CatchSwitchProperties
)
I_CatchPad = _name("catch_pad", (KEEP,), state=_ORDERED_STATE)
I_CleanupPad = _name("cleanup_pad", (KEEP,), state=_ORDERED_STATE)
I_CatchRet = _name("catch_ret", (TERMINATOR,))
# Reads a state where it unwinds to the caller, without an edge.
I_CleanupRet = _name(
    "cleanup_ret",
    (TERMINATOR,),
    state=TrailingState(None, writes=False, optional=True),
)
I_GetElementPtr = _name("gep", properties_type=GetElementPtrProperties)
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
I_FNeg = _name("fneg", properties_type=FNegProperties)
FNEG_ALLOWED_FLAGS = llvm_instructions.ALLOWED_FLAGS[llvm_instructions.FNeg]
I_Freeze = _name("freeze")
I_VAArg = _name("va_arg", state=(1, 1))
I_ExtractValue = _name("extract_value", properties_type=IndicesProperties)
I_InsertValue = _name("insert_value", properties_type=IndicesProperties)
I_Trunc = _name("trunc", properties_type=CastProperties)
I_SExt = _name("sext", properties_type=CastProperties)
I_ZExt = _name("zext", properties_type=CastProperties)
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

I_Add = _binop("add", llvm_instructions.Add)
I_Sub = _binop("sub", llvm_instructions.Sub)
I_FAdd = _binop("fadd", llvm_instructions.FAdd)
I_FSub = _binop("fsub", llvm_instructions.FSub)
I_Mul = _binop("mul", llvm_instructions.Mul)
I_FMul = _binop("fmul", llvm_instructions.FMul)
I_UDiv = _binop("udiv", llvm_instructions.UDiv, _ORDERED_STATE)
I_SDiv = _binop("sdiv", llvm_instructions.SDiv, _ORDERED_STATE)
I_FDiv = _binop("fdiv", llvm_instructions.FDiv)
I_URem = _binop("urem", llvm_instructions.URem, _ORDERED_STATE)
I_SRem = _binop("srem", llvm_instructions.SRem, _ORDERED_STATE)
I_FRem = _binop("frem", llvm_instructions.FRem)
I_Shl = _binop("shl", llvm_instructions.Shl)
I_LShr = _binop("lshr", llvm_instructions.LShr)
I_AShr = _binop("ashr", llvm_instructions.AShr)
I_And = _binop("and", llvm_instructions.And)
I_Or = _binop("or", llvm_instructions.Or)
I_Xor = _binop("xor", llvm_instructions.Xor)


# The native forms of constants, from LLVM-to-MIR transfer on. Make them
# with the builders of isel/generic_build.py (build_iconst(), build_fconst(),
# build_constant(), ...), which put them into the entry block, or through
# constant_operation_name()/constant_properties() below; read them with
# int_constant()/float_constant_bits() of isel/matchers.py. The parser and
# the verifier reject a scalar payload in I_Constant.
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
    extension: Extension | None = field(default=None, kw_only=True, compare=False)


@dataclass(slots=True, frozen=True)
class LegalizedScalarType(RegisterValueType):
    """An integer register carrier retaining its logical integer/pointer type.

    Integer carriers define the low source-width bits; the other bits are
    unspecified unless `extension` declares them zero- or sign-extended
    (isel/extensions.py; `value_extension()` also knows a constant's).
    The declaration is no part of the type's identity. Pointer address
    spaces remain part of source_type, with
    pointer and index widths determined independently by the data layout.
    """

    source_type: IntegerType | PointerType
    carrier_bits: int
    extension: Extension | None = field(default=None, kw_only=True, compare=False)


def value_extension(value: Value) -> Extension | None:
    """What the carrier of `value` holds above its source bits
    (isel/extensions.py): what its type declares, and for an integer
    constant what its value makes it, which the constant need not repeat in
    its type (`constant_extension()`)."""
    typ = value.type
    if not isinstance(typ, (LLVMValueType, LegalizedScalarType)):
        return None
    owner = value.owner
    if (
        isinstance(typ, LegalizedScalarType)
        and isinstance(typ.source_type, IntegerType)
        and owner.name is I_IConst
        and isinstance(owner, Operation)
    ):
        return constant_extension(
            owner.props(IConstProperties).value,
            typ.source_type.bits,
            typ.carrier_bits,
        )
    return typ.extension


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
    "min_object_offset": 0,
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
    name: OperationName, attributes: dict[str, Any]
) -> MIOperationProperties:
    """Decode the opcode's fields from MIR text or LLVM-to-MIR transfer."""
    if not isinstance(name, MIOperationName):
        raise TypeError(f"No property schema for {name.name}")
    # Each opcode checks its own schema. Constructor signatures vary.
    return cast(MIOperationProperties, name.properties_type(**attributes))


def piece_properties(
    name: OperationName, source: Operation, **changes: Any
) -> MIOperationProperties:
    """Copy semantic fields for a piece of the same opcode and apply changes.

    A different opcode starts from its own defaults. Alias facts describe
    the original access's bytes, so a memory piece must restate its own.
    """
    if source.name is not name:
        return generic_properties(name, changes)
    properties = source.props(MIOperationProperties)
    if isinstance(properties, MemoryAccessProperties):
        changes = {
            "min_object_offset": 0,
            "tbaa": None,
            "alias_scopes": None,
            "noalias_scopes": None,
            **changes,
        }
    return replace(properties, **changes)
