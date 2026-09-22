from __future__ import annotations

from io import StringIO

import pytest

from mir.block_layout import BlockLayout
from mir.mifunction import MIFunction
from mir.verify import MIVerifyContext, check_function
from x86 import emit
from x86.parse import parse_mir


@pytest.mark.parametrize("instruction", ["JRCXZ count:%RCX", "LOOP"])
@pytest.mark.parametrize("next_target", ["taken", "not_taken", "same"])
def test_fixed_branch_retains_its_instruction_and_label(
    monkeypatch: pytest.MonkeyPatch, instruction: str, next_target: str
) -> None:
    not_taken_body = (
        "JMP_1\n  taken: s2" if next_target == "same" else "RET64\n  exit: s2"
    )
    function = parse_mir(
        StringIO(f"""mi_function example scheduled registers_assigned {{
  entry(s:state, count:%RCX) {{
    {instruction}
  taken: s
  not_taken: s
  }}
  taken(s1:state) {{
    RET64
  exit: s1
  }}
  not_taken(s2:state) {{
    {not_taken_body}
  }}
  exit(s3:state) {{
  }}
}}
""")
    )[0]
    entry, taken, not_taken, _ = function.blocks
    # Emission must work with either target next, even if layout would prefer
    # the not-taken edge. Forwarding can also make the two targets coincide.
    order = [entry, taken, not_taken]
    forward = {}
    if next_target == "not_taken":
        order = [entry, not_taken, taken]
    elif next_target == "same":
        forward = {not_taken: taken}
        order = [entry, taken]

    def layout(_function: MIFunction) -> BlockLayout:
        return BlockLayout(order, forward)

    monkeypatch.setattr(emit, "layout_blocks", layout)
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert not ctx.errors
    out = StringIO()
    emit.x86_emit_function(out, function.name, function)
    assembly = out.getvalue()
    mnemonic = instruction.split()[0].lower()
    label = f".LBB0_{order.index(taken)}"
    assert f"\t{mnemonic}\t{label}\n" in assembly
    assert f"{label}:\n" in assembly
    assert assembly.count("\tjmp\t") == (next_target == "taken")
