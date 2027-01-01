"""An invoke's normal edge split for its result keeps the state argument.

Merging the indirectbrs of a function lets a target be reached from paths
that never passed an invoke's normal edge; the invoke's result then gets a
block of its own on that edge (`_defining_block()` of isel/llvm2mir.py).
Like every block it begins with a state argument: AArch64 selection reads
the state of each edge from it.
"""

from __future__ import annotations

from io import StringIO
from pathlib import Path

from aarch64.driver import AARCH64_DRIVER
from aarch64.passes import AArch64Options
from isel.llvm2mir import llvm2mir
from llvm_ir.module import Module
from llvm_parse.parser import parse
from mir.mimodule import MIModule
from mir.mistate import StateType
from mir.mitarget import MITarget
from mir.targets import resolve_target
from passes.driver import CGContext, cg_function

INPUT = Path(__file__).parent.parent / "x86/conditions/indirectbr_invoke.ll"


def _module(triple: str) -> Module:
    text = f'target triple = "{triple}"\n' + INPUT.read_text()
    module = parse(StringIO(text), resolve_target=resolve_target)
    assert module is not None
    return module


def test_every_block_has_a_state_argument() -> None:
    for triple in ("x86_64-unknown-linux-gnu", "aarch64-unknown-linux-gnu"):
        module = _module(triple)
        target = MITarget(triple, "e-m:e-i64:64-i128:128-n32:64-S128")
        for source in module.functions:
            if not source.basic_blocks:
                continue
            function = llvm2mir(source, module=MIModule(target, data=module))
            for block in function.blocks[:-1]:
                assert block.arguments, block
                assert isinstance(block.arguments[0].type, StateType), block


def test_aarch64_compiles() -> None:
    module = _module("aarch64-unknown-linux-gnu")
    out = StringIO()
    ctx = CGContext(
        out,
        {},
        target=AARCH64_DRIVER,
        options=AArch64Options(check_regalloc=True),
        verify_each=True,
    )
    defined = [f for f in module.functions if f.basic_blocks]
    for number, function in enumerate(defined):
        cg_function(ctx, function, number)
    assert "br\tx" in out.getvalue()
