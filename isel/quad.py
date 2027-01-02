"""`fp128` as two i64 lanes, for a target without instructions of it.

Such a target passes the values in vector registers and computes with them in
the runtime library. `lower_fp128()` gives every `fp128` value of a function
the type `<2 x i64>` of its bits, the low word first, and what computes with
them becomes calls of the functions that LLVM calls (compiler-rt, libgcc and
glibc):

    %s = fadd fp128 %x, %y            %s = call fp128 @__addtf3(%x, %y)
    %c = fcmp olt fp128 %s, %y   ->   %r = call i32 @__lttf2(%s, %y)
                                      %c = icmp slt i32 %r, 0
    %d = fptrunc fp128 %s to double   %d = call double @__trunctfdf2(%s)

`fneg`, `llvm.fabs` and `llvm.copysign` change the sign bit. Loads, stores,
selects, calls, block arguments and casts of the bits only change the type of
the value; the function types of calls keep `fp128`, which the calling
convention passes as it does a vector of 16 bytes. Runs before vector
legalization, which takes the lanes like any others.

Vectors of `fp128` are not supported, nor is an intrinsic without a runtime
function in `_MATH`.
"""

from __future__ import annotations

from typing import cast

from ir.ir import Block, Operation, OperationName, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.call_state import UNORDERED_ATTRIBUTES
from isel.calls import build_call, build_call_properties
from isel.generic_build import (
    build_constant,
    build_iconst,
    build_value,
    function_of,
)
from isel.generic_ops import (
    BinOpProperties,
    BuiltinCallProperties,
    CastProperties,
    CompareProperties,
    FConstProperties,
    LLVMValueType,
)
from isel.math_intrinsics import lower_float_pair
from isel.rewrite_utils import declare_function, replace_pure
from llvm_ir.constants import (
    Constant,
    ConstantAggregateZero,
    ConstantArray,
    ConstantFP,
    ConstantInt,
    ConstantStruct,
    ConstantVector,
    UndefValue,
)
from llvm_ir.instructions import Predicate
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    StructType,
    Type,
    VectorType,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_x86_fp80,
)
from mir.arbitrary import arbitrary_state
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName
from mir.mistate import type_state

_I32 = IntegerType(32)
_I64 = IntegerType(64)
_LANES = VectorType(_I64, 2)

_ARITHMETIC: dict[OperationName, str] = {
    ops.I_FAdd: "__addtf3",
    ops.I_FSub: "__subtf3",
    ops.I_FMul: "__multf3",
    ops.I_FDiv: "__divtf3",
}
# The letters of the other formats in the names of conversions.
_FORMATS = {
    typ_half: "hf",
    typ_bfloat: "bf",
    typ_float: "sf",
    typ_double: "df",
    typ_x86_fp80: "xf",
}
_INTEGERS = {32: "si", 64: "di", 128: "ti"}
# The functions return a number to compare with zero, on NaNs one that makes
# the ordered comparison of their name false. An unordered one is the
# opposite comparison, negated.
_COMPARISONS = {
    Predicate.OEQ: ("__eqtf2", Predicate.EQ),
    Predicate.OGT: ("__gttf2", Predicate.SGT),
    Predicate.OGE: ("__getf2", Predicate.SGE),
    Predicate.OLT: ("__lttf2", Predicate.SLT),
    Predicate.OLE: ("__letf2", Predicate.SLE),
    Predicate.ORD: ("__unordtf2", Predicate.EQ),
    Predicate.UNO: ("__unordtf2", Predicate.NE),
    Predicate.UNE: ("__netf2", Predicate.NE),
    Predicate.UGT: ("__letf2", Predicate.SGT),
    Predicate.UGE: ("__lttf2", Predicate.SGE),
    Predicate.ULT: ("__getf2", Predicate.SLT),
    Predicate.ULE: ("__gttf2", Predicate.SLE),
}
# Intrinsics by the C function without its suffix (`f128`, `l` where `long
# double` is fp128).
_MATH = {
    "acos": "acos",
    "asin": "asin",
    "atan": "atan",
    "atan2": "atan2",
    "ceil": "ceil",
    "cos": "cos",
    "cosh": "cosh",
    "exp": "exp",
    "exp10": "exp10",
    "exp2": "exp2",
    "floor": "floor",
    "fma": "fma",
    "log": "log",
    "log10": "log10",
    "log2": "log2",
    "maxnum": "fmax",
    "minnum": "fmin",
    "nearbyint": "nearbyint",
    "pow": "pow",
    "rint": "rint",
    "round": "round",
    "roundeven": "roundeven",
    "sin": "sin",
    "sinh": "sinh",
    "sqrt": "sqrt",
    "tan": "tan",
    "tanh": "tanh",
    "trunc": "trunc",
}
_TO_INTEGER = ("lrint", "llrint", "lround", "llround")


