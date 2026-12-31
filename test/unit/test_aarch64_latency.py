"""AArch64 latencies follow the Neoverse V2 model, operand rules included."""

from __future__ import annotations

import pytest

from aarch64.gen import instructions as i
from aarch64.gen import registers as r
from aarch64.latency import family_latency, instruction_latency
from aarch64.moves import MoveImmediateProperties, MOVi64imm
from aarch64.stack import STACK_LOAD, STACK_LOAD_D
from ir.ir import Block, Operation
from mir.mifunction import MIFunction
from mir.mioperation import (
    MIOperationName,
    MIOperationProperties,
    RegisterClassResult,
    new_mi_operation,
)


def _operation(
    name: MIOperationName, properties: MIOperationProperties | None = None
) -> Operation:
    function = MIFunction(container=None)
    block = Block(parent=function)
    function.blocks.append(block)
    return new_mi_operation(name, block, properties)


@pytest.mark.parametrize(
    ("name", "properties", "latency"),
    [
        (i.I_ADDXri, i.ADDXriProperties(1, 0), 1),
        (i.I_LDRXui, i.LDRXuiProperties(offset=0), 4),
        (i.I_LDRDui, i.LDRDuiProperties(offset=0), 6),
        (i.I_LDPSWi, i.LDPSWiProperties(offset=0), 5),
        (STACK_LOAD, None, 4),
        (STACK_LOAD_D, None, 6),
        (i.I_MADDXrrr, None, 2),
        (i.I_UMULHrr, None, 3),
        (i.I_SDIVWr, None, 12),
        (i.I_UDIVXr, None, 20),
        (i.I_FADDDrr, None, 2),
        (i.I_FMULSrr, None, 3),
        (i.I_FMADDHrrr, None, 4),
        (i.I_FDIVSrr, None, 10),
        (i.I_FSQRTDr, None, 16),
        (i.I_FCMPDrr, None, 2),
        (i.I_SCVTFUWDri, None, 3),
        (i.I_FMOVXDr, None, 3),
        (i.I_FMOVDXr, None, 2),
        (i.I_ADDv4i32, None, 2),
        (i.I_FCMEQ64, None, 2),
        (i.I_FCVTLv2i32, None, 3),
        (i.I_SCVTFv4f32, None, 4),
        (i.I_SQADDv16i8, None, 2),
        (i.I_FMAXNMv2f64, None, 2),
        (i.I_FMINNMVv4i32v, None, 4),
        (i.I_FRINTMv2f64, None, 3),
        (i.I_FRINTPv4f32, None, 4),
        (i.I_MULv8i16, None, 4),
        (i.I_FMLAv2f64, None, 4),
        (i.I_ADDVv16i8v, None, 6),
        (i.I_ADDVv4i32v, None, 3),
        (i.I_DUPv4i32gpr, None, 3),
        (i.I_INSvi32gpr, i.INSvi32gprProperties(idx=1), 5),
        (i.I_STRXui, i.STRXuiProperties(offset=0), 1),
    ],
)
def test_families(
    name: MIOperationName, properties: MIOperationProperties | None, latency: int
) -> None:
    assert instruction_latency(_operation(name, properties)) == latency


@pytest.mark.parametrize(
    ("name", "shift", "latency"),
    [
        (i.I_ADDXrs, 0, 1),
        (i.I_ADDXrs, 4, 1),  # LSL #4
        (i.I_ADDXrs, 5, 2),
        (i.I_ADDXrs, (1 << 6) | 2, 2),  # LSR #2
        (i.I_ORRXrs, 0, 1),
        (i.I_ORRXrs, 2, 2),
    ],
)
def test_shifted_register(name: MIOperationName, shift: int, latency: int) -> None:
    properties = name.properties_type(shift=shift)
    assert instruction_latency(_operation(name, properties)) == latency


def test_zero_idioms_and_immediates() -> None:
    assert instruction_latency(_operation(i.I_MOVZWi, i.MOVZWiProperties(0, 0))) == 0
    assert instruction_latency(_operation(i.I_MOVZWi, i.MOVZWiProperties(5, 0))) == 1
    assert instruction_latency(_operation(i.I_MOVID, i.MOVIDProperties(0))) == 0
    # MOVZ and three MOVKs, each waiting for the one before.
    moves = _operation(MOVi64imm, MoveImmediateProperties(0x1234_5678_9ABC_DEF1))
    assert instruction_latency(moves) == 4


def test_extr_rotate_idiom() -> None:
    function = MIFunction(container=None)
    block = Block(parent=function)
    function.blocks.append(block)
    source = new_mi_operation(i.I_MOVZXi, block, i.MOVZXiProperties(1, 0))
    value = source.add_result(RegisterClassResult(r.CLS_GPR64))
    other = source.add_result(RegisterClassResult(r.CLS_GPR64))
    rotate = new_mi_operation(i.I_EXTRXrri, block, i.EXTRXrriProperties(3))
    rotate.add_operand(value)
    rotate.add_operand(value)
    extract = new_mi_operation(i.I_EXTRXrri, block, i.EXTRXrriProperties(3))
    extract.add_operand(value)
    extract.add_operand(other)
    assert instruction_latency(rotate) == 1
    assert instruction_latency(extract) == 3


def test_every_instruction_has_an_entry() -> None:
    # A new opcode must be placed in a family of aarch64/latency.py.
    missing = sorted(
        name.name
        for name in vars(i).values()
        if isinstance(name, MIOperationName) and family_latency(name.name) is None
    )
    assert not missing, missing
