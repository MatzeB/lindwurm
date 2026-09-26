from __future__ import annotations

from io import StringIO

import pytest

from llvm_ir.function import Function
from llvm_parse.parser import parse
from x86.gen.features import X86Feature
from x86.policy import UnsupportedAttributeError, X86Policy, x86_policy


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


def _features(attributes: str) -> X86Policy:
    return x86_policy(_function("#0", f"attributes #0 = {{ {attributes} }}\n"))


def test_tuning_follows_llvm() -> None:
    # "x86-64" alone asks for generic tuning, which forms INC/DEC.
    policy = _features('"target-cpu"="x86-64"')
    assert policy.tune_cpu == "generic" and policy.use_inc_dec
    # Tuned for x86-64 itself, or for Silvermont, INC/DEC are slow.
    assert not _features('"target-cpu"="x86-64" "tune-cpu"="x86-64"').use_inc_dec
    silvermont = _features('"target-cpu"="silvermont"')
    assert X86Feature.TuningSlowIncDec in silvermont.features
    assert not silvermont.use_inc_dec
    # Unless the function is optimized for size.
    assert _features('optsize "target-cpu"="silvermont"').use_inc_dec
    assert _features('"target-cpu"="raptorlake"').use_inc_dec


def test_target_features_apply_in_order() -> None:
    policy = _features('"target-cpu"="x86-64" "target-features"="+avx2,-sse4.2"')
    # +avx2 brought AVX and SSE4.2; -sse4.2 took them away again, with AVX2,
    # which implies it.
    assert X86Feature.FeatureSSE41 in policy.features
    assert X86Feature.FeatureSSE42 not in policy.features
    assert X86Feature.FeatureAVX not in policy.features
    assert X86Feature.FeatureAVX2 not in policy.features
    policy = _features('"target-cpu"="x86-64" "target-features"="+slow-incdec"')
    assert not policy.use_inc_dec


def test_unknown_cpu_or_feature_is_refused() -> None:
    with pytest.raises(UnsupportedAttributeError, match="unknown CPU"):
        _features('"target-cpu"="pentium9"')
    with pytest.raises(UnsupportedAttributeError, match="unknown target feature"):
        _features('"target-features"="+warp-drive"')
    # Turning off a feature newer than our tables changes nothing.
    assert _features('"target-features"="-warp-drive"').use_inc_dec


def test_generic_64_bit_feature_baseline() -> None:
    baseline = X86Feature.FeatureSSE1 | X86Feature.FeatureSSE2
    assert baseline in X86Policy().features
    assert baseline in x86_policy(_function("")).features
    disabled = _features('"target-features"="-sse2"')
    assert X86Feature.FeatureSSE2 not in disabled.features
    assert X86Feature.FeatureSSE1 in disabled.features
