"""Generated EVEX choices retain opcode identity and feature requirements."""

from __future__ import annotations

import builtins

from mir.mioperation import MIOperationName
from x86.evex import evex_forms
from x86.gen.features import X86Feature
from x86.gen.instructions import (
    EVEX_FORMS,
    I_VADDPSrr,
    I_VADDPSZ128rr,
    I_VPADDWrr,
)


def test_evex_table_uses_opcodes_and_features() -> None:
    assert isinstance(EVEX_FORMS, getattr(builtins, "frozendict", dict))
    for vex, (evex, required) in EVEX_FORMS.items():
        assert isinstance(vex, MIOperationName)
        assert isinstance(evex, MIOperationName)
        assert all(isinstance(feature, X86Feature) for feature in required)
    evex, required = EVEX_FORMS[I_VADDPSrr]
    assert evex is I_VADDPSZ128rr
    assert required == (X86Feature.FeatureAVX512, X86Feature.FeatureVLX)


def test_evex_forms_require_their_features() -> None:
    assert not evex_forms(X86Feature.FeatureAVX512)
    baseline = X86Feature.FeatureAVX512 | X86Feature.FeatureVLX
    forms = evex_forms(baseline)
    assert forms[I_VADDPSrr] is I_VADDPSZ128rr
    assert I_VPADDWrr not in forms
    assert I_VPADDWrr in evex_forms(baseline | X86Feature.FeatureBWI)
