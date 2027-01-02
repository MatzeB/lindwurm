from __future__ import annotations

from io import StringIO

import pytest

from llvm_ir.function import Function
from llvm_parse.parser import parse
from passes.refusal import RefusedInputError
from x86.gen.features import X86Feature
from x86.isel.vector import zmm_registers
from x86.policy import (
    _HANDLED,
    _KNOWN_GAPS,
    _NO_EFFECT,
    _UNSUPPORTED_FEATURES,
    _UNSUPPORTED_MODULE_FLAGS,
    UnsupportedAttributeError,
    X86Policy,
    x86_policy,
)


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
        '"zero-call-used-regs"="unknown"',
        '"probe-stack"="__chkstk"',
        "alignstack(16)",
        "noimplicitfloat",
        '"future-unknown-attribute"',
    ):
        function = _function("#0", f"attributes #0 = {{ {attributes} }}\n")
        with pytest.raises(UnsupportedAttributeError, match="unsupported"):
            x86_policy(function)


def test_zero_call_used_regs_all_is_refused() -> None:
    # LLVM zeroes the x87 stack and the mask registers under "all".
    function = _function("#0", 'attributes #0 = { "zero-call-used-regs"="all" }\n')
    with pytest.raises(
        UnsupportedAttributeError, match='@f: unsupported "zero-call-used-regs"="all"'
    ):
        x86_policy(function)
    for kind in ("all-gpr", "all-arg", "used"):
        function = _function(
            "#0", f'attributes #0 = {{ "zero-call-used-regs"="{kind}" }}\n'
        )
        assert x86_policy(function).zero_call_used_regs == kind


@pytest.mark.parametrize("feature", _UNSUPPORTED_FEATURES)
def test_hardening_features_are_refused(feature: str) -> None:
    with pytest.raises(UnsupportedAttributeError, match="@f: unsupported hardening"):
        _features(f'"target-features"="+{feature}"')
    # Clang lists what is off, too.
    _features(f'"target-features"="-{feature}"')


@pytest.mark.parametrize("flag", _UNSUPPORTED_MODULE_FLAGS)
def test_hardening_module_flags_are_refused(flag: str) -> None:
    flags = '!llvm.module.flags = !{{!0}}\n!0 = !{{i32 8, !"{}", i32 {}}}\n'
    message = f"@f: unsupported hardening: module flag '{flag}'"
    with pytest.raises(UnsupportedAttributeError, match=message):
        x86_policy(_function("", flags.format(flag, 1)))
    x86_policy(_function("", flags.format(flag, 0)))


@pytest.mark.parametrize("model", ["tiny", "small", "kernel", "medium", "large"])
def test_code_model_other_than_small_is_refused(model: str) -> None:
    """As -mcmodel; llc's x86 small model is the only one generated."""
    number = ("tiny", "small", "kernel", "medium", "large").index(model)
    flags = (
        f'!llvm.module.flags = !{{!0}}\n!0 = !{{i32 1, !"Code Model", i32 {number}}}\n'
    )
    if model == "small":
        assert x86_policy(_function("", flags)) == x86_policy(_function(""))
    else:
        with pytest.raises(
            RefusedInputError, match=f"@f: unsupported Code Model: {model}"
        ):
            x86_policy(_function("", flags))


def test_control_flow_protection_is_ignored() -> None:
    # -fcf-protection: the object does not claim IBT or SHSTK, see policy.py.
    for flag in ("cf-protection-branch", "cf-protection-return"):
        flags = f'!llvm.module.flags = !{{!0}}\n!0 = !{{i32 8, !"{flag}", i32 1}}\n'
        assert x86_policy(_function("", flags)) == x86_policy(_function(""))


def _features(attributes: str) -> X86Policy:
    if not attributes:
        return x86_policy(_function(""))
    return x86_policy(_function("#0", f"attributes #0 = {{ {attributes} }}\n"))


@pytest.mark.parametrize("name", sorted(_NO_EFFECT))
def test_no_effect_attribute_does_not_change_policy(name: str) -> None:
    # Exercise the complete spelling allowlist, including legacy strings.
    assert _features(f'"{name}"') == _features("")


