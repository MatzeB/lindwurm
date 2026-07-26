# ruff: noqa: N802, N816
from __future__ import annotations

import sys
from collections.abc import Callable, Generator, Sequence
from dataclasses import dataclass
from typing import ClassVar, TextIO

import llvm_ir.instructions as insns
from llvm_ir.constants import ConstantInt

OP_CXXTYPE: dict[type, str] = {
    ConstantInt: "ConstantInt",
    insns.Alloca: "AllocaInst",
    insns.Add: "AddInst",
    insns.Return: "ReturnInst",
    insns.Br: "BrInst",
    insns.Switch: "SwitchInst",
    insns.Phi: "PHINode",
    insns.Load: "LoadInst",
    insns.Store: "StoreInst",
    insns.Call: "CallInst",
    insns.Select: "SelectInst",
    insns.ICmp: "ICmpInst",
    insns.FCmp: "FCmpInst",
    insns.Trunc: "TruncInst",
    insns.SExt: "SExtInst",
    insns.ZExt: "ZExtInst",
    insns.BitCast: "BitCastInst",
    insns.Add: "AddInst",
    insns.Sub: "SubInst",
    insns.Mul: "MulInst",
    insns.Shl: "ShlInst",
    insns.LShr: "LShrInst",
    insns.AShr: "AShrInst",
    insns.And: "AndInst",
    insns.Or: "OrInst",
    insns.Xor: "XorInst",
}

OP_CXXVALUE_ID: dict[type, str] = {
    ConstantInt: "Value::ConstantIntVal",
    insns.ICmp: "Instruction::ICmp",
    insns.SExt: "Instruction::SExt",
    insns.Add: "Instruction::Add",
    insns.And: "Instruction::And",
}


@dataclass(slots=True, frozen=True)
class SpecialToken:
    descr: str

    def __str__(self) -> str:
        return self.descr


NL_INDENT = SpecialToken("INDENT")
NL_DEDENT = SpecialToken("DEDENT")
NEWLINE = SpecialToken("\\n")

CGToken = str | SpecialToken


@dataclass(slots=True, frozen=True)
class CGExpr:
    ctype: str
    operands: tuple[CGExpr, ...]

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True, frozen=True)
class CGLiteral(CGExpr):
    value: str
    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True, frozen=True)
class CGCall(CGExpr):
    OP_function: ClassVar[int] = 0


@dataclass(slots=True, frozen=True)
class CGField(CGExpr):
    symbol: str
    OP_object: ClassVar[int] = 0
    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True, frozen=True)
class CGBinOp(CGExpr):
    op: str
    OP_lhs: ClassVar[int] = 0
    OP_rhs: ClassVar[int] = 1
    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True, frozen=True)
class CGRef(CGExpr):
    OP_value: ClassVar[int] = 0


@dataclass(slots=True, frozen=True)
class CGBind(CGExpr):
    OP_ref: ClassVar[int] = 0
    OP_value: ClassVar[int] = 1
    OP_result: ClassVar[int] = 2


@dataclass(slots=True, frozen=True)
class CGReturn(CGExpr):
    OP_value: ClassVar[int] = 0


@dataclass(slots=True, frozen=True)
class CGIf(CGExpr):
    OP_condition: ClassVar[int] = 0
    OP_then: ClassVar[int] = 1


@dataclass(slots=True, frozen=True)
class CGVarDecl(CGExpr):
    var_ctype: str
    name: str
    OP_init: ClassVar[int] = 0


@dataclass(slots=True, frozen=True)
class CGBlock(CGExpr):
    pass


def literal(ctype: str, value: str) -> CGLiteral:
    return CGLiteral(ctype=ctype, operands=(), value=value)


def field(ctype: str, obj: CGExpr, symbol: str) -> CGField:
    return CGField(ctype=ctype, operands=(obj,), symbol=symbol)


def call(ctype: str, function: CGExpr, *args: CGExpr) -> CGCall:
    assert function.ctype == ""
    return CGCall(ctype=ctype, operands=(function, *args))