def lower_fp128(function: MIFunction, suffix: str = "f128") -> bool:
    """Replace the `fp128` values of `function`; the C library's functions
    of `fp128` end in `suffix`, `sinf128` on x86 and `sinl` where `long
    double` is `fp128`, as on AArch64 Linux."""
    operations = [op for block in function for op in block]
    arguments = [value for block in function.blocks for value in block.arguments]
    if not any(
        _holds_quad(value) for op in operations for value in (*op.results, *_inputs(op))
    ) and not any(_holds_quad(value) for value in arguments):
        return False
    for operation in operations:
        _lower_operation(operation, suffix)
    # What is left has the semantics of its bits.
    bitcasts = []
    for block in function.blocks:
        for argument in block.arguments:
            _retype(argument)
        # A copy: `_retype()` takes a constant out of the block.
        for operation in list(block):
            for operand in _inputs(operation):
                _retype(operand)
            for result in operation.results:
                _retype(result)
            if operation.name is ops.I_BitCast:
                bitcasts.append(operation)
    for operation in bitcasts:
        (source,) = _inputs(operation)
        if g.value_type(source) == g.value_type(operation.results[0]):
            replace_pure(operation, source)
    return True


def _inputs(operation: Operation) -> list[Value]:
    return [operand.value for operand in operation.operands]


def _quad(value: Value) -> bool:
    return isinstance(value.type, LLVMValueType) and value.type.llvm_type is typ_fp128


def _holds_quad(value: Value) -> bool:
    return (
        isinstance(value.type, LLVMValueType)
        and _lane_type(value.type.llvm_type) is not value.type.llvm_type
    )


def _lane_type(typ: Type) -> Type:
    """`typ` with `<2 x i64>` for `fp128`, in members of aggregates too."""
    if typ is typ_fp128:
        return _LANES
    if isinstance(typ, VectorType) and typ.element_type is typ_fp128:
        raise ValueError("Vectors of fp128 are unsupported")
    if isinstance(typ, ArrayType):
        element = _lane_type(typ.element_type)
        if element is not typ.element_type:
            return ArrayType(element, typ.num_elements)
    elif isinstance(typ, StructType):
        members = [_lane_type(member) for member in typ.element_types]
        if any(a is not b for a, b in zip(members, typ.element_types, strict=True)):
            return StructType(members, typ.packed)
    return typ


def _lane_constant(constant: Constant) -> Constant:
    """`constant` in the type of `_lane_type()`."""
    typ = _lane_type(constant.type)
    if typ is constant.type:
        return constant
    if isinstance(constant, ConstantFP):
        return _quad_constant(constant.bits)
    if isinstance(constant, (ConstantAggregateZero, UndefValue)):
        return type(constant)(typ)
    if isinstance(constant, (ConstantArray, ConstantStruct)):
        members = [
            _lane_constant(cast(Constant, member)) for member in constant.operands
        ]
        return type(constant)(typ, members)
    raise ValueError(f"Unsupported constant with fp128 members: {constant}")


def _quad_constant(bits: int) -> ConstantVector:
    return ConstantVector(
        _LANES,
        [
            ConstantInt(_I64, word - (1 << 64) if word >> 63 else word)
            for word in (bits & (1 << 64) - 1, bits >> 64)
        ],
    )


def _retype(value: Value) -> None:
    """Give `value` the type of its bits; a constant is one of them."""
    if not _holds_quad(value):
        return
    assert isinstance(value.type, LLVMValueType)
    value.type = LLVMValueType(_lane_type(value.type.llvm_type))
    owner = value.owner
    if not isinstance(owner, Operation):
        return
    if owner.name is ops.I_FConst:
        constant: Constant = _quad_constant(owner.props(FConstProperties).bits)
    elif owner.name is ops.I_Constant:
        payload = g.payload(value)
        assert isinstance(payload, Constant)
        constant = _lane_constant(payload)
    else:
        return
    replace_pure(owner, build_constant(function_of(owner), constant))


