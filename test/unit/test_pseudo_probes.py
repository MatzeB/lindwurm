"""Pseudo probes as text, in discriminators and on blocks and calls: what
the MIR tests of doc/pseudo_probes.md do not reach."""

from __future__ import annotations

import io

import pytest

from ir.ir import Block
from isel.pseudo_probes import _discriminator_probe, function_guid
from mir.mifunction import MIFunction
from mir.pseudo_probe import (
    ProbeKind,
    PseudoProbe,
    append_block_probes,
    block_probes,
    merge_block_probes,
    parse_probe,
    probe_text,
    set_block_probes,
)
from mir.verify import MIVerifyContext, check_function
from mir_parse.parse import ParseError
from mir_print.print import print_context, print_function
from x86.parse import parse_mir

ONE, TWO = PseudoProbe(7, 1), PseudoProbe(7, 2)

MIR = """\
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"
x = import x86
func @f scheduled {
  ^entry(%0:state) pseudo_probes=(PROBES):
    x.RET64
    > ^exit %0
  ^exit(%1:state):
}
"""


def _parse(probes: str) -> MIFunction:
    (function,) = parse_mir(io.StringIO(MIR.replace("PROBES", probes))).functions
    return function


def _errors(function: MIFunction) -> list[str]:
    ctx = MIVerifyContext()
    check_function(ctx, function)
    return [str(error) for error in ctx.errors]


def _block(*probes: PseudoProbe) -> Block:
    block = Block()
    set_block_probes(block, probes)
    return block


@pytest.mark.parametrize(
    "probe",
    [
        ONE,
        PseudoProbe(2**64 - 1, 3, ProbeKind.DIRECT_CALL, 2),
        PseudoProbe(5, 3, ProbeKind.INDIRECT_CALL, 0, ((8, 2), (9, 0))),
    ],
)
def test_text_round_trip(probe: PseudoProbe) -> None:
    assert parse_probe(probe_text(probe)) == probe


@pytest.mark.parametrize("text", ["", "1 2 3", "1 2 7 0", "1 2 0 0 @ 3", "-1 2 0 0"])
def test_malformed_text(text: str) -> None:
    with pytest.raises(ValueError):
        parse_probe(text)


def test_discriminators() -> None:
    assert _discriminator_probe(0) is None
    assert _discriminator_probe(7) is None
    assert _discriminator_probe(7 | 3 << 3 | 2 << 26) == (3, ProbeKind.DIRECT_CALL, 0)
    # Sixteen bits of index, or thirteen beside a base discriminator.
    assert _discriminator_probe(7 | 0xFFFF << 3) == (0xFFFF, ProbeKind.BLOCK, 0)
    shared = 7 | 0xFFFF << 3 | 1 << 28 | 1 << 26 | 2 << 29
    assert _discriminator_probe(shared) == (0x1FFF, ProbeKind.INDIRECT_CALL, 2)


def test_guid() -> None:
    # Function::getGUIDAssumingExternalLinkage("main").
    assert function_guid(b"main") == 15822663052811949562


def test_joined_and_merged_blocks() -> None:
    joined = _block(ONE)
    append_block_probes(joined, _block(TWO, ONE))
    # Copies of one block stay twice: llvm-profgen adds up their counts.
    assert block_probes(joined) == (ONE, TWO, ONE)
    merge_block_probes(joined, _block(ONE, TWO, ONE))
    assert block_probes(joined) == (ONE, TWO, ONE)
    # What both have counts the runs of both.
    merge_block_probes(joined, _block(ONE))
    assert block_probes(joined) == (ONE,)
    merge_block_probes(joined, _block(TWO))
    assert block_probes(joined) == ()


def test_merged_tail() -> None:
    kept, head = _block(TWO), _block(ONE, TWO)
    merge_block_probes(kept, _block(), head)
    assert block_probes(kept) == (TWO,)
    assert block_probes(head) == (ONE,)
    merge_block_probes(kept, _block(), head)
    assert block_probes(kept) == ()
    assert block_probes(head) == (ONE,)


def test_blocks_round_trip() -> None:
    function = _parse('"7 1 0 0", "7 2 0 0 @ 9:3"')
    assert not _errors(function)
    assert block_probes(function.entry()) == (
        ONE,
        PseudoProbe(7, 2, inline_stack=((9, 3),)),
    )
    text = io.StringIO()
    print_function(print_context(text), function)
    assert 'pseudo_probes=("7 1 0 0", "7 2 0 0 @ 9:3")' in text.getvalue()


@pytest.mark.parametrize(
    ("probes", "message"),
    [('"7 1 2 0"', "is not a block's"), ('"7 0 0 0"', "numbered from 1")],
)
def test_verifier(probes: str, message: str) -> None:
    (error,) = _errors(_parse(probes))
    assert message in error


def test_parse_error_names_the_text() -> None:
    with pytest.raises(ParseError, match="nonsense"):
        _parse('"nonsense"')
