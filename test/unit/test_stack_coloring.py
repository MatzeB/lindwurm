"""Frame sharing follows contents liveness while retaining logical objects."""

from __future__ import annotations

import platform
import shutil
import subprocess
import sys
from dataclasses import replace
from io import StringIO
from pathlib import Path

import pytest

from mir.mifunction import MIFunction
from mir.mioperation import FixedRegisterResult
from mir.mistack import StackObject
from mir.stack_model import StackModel
from mir.verify import MIVerifyContext, check_function
from mir_print.print import print_function
from regalloc.stack_coloring import color_stack_objects
from scheduler.block_layout import layout_blocks
from test.mir.fixtures import parse_mir_fragment
from x86.emit import x86_emit_function
from x86.frame import x86_layout_frame
from x86.gen.registers import R_RAX
from x86.policy import function_policy
from x86.print import print_context
from x86.prologue_epilogue import x86_prologue_epilogue
from x86.stack_ssa import x86_reconstruct_stack_contents

_FRAME = """
    a: size=8, align=8, does_not_escape=true, model=direct
    b: size=8, align=8, does_not_escape=true, model=direct
"""
_SEQUENTIAL = """
    %sa:state = x.MOV64mr [a] %f:state, %x:x.gr64
    %la:state, %va:x.gr64[x.rax] = x.MOV64rm [a] %f:state
    %sb:state = x.MOV64mr [b] %f:state, %y:x.gr64
    %lb:state, %vb:x.gr64[x.rcx] = x.MOV64rm [b] %f:state
"""


def _verify(function: MIFunction) -> None:
    context = MIVerifyContext()
    check_function(context, function)
    assert not context.errors, "\n".join(context.errors)


def _parse(source: str) -> MIFunction:
    (function,) = parse_mir_fragment(StringIO(source))
    _verify(function)
    x86_reconstruct_stack_contents(function)
    _verify(function)
    return function


def _straight(body: str = _SEQUENTIAL, frame: str = _FRAME) -> MIFunction:
    return _parse(f"""func @f scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rdi, %y:x.rsi, %rsp:x.rsp, %z:x.xmm0):
        %f:state = g.frame_setup %s:state
        {body}
        x.RET64
        > ^exit %f
        ^exit(%e:state):
      frame {{ {frame} }}
    }}""")


def _slots(function: MIFunction) -> tuple[StackObject, StackObject]:
    a, b = function.stack_objects[:2]
    return a, b


def _roundtrip(function: MIFunction) -> None:
    text = StringIO()
    print_function(print_context(text), function)
    (parsed,) = parse_mir_fragment(StringIO(text.getvalue()))
    _verify(parsed)
    again = StringIO()
    print_function(print_context(again), parsed)
    assert again.getvalue() == text.getvalue()


def _layout(function: MIFunction, *, stack_coloring: bool = True) -> None:
    """Frame layout with every store kept a store: pushing one at the frame
    setup takes its slot out of coloring (doc/x86_isel.md, "Pushing stores
    at the frame setup")."""
    policy = replace(function_policy(function), prologue_spill_pushes=False)
    x86_layout_frame(function, policy, stack_coloring=stack_coloring)


def test_disjoint_contents_share_offsets_and_retain_identity() -> None:
    function = _straight()
    a, b = _slots(function)
    results = [
        r for block in function.blocks for op in block.operations for r in op.results
    ]
    _layout(function)
    assert a is not b and a.offset == b.offset == 0
    assert function.frame_size == 8
    assert results == [
        r for block in function.blocks for op in block.operations for r in op.results
    ]
    _verify(function)
    _roundtrip(function)
    x86_prologue_epilogue(function)
    _verify(function)
    _roundtrip(function)


def test_disabled_coloring_keeps_distinct_offsets_and_contents_ssa() -> None:
    function = _straight()
    a, b = _slots(function)
    _layout(function, stack_coloring=False)
    assert a.offset == 0 and b.offset == 8
    assert function.frame_size == 24
    assert a.model is b.model is StackModel.CONTENTS_SSA
    _verify(function)