def method_call(ctype: str, obj: CGExpr, symbol: str, *args: CGExpr) -> CGCall:
    method = field("", obj, symbol)
    return call(ctype, method, *args)


def binop(ctype: str, lhs: CGExpr, op: str, rhs: CGExpr) -> CGBinOp:
    return CGBinOp(ctype=ctype, operands=(lhs, rhs), op=op)


def bind(ref: CGRef, value: CGExpr, result: CGExpr) -> CGBind:
    return CGBind(ctype=result.ctype, operands=(ref, value, result))


def ref(ctype: str = "Value*") -> CGRef:
    return CGRef(ctype=ctype, operands=())


def s_return(value: CGExpr) -> CGReturn:
    return CGReturn(ctype="void", operands=(value,))


def s_if(condition: CGExpr, then: CGExpr) -> CGIf:
    return CGIf(ctype="void", operands=(condition, then))


def s_vardecl(var_ctype: str, name: str, init: CGExpr) -> CGVarDecl:
    return CGVarDecl(
        ctype="void",
        operands=(init,),
        name=name,
        var_ctype=var_ctype,
    )


def s_block(statements: Sequence[CGExpr]) -> CGBlock:
    return CGBlock(ctype="void", operands=tuple(statements))


def op_eq(lhs: CGExpr, rhs: CGExpr) -> CGBinOp:
    return binop("bool", lhs, "==", rhs)


def op_and(lhs: CGExpr, rhs: CGExpr) -> CGBinOp:
    return binop("bool", lhs, "&&", rhs)


def op_or(lhs: CGExpr, rhs: CGExpr) -> CGBinOp:
    return binop("bool", lhs, "||", rhs)


def known_method(
    ctype: str, symbol: str, arg_types: Sequence[str]
) -> Callable[..., CGExpr]:
    def call(obj: CGExpr, *args: CGExpr) -> CGExpr:
        assert len(args) == len(arg_types)
        for arg, expected_type in zip(args, arg_types, strict=False):
            assert arg.ctype == expected_type
        return method_call(ctype, obj, symbol, *args)

    return call


m_getOperand = known_method("Value*", "getOperand", ("unsigned",))
m_getValueID = known_method("unsigned", "getValueID", ())

l_true = literal("true", "bool")
l_false = literal("false", "bool")


def l_unsigned(value: int) -> CGLiteral:
    return literal("unsigned", str(value))


OP_PRECEDENCE = {
    "<": 6,
    "<=": 6,
    ">": 6,
    ">=": 6,
    "==": 5,
    "!=": 5,
    "&&": 3,
    "||": 2,
}


def subexpressions(expr: CGExpr) -> Generator[CGExpr]:
    queue: list[CGExpr] = [expr]
    visited: set[CGExpr] = set()
    while queue:
        e = queue.pop()
        yield e
        for op in e.operands:
            if op not in visited:
                visited.add(op)
                queue.append(op)


def operands(expr: CGExpr) -> Generator[tuple[CGExpr, CGExpr]]:
    queue: list[CGExpr] = [expr]
    visited: set[CGExpr] = set()
    while queue:
        e = queue.pop()
        for op in e.operands:
            yield (e, op)
            if op not in visited:
                visited.add(op)
                queue.append(op)


def usercount(expr: CGExpr) -> dict[CGExpr, int]:
    num_uses: dict[CGExpr, int] = {}
    for _user, op in operands(expr):
        num_uses[op] = num_uses.get(op, 0) + 1
    return num_uses


NAMES: dict[CGExpr, str] = {}


def make_name(expr: CGExpr) -> str:
    assert expr not in NAMES
    name = f"v{len(NAMES)}"
    NAMES[expr] = name
    return name