@pytest.mark.parametrize("name", sorted(_HANDLED | _KNOWN_GAPS))
def test_checked_attribute_spelling_is_accepted(name: str) -> None:
    values = {
        "disable-tail-calls": "false",
        "frame-pointer": "none",
        "no-jump-tables": "false",
        "prefer-vector-width": "256",
        "probe-stack": "inline-asm",
        "stack-probe-size": "4096",
        "warn-stack-size": "512",
        "zero-call-used-regs": "skip",
    }
    argument = f'="{values[name]}"' if name in values else ""
    _features(f'"{name}"{argument}')


@pytest.mark.parametrize(
    "name",
    [
        "alignstack",
        "allow_direct_access_in_hot_patch_function",
        "convergent",
        "denormal-fp-math",
        "denormal-fp-math-f32",
        "denormal_fpenv",
        "dontcall-error",
        "dontcall-warn",
        "fentry-call",
        "instrument-function-entry-inlined",
        "instrument-function-exit-inlined",
        "fn_ret_thunk_extern",
        "function-instrument",
        "indirect-tls-seg-refs",
        "loader-replaceable",
        "marked_for_windows_hot_patching",
        "nocf_check",
        "noimplicitfloat",
        "no-realign-stack",
        "no_callee_saved_registers",
        "no_caller_saved_registers",
        "patchable-function",
        "patchable-function-entry",
        "patchable-function-entry-section",
        "patchable-function-prefix",
        "preallocated",
        "reciprocal-estimates",
        "safeseh",
        "safestack",
        "sanitize_address",
        "sanitize_hwaddress",
        "sanitize_memory",
        "sanitize_thread",
        "sanitize_type",
        "speculative_load_hardening",
        "split-stack",
        "stackrealign",
        "tail-pad-to-size",
        "tail-pad-value",
        "trap-func-name",
        "use-soft-float",
        "xray-ignore-loops",
        "xray-instruction-threshold",
        "xray-log-args",
        "xray-skip-entry",
        "xray-skip-exit",
    ],
)
def test_unsupported_codegen_attribute_stays_refused(name: str) -> None:
    with pytest.raises(UnsupportedAttributeError, match="unsupported function"):
        _features(f'"{name}"')


def test_clang_fbgemm_attributes() -> None:
    assert _features(
        'nobuiltin "sample-profile-suffix-elision-policy"="selected"'
    ) == _features("")


@pytest.mark.parametrize(
    ("cpu", "features", "prefer", "required", "enabled"),
    (
        ("znver5", "", "256", "256", False),
        ("znver5", "", "128", "512", True),
        ("znver5", "", "256", None, True),
        ("skylake-avx512", "", "512", "0", True),
        ("skylake-avx512", "-avx512vl", "256", "0", True),
        ("haswell", "", "512", "512", False),
    ),
)
def test_explicit_preferred_vector_width(
    cpu: str, features: str, prefer: str, required: str | None, enabled: bool
) -> None:
    attributes = (
        f'"target-cpu"="{cpu}" "target-features"="{features}" '
        f'"prefer-vector-width"="{prefer}"'
    )
    if required is not None:
        attributes += f' "min-legal-vector-width"="{required}"'
    assert zmm_registers(_features(attributes)) is enabled


@pytest.mark.parametrize("prefer", (None, "128", "256", "512"))
@pytest.mark.parametrize("required", (None, "0", "256", "512"))
def test_missing_required_vector_width_allows_zmm(
    prefer: str | None, required: str | None
) -> None:
    """Without "min-legal-vector-width" 512-bit values may be present,
    whatever width the function or its tuning prefers."""
    attributes = '"target-cpu"="skylake-avx512"'
    if prefer is not None:
        attributes += f' "prefer-vector-width"="{prefer}"'
    if required is not None:
        attributes += f' "min-legal-vector-width"="{required}"'
    enabled = required in (None, "512") or prefer == "512"
    assert zmm_registers(_features(attributes)) is enabled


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
