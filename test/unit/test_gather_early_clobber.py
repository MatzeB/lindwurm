"""An AVX2 gather faults unless its destination, mask and index are three
registers: its results are early clobbers, from the opcode on, so that the
register verifier (test_register_verifier.py) keeps them out of the
registers of the other operands."""

from __future__ import annotations

from io import StringIO

from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName, RegisterClassResult, WriteRegister
from mir.verify import MIVerifyContext, check_function
from test.mir.fixtures import parse_mir_fragment
from x86.gen import instructions as insn

# The pass-through and the index are one value, as the zeros of a gather
# through a broadcast address are.
_OPERATION = (
    "%1:state, %value:x.vr256, %done:x.vr256 = x.VPGATHERDDYrm [(#3,#4)] "
    "%0:state, %zero:x.vr256, %mask:x.vr256, %base:x.gr64, %zero:x.vr256"
)
GATHER = f"""func @f {{
  ^entry(%0:state, %base:x.gr64, %zero:x.vr256, %mask:x.vr256):
    {_OPERATION}
    x.RET64
    > ^exit %1
  ^exit(%2:state):
}}
"""


def _gather() -> MIFunction:
    (function,) = parse_mir_fragment(StringIO(GATHER))
    return function


def _errors(function: MIFunction) -> str:
    context = MIVerifyContext()
    check_function(context, function)
    return "\n".join(context.errors)


def test_every_gather_writes_its_results_early() -> None:
    gathers = [
        opcode
        for name in dir(insn)
        if name.startswith("I_V") and "GATHER" in name
        if isinstance(opcode := getattr(insn, name), MIOperationName)
    ]
    assert len(gathers) == 16
    for opcode in gathers:
        results = [
            spec for spec in opcode.operands_results if isinstance(spec, WriteRegister)
        ]
        assert len(results) == 2
        for spec in results:
            assert spec.early_clobber and spec.tied_to is not None, opcode.name


def test_parsed_gather_results_take_the_mark_from_the_opcode() -> None:
    function = _gather()
    gather = function.entry().operations[0]
    for result in gather.results[1:]:
        constraint = result.type
        assert isinstance(constraint, RegisterClassResult)
        assert constraint.early_clobber and constraint.tied_to is not None
    assert not _errors(function)


def test_verifier_requires_the_mark() -> None:
    function = _gather()
    gather = function.entry().operations[0]
    constraint = gather.results[1].type
    assert isinstance(constraint, RegisterClassResult)
    constraint.early_clobber = False
    assert "result 1 (dst) is written before the operands are read" in _errors(function)