@pytest.mark.parametrize(
    "body",
    [
        # Simultaneously live stored bytes.
        """%sa:state = x.MOV64mr [a] %f:state, %x:x.gr64
        %sb:state = x.MOV64mr [b] %f:state, %y:x.gr64
        %la:state, %va:x.gr64[x.rax] = x.MOV64rm [a] %f:state
        %lb:state, %vb:x.gr64[x.rcx] = x.MOV64rm [b] %f:state""",
        # Even an unread store would corrupt a's live bytes.
        """%sa:state = x.MOV64mr [a] %f:state, %x:x.gr64
        %sb:state = x.MOV64mr [b] %f:state, %y:x.gr64
        %la:state, %va:x.gr64[x.rax] = x.MOV64rm [a] %f:state""",
        # The first version of a is dead; its second write conflicts with b.
        """%sa:state = x.MOV64mr [a] %f:state, %x:x.gr64
        %la:state, %va:x.gr64[x.rax] = x.MOV64rm [a] %f:state
        %sb:state = x.MOV64mr [b] %f:state, %y:x.gr64
        %sa2:state = x.MOV64mr [a] %f:state, %x:x.gr64
        %lb:state, %vb:x.gr64[x.rcx] = x.MOV64rm [b] %f:state""",
        # A partial store must preserve the bytes the first store wrote.
        _SEQUENTIAL
        + """
        %partial:state = x.MOV32mr [a+4] %f:state, %x:x.gr64<sub_32bit>
        %la2:state, %va2:x.gr64[x.rdx] = x.MOV64rm [a] %f:state""",
        # Reading initial contents must count even without a supplying store.
        """%sb:state = x.MOV64mr [b] %f:state, %y:x.gr64
        %la:state, %va:x.gr64[x.rax] = x.MOV64rm [a] %f:state""",
    ],
)
def test_interfering_objects_never_share(body: str) -> None:
    function = _straight(body)
    a, b = _slots(function)
    _layout(function)
    assert a.offset != b.offset
    _verify(function)


def test_all_versions_can_share_when_overwrites_follow_last_reads() -> None:
    function = _straight(
        _SEQUENTIAL
        + """
      %sa2:state = x.MOV64mr [a] %f:state, %x:x.gr64
      %la2:state, %va2:x.gr64[x.rdx] = x.MOV64rm [a] %f:state
    """
    )
    _layout(function)
    a, b = _slots(function)
    assert a.offset == b.offset


def test_folded_reload_extends_lifetime() -> None:
    function = _straight("""
      %sa:state = x.MOV64mr [a] %f:state, %x:x.gr64
      %sb:state = x.MOV64mr [b] %f:state, %y:x.gr64
      %sum:state, %r:x.gr64[x.rdi], %flags:x.eflags = x.ADD64rm [a] %f:state, %x:x.gr64
    """)
    _layout(function)
    a, b = _slots(function)
    assert a.offset != b.offset


def test_different_sizes_and_alignments_share_a_large_enough_color() -> None:
    function = _straight(
        "%outgoing:state = x.MOV64mr [c] %f:state, %x:x.gr64\n"
        + _SEQUENTIAL.replace(
            "%sb:state = x.MOV64mr [b] %f:state, %y:x.gr64",
            "%sb:state = x.MOVUPSmr [b] %f:state, %z:x.vr128",
        ).replace(
            "%lb:state, %vb:x.gr64[x.rcx] = x.MOV64rm [b] %f:state",
            "%lb:state, %vb:x.vr128x[x.xmm1] = x.MOVUPSrm [b] %f:state",
        ),
        _FRAME.replace("b: size=8, align=8", "b: size=16, align=16")
        + "c: size=8, align=8, outgoing=0",
    )
    a, b = _slots(function)
    colors = color_stack_objects(function, [a, b])
    assert colors[a] is colors[b]
    assert colors[a].size_bytes == colors[a].alignment == 16
    _layout(function)
    assert a.offset == b.offset == 16
    assert function.stack_objects[2].offset == 0
    assert function.frame_size == 40
    assert a.size_bytes == 8 and b.size_bytes == 16


