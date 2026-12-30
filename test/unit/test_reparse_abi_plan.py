"""MIR read back between the ABI plan and selection gets its ABI planned
again, and only there: selected MIR keeps generic operations (state joins),
which say nothing about whether a plan is needed (passes/driver.py)."""

from __future__ import annotations

from dataclasses import replace
from io import StringIO

from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistate import STATE_JOIN
from passes.driver import CGContext, cg_function
from passes.pipeline import StageRole, role_index
from passes.run import PassRunContext
from x86.driver import X86_DRIVER, X86DriverOptions

# Two loads of one state, which selection leaves joined.
SOURCE = """\
define i64 @f(ptr %p, ptr %q) {
  %a = load i64, ptr %p
  %b = load i64, ptr %q
  %s = add i64 %a, %b
  ret i64 %s
}
"""


def test_reparse_plans_the_abi_only_between_plan_and_selection() -> None:
    module = parse(StringIO(SOURCE))
    assert module is not None
    stages: list[str] = []
    planned: list[str] = []
    joins: list[bool] = []

    def note_stage(_run: PassRunContext, name: str, value: object) -> None:
        stages.append(name)
        if isinstance(value, MIFunction) and value.generic_phase is None:
            joins.append(
                any(
                    operation.name is STATE_JOIN
                    for block in value
                    for operation in block
                )
            )

    def plan_abi(function: MIFunction) -> None:
        planned.append(stages[-1])
        X86_DRIVER.plan_abi(function)

    run = PassRunContext()
    run.hooks_after.append(note_stage)
    ctx = CGContext(
        StringIO(),
        {},
        pass_context=run,
        reparse_after=("all",),
        target=replace(X86_DRIVER, plan_abi=plan_abi),
        options=X86DriverOptions(),
    )
    cg_function(ctx, module.functions[0], 0)
    pipeline = X86_DRIVER.pipeline()
    between = pipeline[
        role_index(pipeline, StageRole.PLAN_ABI) : role_index(
            pipeline, StageRole.SELECT
        )
    ]
    assert planned == [stage.name for stage in between]
    # Selected MIR still holds the state join of the two loads.
    assert joins and joins[0]
