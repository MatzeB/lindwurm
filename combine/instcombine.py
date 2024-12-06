# ruff: noqa: N802, N816
from __future__ import annotations

import sys
from dataclasses import dataclass
from typing import Callable, Generator, Sequence, TextIO, TypeAlias

import llvm_ir.instructions as insns
from llvm_ir.constants import ConstantInt

OP_CXXTYPE = {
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

OP_CXXVALUE_ID = {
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
    OP_function = 0


@dataclass(slots=True, frozen=True)
class CGField(CGExpr):
    symbol: str
    OP_object = 0
    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True, frozen=True)
class CGBinOp(CGExpr):
    op: str
    OP_lhs = 0
    OP_rhs = 1
    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True, frozen=True)
class CGRule(CGExpr):
    OP_condition = 0
    OP_result = 1


@dataclass(slots=True, frozen=True)
class CGRef(CGExpr):
    OP_value = 0


@dataclass(slots=True, frozen=True)
class CGBind(CGExpr):
    OP_ref = 0
    OP_value = 1
    OP_result = 2


def literal(ctype: str, value: str) -> CGLiteral:
    return CGLiteral(ctype=ctype, operands=(), value=value)


def field(ctype: str, obj: CGExpr, symbol: str) -> CGField:
    return CGField(ctype=ctype, operands=(obj,), symbol=symbol)


def call(ctype: str, function: CGExpr, *args: Sequence[CGExpr]) -> CGCall:
    assert function.ctype == ""
    return CGCall(ctype=ctype, operands=(function, *args))


def method_call(
    ctype: str, obj: CGExpr, symbol: str, *args: Sequence[CGExpr]
) -> CGCall:
    method = field("", obj, symbol)
    return call(ctype, method, *args)


def binop(ctype: str, lhs: CGExpr, op: str, rhs: CGExpr) -> CGBinOp:
    return CGBinOp(ctype=ctype, operands=(lhs, rhs), op=op)


def rule(condition: CGExpr, result: CGExpr) -> CGRule:
    return CGRule(ctype="void", operands=(condition, result))


def bind(ref: CGRef, value: CGExpr, result: CGExpr) -> CGBind:
    return CGBind(ctype=result.ctype, operands=(ref, value, result))


def ref(ctype: str = "Value*") -> CGRef:
    return CGRef(ctype=ctype, operands=())


def op_eq(lhs: CGRef, rhs: CGRef) -> CGBinOp:
    return binop("bool", lhs, "==", rhs)


def op_and(lhs: CGExpr, rhs: CGExpr) -> CGBinOp:
    return binop("bool", lhs, "&&", rhs)


def op_or(lhs: CGExpr, rhs: CGExpr) -> CGBinOp:
    return binop("bool", lhs, "||", rhs)


def known_method(
    ctype: str, symbol: str, arg_types: Sequence[str]
) -> Callable[[CGExpr, Sequence[CGExpr]], CGExpr]:
    def call(obj: CGExpr, *args: Sequence[CGExpr]) -> CGExpr:
        assert len(args) == len(arg_types)
        for arg, expected_type in zip(args, arg_types):
            assert arg.ctype == expected_type
        return method_call(ctype, obj, symbol, *args)

    return call


m_getOperand = known_method("Value*", "getOperand", ("unsigned",))
m_getValueID = known_method("unsigned", "getValueID", ())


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


def operands(expr: CGExpr) -> Generator[CGExpr]:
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


# def cg_rule(namespace: dict[CGExpr, str], rule: CGBinOp) -> Sequence[CGToken]:
#    num_uses = usercount(rule)
#
#    assert rule.op == "rule"
#    condition = rule.operands[OP_lhs]
#    conjunctions = []
#    c = condition
#    while isinstance(c, CGBinOp) and c.op == "&&":
#        conjunctions.append(c.operands[CGBinOp.OP_lhs])
#        c = c.operands[CGBinOp.OP_rhs]
#    conjunctions.append(c)
#
#    for c in conjunctions:
#        for e in subexpressions(c):
#            if num_uses[e] > 1:
#                pass