def anticipated_subexpressions(expr: CGExpr) -> Generator[CGExpr]:
    queue: list[CGExpr] = [expr]
    visited: set[CGExpr] = set()
    while queue:
        e = queue.pop()
        yield e
        operands_to_visit: tuple[CGExpr, ...]
        if isinstance(e, CGIf):
            operands_to_visit = (e.operands[CGIf.OP_condition],)
        elif isinstance(e, CGBinOp) and e.op in ("&&", "||"):
            operands_to_visit = (e.operands[CGBinOp.OP_lhs],)
        else:
            operands_to_visit = e.operands
        for op in operands_to_visit:
            visited.add(op)
            queue.append(op)


def extract_common_step(
    namespace: dict[CGExpr, str], num_uses: dict[CGExpr, int], expr: CGExpr
) -> CGExpr:
    if isinstance(expr, CGBlock):
        extract = set()
        statements = expr.operands
        for statement in statements:
            for e in anticipated_subexpressions(statement):
                if (
                    num_uses[e] > 1
                    and not isinstance(e, CGLiteral)
                    and e not in namespace
                ):
                    extract.add(e)
        if not extract:
            return expr

        new_statements: list[CGExpr] = []
        for e in reversed(list(extract)):
            varname = make_name(e)
            new_statements.append(s_vardecl(e.ctype, varname, e))
            namespace[e] = varname
        for statement in statements:
            statement = extract_common_step(namespace, num_uses, statement)
            new_statements.append(statement)
        return with_operands(expr, tuple(new_statements))
    if isinstance(expr, CGIf):
        # TODO
        return expr
    raise Exception(f"Unexpected statement {type(expr)}")


def replace_common(namespace: dict[CGExpr, str], expr: CGExpr) -> CGExpr:
    new_operands_tuple: tuple[CGExpr, ...]
    if isinstance(expr, CGVarDecl):
        init = expr.operands[CGVarDecl.OP_init]
        new_operands_tuple = (replace_common(namespace, init),)
    else:
        new_operands: list[CGExpr] = []
        for operand in expr.operands:
            varname = namespace.get(operand)
            if varname is not None:
                new_operands.append(literal(operand.ctype, varname))
                continue
            new_operands.append(replace_common(namespace, operand))
        new_operands_tuple = tuple(new_operands)

    if new_operands_tuple == expr.operands:
        return expr
    return with_operands(expr, new_operands_tuple)


def extract_common(expr: CGExpr) -> CGExpr:
    namespace: dict[CGExpr, str] = {}
    num_uses = usercount(expr)

    extracted = extract_common_step(namespace, num_uses, expr)
    result_expr = replace_common(namespace, extracted)
    return result_expr


def print_statement(expr: CGExpr) -> Sequence[CGToken]:
    if isinstance(expr, CGBlock):
        result: list[CGToken] = []
        for statement in expr.operands:
            result += print_statement(statement)
            result.append(NEWLINE)
        return result
    if isinstance(expr, CGVarDecl):
        var_ctype = expr.var_ctype
        name = expr.name
        init = expr.operands[CGVarDecl.OP_init]
        return (
            var_ctype,
            " ",
            name,
            " = ",
            *print_expr(init),
            ";",
        )
    if isinstance(expr, CGIf):
        condition = expr.operands[CGIf.OP_condition]
        then = expr.operands[CGIf.OP_then]
        return (
            "if (",
            *print_expr(condition),
            ") {",
            NL_INDENT,
            *print_statement(then),
            NL_DEDENT,
            "}",
        )
    if isinstance(expr, CGReturn):
        value = expr.operands[CGReturn.OP_value]
        return ("return ", *print_expr(value), ";")
    raise Exception(f"Unexpected statement {type(expr)}")


