"""fp_arithmetic.md: the rules of the floating arithmetic.

LLVM 23's simplifyFNegInst, simplifyFAddInst, simplifyFSubInst,
simplifyFMulInst (with simplifyFMAFMul), simplifyFDivInst and
simplifyFRemInst, with their shared simplifyFPOp, and the dispatch of
`fma`, `fmuladd` and the constrained intrinsics (`simplify_fp_call()`).
An `FPEnvironment` holds the rounding and exception behaviour; ordinary
instructions have the default one, constrained calls take theirs from their
metadata arguments.
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass

from ir.ir import OperationName
from isel.generic_ops import (
    I_FAdd,
    I_FDiv,
    I_FMul,
    I_FNeg,
    I_FRem,
    I_FSub,
    I_MetadataAsValue,
    LLVMSourceProperties,
)
from llvm_ir.constants import Constant, PoisonValue
from llvm_ir.instructions import (
    FLAG_NINF,
    FLAG_NNAN,
    FLAG_NSZ,
    FLAG_REASSOC,
    MetadataAsValue,
)
from llvm_ir.keywords import decode_keyword
from llvm_ir.metadata import MDString
from llvm_ir.types import Type as LLVMType

from .context import (
    Simplified,
    SimplifyContext,
    Term,
    as_constant,
    intrinsic,
    producer,
    property_flags,
    same,
    undef,
)
from .floating import (
    cannot_be_negative_zero,
    fold_fneg,
    fold_fp_binary,
    fp_class,
    fp_nan,
    fp_value,
    fp_zero,
    is_any_zero,
    is_fp_one,
    is_inf,
    is_nan,
    is_negative_zero,
    is_positive_zero,
    propagate_nan,
)


@dataclass(frozen=True, slots=True)
class FPEnvironment:
    """The rounding mode and exception behaviour, as the constrained
    intrinsics spell them without their prefixes."""

    rounding: str = "tonearest"
    exceptions: str = "ignore"

    @property
    def default(self) -> bool:
        """isDefaultFPEnvironment."""
        return self.rounding == "tonearest" and self.exceptions == "ignore"

    def may_round_down(self) -> bool:
        """canRoundingModeBe(TowardNegative)."""
        return self.rounding in ("downward", "dynamic")

    def ignores_snan(self, flags: int) -> bool:
        """canIgnoreSNaN."""
        return self.exceptions == "ignore" or bool(flags & FLAG_NNAN)


DEFAULT_ENVIRONMENT = FPEnvironment()


def fneg_operand(term: Term) -> Term | None:
    """m_FNeg: `fneg X`, `fsub -0.0, X`, or `fsub nsz` of either zero."""
    negation = producer(term, I_FNeg)
    if negation is not None:
        return negation.operands[0].value
    subtraction = producer(term, I_FSub)
    if subtraction is None:
        return None
    left = subtraction.operands[0].value
    if property_flags(subtraction) & FLAG_NSZ:
        matched = is_any_zero(left)
    else:
        matched = is_negative_zero(left)
    return subtraction.operands[1].value if matched else None


def zero_minus(term: Term) -> Term | None:
    """`fsub (+0 or -0), X` whatever its flags (m_FNegNSZ's form)."""
    subtraction = producer(term, I_FSub)
    if subtraction is None or not is_any_zero(subtraction.operands[0].value):
        return None
    return subtraction.operands[1].value


def _is(matched: Term | None, term: Term) -> bool:
    """Whether a matcher found `term`."""
    return matched is not None and same(matched, term)


def _operands(term: Term, name: OperationName) -> tuple[Term, Term] | None:
    operation = producer(term, name)
    if operation is None:
        return None
    return operation.operands[0].value, operation.operands[1].value


def simplify_fp_operands(
    ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    flags: int,
    env: FPEnvironment,
) -> Simplified | None:
    """fp.special: LLVM's simplifyFPOp."""
    if any(isinstance(as_constant(o), PoisonValue) for o in operands):
        return PoisonValue(type=typ)
    for operand in operands:
        nan, inf, is_undef = is_nan(operand), is_inf(operand), undef(ctx, operand)
        if flags & FLAG_NNAN and (nan or is_undef):
            return PoisonValue(type=typ)
        if flags & FLAG_NINF and (inf or is_undef):
            return PoisonValue(type=typ)
        constant = as_constant(operand)
        if env.default:
            if is_undef:
                return fp_nan(typ)
            if nan and constant is not None:
                return propagate_nan(constant, typ)
        elif env.exceptions != "strict" and nan and constant is not None:
            return propagate_nan(constant, typ)
    return None


def _fold(
    name: OperationName, left: Term, right: Term, typ: LLVMType
) -> Constant | None:
    a, b = as_constant(left), as_constant(right)
    if a is None or b is None:
        return None
    return fold_fp_binary(name, a, b, typ)


def fadd(
    ctx: SimplifyContext,
    left: Term,
    right: Term,
    typ: LLVMType,
    flags: int,
    env: FPEnvironment = DEFAULT_ENVIRONMENT,
) -> Simplified | None:
    """simplifyFAddInst."""
    if env.default:
        folded = _fold(I_FAdd, left, right, typ)
        if folded is not None:
            return folded
        if as_constant(left) is not None:
            left, right = right, left
    result = simplify_fp_operands(ctx, (left, right), typ, flags, env)
    if result is not None:
        return result
    nsz = bool(flags & FLAG_NSZ)
    # fadd.zero
    if (
        env.ignores_snan(flags)
        and (not env.may_round_down() or nsz)
        and is_negative_zero(right)
    ):
        return left
    if (
        env.ignores_snan(flags)
        and is_positive_zero(right)
        and (nsz or cannot_be_negative_zero(ctx, left))
    ):
        return left
    if not env.default:
        return None
    if flags & FLAG_NNAN:
        # fadd.infinity
        if is_inf(right):
            return right
        # fadd.cancel
        if (
            _is(zero_minus(left), right)
            or _is(zero_minus(right), left)
            or _is(fneg_operand(left), right)
            or _is(fneg_operand(right), left)
        ):
            return fp_zero(typ)
    # fadd.reassociate
    if nsz and flags & FLAG_REASSOC:
        for difference, other in ((left, right), (right, left)):
            operands = _operands(difference, I_FSub)
            if operands is not None and same(operands[1], other):
                return operands[0]
    return None


def fsub(
    ctx: SimplifyContext,
    left: Term,
    right: Term,
    typ: LLVMType,
    flags: int,
    env: FPEnvironment = DEFAULT_ENVIRONMENT,
) -> Simplified | None:
    """simplifyFSubInst."""
    if env.default:
        folded = _fold(I_FSub, left, right, typ)
        if folded is not None:
            return folded
    result = simplify_fp_operands(ctx, (left, right), typ, flags, env)
    if result is not None:
        return result
    nsz = bool(flags & FLAG_NSZ)
    ignores_snan = env.ignores_snan(flags)
    # fsub.zero
    if ignores_snan and (not env.may_round_down() or nsz) and is_positive_zero(right):
        return left
    if (
        ignores_snan
        and is_negative_zero(right)
        and (nsz or cannot_be_negative_zero(ctx, left))
    ):
        return left
    # fsub.double-negation
    if ignores_snan:
        negated = fneg_operand(right)
        if negated is not None and is_negative_zero(left):
            return negated
        if nsz and is_any_zero(left):
            negated = zero_minus(right) or negated
            if negated is not None:
                return negated
    if not env.default:
        return None
    if flags & FLAG_NNAN:
        # fsub.self
        if same(left, right):
            return fp_zero(typ)
        # fsub.infinity
        if is_inf(left):
            return left
        constant = as_constant(right)
        if is_inf(right) and constant is not None:
            return fold_fneg(constant, typ)
    # fsub.reassociate
    if nsz and flags & FLAG_REASSOC:
        operands = _operands(right, I_FSub)
        if operands is not None and same(operands[0], left):
            return operands[1]
        operands = _operands(left, I_FAdd)
        if operands is not None:
            if same(operands[0], right):
                return operands[1]
            if same(operands[1], right):
                return operands[0]
    return None


def fma_fmul(
    ctx: SimplifyContext,
    left: Term,
    right: Term,
    typ: LLVMType,
    flags: int,
    env: FPEnvironment,
) -> Simplified | None:
    """simplifyFMAFMul."""
    if not env.default:
        return None
    if is_fp_one(left) or is_any_zero(left):
        left, right = right, left
    # fmul.one
    if is_fp_one(right):
        return left
    # fmul.zero
    if is_any_zero(right):
        if flags & FLAG_NNAN and flags & FLAG_NSZ:
            return fp_zero(typ)
        known = fp_class(left, flags, ctx=ctx)
        if not known.nan and not known.inf:
            if flags & FLAG_NSZ:
                return fp_zero(typ)
            if known.sign is False:
                return right
            constant = as_constant(right)
            if known.sign is True and constant is not None:
                return fold_fneg(constant, typ)
    # fmul.sqrt-square
    if (
        same(left, right)
        and flags & FLAG_REASSOC
        and flags & FLAG_NNAN
        and flags & FLAG_NSZ
    ):
        found = intrinsic(left)
        if found is not None and found[0] == "llvm.sqrt":
            return found[1][0]
    return None


def fmul(
    ctx: SimplifyContext,
    left: Term,
    right: Term,
    typ: LLVMType,
    flags: int,
    env: FPEnvironment = DEFAULT_ENVIRONMENT,
) -> Simplified | None:
    """simplifyFMulInst."""
    if env.default:
        folded = _fold(I_FMul, left, right, typ)
        if folded is not None:
            return folded
        if as_constant(left) is not None:
            left, right = right, left
    result = simplify_fp_operands(ctx, (left, right), typ, flags, env)
    if result is not None:
        return result
    return fma_fmul(ctx, left, right, typ, flags, env)


def fdiv(
    ctx: SimplifyContext,
    left: Term,
    right: Term,
    typ: LLVMType,
    flags: int,
    env: FPEnvironment = DEFAULT_ENVIRONMENT,
) -> Simplified | None:
    """simplifyFDivInst."""
    if env.default:
        folded = _fold(I_FDiv, left, right, typ)
        if folded is not None:
            return folded
    result = simplify_fp_operands(ctx, (left, right), typ, flags, env)
    if result is not None or not env.default:
        return result
    # fdiv.one
    if is_fp_one(right):
        return left
    # fdiv.zero
    if flags & FLAG_NNAN and flags & FLAG_NSZ and is_any_zero(left):
        return fp_zero(typ)
    if flags & FLAG_NNAN:
        # fdiv.self
        if same(left, right):
            return fp_value(typ, 1)
        # fdiv.cancel
        if flags & FLAG_REASSOC:
            operands = _operands(left, I_FMul)
            if operands is not None:
                if same(operands[1], right):
                    return operands[0]
                if same(operands[0], right):
                    return operands[1]
        if _is(zero_minus(left), right) or _is(zero_minus(right), left):
            return fp_value(typ, -1)
        # fdiv.zero-divisor
        if flags & FLAG_NINF and is_any_zero(right):
            return PoisonValue(type=typ)
    return None


def frem(
    ctx: SimplifyContext,
    left: Term,
    right: Term,
    typ: LLVMType,
    flags: int,
    env: FPEnvironment = DEFAULT_ENVIRONMENT,
) -> Simplified | None:
    """simplifyFRemInst."""
    if env.default:
        folded = _fold(I_FRem, left, right, typ)
        if folded is not None:
            return folded
    result = simplify_fp_operands(ctx, (left, right), typ, flags, env)
    if result is not None or not env.default:
        return result
    # frem.zero
    if flags & FLAG_NNAN:
        if is_positive_zero(left):
            return fp_zero(typ)
        if is_negative_zero(left):
            return fp_zero(typ, negative=True)
    return None


_BINARY: dict[
    OperationName,
    Callable[[SimplifyContext, Term, Term, LLVMType, int], Simplified | None],
] = {
    I_FAdd: fadd,
    I_FSub: fsub,
    I_FMul: fmul,
    I_FDiv: fdiv,
    I_FRem: frem,
}
_CONSTRAINED = {
    "llvm.experimental.constrained.fadd": fadd,
    "llvm.experimental.constrained.fsub": fsub,
    "llvm.experimental.constrained.fmul": fmul,
    "llvm.experimental.constrained.fdiv": fdiv,
    "llvm.experimental.constrained.frem": frem,
}


def simplify_fneg(
    _ctx: SimplifyContext,
    operands: Sequence[Term],
    typ: LLVMType,
    _properties: object,
) -> Simplified | None:
    """fp.constant and fneg.double-negation: simplifyFNegInst."""
    operand = operands[0]
    constant = as_constant(operand)
    if constant is not None:
        folded = fold_fneg(constant, typ)
        if folded is not None:
            return folded
    return fneg_operand(operand)


def _simplify_binary(
    ctx: SimplifyContext,
    name: OperationName,
    operands: Sequence[Term],
    typ: LLVMType,
    properties: object,
) -> Simplified | None:
    rule = _BINARY[name]
    return rule(ctx, operands[0], operands[1], typ, property_flags(properties))


def simplify_fadd(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_binary(ctx, I_FAdd, operands, typ, properties)


def simplify_fsub(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_binary(ctx, I_FSub, operands, typ, properties)


def simplify_fmul(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_binary(ctx, I_FMul, operands, typ, properties)


def simplify_fdiv(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_binary(ctx, I_FDiv, operands, typ, properties)


def simplify_frem(
    ctx: SimplifyContext, operands: Sequence[Term], typ: LLVMType, properties: object
) -> Simplified | None:
    return _simplify_binary(ctx, I_FRem, operands, typ, properties)


def _metadata_string(term: Term, what: str) -> str | None:
    operation = producer(term, I_MetadataAsValue)
    if operation is None:
        return None
    source = operation.properties
    if not isinstance(source, LLVMSourceProperties) or not isinstance(
        source.value, MetadataAsValue
    ):
        return None
    metadata = source.value.metadata
    if not isinstance(metadata, MDString):
        return None
    return decode_keyword(metadata.value, what)


def _environment(rounding: Term, exceptions: Term) -> FPEnvironment | None:
    """The environment of a constrained call's metadata arguments."""
    mode = _metadata_string(rounding, "constrained FP rounding mode")
    behaviour = _metadata_string(exceptions, "constrained FP exception behavior")
    if (
        mode is None
        or behaviour is None
        or not mode.startswith("round.")
        or not behaviour.startswith("fpexcept.")
    ):
        return None
    return FPEnvironment(
        mode.removeprefix("round."), behaviour.removeprefix("fpexcept.")
    )


FP_INTRINSICS = frozenset(
    ("llvm.fma", "llvm.fmuladd", "llvm.experimental.constrained.fma", *_CONSTRAINED)
)


def constrained_environment(arguments: Sequence[Term]) -> FPEnvironment | None:
    """The environment of a constrained call from its last two arguments."""
    if len(arguments) < 2:
        return None
    return _environment(arguments[-2], arguments[-1])


def simplify_fp_call(
    ctx: SimplifyContext,
    name: str,
    arguments: Sequence[Term],
    typ: LLVMType,
    flags: int,
) -> Simplified | None:
    """fp.constrained and fp.fma-special: the floating intrinsics of
    simplifyIntrinsic."""
    if name in ("llvm.fma", "llvm.fmuladd") and len(arguments) == 3:
        return simplify_fp_operands(ctx, arguments, typ, 0, DEFAULT_ENVIRONMENT)
    if name == "llvm.experimental.constrained.fma" and len(arguments) == 5:
        env = constrained_environment(arguments)
        if env is None:
            return None
        return simplify_fp_operands(ctx, arguments[:3], typ, 0, env)
    rule = _CONSTRAINED.get(name)
    if rule is None or len(arguments) != 4:
        return None
    env = constrained_environment(arguments)
    if env is None:
        return None
    return rule(ctx, arguments[0], arguments[1], typ, flags, env)
