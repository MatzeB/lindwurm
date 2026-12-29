"""The guarantees established on generic MIR survive until selection."""

from __future__ import annotations

from io import StringIO

import pytest

from isel import generic_ops as ops
from isel.aggregates import split_aggregates
from isel.generic_build import build_poison, build_value
from isel.legalize import legalize_scalar_types
from isel.llvm2mir import llvm2mir
from isel.phases import GenericPhase
from isel.wide_integers import lower_wide_integers
from llvm_ir.types import IntegerType, StructType, Type, VectorType
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mimodule import MIModule
from mir.mioperation import MIOperationProperties
from mir.mitarget import MITarget
from mir.verify import MIVerifyContext, check_function
from passes.driver import cg_function, cg_mir
from passes.run import PassRunContext, pass_name
from x86.driver import context as x86_context
from x86.isel import x86_select_instructions
from x86.isel.legalize import X86_SCALAR_LEGALIZATION
from x86.isel.vector_legalize import legalize_x86_vectors, widest_vector_policy
from x86.parse import parse_mir
from x86.passes import PHASE_STAGES, pipeline_stages
from x86.policy import X86Policy


def _empty() -> MIFunction:
    module = parse(StringIO("define void @f() { ret void }"))
    assert module is not None
    target = MITarget("x86_64-unknown-linux-gnu", "e-p:64:64")
    function = llvm2mir(module.functions[0], module=MIModule(target))
    function.phase_stages = PHASE_STAGES
    return function


def test_each_phase_names_one_stage_in_pipeline_order() -> None:
    """Resume finds the last completed milestone by the stage's phase, and
    the phase checks name the stage."""
    stages = [stage for stage in pipeline_stages() if stage.phase is not None]
    assert [stage.phase for stage in stages] == list(GenericPhase)
    assert PHASE_STAGES == {
        GenericPhase.TRANSFERRED: "llvm2mir",
        GenericPhase.AGGREGATES_SPLIT: "split_aggregates",
        GenericPhase.VECTOR_PIECES: "legalize_x86_vectors",
        GenericPhase.WIDE_INTEGERS_LOWERED: "lower_wide_integers",
        GenericPhase.SCALAR_CARRIERS: "legalize_scalar_types",
    }


def test_phases_without_a_pipeline_go_by_their_description() -> None:
    function = _empty()
    function.phase_stages = None
    with pytest.raises(
        ValueError,
        match=r"vector legalization in phase TRANSFERRED requires phase "
        r"AGGREGATES_SPLIT established by aggregate splitting",
    ):
        legalize_x86_vectors(function, X86Policy())


def test_milestones_even_without_rewrites() -> None:
    function = _empty()
    assert function.generic_phase is GenericPhase.TRANSFERRED
    policy = X86Policy()
    with pytest.raises(
        ValueError,
        match=r"legalize_x86_vectors.*TRANSFERRED.*AGGREGATES_SPLIT.*split_aggregates",
    ):
        legalize_x86_vectors(function, policy)
    assert not split_aggregates(function)
    assert not split_aggregates(function)
    with pytest.raises(
        ValueError,
        match=r"lower_wide_integers.*AGGREGATES_SPLIT.*VECTOR_PIECES.*legalize_x86_vectors",
    ):
        lower_wide_integers(function)
    assert not legalize_x86_vectors(function, policy)
    with pytest.raises(
        ValueError,
        match=r"legalize_scalar_types.*VECTOR_PIECES.*WIDE_INTEGERS_LOWERED.*lower_wide_integers",
    ):
        legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    lower_wide_integers(function)
    with pytest.raises(
        ValueError,
        match=r"x86_select_instructions.*WIDE_INTEGERS_LOWERED.*SCALAR_CARRIERS.*legalize_scalar_types",
    ):
        x86_select_instructions(function, policy)
    assert not legalize_scalar_types(function, X86_SCALAR_LEGALIZATION)
    with pytest.raises(
        ValueError, match=r"split_aggregates.*SCALAR_CARRIERS.*TRANSFERRED.*llvm2mir"
    ):
        split_aggregates(function)


@pytest.mark.parametrize(
    ("phase", "typ"),
    [
        (GenericPhase.AGGREGATES_SPLIT, StructType((IntegerType(32),))),
        (GenericPhase.VECTOR_PIECES, VectorType(IntegerType(32), 32)),
        (GenericPhase.WIDE_INTEGERS_LOWERED, IntegerType(128)),
        (GenericPhase.SCALAR_CARRIERS, IntegerType(32)),
    ],
)
def test_reintroduced_type(phase: GenericPhase, typ: Type) -> None:
    function = _empty()
    function.generic_phase = phase
    build_value(
        function.entry(),
        ops.I_Freeze,
        typ,
        (build_poison(function, typ),),
        MIOperationProperties(),
    )
    ctx = MIVerifyContext(
        scalar_policy=X86_SCALAR_LEGALIZATION,
        vector_policy=widest_vector_policy(X86Policy()),
    )
    check_function(ctx, function, full=False)
    assert not ctx.errors
    check_function(ctx, function)
    assert any(
        f"g.freeze in phase {phase.name}" in message and PHASE_STAGES[phase] in message
        for message in ctx.errors
    ), ctx.errors


def test_reintroduced_wide_bitcast() -> None:
    function = _empty()
    split_aggregates(function)
    legalize_x86_vectors(function, X86Policy())
    build_value(
        function.entry(),
        ops.I_BitCast,
        IntegerType(128),
        (build_poison(function, VectorType(IntegerType(32), 4)),),
        ops.CastProperties(),
    )
    ctx = MIVerifyContext()
    check_function(ctx, function)
    assert any(
        "g.bitcast in phase VECTOR_PIECES" in error and "legalize_x86_vectors" in error
        for error in ctx.errors
    ), ctx.errors


@pytest.mark.parametrize("after", [False, True])
def test_resume_recovers_phase(after: bool, monkeypatch: pytest.MonkeyPatch) -> None:
    module = parse(
        StringIO("define i128 @f(i128 %x) { %y = add i128 %x, 7 ret i128 %y }")
    )
    assert module is not None
    text = StringIO()
    cg_function(
        x86_context(
            text, {}, pass_context=PassRunContext(stop_after=pass_name(llvm2mir))
        ),
        module.functions[0],
        0,
    )
    (function,) = parse_mir(StringIO(text.getvalue())).functions
    assert function.generic_phase is None
    ctx = x86_context(StringIO(), {})
    if after:
        ctx.start_after = pass_name(lower_wide_integers)
    else:
        ctx.start_before = pass_name(legalize_scalar_types)
    errors = StringIO()
    monkeypatch.setattr("ir.verify.stderr", errors)
    with pytest.raises(SystemExit):
        cg_mir(ctx, function)
    assert (
        "g.add in phase WIDE_INTEGERS_LOWERED: wide integer computation "
        "after lower_wide_integers" in errors.getvalue()
    )