def _call(block: Block, name: str, result: Type, arguments: list[Value]) -> Value:
    """A call of the runtime function `name`, which has no side effects."""
    function = function_of(block)
    signature = FunctionType(
        result, tuple(g.value_type(value) for value in arguments), False
    )
    callee = declare_function(function, name, signature)
    call = build_call(
        block,
        result,
        (build_constant(function, callee), *arguments),
        build_call_properties(
            ops.I_Call,
            {
                "function_type": signature,
                "num_arguments": len(arguments),
                "attributes": UNORDERED_ATTRIBUTES,
            },
        ),
    )
    call.add_operand(arbitrary_state(function))
    call.add_result(type_state)
    return call.results[0]


def _lower_operation(operation: Operation, suffix: str) -> None:
    name = operation.name
    block = operation.block
    inputs = _inputs(operation)
    if name in _ARITHMETIC:
        if _quad(inputs[0]):
            replace_pure(
                operation, _call(block, _ARITHMETIC[name], typ_fp128, inputs[:2])
            )
    elif name is ops.I_FRem:
        if _quad(inputs[0]):
            replace_pure(
                operation, _call(block, f"fmod{suffix}", typ_fp128, inputs[:2])
            )
    elif name is ops.I_FCmp:
        if _quad(inputs[0]):
            replace_pure(operation, _compare(operation))
    elif name is ops.I_FPExt and _quad(operation.results[0]):
        letters = _FORMATS[g.value_type(inputs[0])]
        source = inputs[0]
        if letters == "bf":
            source = build_value(
                block, ops.I_FPExt, typ_float, (source,), CastProperties()
            )
            letters = "sf"
        replace_pure(
            operation, _call(block, f"__extend{letters}tf2", typ_fp128, [source])
        )
    elif name is ops.I_FPTrunc and _quad(inputs[0]):
        typ = g.value_type(operation.results[0])
        replace_pure(
            operation, _call(block, f"__trunctf{_FORMATS[typ]}2", typ, inputs[:1])
        )
    elif name in (ops.I_FPToSI, ops.I_FPToUI) and _quad(inputs[0]):
        replace_pure(operation, _to_integer(operation))
    elif name in (ops.I_SIToFP, ops.I_UIToFP) and _quad(operation.results[0]):
        replace_pure(operation, _from_integer(operation))
    elif name is ops.I_FNeg and _quad(inputs[0]):
        replace_pure(
            operation, _bits(block, ops.I_Xor, inputs[0], _words(block, 0, -1 << 63))
        )
    elif name is ops.I_BuiltinCall:
        _lower_intrinsic(operation, suffix)


def _compare(operation: Operation) -> Value:
    block = operation.block
    predicate = operation.props(CompareProperties).pred
    inputs = _inputs(operation)[:2]
    if predicate in (Predicate.ONE, Predicate.UEQ):
        unordered = predicate is Predicate.UEQ
        return build_value(
            block,
            ops.I_Or if unordered else ops.I_And,
            IntegerType(1),
            [
                _test(block, inputs, kind)
                for kind in (
                    (Predicate.UNO, Predicate.OEQ)
                    if unordered
                    else (Predicate.ORD, Predicate.UNE)
                )
            ],
            BinOpProperties(),
        )
    if predicate not in _COMPARISONS:
        raise ValueError(f"Unsupported fp128 comparison {predicate}")
    return _test(block, inputs, predicate)


def _test(block: Block, inputs: list[Value], predicate: Predicate) -> Value:
    name, test = _COMPARISONS[predicate]
    return build_value(
        block,
        ops.I_ICmp,
        IntegerType(1),
        (
            _call(block, name, _I32, inputs),
            build_iconst(function_of(block), _I32, 0),
        ),
        CompareProperties(pred=test),
    )


def _integer_width(bits: int) -> int:
    """The width of the runtime's integer for one of `bits`; a narrower
    unsigned one fits the positive values of i32."""
    widths = [width for width in _INTEGERS if bits <= width]
    if not widths:
        raise ValueError(f"Unsupported conversion between fp128 and i{bits}")
    return widths[0]


