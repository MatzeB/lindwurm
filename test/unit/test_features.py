from __future__ import annotations

from x86.gen.features import CPUS, FEATURE_NAMES, IMPLIES, X86Feature


def test_feature_strings_name_members() -> None:
    assert FEATURE_NAMES["avx2"] is X86Feature.FeatureAVX2
    assert FEATURE_NAMES["macrofusion"] is X86Feature.TuningMacroFusion


def test_implications_are_transitive() -> None:
    implied = IMPLIES[X86Feature.FeatureAVX2]
    assert X86Feature.FeatureAVX in implied
    # AVX implies SSE4.2, which implies ... SSE2: all of it is listed.
    assert X86Feature.FeatureSSE42 in implied
    assert X86Feature.FeatureSSE2 in implied
    assert X86Feature.FeatureAVX2 not in implied


def test_cpus_have_closed_features_and_tuning() -> None:
    features, tuning = CPUS["raptorlake"]
    assert X86Feature.FeatureAVX2 in features
    assert X86Feature.FeatureSSE42 in features
    assert X86Feature.TuningMacroFusion in tuning
    for cpu, (features, _) in CPUS.items():
        for member in X86Feature:
            if member in features:
                assert IMPLIES.get(member, X86Feature(0)) in features, cpu
    baseline, _ = CPUS["x86-64"]
    assert X86Feature.FeatureSSE2 in baseline
    assert X86Feature.FeatureAVX not in baseline
