"""Validate the fields of generic MIR property records.

check_generic_properties() uses the shared IR VerifyContext and reports into
its caller's operation context. It checks the opcode's declared record class,
generic field contracts and opaque payloads. MIR structure and machine
constraints belong to mir/verify.py. Record classes select checks, with opcode
tables supplying instruction-specific predicate and flag restrictions.
"""

from __future__ import annotations

from ir.ir import Operation
from ir.verify import VerifyContext
from isel.extensions import ExtensionKind
from isel.generic_ext_ops import (
    FMAProperties,
    GatherProperties,
    I_ExtractInteger,
    ScatterProperties,
)
from isel.generic_ops import (
    BINOP_ALLOWED_FLAGS,
    COMPARE_ALLOWED_FLAGS,
    COMPARE_PREDICATES,
    FNEG_ALLOWED_FLAGS,
    SELECT_ALLOWED_FLAGS,
    AllocaProperties,
    AtomicAccessProperties,
    AtomicCmpXchgProperties,
    AtomicRMWProperties,
    BinOpProperties,
    BranchProperties,
    CatchSwitchProperties,
    CompareProperties,
    DbgRecordProperties,
    FenceProperties,
    FNegProperties,
    GetElementPtrProperties,
    IndicesProperties,
    LegalizedScalarType,
    LLVMValueType,
    LoadProperties,
    MemoryAccessProperties,
    SelectProperties,
)
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantFP, ConstantInt, UndefValue
from llvm_ir.function import Argument
from llvm_ir.instructions import (
    ATOMIC_RMW_OPERATIONS,
    FAST_MATH_FLAGS,
    AtomicOrdering,
    Predicate,
)
from llvm_ir.types import IntegerType
from llvm_ir.types import Type as LLVMType
from mir.mioperation import MIOperationName, MIOperationProperties

_LLVM_FUNCTION_PARTS = (Instruction, BasicBlock, Argument)
# Constants that MIR defines by an opcode of their own, never as a payload:
# an integer by g.iconst, a floating-point value by g.fconst, undef and
# poison by g.undef and g.poison.
_NATIVE_CONSTANTS = (ConstantInt, ConstantFP, UndefValue)


# The records whose fields check_generic_properties() looks at.
_CHECKED_RECORDS = (
    AllocaProperties,
    AtomicAccessProperties,
    AtomicCmpXchgProperties,
    AtomicRMWProperties,
    BinOpProperties,
    BranchProperties,
    CatchSwitchProperties,
    CompareProperties,
    DbgRecordProperties,
    FMAProperties,
    FNegProperties,
    FenceProperties,
    GatherProperties,
    GetElementPtrProperties,
    IndicesProperties,
    LoadProperties,
    MemoryAccessProperties,
    ScatterProperties,
    SelectProperties,
)
_HAS_FIELD_CHECKS: dict[type, bool] = {}


def has_field_checks(record: type) -> bool:
    """Whether check_generic_properties() looks at more of a record of this
    class than the class: at a field, or at a payload in `value`, which an
    instance may also have where the class does not say so."""
    found = _HAS_FIELD_CHECKS.get(record)
    if found is None:
        found = _HAS_FIELD_CHECKS[record] = (
            issubclass(record, _CHECKED_RECORDS)
            or hasattr(record, "value")
            or "__dict__" in dir(record)
        )
    return found


def _check_atomic_access(
    ctx: VerifyContext, properties: AtomicAccessProperties
) -> None:
    if type(properties.align) is not int or properties.align < 0:
        ctx.error("Atomic alignment must be a nonnegative integer")
    if type(properties.volatile) is not bool:
        ctx.error("Atomic volatility must be boolean")
    if properties.sync_scope is not None and not isinstance(
        properties.sync_scope, bytes
    ):
        ctx.error("Atomic synchronization scope must be bytes")


