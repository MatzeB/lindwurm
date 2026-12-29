"""Run the x86 pipeline through selection for clients without pass hooks.

The LLVM input keeps its body and receives no runtime declarations.
The driver of passes/driver.py also handles captures and emission.
"""

from __future__ import annotations

from llvm_ir.function import Function
from mir.mifunction import MIFunction
from mir.mimodule import MIModule
from passes.run import PassRunContext
from x86.isel import x86_select_instructions
from x86.passes import StageContext, X86PipelineOptions, pipeline_stages
from x86.policy import X86Policy
from x86.target_info import effective_target, resolve_module_target


def lower_to_x86(
    source: Function,
    policy: X86Policy,
    *,
    parallel_loads: bool = True,
    remove_unread: bool = True,
    before_selection: bool = False,
) -> MIFunction:
    """Select `source`; `remove_unread=False` keeps unread loads, for tests
    of what selection makes of them. With `before_selection`, return the
    legalized input so a test can edit it before running selection."""
    resolve_module_target(source.parent)
    # This convenience driver keeps runtime declarations out of the LLVM input.
    module = MIModule(
        effective_target(
            source.parent.target_triple, source.parent.data_layout.specification_bytes
        ),
    )
    state = StageContext(
        X86PipelineOptions(parallel_loads=parallel_loads, remove_unread=remove_unread),
        PassRunContext(),
        lambda _: None,
        source,
        module,
        policy,
        source,
    )
    for stage in pipeline_stages():
        if before_selection and stage.function is x86_select_instructions:
            return state.mir()
        stage.run(state.pass_context, state)
        if stage.function is x86_select_instructions:
            return state.mir()
    raise AssertionError("Pipeline has no instruction selection stage")
