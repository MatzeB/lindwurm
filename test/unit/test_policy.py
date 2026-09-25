from __future__ import annotations

from io import StringIO

import pytest

from llvm_ir.function import Function
from llvm_parse.parser import parse
from x86.policy import UnsupportedAttributeError, x86_policy


def _function(header: str, groups: str = "") -> Function:
    module = parse(StringIO(f"define void @f() {header} {{\n  ret void\n}}\n{groups}"))
    assert module is not None
    function = module.symbols["f"]
    assert isinstance(function, Function)
    return function


def test_cpu_comes_from_the_attributes() -> None:
    policy = x86_policy(
        _function("#0", 'attributes #0 = { "target-cpu"="raptorlake" }\n')
    )
    assert (policy.target_cpu, policy.tune_cpu) == ("raptorlake", "raptorlake")
    policy = x86_policy(
        _function(
            "#0",
            'attributes #0 = { "target-cpu"="x86-64" "tune-cpu"="generic" }\n',
        )
    )
    assert (policy.target_cpu, policy.tune_cpu) == ("x86-64", "generic")


def test_alignment_as_llvm_chooses_it() -> None:
    # LLVM's x86 backend aligns functions and loops to 16 bytes on every CPU.
    for cpu in ("x86-64", "raptorlake", "znver4"):
        policy = x86_policy(
            _function("#0", f'attributes #0 = {{ "target-cpu"="{cpu}" }}\n')
        )
        assert (policy.function_alignment, policy.loop_alignment) == (16, 16)


def test_no_alignment_when_optimizing_for_size() -> None:
    for attribute in ("optsize", "minsize"):
        policy = x86_policy(_function(attribute))
        assert (policy.function_alignment, policy.loop_alignment) == (1, 1)
    policy = x86_policy(_function("#0", "attributes #0 = { minsize }\n"))
    assert policy.loop_alignment == 1


def test_attributes_known_to_make_no_difference_pass() -> None:
    x86_policy(
        _function(
            "#0",
            "attributes #0 = { mustprogress nofree norecurse nosync nounwind "
            'willreturn memory(none) uwtable "min-legal-vector-width"="0" '
            '"no-trapping-math"="true" "stack-protector-buffer-size"="8" '
            '"target-cpu"="x86-64" "target-features"="+cmov,+sse2" }\n',
        )
    )


def test_attributes_asking_for_other_code_are_refused() -> None:
    for attributes in (
        "sspstrong",
        '"zero-call-used-regs"="used-gpr"',
        '"probe-stack"="inline-asm"',
        "alignstack(16)",
        "noimplicitfloat",
    ):
        function = _function("#0", f"attributes #0 = {{ {attributes} }}\n")
        with pytest.raises(UnsupportedAttributeError, match="unsupported"):
            x86_policy(function)