def check_generic_properties(ctx: VerifyContext, operation: Operation) -> bool:
    """Record property errors; return False if the declared class mismatches.

    A false result tells the caller to skip further checks that require a
    well-shaped record. Other field errors are collected without stopping
    structural or machine-constraint verification.
    """
    properties = operation.properties
    name = operation.name
    payload = getattr(properties, "value", None)
    if isinstance(payload, _LLVM_FUNCTION_PARTS):
        ctx.error(f"MIR refers to part of an LLVM function: {type(payload)}")
    if isinstance(payload, _NATIVE_CONSTANTS):
        ctx.error(
            f"{type(payload).__name__} payload: integer, floating-point, "
            "undef and poison constants have their own opcodes"
        )

    if isinstance(name, MIOperationName) and (
        not isinstance(properties, name.properties_type)
        or (
            name.properties_type is MIOperationProperties
            and type(properties) is not MIOperationProperties
        )
    ):
        ctx.error(
            f"Wrong properties type: got {type(properties)} "
            f"expected {name.properties_type}"
        )
        return False

    if isinstance(properties, DbgRecordProperties):
        kind = properties.kind
        if not isinstance(kind, str) or not kind:
            ctx.error("Debug record kind must be a nonempty string")

    if isinstance(properties, GatherProperties):
        if type(properties.align) is not int or properties.align < 0:
            ctx.error("Gather alignment must be a nonnegative integer")
        if type(properties.scale) is not int or properties.scale not in (
            1,
            2,
            4,
            8,
        ):
            ctx.error("Gather scale must be 1, 2, 4 or 8")

    if isinstance(properties, ScatterProperties) and (
        type(properties.mask) is not int or properties.mask <= 0
    ):
        ctx.error("Scatter mask must be a positive integer")

    if isinstance(properties, AtomicAccessProperties):
        _check_atomic_access(ctx, properties)

    if isinstance(properties, AtomicCmpXchgProperties):
        if not isinstance(
            properties.success_ordering, AtomicOrdering
        ) or not isinstance(properties.failure_ordering, AtomicOrdering):
            ctx.error("Compare-exchange orderings must be LLVM AtomicOrdering values")
        if type(properties.weak) is not bool:
            ctx.error("Compare-exchange weak marker must be boolean")

    if isinstance(properties, AtomicRMWProperties):
        if (
            not isinstance(properties.operation, str)
            or properties.operation not in ATOMIC_RMW_OPERATIONS
        ):
            ctx.error("Atomic RMW operation must be an LLVM atomicrmw name")
        if not isinstance(properties.ordering, AtomicOrdering):
            ctx.error("Atomic RMW ordering must be an LLVM AtomicOrdering")
        if type(properties.elementwise) is not bool:
            ctx.error("Atomic elementwise marker must be boolean")

    if isinstance(properties, FenceProperties):
        if not isinstance(properties.ordering, AtomicOrdering):
            ctx.error("Fence ordering must be an LLVM AtomicOrdering")
        if properties.sync_scope is not None and not isinstance(
            properties.sync_scope, bytes
        ):
            ctx.error("Fence synchronization scope must be bytes")

    if isinstance(properties, SelectProperties):
        if (
            type(properties.flags) is not int
            or properties.flags & ~SELECT_ALLOWED_FLAGS
        ):
            ctx.error("Select flags do not apply to this opcode")
        if type(properties.unpredictable) is not bool:
            ctx.error("Select unpredictable hint must be boolean")
        if type(properties.profiled) is not bool:
            ctx.error("Select profiled mark must be boolean")
        probabilities = properties.probabilities
        if probabilities is not None:
            if (
                not isinstance(probabilities, tuple)
                or len(probabilities) != 2
                or any(
                    type(p) is not int or not 0 <= p <= 1 << 31 for p in probabilities
                )
            ):
                ctx.error(
                    "Select probabilities must be two integer numerators in [0, 2^31]"
                )
            elif abs(sum(probabilities) - (1 << 31)) > 2:
                ctx.error("Select probabilities do not sum to 1")

    if isinstance(properties, FNegProperties) and (
        type(properties.flags) is not int or properties.flags & ~FNEG_ALLOWED_FLAGS
    ):
        ctx.error("Floating negation flags do not apply to this opcode")

    if (
        isinstance(properties, BranchProperties)
        and type(properties.unpredictable) is not bool
    ):
        ctx.error("Branch unpredictable hint must be boolean")

    if isinstance(properties, IndicesProperties):
        indices = properties.indices
        if (
            not isinstance(indices, tuple)
            or not indices
            or any(type(index) is not int or index < 0 for index in indices)
        ):
            ctx.error("Indices must be a nonempty tuple of nonnegative integers")
        elif name is I_ExtractInteger and len(indices) != 1:
            ctx.error("Integer extraction requires exactly one limb index")

    if (
        isinstance(properties, CatchSwitchProperties)
        and type(properties.unwinds_to_caller) is not bool
    ):
        ctx.error("Catch switch unwind marker must be boolean")

    if isinstance(properties, GetElementPtrProperties):
        if not isinstance(properties.source_element_type, LLVMType):
            ctx.error("GEP source element type must be an LLVM type")
        if any(
            type(flag) is not bool
            for flag in (properties.inbounds, properties.nusw, properties.nuw)
        ):
            ctx.error("GEP wrap promises must be boolean")

    if isinstance(properties, AllocaProperties):
        if not isinstance(properties.allocated_type, LLVMType):
            ctx.error("Alloca allocated type must be an LLVM type")
        if type(properties.align) is not int or properties.align < 0:
            ctx.error("Alloca alignment must be a nonnegative integer")
        if any(
            type(flag) is not bool
            for flag in (
                properties.inalloca,
                properties.swifterror,
                properties.dynamic_size_lowered,
            )
        ):
            ctx.error("Alloca promises and lowering state must be boolean")

    if isinstance(properties, MemoryAccessProperties):
        if type(properties.align) is not int or properties.align < 0:
            ctx.error("Memory alignment must be a nonnegative integer")
        if type(properties.volatile) is not bool:
            ctx.error("Memory volatility must be boolean")
        if properties.ordering is not None and not isinstance(
            properties.ordering, AtomicOrdering
        ):
            ctx.error("Memory ordering must be an LLVM AtomicOrdering")
        if properties.sync_scope is not None and not isinstance(
            properties.sync_scope, bytes
        ):
            ctx.error("Memory synchronization scope must be bytes")
        width = properties.memory_bits
        if width is not None and (type(width) is not int or width <= 0):
            ctx.error("Memory access width must be a positive integer")

    if isinstance(properties, FMAProperties) and (
        type(properties.negate_product) is not bool
        or type(properties.negate_addend) is not bool
    ):
        ctx.error("FMA signs must be boolean")
    if isinstance(properties, FMAProperties) and (
        type(properties.flags) is not int or properties.flags & ~FAST_MATH_FLAGS
    ):
        ctx.error("FMA flags must be fast-math flags")

    if isinstance(properties, LoadProperties) and properties.extension is not None:
        if properties.extension not in (ExtensionKind.SIGN, ExtensionKind.ZERO):
            ctx.error("Load extension must be sign or zero")
        result = operation.results[0].type if operation.results else None
        typ = (
            result.llvm_type
            if isinstance(result, LLVMValueType)
            else result.source_type
            if isinstance(result, LegalizedScalarType)
            else None
        )
        width = properties.memory_bits
        if (
            not isinstance(typ, IntegerType)
            or type(width) is not int
            or width <= 0
            or width % 8
            or width >= typ.bits
        ):
            ctx.error("Extending load needs a narrower explicit whole-byte width")
        if properties.ordering is not None or properties.elementwise:
            ctx.error("Extending load must be an ordinary scalar load")

    if isinstance(properties, CompareProperties):
        if not isinstance(
            properties.pred, Predicate
        ) or properties.pred not in COMPARE_PREDICATES.get(name, ()):
            ctx.error("Comparison predicate does not apply to this opcode")
        if type(
            properties.flags
        ) is not int or properties.flags & ~COMPARE_ALLOWED_FLAGS.get(name, 0):
            ctx.error("Comparison flags do not apply to this opcode")
        width = properties.operation_bits
        if width is not None and (type(width) is not int or width <= 0):
            ctx.error("Comparison width must be a positive integer")

    if isinstance(properties, BinOpProperties):
        allowed_flags = BINOP_ALLOWED_FLAGS.get(name, 0)
        if type(properties.flags) is not int or properties.flags & ~allowed_flags:
            ctx.error("Binary operation flags do not apply to this opcode")
        width = properties.operation_bits
        if width is not None and (type(width) is not int or width <= 0):
            ctx.error("Binary operation width must be a positive integer")
    return True
