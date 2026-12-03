"""Static state comparisons report groups and folds without hiding failures."""

from __future__ import annotations

from io import StringIO

from llvm_parse.parser import parse
from scripts.state_compare import METRICS, measure


def test_measurement_separates_state_groups_from_machine_instructions() -> None:
    source = """
        define i64 @f(ptr %p, ptr %q) {
          %a = load i64, ptr %p
          %b = load i64, ptr %q
          %inc = add i64 %b, 1
          store i64 %inc, ptr %q
          ret i64 %a
        }
    """
    for parallel in (False, True):
        module = parse(StringIO(source))
        assert module is not None
        metrics, error = measure(module.functions[0], "current", parallel)
        assert error == ""
        assert set(metrics) == set(METRICS)
        assert metrics["groups"] == 1
        assert metrics["group_loads"] == metrics["largest_group"] == 2
        assert metrics["selected_joins"] == int(parallel)
        assert metrics["selected_rmw_forms"] == 1
        assert metrics["gpr"] > 0
        assert metrics["asm_instructions"] > 0
        assert all(value >= 0 for value in metrics.values())


def test_failed_pipeline_does_not_publish_partial_measurements() -> None:
    module = parse(
        StringIO(
            "define void @f(ptr %p) {\n"
            "%c = atomicrmw fadd ptr %p, fp128 0xL00000000000000003FFF000000000000"
            " seq_cst\nret void\n}"
        )
    )
    assert module is not None
    metrics, error = measure(module.functions[0], "pressure", True)
    assert not metrics
    assert "ValueError" in error
