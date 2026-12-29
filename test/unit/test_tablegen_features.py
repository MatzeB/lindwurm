"""Subtarget and intrinsic selection from small TableGen record sets."""

from __future__ import annotations

from io import StringIO

from llvmtables import Record
from llvmtables.features import feature_implications, processor_features
from llvmtables.intrinsics import write_intrinsics


def test_tuning_is_separate_from_transitive_isa_features() -> None:
    feature = {"!superclasses": ["SubtargetFeature"]}
    records = {
        "Base": feature | {"Implies": []},
        "Mid": feature | {"Implies": [{"def": "Base"}]},
        "Top": feature | {"Implies": ["Mid"]},
        "Tune": feature | {"Implies": []},
    }
    cpu = {"Features": ["Top", "Base"], "TuneFeatures": [{"def": "Tune"}]}
    implications = feature_implications(records)
    assert implications["Top"] == ["Base", "Mid"]
    assert processor_features(cpu, implications) == (["Base", "Mid", "Top"], ["Tune"])


def test_intrinsic_attribute_indices_are_local_to_the_requested_prefixes() -> None:
    intrinsic: Record = {
        "!superclasses": ["Intrinsic"],
        "TypeInfo": "T",
        "LLVMName": "",
        "DisableDefaultAttributes": False,
        "IntrProperties": [],
    }
    records: dict[str, Record] = {
        "T": {"!superclasses": ["TypeInfoGen"], "isOverloaded": False},
        "IntrNoMem": {"!superclasses": ["IntrinsicProperty"]},
        "int_f": intrinsic | {"!name": "int_f", "TargetPrefix": ""},
        "int_aarch64_g": intrinsic
        | {
            "!name": "int_aarch64_g",
            "TargetPrefix": "aarch64",
            "IntrProperties": ["IntrNoMem"],
        },
    }
    out = StringIO()
    write_intrinsics(out, records, ("aarch64",))
    assert "'llvm.f'" not in out.getvalue()
    assert "'llvm.aarch64.g': (False, 0)" in out.getvalue()
