"""The packed memory forms selection folds loads into all have a VEX form.

A legacy memory operand has to be aligned to 16 bytes, so that a form without
one would keep a load that only AVX allows to fold.
"""

from __future__ import annotations

from x86.instruction_lists import PACKED_MEMORY_FORMS, VEX_SAME_INPUTS


def test_packed_memory_forms_have_vex_forms() -> None:
    missing = [
        op.name
        for op in PACKED_MEMORY_FORMS.values()
        if not op.name.startswith("V") and op not in VEX_SAME_INPUTS
    ]
    assert not missing