def _to_integer(operation: Operation) -> Value:
    block = operation.block
    typ = g.value_type(operation.results[0])
    if not isinstance(typ, IntegerType):
        raise ValueError("Unsupported fp128 conversion")
    signed = operation.name is ops.I_FPToSI
    width = _integer_width(typ.bits)
    unsigned = not signed and typ.bits == width
    result = _call(
        block,
        f"__fix{'uns' if unsigned else ''}tf{_INTEGERS[width]}",
        IntegerType(width),
        _inputs(operation)[:1],
    )
    if typ.bits == width:
        return result
    return build_value(block, ops.I_Trunc, typ, (result,), CastProperties())


def _from_integer(operation: Operation) -> Value:
    block = operation.block
    source = _inputs(operation)[0]
    typ = g.value_type(source)
    if not isinstance(typ, IntegerType):
        raise ValueError("Unsupported fp128 conversion")
    signed = operation.name is ops.I_SIToFP
    width = _integer_width(typ.bits)
    unsigned = not signed and typ.bits == width
    if typ.bits != width:
        source = build_value(
            block,
            ops.I_SExt if signed else ops.I_ZExt,
            IntegerType(width),
            (source,),
            CastProperties(),
        )
    return _call(
        block,
        f"__float{'un' if unsigned else ''}{_INTEGERS[width]}tf",
        typ_fp128,
        [source],
    )


def _words(block: Block, low: int, high: int) -> Value:
    return build_constant(
        function_of(block),
        ConstantVector(_LANES, [ConstantInt(_I64, low), ConstantInt(_I64, high)]),
    )


def _bits(block: Block, name: MIOperationName, value: Value, other: Value) -> Value:
    """`value` and `other`, of either type, combined bit by bit."""
    lanes = [
        build_value(block, ops.I_BitCast, _LANES, (v,), CastProperties())
        if _quad(v)
        else v
        for v in (value, other)
    ]
    return _number(block, build_value(block, name, _LANES, lanes, BinOpProperties()))


def _number(block: Block, lanes: Value) -> Value:
    return build_value(block, ops.I_BitCast, typ_fp128, (lanes,), CastProperties())


def _lower_intrinsic(call: Operation, suffix: str) -> None:
    arguments = g.call_arguments(call)
    if not any(_quad(value) for value in arguments):
        return
    full = call.props(BuiltinCallProperties).callee_name
    name = full.split(".")[1] if full.startswith("llvm.") else ""
    block = call.block
    sign = -1 << 63
    if name == "fabs":
        result = _bits(block, ops.I_And, arguments[0], _words(block, -1, ~sign))
    elif name == "copysign":
        if not _quad(arguments[1]):
            raise ValueError(f"Unsupported fp128 intrinsic {full}")
        result = _bits(
            block,
            ops.I_Or,
            _bits(block, ops.I_And, arguments[0], _words(block, -1, ~sign)),
            _bits(block, ops.I_And, arguments[1], _words(block, 0, sign)),
        )
    elif name == "fmuladd":
        product = _call(block, "__multf3", typ_fp128, arguments[:2])
        result = _call(block, "__addtf3", typ_fp128, [product, arguments[2]])
    elif name in ("ldexp", "powi"):
        function = f"ldexp{suffix}" if name == "ldexp" else "__powitf2"
        if g.value_type(arguments[1]) != _I32:
            raise ValueError(f"Unsupported fp128 intrinsic {full}")
        result = _call(block, function, typ_fp128, arguments)
    elif name in _TO_INTEGER:
        typ = g.value_type(call.results[0])
        if typ == _I32 and name in ("lrint", "lround"):
            # The C function returns a long.
            wide = _call(block, f"{name}{suffix}", _I64, arguments)
            result = build_value(block, ops.I_Trunc, typ, (wide,), CastProperties())
            replace_pure(call, result)
            return
        if typ != _I64:
            raise ValueError(f"Unsupported fp128 intrinsic {full}")
        result = _call(block, f"{name}{suffix}", typ, arguments)
    elif name in _MATH:
        result = _call(block, f"{_MATH[name]}{suffix}", typ_fp128, arguments)
    elif name in ("frexp", "modf", "sincos"):
        # What the call writes lands in slots of fp128 values, which the
        # retyping below gives their bits. x86 expands these earlier.
        lower_float_pair(call, extracts=True, suffix=suffix)
        return
    else:
        raise ValueError(f"Unsupported fp128 intrinsic {full}")
    replace_pure(call, result)