def cg_expr(
    namespace: dict[CGExpr, str], expr: CGExpr, precedence: int = -1
) -> Sequence[CGToken]:
    name = namespace.get(expr)
    if name is not None:
        return (literal(name, ctype=expr.ctype),)
    if isinstance(expr, CGLiteral):
        return (expr.value,)
    if isinstance(expr, CGCall):
        function = expr.operands[CGCall.OP_function]
        result = [*cg_expr(namespace, function, precedence=100), "("]
        sep = ()
        for arg in expr.operands[1:]:
            result += (*sep, *cg_expr(namespace, arg, 0))
            sep = (",",)
        result += (")",)
        return result
    if isinstance(expr, CGField):
        op_object = expr.operands[CGField.OP_object]
        return [
            *cg_expr(namespace, op_object, precedence=100),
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
                *cg_expr(namespace, lhs, prec),
                f" {expr.op} ",
                *cg_expr(namespace, rhs, prec),
            ]
        return [
            "(",
            *cg_expr(namespace, lhs, prec),
            " ",
            expr.op,
            " ",
            *cg_expr(namespace, rhs, prec),
            ")",
        ]
    if isinstance(expr, CGRule):
        condition = expr.operands[0]
        result = expr.operands[1]
        return [
            "if (",
            *cg_expr(namespace, condition),
            ") {",
            NL_INDENT,
            "return ",
            *cg_expr(namespace, result),
            ";",
            NL_DEDENT,
            "}",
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
            out.write(token)


l_true = literal("true", "bool")
l_false = literal("false", "bool")


Matcher: TypeAlias = Callable[[CGExpr], CGExpr]


def m_Op(opcode: type, *opmatchers: Sequence[Matcher]) -> Matcher:
    def expr(value: CGExpr) -> CGExpr:
        value_id = literal("unsigned", OP_CXXVALUE_ID[opcode])
        e = op_eq(m_getValueID(value), value_id)
        for idx, opmatcher in enumerate(opmatchers):
            opexpr = m_getOperand(value, l_unsigned(idx))
            e = op_and(e, opmatcher(opexpr))
        return e

    return expr


def m_BinOpUnord(opcode: type, *opmatchers: Sequence[Matcher]) -> Matcher:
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
            m_getValueID(value), literal("unsigned", "Value::ConstantIntVal")
        )
        if expected_value is not None:
            as_cint = call(
                "ConstantInt*", literal("", "cast<ConstantInt>"), value
            )
            intvalue = method_call("const APInt&", as_cint, "getValue")
            equals = op_eq(intvalue, literal("uint64_t", str(expected_value)))
            e = op_and(e, equals)
        return e

    return expr


def m_Bind(ref: CGRef, matcher: Matcher | None = None) -> Matcher:
    def expr(value: CGExpr) -> CGExpr:
        if matcher is None:
            result_expr = l_true
        else:
            result_expr = matcher(value)
        return bind(ref, value, result_expr)

    return expr


def m_Exact(expected_expr: CGExpr) -> Matcher:
    def expr(value: CGExpr) -> CGExpr:
        return binop(expected_expr, "==", value)

    return expr


def m_rule(cond_matcher: Matcher, result_expr: CGExpr) -> Matcher:
    def expr(value: CGExpr) -> CGExpr:
        condition = cond_matcher(value)
        return rule(condition, result_expr)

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


def with_operands(expr: CGExpr, new_operands: type[CGExpr, ...]) -> CGExpr:
    assert len(new_operands) == len(expr.operands)
    if isinstance(expr, (CGLiteral, CGRef)):
        assert len(new_operands) == 0
        return expr
    if isinstance(expr, (CGCall, CGBind, CGRule)):
        tp = type(expr)
        return tp(expr.ctype, new_operands)
    if isinstance(expr, CGField):
        return CGField(expr.ctype, new_operands, expr.symbol)
    if isinstance(expr, CGBinOp):
        return CGBinOp(expr.ctype, new_operands, expr.op)
    raise Exception(f"unexpected expr {type(expr)}")


def combine(namespace: dict[CGRef, CGExpr], expr: CGExpr) -> CGExpr:
    if isinstance(expr, CGBind):
        ref = expr.operands[CGBind.OP_ref]
        value = expr.operands[CGBind.OP_value]
        expr = expr.operands[CGBind.OP_result]
        namespace[ref] = value

    new_operands = []
    for use in expr.operands:
        new_use = combine(namespace, use)
        new_operands.append(new_use)
    new_operands = tuple(new_operands)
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
    return expr


def _main() -> None:
    # cond = m_Op(insns.And, m_Bind(a := ref()), m_Exact(a))
    # r0 = m_rule(cond, a)

    r1 = m_rule(
        m_Op(insns.And, m_Any(), m_Bind(z := ref(), m_ConstantInt(0))), z
    )

    x = literal("Value*", "x")
    expr = r1(x)

    expr = combine({}, expr)

    tokens = [
        "Value *combine(Value *x) {",
        NL_INDENT,
        *cg_expr({}, expr),
        NL_DEDENT,
        "}",
        NEWLINE,
    ]
    render_tokens(sys.stdout, tokens)


if __name__ == "__main__":
    _main()