def print_expr(expr: CGExpr, precedence: int = -1) -> Sequence[CGToken]:
    if isinstance(expr, CGLiteral):
        return (expr.value,)
    if isinstance(expr, CGCall):
        function = expr.operands[CGCall.OP_function]
        result = [*print_expr(function, precedence=100), "("]
        sep: tuple[str, ...] = ()
        for arg in expr.operands[1:]:
            result += (*sep, *print_expr(arg, 0))
            sep = (",",)
        result += (")",)
        return result
    if isinstance(expr, CGField):
        op_object = expr.operands[CGField.OP_object]
        return [
            *print_expr(op_object, precedence=100),
            "->",
            expr.symbol,
        ]
    if isinstance(expr, CGBinOp):
        op = expr.op
        prec = OP_PRECEDENCE.get(op, -1)
        lhs = expr.operands[0]
        rhs = expr.operands[1]
        if prec >= precedence:
            return [
                *print_expr(lhs, prec),
                f" {expr.op} ",
                *print_expr(rhs, prec),
            ]
        return [
            "(",
            *print_expr(lhs, prec),
            " ",
            expr.op,
            " ",
            *print_expr(rhs, prec),
            ")",
        ]
    raise Exception(f"unexpected expr {type(expr)}")


def render_tokens(out: TextIO, tokens: Sequence[CGToken]) -> None:
    indent = ""
    for token in tokens:
        if token is NL_INDENT:
            indent += "  "
            out.write(f"\n{indent}")
        elif token is NL_DEDENT:
            indent = indent[:-2]
            out.write(f"\n{indent}")
        elif token is NEWLINE:
            out.write(f"\n{indent}")
        else:
            out.write(str(token))


type Matcher = Callable[[CGExpr], CGExpr]


def m_Op(opcode: type, *opmatchers: Matcher) -> Matcher:
    def expr(value: CGExpr) -> CGExpr:
        value_id = literal("unsigned", OP_CXXVALUE_ID[opcode])
        e = op_eq(m_getValueID(value), value_id)
        for idx, opmatcher in enumerate(opmatchers):
            opexpr = m_getOperand(value, l_unsigned(idx))
            e = op_and(e, opmatcher(opexpr))
        return e

    return expr


def m_BinOpUnord(opcode: type, *opmatchers: Matcher) -> Matcher:
    assert len(opmatchers) == 2
    matcher0 = opmatchers[0]
    matcher1 = opmatchers[1]

    def expr(value: CGExpr) -> CGExpr:
        value_id = literal(OP_CXXVALUE_ID[opcode], "unsigned")
        isop = op_eq(m_getValueID(value), value_id)
        op0 = m_getOperand(value, l_unsigned(0))
        op1 = m_getOperand(value, l_unsigned(1))
        return op_and(
            isop,
            op_or(
                op_and(matcher0(op0), matcher1(op1)),
                op_and(matcher0(op1), matcher1(op0)),
            ),
        )

    return expr


def m_Any() -> Matcher:
    def expr(_value: CGExpr) -> CGExpr:
        return l_true

    return expr


def m_ConstantInt(expected_value: int | None) -> Matcher:
    def expr(value: CGExpr) -> CGExpr:
        e = op_eq(
            m_getValueID(value),
            literal("Value::ValueTy", "Value::ConstantIntVal"),
        )
        if expected_value is not None:
            as_cint = call("ConstantInt*", literal("", "cast<ConstantInt>"), value)
            intvalue = method_call("const APInt&", as_cint, "getValue")
            equals = op_eq(intvalue, literal("uint64_t", str(expected_value)))
            e = op_and(e, equals)
        return e

    return expr


def m_Bind(ref: CGRef, matcher: Matcher | None = None) -> Matcher:
    def expr(value: CGExpr) -> CGExpr:
        result_expr: CGExpr
        if matcher is None:
            result_expr = l_true
        else:
            result_expr = matcher(value)
        return bind(ref, value, result_expr)

    return expr


def m_Exact(expected_expr: CGExpr) -> Matcher:
    def expr(value: CGExpr) -> CGExpr:
        return op_eq(expected_expr, value)

    return expr


def m_rule(cond_matcher: Matcher, result_expr: CGExpr) -> Matcher:
    def expr(value: CGExpr) -> CGExpr:
        condition = cond_matcher(value)
        return s_if(condition, s_return(result_expr))

    return expr