@pytest.mark.parametrize("model", [StackModel.OPAQUE, StackModel.DIRECT_ACCESSES])
def test_only_contents_ssa_objects_are_candidates(model: StackModel) -> None:
    function = _straight()
    a, b = _slots(function)
    a.model = model
    assert a not in color_stack_objects(function, [a, b])


def test_escaped_and_reserved_objects_are_excluded() -> None:
    function = _straight()
    a, b = _slots(function)
    a.does_not_escape = False
    assert a not in color_stack_objects(function, [a, b])
    a.does_not_escape = True
    assert a not in color_stack_objects(function, [a, b], excluded={a})
    a.incoming_offset = 8
    assert a not in color_stack_objects(function, [a, b])
    a.incoming_offset = None
    a.outgoing_offset = 0
    assert a not in color_stack_objects(function, [a, b])


def test_coloring_checks_every_member_of_a_color() -> None:
    # a and b can share, as can a and c; b and c cannot. Checking only the
    # representative a would incorrectly put all three in the same storage.
    function = _straight(
        _SEQUENTIAL.replace(
            "%lb:state", "%sc:state = x.MOV64mr [c] %f:state, %x:x.gr64\n    %lb:state"
        ),
        _FRAME + "c: size=8, align=8, does_not_escape=true, model=direct",
    )
    _layout(function)
    a, b, c = function.stack_objects
    assert a.offset == b.offset and c.offset != b.offset


def test_mutually_exclusive_branches_share_storage() -> None:
    function = _parse(f"""func @f scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rdi):
        %f:state = g.frame_setup %s:state
        %flags:x.eflags = x.TEST64rr %x:x.gr64, %x:x.gr64
        x.JCC_1 [$x.equal] %flags:x.eflags
        > ^left %s
        > ^right %s
      ^left(%l:state):
        %sa:state = x.MOV64mr [a] %f:state, %x:x.gr64
        %la:state, %va:x.gr64[x.rax] = x.MOV64rm [a] %f:state
        x.JMP_1
        > ^join %la
      ^right(%r:state):
        %sb:state = x.MOV64mr [b] %f:state, %x:x.gr64
        %lb:state, %vb:x.gr64[x.rax] = x.MOV64rm [b] %f:state
        x.JMP_1
        > ^join %lb
        ^join(%j:state):
          x.RET64
        > ^exit %j
      ^exit(%e:state):
      frame {{ {_FRAME} }}
    }}""")
    _layout(function)
    a, b = _slots(function)
    assert a.offset == b.offset
    _verify(function)


def test_loop_carried_contents_interfere_with_body_write() -> None:
    function = _parse(f"""func @f scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rdi):
        %f:state = g.frame_setup %s:state
        %sa:state = x.MOV64mr [a] %f:state, %x:x.gr64
        x.JMP_1
        > ^loop %sa
      ^loop(%l:state):
        %sb:state = x.MOV64mr [b] %f:state, %x:x.gr64
        %la:state, %va:x.gr64[x.rax] = x.MOV64rm [a] %f:state
        %sa2:state = x.MOV64mr [a] %f:state, %x:x.gr64
        x.JMP_1
        > ^loop %sa2
        ^exit():
      frame {{ {_FRAME} }}
    }}""")
    _layout(function)
    a, b = _slots(function)
    assert a.offset != b.offset
    _verify(function)


