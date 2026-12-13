"""Pointers of a function that may point into the same object.

`pointer_classes()` walks a function once and joins a pointer with what it is
computed from: a GEP, `ptr_add`, cast or `freeze` with its operand, a select
with both of its values, a block argument with what its edges pass. In

    %p = g.gep %a, 1
    %q = g.select %c, %p, %b

`%a`, `%b`, `%p` and `%q` are one class. A global is the same object in each
operation that names it, also inside a constant expression. Null, undef and
poison join nothing. Pointers of different classes may still alias, such as
two function arguments or a loaded pointer: this is for choices between
correct forms of an access, not a proof.

`find()` is as good as constant, so that a query per memory intrinsic costs
no search, where `underlying_objects()` of isel/simplify/value_tracking.py
walks the definitions each time and gives up after a few steps.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from ir.ir import Operation, Value
from isel import generic_ops as ops
from isel import matchers as g
from isel.generic_ext_ops import I_PtrAdd
from isel.simplify.value_tracking import POINTER_PRESERVING
from llvm_ir.constants import Constant, ConstantExpr
from llvm_ir.globals import GlobalValue
from llvm_ir.types import PointerType
from mir.mifunction import MIFunction
from mir.mistate import type_state

_FROM_OPERAND = frozenset(
    (ops.I_GetElementPtr, I_PtrAdd, ops.I_BitCast, ops.I_AddrSpaceCast, ops.I_Freeze)
)


@dataclass(slots=True)
class PointerClasses:
    _parent: dict[object, object] = field(default_factory=dict, repr=False)

    def find(self, pointer: Value) -> object:
        """What stands for the class of `pointer`; compare it by identity."""
        node = root = _object(pointer)
        parent = self._parent
        while (above := parent.get(root, root)) is not root:
            root = above
        while (above := parent.get(node, node)) is not root:
            parent[node], node = root, above
        return root

    def join(self, a: Value, b: Value) -> None:
        if _joins_nothing(a) or _joins_nothing(b):
            return
        first, second = self.find(a), self.find(b)
        if first is not second:
            self._parent[first] = second


def is_pointer(value: Value) -> bool:
    """Whether `value` is a single pointer."""
    return value.type is not type_state and isinstance(g.value_type(value), PointerType)


def pointer_classes(function: MIFunction) -> PointerClasses:
    """The classes of all pointers of `function`."""
    classes = PointerClasses()
    for block in function:
        for argument in block.arguments:
            if is_pointer(argument):
                for edge in block.ins:
                    classes.join(argument, edge.operands[argument.number].value)
        for operation in block:
            for source in _sources(operation):
                if is_pointer(source) and is_pointer(operation.results[0]):
                    classes.join(operation.results[0], source)
    return classes


def _sources(operation: Operation) -> list[Value]:
    """The operands whose object the result points into."""
    name = operation.name
    if name in _FROM_OPERAND:
        return [operation.operands[0].value]
    if name is ops.I_Select:
        return [operation.operands[1].value, operation.operands[2].value]
    if name is ops.I_BuiltinCall:
        callee = operation.props(ops.BuiltinCallProperties).callee_name
        if callee.startswith(POINTER_PRESERVING):
            return g.call_arguments(operation)[:1]
    return []


def _object(pointer: Value) -> object:
    """The global that a constant pointer points into, else `pointer`."""
    base = g.payload(pointer)
    while isinstance(base, ConstantExpr) and isinstance(base.type, PointerType):
        base = base.operands[0]
    return base if isinstance(base, GlobalValue) else pointer


def _joins_nothing(pointer: Value) -> bool:
    if pointer.owner.name in (ops.I_IConst, ops.I_UndefValue, ops.I_PoisonValue):
        return True
    return isinstance(g.payload(pointer), Constant) and not isinstance(
        _object(pointer), GlobalValue
    )