def comb1(expr: CGExpr) -> CGExpr:
    if isinstance(expr, CGBinOp):
        lhs = expr.operands[0]
        rhs = expr.operands[1]
        if expr.op == "&&":
            if lhs == l_true:
                return rhs
            if rhs == l_true:
                return lhs
    return expr


def with_operands(expr: CGExpr, new_operands: tuple[CGExpr, ...]) -> CGExpr:
    assert isinstance(expr, CGBlock) or len(new_operands) == len(expr.operands)
    if isinstance(expr, (CGLiteral, CGRef)):
        assert len(new_operands) == 0
        return expr
    if isinstance(expr, (CGCall, CGBind, CGIf, CGReturn, CGBlock)):
        tp = type(expr)
        return tp(expr.ctype, new_operands)
    if isinstance(expr, CGField):
        return CGField(expr.ctype, new_operands, expr.symbol)
    if isinstance(expr, CGBinOp):
        return CGBinOp(expr.ctype, new_operands, expr.op)
    if isinstance(expr, CGVarDecl):
        return CGVarDecl(expr.ctype, new_operands, expr.var_ctype, expr.name)
    raise Exception(f"unexpected expr {type(expr)}")


@dataclass(slots=True, frozen=True)
class CSEWrapper:
    expr: CGExpr

    def __hash__(self) -> int:
        expr = self.expr
        return hash(
            (
                id(type(expr)),
                hash(expr.operands),
            )
        )

    def __eq__(self, other: object) -> bool:
        assert isinstance(other, CSEWrapper)
        expr = self.expr
        other_expr = other.expr
        tp = type(expr)
        if not isinstance(other_expr, tp):
            return False
        for name in tp.__dataclass_fields__:
            value_self = getattr(expr, name)
            value_other = getattr(other_expr, name)
            if value_self != value_other:
                return False
        return True


def combine_step(
    expressions: dict[CSEWrapper, CGExpr],
    namespace: dict[CGRef, CGExpr],
    expr: CGExpr,
) -> CGExpr:
    if isinstance(expr, CGBind):
        ref = expr.operands[CGBind.OP_ref]
        assert isinstance(ref, CGRef)
        value = expr.operands[CGBind.OP_value]
        expr = expr.operands[CGBind.OP_result]
        namespace[ref] = value

    new_operands_list = []
    for use in expr.operands:
        new_use = combine_step(expressions, namespace, use)
        new_operands_list.append(new_use)
    new_operands = tuple(new_operands_list)
    if new_operands != expr.operands:
        expr = with_operands(expr, new_operands)
    while True:
        prev = expr
        if isinstance(expr, CGRef):
            new_expr = namespace.get(expr)
            assert new_expr is not None  # unbound ref?
            expr = new_expr
        expr = comb1(expr)
        if expr is prev:
            break

    expr_wrap = CSEWrapper(expr)
    prev_expr = expressions.get(expr_wrap)
    if prev_expr is None:
        expressions[expr_wrap] = expr
    else:
        expr = prev_expr

    return expr


def combine(expr: CGExpr) -> CGExpr:
    expressions: dict[CSEWrapper, CGExpr] = {}
    namespace: dict[CGRef, CGExpr] = {}
    return combine_step(expressions, namespace, expr)


def _main() -> None:
    cond = m_Op(insns.And, m_Bind(a := ref()), m_Exact(a))
    r0 = m_rule(cond, a)
    r1 = m_rule(m_Op(insns.And, m_Any(), m_Bind(z := ref(), m_ConstantInt(0))), z)

    x = literal("Value*", "x")
    expr: CGExpr = s_block(
        statements=(
            r0(x),
            r1(x),
        )
    )

    expr = combine(expr)

    expr = extract_common(expr)

    tokens = [
        "Value *combine(Value *x) {",
        NL_INDENT,
        *print_statement(expr),
        NL_DEDENT,
        "}",
        NEWLINE,
    ]
    render_tokens(sys.stdout, tokens)


if __name__ == "__main__":
    _main()
