"""Keep field views compatible with the generated opcode property schemas."""

from __future__ import annotations

from mir.mioperation import ClobberProperties
from x86.gen.instructions import (
    ADD8miProperties,
    AND32riProperties,
    CALL64pcrel32_INVOKEProperties,
    CALL64pcrel32Properties,
    CMOV32rrProperties,
    LEA64rProperties,
    MOV8mrProperties,
    MOV32riProperties,
    MOV64rmProperties,
)
from x86.operands import (
    CCODE,
    ConditionProperties,
    ConstantAddress,
    DirectCallProperties,
    ImmediateSource2Properties,
    ImmediateSourceProperties,
    MemoryDestinationProperties,
    MemorySource1Properties,
    MemorySourceProperties,
)


def test_generated_properties_implement_field_views() -> None:
    # These assignments check the protocols structurally with the type checker,
    # unlike casting an operation after its opcode has selected a field layout.
    condition: ConditionProperties = CMOV32rrProperties(cond=CCODE.EQUAL)
    immediate: ImmediateSourceProperties = MOV32riProperties(src=ConstantAddress(7))
    immediate2: ImmediateSource2Properties = AND32riProperties(src2=255)
    sources: tuple[MemorySourceProperties, ...] = (
        LEA64rProperties(),
        MOV64rmProperties(),
    )
    source1: MemorySource1Properties = ADD8miProperties(src2=1)
    destination: MemoryDestinationProperties = MOV8mrProperties()
    call = CALL64pcrel32Properties(dst=ConstantAddress(0), clobbers=3)
    invoke = CALL64pcrel32_INVOKEProperties(dst=ConstantAddress(0), clobbers=3)
    calls: tuple[DirectCallProperties, ...] = (call, invoke)
    clobbers: tuple[ClobberProperties, ...] = (call, invoke)

    condition.cond = CCODE.NOT_EQUAL
    assert condition.cond is CCODE.NOT_EQUAL
    assert immediate.src == ConstantAddress(7)
    immediate2.src2 = 7
    assert immediate2.src2 == 7
    for source in sources:
        source.src.base = 1
        assert source.src.base == 1
    source1.src1.base = 2
    assert source1.src1.base == 2
    destination.dst.base = 3
    assert destination.dst.base == 3
    for direct, overwritten in zip(calls, clobbers, strict=True):
        direct.dst.offset = 17
        overwritten.clobbers = 5
    assert call.dst.offset == invoke.dst.offset == 17
    assert call.clobbers == invoke.clobbers == 5
