"""The AArch64 generated tables and the two supported CPU spellings."""

from __future__ import annotations

from io import StringIO

import pytest

from aarch64.calls import CallProperties
from aarch64.copies import copy_form
from aarch64.gen import instructions as i
from aarch64.gen import registers as r
from aarch64.operands import ExtendOperand, ImmediateOperand, ShiftOperand
from aarch64.policy import (
    RESERVED,
    UnsupportedAttributeError,
    aarch64_policy,
    subtarget_features,
)
from llvm_parse.parser import parse
from mir.mioperation import ControlFlowShape, ReadRegister, WriteRegister
from mir.registers import get_recursive_sub_register


def test_registers() -> None:
    for wide, narrow in zip(
        (*r.CLS_GPR64, r.R_SP), (*r.CLS_GPR32, r.R_WSP), strict=True
    ):
        assert wide.sub_registers[r.AArch64SubReg.sub_32] is narrow
        assert wide.register_units & narrow.register_units == narrow.register_units
    assert not r.R_SP.register_units & r.R_XZR.register_units
    assert all(reg in RESERVED for reg in (r.R_LR, r.R_SP, r.R_XZR))


def test_integer_operands() -> None:
    assert WriteRegister(None, 1, r.R_NZCV) == i.I_SUBSXrs.RES_NZCV
    assert i.I_MOVKWi.RES_Rd == WriteRegister("Rd", 0, r.CLS_GPR32, tied_to=0)
    assert i.I_MOVKXi.RES_Rd == WriteRegister("Rd", 0, r.CLS_GPR64, tied_to=0)
    assert i.I_RET.OP_Rn == ReadRegister("Rn", 0, r.CLS_GPR64)
    assert i.I_RET.control_flow is ControlFlowShape.EXIT
    mov = i.I_MOVKXi.OP_shift
    assert isinstance(mov, ImmediateOperand)
    assert mov.accepts(48) and not mov.accepts(8) and not mov.accepts(64)
    extend = i.I_SUBSXrx.OP_extend
    assert isinstance(extend, ExtendOperand)
    assert extend.accepts(0) and extend.accepts(48 + 4)
    assert not extend.accepts(5) and not extend.accepts(24)
    assert not extend.accepts(-1) and not extend.accepts(64)
    add = i.I_ADDWrs.OP_shift
    logical = i.I_ORRWrs.OP_shift
    assert isinstance(add, ShiftOperand) and isinstance(logical, ShiftOperand)
    assert add.accepts(31) and not add.accepts(32)
    assert logical.accepts(3 << 6) and not add.accepts(3 << 6)


def test_copy_encoding_31() -> None:
    assert copy_form(r.R_X3, r.R_X4) == (i.I_ORRXrs, (r.R_XZR, r.R_X4))
    assert copy_form(r.R_W0, r.R_WZR) == (i.I_ORRWrs, (r.R_WZR, r.R_WZR))
    assert copy_form(r.R_SP, r.R_X4) == (i.I_ADDXri, (r.R_X4,))
    assert copy_form(r.R_W0, r.R_WSP) == (i.I_ADDWri, (r.R_WSP,))
    with pytest.raises(ValueError, match="XZR to SP"):
        copy_form(r.R_SP, r.R_XZR)
    with pytest.raises(ValueError, match="WSP to WZR"):
        copy_form(r.R_WZR, r.R_WSP)


@pytest.mark.parametrize(
    ("cpu", "triple", "attrs"),
    [
        (
            "neoverse-v2",
            "aarch64-unknown-linux-gnu",
            'vscale_range(1,16) "target-features"="+sve,+sve2,-fmv"',
        ),
        (
            "apple-a14",
            "arm64-apple-macosx14.0.0",
            'ssp "target-features"="+pauth,+neon"',
        ),
    ],
)
def test_clang_attributes(cpu: str, triple: str, attrs: str) -> None:
    module = parse(
        StringIO(f'''target triple = "{triple}"
define i32 @f(i32 %x) #0 {{ ret i32 %x }}
attributes #0 = {{ nounwind uwtable "target-cpu"="{cpu}"
  "frame-pointer"="non-leaf-no-reserve" {attrs} }}
''')
    )
    assert module is not None
    policy = aarch64_policy(module.functions[0])
    assert policy.darwin == ("apple" in triple)
    assert policy.target_cpu == cpu
    assert "lse" in policy.features
    assert ("sve" in policy.features) == (cpu == "neoverse-v2")


def test_target_attributes() -> None:
    assert subtarget_features("apple-m1", "") == subtarget_features("apple-a14", "")
    assert "sve2" not in subtarget_features("neoverse-v2", "-sve")
    with pytest.raises(UnsupportedAttributeError, match="no-such-feature"):
        subtarget_features("apple-m1", "+no-such-feature")
    # Turned off and newer than the tables: nothing known depends on it.
    assert subtarget_features("apple-m1", "-no-such-feature,+v8a") == (
        subtarget_features("apple-m1", "+v8a")
    )
    module = parse(StringIO('define void @f() "unknown-attribute" { ret void }'))
    assert module is not None
    with pytest.raises(UnsupportedAttributeError, match="unknown-attribute"):
        aarch64_policy(module.functions[0])


@pytest.mark.parametrize(
    "attribute",
    [
        # The default CPU has SVE, whose predicate registers "all" clears.
        '"zero-call-used-regs"="all"',
        '"probe-stack"="inline-asm"',
    ],
)
def test_unsupported_protection(attribute: str) -> None:
    module = parse(StringIO(f"define void @f() {attribute} {{ ret void }}"))
    assert module is not None
    with pytest.raises(UnsupportedAttributeError, match=attribute.split("=")[0]):
        aarch64_policy(module.functions[0])


@pytest.mark.parametrize(
    "feature", ["reserve-x1", "reserve-x28", "call-saved-x8", "call-saved-x18"]
)
def test_unsupported_register_feature(feature: str) -> None:
    module = parse(
        StringIO(f'define void @f() "target-features"="+{feature}" {{ ret void }}')
    )
    assert module is not None
    with pytest.raises(UnsupportedAttributeError, match=feature):
        aarch64_policy(module.functions[0])


def test_fp_units_and_call_survival() -> None:
    assert not r.FP_UNITS & r.CLS_GPR64.register_units
    mask = CallProperties().clobbers
    units = r.FP_UNITS
    for q in r.CLS_FPR128:
        index = int(q.name[1:])
        d = r.D_REGISTERS[index]
        assert get_recursive_sub_register(q, r.AArch64SubReg.dsub) is d
        for sub in (r.AArch64SubReg.bsub, r.AArch64SubReg.hsub, r.AArch64SubReg.ssub):
            low = get_recursive_sub_register(q, sub)
            assert low and low.register_units == d.register_units
        assert q.register_units == 3 * d.register_units
        all_views = 7 * d.register_units
        assert all_views & units == all_views
        units ^= all_views
        preserved = d.register_units if 8 <= index < 16 else 0
        assert all_views & ~mask == preserved
    assert not units


def test_fp_allocation_order() -> None:
    for cls in (r.CLS_FPR32, r.CLS_FPR64, r.CLS_FPR128):
        assert [int(reg.name[1:]) for reg in cls] == [
            *range(8),
            *range(16, 32),
            *range(8, 16),
        ]
