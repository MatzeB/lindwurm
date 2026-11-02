"""Module-local uniquing of immutable, spelling-preserving LLVM literals.

Create literals through the owning module's ``constants`` pool. Equal keys
return the same Value; integer values are normalized to their signed width,
and floating-point keys are the encoded bits, including NaN payloads and
signed zero. Undef and poison, byte strings and explicit aggregates, and
zeroinitializer and explicit zero elements retain their distinct spellings.

Compound literals are pooled only when every operand already belongs to this
pool. Expressions involving globals, blocks or unresolved references remain
ordinary constants: resolving references and stripping function definitions
can change those operands. Pool keys must never depend on mutable operands.
Canonical literal contents must not be mutated. Each canonical Value has one
combined use list; constructors register each actual User operand occurrence
normally. Per-use state belongs to the user, not the shared literal.

Direct constructors remain available for unattached values and temporary MIR
builder payloads. Their identities have no uniquing guarantee.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass, field
from typing import cast

from .constants import (
    Constant,
    ConstantAggregateZero,
    ConstantByte,
    ConstantData,
    ConstantDataArray,
    ConstantExpr,
    ConstantExprOpcode,
    ConstantFP,
    ConstantInt,
    ConstantPointerNull,
    ConstantTargetNone,
    ConstantTokenNone,
    GetElementPtrConstantExpr,
    PoisonValue,
    UndefValue,
)
from .types import ByteType, IntegerType, Type
from .values import Value


def signed_integer(value: int, bits: int) -> int:
    """Normalize LLVM integer contents; i1 holds 0 or 1."""
    value &= (1 << bits) - 1
    return value - (1 << bits) if bits > 1 and value >> (bits - 1) else value


@dataclass(slots=True)
class ConstantPool:
    _integers: dict[tuple[int, int], ConstantInt] = field(default_factory=dict)
    _bytes: dict[tuple[int, int], ConstantByte] = field(default_factory=dict)
    _floats: dict[tuple[Type, int], ConstantFP] = field(default_factory=dict)
    _strings: dict[tuple[Type, bytes], ConstantDataArray] = field(default_factory=dict)
    _singletons: dict[tuple[type[ConstantData], Type], ConstantData] = field(
        default_factory=dict
    )
    _compounds: dict[tuple[object, ...], Constant] = field(default_factory=dict)
    _owned: set[Constant] = field(default_factory=set, repr=False)

    def integer(self, typ: Type, value: int) -> ConstantInt:
        assert isinstance(typ, IntegerType)
        value = signed_integer(value, typ.bits)
        key = (typ.bits, value)
        result = self._integers.get(key)
        if result is None:
            result = ConstantInt(typ, value)
            self._integers[key] = result
            self._owned.add(result)
        return result

    def byte(self, typ: Type, value: int) -> ConstantByte:
        assert isinstance(typ, ByteType)
        value = signed_integer(value, typ.bits)
        key = (typ.bits, value)
        result = self._bytes.get(key)
        if result is None:
            result = ConstantByte(typ, value)
            self._bytes[key] = result
            self._owned.add(result)
        return result

    def floating(self, typ: Type, bits: int) -> ConstantFP:
        key = (typ, bits)
        result = self._floats.get(key)
        if result is None:
            result = ConstantFP(typ, bits)
            self._floats[key] = result
            self._owned.add(result)
        return result

    def data_array(self, typ: Type, data: bytes) -> ConstantDataArray:
        key = (typ, data)
        result = self._strings.get(key)
        if result is None:
            result = ConstantDataArray(typ, data)
            self._strings[key] = result
            self._owned.add(result)
        return result

    def _singleton[C: ConstantData](self, kind: type[C], typ: Type) -> C:
        key = (kind, typ)
        result = self._singletons.get(key)
        if result is None:
            result = kind(type=typ, operands=[])
            self._singletons[key] = result
            self._owned.add(result)
        return cast(C, result)

    def null(self, typ: Type) -> ConstantPointerNull:
        return self._singleton(ConstantPointerNull, typ)

    def undef(self, typ: Type) -> UndefValue:
        return self._singleton(UndefValue, typ)

    def poison(self, typ: Type) -> PoisonValue:
        return self._singleton(PoisonValue, typ)

    def aggregate_zero(self, typ: Type) -> ConstantAggregateZero:
        return self._singleton(ConstantAggregateZero, typ)

    def target_none(self, typ: Type) -> ConstantTargetNone:
        return self._singleton(ConstantTargetNone, typ)

    def token_none(self, typ: Type) -> ConstantTokenNone:
        return self._singleton(ConstantTokenNone, typ)

    def aggregate[C: Constant](
        self, kind: type[C], typ: Type, operands: Iterable[Value]
    ) -> C:
        elements = tuple(operands)
        pooled = all(element in self._owned for element in elements)
        key = (kind, typ, elements)
        if pooled and (known := self._compounds.get(key)) is not None:
            return cast(C, known)
        result = kind(type=typ, operands=list(elements))
        if pooled:
            self._compounds[key] = result
            self._owned.add(result)
        return result

    def expression(
        self,
        typ: Type,
        opcode: ConstantExprOpcode,
        operands: Iterable[Value],
        *,
        nuw: bool = False,
        nsw: bool = False,
    ) -> ConstantExpr:
        elements = tuple(operands)
        pooled = all(element in self._owned for element in elements)
        key = (ConstantExpr, typ, opcode, elements, nuw, nsw)
        if pooled and (known := self._compounds.get(key)) is not None:
            return cast(ConstantExpr, known)
        result = ConstantExpr(
            typ, operands=list(elements), opcode=opcode, nuw=nuw, nsw=nsw
        )
        if pooled:
            self._compounds[key] = result
            self._owned.add(result)
        return result

    def gep(
        self,
        typ: Type,
        source_element_type: Type,
        operands: Iterable[Value],
        *,
        inbounds: bool = False,
        nuw: bool = False,
        nusw: bool = False,
        in_range: tuple[int, int] | None = None,
    ) -> GetElementPtrConstantExpr:
        elements = tuple(operands)
        pooled = all(element in self._owned for element in elements)
        key = (
            GetElementPtrConstantExpr,
            typ,
            source_element_type,
            elements,
            inbounds,
            nuw,
            nusw,
            in_range,
        )
        if pooled and (known := self._compounds.get(key)) is not None:
            return cast(GetElementPtrConstantExpr, known)
        result = GetElementPtrConstantExpr(
            typ,
            operands=list(elements),
            opcode=ConstantExprOpcode.GETELEMENTPTR,
            source_element_type=source_element_type,
            inbounds=inbounds,
            nuw=nuw,
            nusw=nusw,
            in_range=in_range,
        )
        if pooled:
            self._compounds[key] = result
            self._owned.add(result)
        return result
