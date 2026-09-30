#!/usr/bin/env python3
"""Compare serial/parallel state under both schedulers and allocators as CSV.

Each configuration reparses its LLVM input and runs the verified full pipeline.
Costs are heuristic units, never cycles. See analysis/README.md for metrics.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
from io import StringIO
from pathlib import Path
from typing import Literal

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from analysis.function_cost import estimate_function_cost
from analysis.register_pressure import RegisterPressure
from cg_test import CGContext, cg_function
from ir.ir import Operation
from isel.state import StateJoinRef, compute_state_plan
from llvm_ir.constants import ConstantInt
from llvm_ir.function import Function
from llvm_ir.instructions import Alloca
from llvm_parse.parser import parse
from mir.mifunction import MIFunction
from mir.mistack import StackObject
from mir.state_join import STATE_JOIN
from passes.run import PassRunContext, pass_name
from regalloc.order import allocation_frequencies
from x86.cost import X86CostModel
from x86.frame import stack_addresses
from x86.isel import x86_select_instructions
from x86.regalloc import x86_allocate_registers
from x86.traits import MAY_LOAD, MAY_STORE

METRICS = (
    "groups",
    "group_loads",
    "largest_group",
    "selected_joins",
    "selected_read_forms",
    "selected_rmw_forms",
    "selected_memory_calls",
    "gpr",
    "xmm",
    "block_gpr_sum",
    "block_xmm_sum",
    "static",
    "weighted",
    "capped_blocks",
    "allocated_ops",
    "new_copy_ops",
    "spill_slots",
    "spill_reads",
    "spill_writes",
    "spill_weighted",
    "asm_instructions",
)


def _operations(function: MIFunction) -> list[Operation]:
    return [op for block in function.blocks for op in block.operations]


def _slots(function: MIFunction) -> set[StackObject]:
    slots: set[StackObject] = set()
    for _, _, properties in stack_addresses(function):
        assert properties.address is not None
        slot = properties.address.symbol_or_stackaddress
        assert isinstance(slot, StackObject)
        slots.add(slot)
    return slots


def measure(
    function: Function,
    scheduler: Literal["current", "pressure"],
    allocator: Literal["current", "two-phase"],
    parallel: bool,
) -> tuple[dict[str, float | int], str]:
    metrics: dict[str, float | int] = {}
    pressures: dict[str, RegisterPressure] = {}
    old_operations: set[Operation] = set()
    old_slots: set[StackObject] = set()
    model = X86CostModel()
    instruction_model = X86CostModel(load=0, store=0)

    def before(_ctx: PassRunContext, name: str, value: object) -> None:
        if name == pass_name(x86_allocate_registers):
            assert isinstance(value, MIFunction)
            old_operations.update(_operations(value))
            old_slots.update(_slots(value))

    def after(_ctx: PassRunContext, name: str, value: object) -> None:
        if name == pass_name(x86_select_instructions):
            assert isinstance(value, MIFunction)
            # Count potential read groups on prepared input in both modes.
            plan = compute_state_plan(
                function,
                serial_blocks=(
                    inst.parent
                    for block in function
                    for inst in block
                    if isinstance(inst, Alloca)
                    and (
                        inst.parent is not function.basic_blocks[0]
                        or not isinstance(inst.operands[0], ConstantInt)
                    )
                ),
            )
            groups = {
                ref
                for ref in (*plan.inputs.values(), *plan.ends.values())
                if isinstance(ref, StateJoinRef)
            }
            metrics.update(
                groups=len(groups),
                group_loads=sum(len(ref.inputs) for ref in groups),
                largest_group=max((len(ref.inputs) for ref in groups), default=0),
            )
            operations = _operations(value)
            metrics["selected_joins"] = sum(op.name is STATE_JOIN for op in operations)
            # Opcode-form counts, not source-load counts: folding, legalization
            # and flag sharing can change the number of selected reads.
            metrics["selected_memory_calls"] = sum(
                op.name.name.startswith("CALL64m") for op in operations
            )
            metrics["selected_read_forms"] = sum(
                op.has_trait(MAY_LOAD)
                and not op.has_trait(MAY_STORE)
                and not op.name.name.startswith(("MOV", "VMOV", "CALL", "TAIL"))
                for op in operations
            )
            metrics["selected_rmw_forms"] = sum(
                op.has_trait(MAY_LOAD)
                and op.has_trait(MAY_STORE)
                and not op.name.name.startswith(("CALL", "TAIL"))
                for op in operations
            )
        elif name == pass_name(x86_allocate_registers):
            assert isinstance(value, MIFunction)
            frequencies = allocation_frequencies(value)
            cost = estimate_function_cost(value, frequencies, model)
            operations = _operations(value)
            metrics.update(
                static=cost.static,
                weighted=cost.weighted,
                capped_blocks=cost.capped_blocks,
                allocated_ops=sum(instruction_model(op) for op in operations),
            )
            metrics["new_copy_ops"] = sum(
                op not in old_operations
                and op.name.name in ("MOV64rr", "MOVAPSrr", "VMOVAPSrr")
                for op in operations
            )
            new_slots = _slots(value) - old_slots
            metrics["spill_slots"] = len(new_slots)
            spill_ops: set[Operation] = set()
            for op, _, properties in stack_addresses(value):
                assert properties.address is not None
                if properties.address.symbol_or_stackaddress in new_slots:
                    spill_ops.add(op)
            metrics["spill_reads"] = sum(op.has_trait(MAY_LOAD) for op in spill_ops)
            metrics["spill_writes"] = sum(op.has_trait(MAY_STORE) for op in spill_ops)
            metrics["spill_weighted"] = sum(
                model(op) * cost.blocks[op.block].weight for op in spill_ops
            )

    try:
        assembly = StringIO()
        cg_function(
            CGContext(
                assembly,
                {},
                scheduler=scheduler,
                regalloc=allocator,
                parallel_loads=parallel,
                register_pressures=pressures,
                pass_context=PassRunContext(hooks_before=[before], hooks_after=[after]),
            ),
            function,
            0,
        )
        pressure = pressures[function.name]
        for bank in ("GPR", "XMM"):
            metrics[bank.lower()] = pressure.maximum[bank]
            metrics[f"block_{bank.lower()}_sum"] = sum(
                block[bank].count for block in pressure.blocks.values()
            )
        metrics["asm_instructions"] = len(
            re.findall(r"^\t[a-z][a-z0-9]*\b", assembly.getvalue(), re.MULTILINE)
        )
        return metrics, ""
    except (Exception, SystemExit) as error:
        # Partial snapshots must not be mistaken for successful full pipelines.
        return {}, f"{type(error).__name__}: {error}"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path, nargs="+")
    parser.add_argument(
        "--regalloc", choices=("current", "two-phase", "both"), default="both"
    )
    parser.add_argument("--strict", action="store_true")
    args = parser.parse_args()
    fields = [
        "source",
        "function",
        "scheduler",
        "allocator",
        "state",
        "status",
        *METRICS,
        "error",
    ]
    writer = csv.DictWriter(sys.stdout, fieldnames=fields)
    writer.writeheader()
    failures = 0
    for path in args.inputs:
        for allocator in ("current", "two-phase"):
            if args.regalloc not in ("both", allocator):
                continue
            for scheduler in ("current", "pressure"):
                for parallel in (False, True):
                    common = {
                        "source": str(path),
                        "allocator": allocator,
                        "scheduler": scheduler,
                        "state": "parallel" if parallel else "serial",
                    }
                    try:
                        with path.open(encoding="utf-8") as stream:
                            module = parse(stream)
                        if module is None:
                            raise ValueError("parse returned no module")
                    except Exception as error:
                        writer.writerow(
                            dict(common, status="parse-failed", error=str(error))
                        )
                        failures += 1
                        continue
                    for function in module.functions:
                        if not function:
                            continue
                        metrics, error = measure(
                            function, scheduler, allocator, parallel
                        )
                        failures += bool(error)
                        writer.writerow(
                            dict(
                                common,
                                function=function.name,
                                status="failed" if error else "ok",
                                error=error,
                                **metrics,
                            )
                        )
                        sys.stdout.flush()
    if failures:
        print(f"{failures} configurations failed", file=sys.stderr)
        if args.strict:
            sys.exit(1)


if __name__ == "__main__":
    main()