def test_native_shared_storage_preserves_values(tmp_path: Path) -> None:
    cc = shutil.which("cc")
    if cc is None or platform.system() != "Linux" or platform.machine() != "x86_64":
        pytest.skip("requires Linux x86-64 and a C toolchain")
    function = _straight(
        _SEQUENTIAL
        + """
        %out:x.gr64[x.rax], %flags:x.eflags = x.ADD64rr %va:x.gr64, %vb:x.gr64
    """
    )
    function.exit().add_argument(FixedRegisterResult(R_RAX))
    function.entry().outs[0].add_operand(function.entry().operations[-2].results[0])
    _layout(function)
    a, b = _slots(function)
    assert a.offset == b.offset
    x86_prologue_epilogue(function)
    _verify(function)
    layout_blocks(function)
    assembly, harness, executable = (
        tmp_path / "f.s",
        tmp_path / "main.c",
        tmp_path / "run",
    )
    with assembly.open("w", encoding="utf-8") as output:
        x86_emit_function(output, "f", function)
    harness.write_text(
        """
      extern long f(long, long);
      int main(void) {
        return f(123, 456) != 579 || f(-17, 22) != 5;
      }
    """,
        encoding="utf-8",
    )
    subprocess.run(
        [cc, str(assembly), str(harness), "-o", str(executable)],
        check=True,
        capture_output=True,
    )
    subprocess.run([str(executable)], check=True, capture_output=True)


def test_codegen_cli_coloring_switch(tmp_path: Path) -> None:
    # A call on a rare path spills values whose slots coloring can share.
    # The switch must preserve reconstruction and only affect final offsets.
    source = Path("test/x86/regalloc/regalloc_preserve_check.ll")
    frames = []
    for options in ([], ["--stack-coloring"], ["--no-stack-coloring"]):
        output = tmp_path / f"frame-{len(frames)}.mi"
        subprocess.run(
            [
                sys.executable,
                "cg_test.py",
                "--no-prologue-spill-pushes",
                *options,
                "--function=check",
                "--stop-after=x86.frame.x86_layout_frame",
                str(source),
                "-o",
                str(output),
            ],
            check=True,
            capture_output=True,
        )
        with output.open(encoding="utf-8") as fp:
            (function,) = parse_mir_fragment(fp)
        assert any(
            slot.model is StackModel.CONTENTS_SSA for slot in function.stack_objects
        )
        frames.append(function.frame_size)
    assert frames[0] == frames[1] < frames[2]


def test_pushed_callee_save_slot_is_not_shared() -> None:
    function = _parse(
        f"""func @f scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rbx, %y:x.rsi, %rsp:x.rsp):
        %f:state = g.frame_setup %s:state
        {_SEQUENTIAL}
        x.RET64
        > ^exit %f, %va
        ^exit(%e:state, %caller:x.rbx):
      frame {{ {_FRAME} }}
    }}""".replace("%va:x.gr64[x.rax]", "%va:x.gr64[x.rbx]")
        # Another value in RBX makes it a save (drop_unwritten()).
        .replace(
            "%la:state,",
            "%z:x.gr64[x.rbx] = x.MOV64rr %y:x.gr64\n"
            "    %sz:state = x.MOV64mr [b] %f:state, %z:x.gr64\n"
            "    %la:state,",
        )
    )
    _layout(function)
    a, b = _slots(function)
    assert a.pushed is not None and b.pushed is None
    assert a.offset != b.offset
    x86_prologue_epilogue(function)
    _verify(function)


def test_merge_contents_remain_live_on_predecessor_edges() -> None:
    function = _parse(f"""func @f scheduled registers_assigned {{
      ^entry(%s:state, %x:x.rdi):
        %f:state = g.frame_setup %s:state
        %flags:x.eflags = x.TEST64rr %x:x.gr64, %x:x.gr64
        x.JCC_1 [$x.equal] %flags:x.eflags
        > ^left %s
        > ^right %s
      ^left(%l:state):
        %sa:state = x.MOV64mr [a] %f:state, %x:x.gr64
        %dead:state = x.MOV64mr [b] %f:state, %x:x.gr64
        x.JMP_1
        > ^join %sa
      ^right(%r:state):
        %sa2:state = x.MOV64mr [a] %f:state, %x:x.gr64
        x.JMP_1
        > ^join %sa2
      ^join(%j:state):
        %la:state, %va:x.gr64[x.rax] = x.MOV64rm [a] %f:state
        x.RET64
        > ^exit %la, %va
        ^exit(%e:state, %result:x.rax):
      frame {{ {_FRAME} }}
    }}""")
    _layout(function)
    a, b = _slots(function)
    assert a.offset != b.offset
    _verify(function)
