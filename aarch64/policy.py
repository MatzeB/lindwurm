"""CPU and function attributes for integer code on Linux and macOS.

Feature names describe the input ISA. Knowing a feature such as SVE does
not enable lowering any of its operations.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass
from typing import NoReturn

from llvm_ir.attributes import Attribute
from llvm_ir.fact_attributes import FACT_FUNCTION_ATTRIBUTES
from llvm_ir.function import Function
from llvm_ir.instructions import CallBase
from llvm_ir.metadata import MDString, MDTuple
from llvm_ir.module import Module
from llvm_ir.target import is_darwin
from llvm_ir.target_features import apply_target_features
from llvm_ir.zero_call_used_regs import ZERO_CALL_USED_REGS_KINDS
from llvm_transform.stack_protector import StackGuard, protect_stack
from passes.refusal import RefusedInputError

from .gen import registers as r
from .gen.features import CPU_FEATURES, IMPLIES
from .instruction_lists import CRC32

# Reserving X also keeps the overlapping W out of allocation. Keep FP
# and the incoming return address intact for now. LLVM allocates LR.
RESERVED = (r.R_FP, r.R_LR, r.R_SP, r.R_XZR)


class UnsupportedAttributeError(RefusedInputError):
    """An unknown function attribute, processor or feature."""


@dataclass(slots=True, frozen=True)
class AArch64Policy:
    darwin: bool
    target_cpu: str
    tune_cpu: str
    features: frozenset[str]
    frame_pointer: str
    unwind_table: bool
    async_unwind: bool
    # `minsize`: divisions by constants stay divisions, as llc's
    # isIntDivCheap() says (aarch64/isel/arithmetic.py).
    minimum_size: bool = False
    shared_library: bool = True
    static_guard: bool = False
    # `"disable-tail-calls"="true"` leaves only musttail calls tail jumps
    # (isel/tail_calls.py).
    tail_calls: bool = True
    fp_registers: bool = True
    optimize_size: bool = False
    # `"zero-call-used-regs"` (aarch64/zero_call_used_regs.py): "skip" for
    # none.
    zero_call_used_regs: str = "skip"

    @property
    def neon(self) -> bool:
        return self.fp_registers and "neon" in self.features


# Facts on AArch64 beyond those on every target: code that ignores them is
# still correct.
_NO_EFFECT = FACT_FUNCTION_ATTRIBUTES | frozenset(
    {
        # No scalable vectors are generated.
        "vscale_range",
        # x86 pushes callee-saved registers by it; here only a fact.
        "cold",
        "noundef",
        # llvm2mir has made the second return explicit in the CFG.
        "returns_twice",
        # Only llc's x86 backend reads it, for the vector registers it may
        # use; Clang writes it into x86 code, whose IR may be retargeted.
        "min-legal-vector-width",
    }
)

# Accepted optimization preferences.
_KNOWN_GAPS = frozenset(
    {
        "optnone",
    }
)


def _cpu(name: str) -> str:
    # Clang canonicalizes -mcpu=apple-m1 to apple-a14 in the IR.
    if name == "apple-m1":
        return "apple-a14"
    if name not in CPU_FEATURES:
        raise UnsupportedAttributeError(f"unknown target CPU '{name}'")
    return name


def subtarget_features(cpu: str, flags: str) -> frozenset[str]:
    """The CPU's features with the flags of `"target-features"` applied
    (llvm_ir/target_features.py)."""
    return apply_target_features(
        frozenset(CPU_FEATURES[_cpu(cpu)]), flags, _MEMBERS, _IMPLIES, _unknown_feature
    )


_MEMBERS = {name: frozenset({name}) for name in IMPLIES}
_IMPLIES = {name: frozenset(implied) for name, implied in IMPLIES.items()}


def _unknown_feature(flag: str) -> NoReturn:
    raise UnsupportedAttributeError(f"unknown target feature '{flag}'")


def check_module_flags(module: Module | None) -> None:
    if module is None:
        return
    for named in module.named_metadata:
        if named.name != "llvm.module.flags":
            continue
        for node in named.operands:
            if (
                isinstance(node, MDTuple)
                and len(node.operands) == 3
                and isinstance(key := node.operands[1], MDString)
                and key.value.startswith(b"stack-protector-guard")
            ):
                value = node.operands[2]
                if (
                    key.value == b"stack-protector-guard"
                    and isinstance(value, MDString)
                    and value.value == b"global"
                ):
                    continue
                flag_name = key.value.decode(errors="replace")
                raise RefusedInputError(f"unsupported AArch64 module flag {flag_name}")
    for flag in (
        "branch-target-enforcement",
        "sign-return-address",
        "sign-return-address-all",
        "guarded-control-stack",
    ):
        if module.module_flag(flag):
            raise RefusedInputError(f"unsupported AArch64 module flag {flag}")
    model = module.module_flag("Code Model")
    if model not in (None, 1):
        name = {0: "tiny", 2: "kernel", 3: "medium", 4: "large"}.get(model, str(model))
        raise RefusedInputError(f"unsupported AArch64 Code Model: {name}")


def policy_from_attributes(
    attributes: Iterable[Attribute],
    *,
    name: str,
    triple: bytes,
    shared_library: bool = True,
    static_guard: bool = False,
) -> AArch64Policy:
    darwin = is_darwin(triple)
    cpu = "apple-a14" if darwin else "neoverse-v2"
    tune = None
    flags = ""
    frame = "non-leaf-no-reserve"
    nounwind = uwtable = async_unwind = minimum_size = False
    tail_calls = implicit = True
    optimize_size = False
    zero_call_used_regs = "skip"
    for attr in attributes:
        key, value = attr.name, attr.argument
        if key == "noimplicitfloat" and not attr.is_string:
            implicit = False
            continue
        if key == "optsize" and not attr.is_string:
            optimize_size = True
            continue
        if key == "minsize" and not attr.is_string:
            minimum_size = True
            continue
        if key in (
            "ssp",
            "sspstrong",
            "sspreq",
            "nossp",
            "stack-protector-buffer-size",
        ):
            continue
        if key in _NO_EFFECT or key in _KNOWN_GAPS:
            continue
        if key == "disable-tail-calls" and attr.is_string:
            tail_calls = value != "true"
        elif (
            key == "zero-call-used-regs"
            and attr.is_string
            and value in ZERO_CALL_USED_REGS_KINDS
        ):
            zero_call_used_regs = str(value)
        elif key == "nounwind" and not attr.is_string:
            nounwind = True
        elif key == "uwtable" and not attr.is_string:
            uwtable = True
            async_unwind = value != "sync"
        elif key == "target-cpu" and isinstance(value, str):
            cpu = _cpu(value)
        elif key == "tune-cpu" and isinstance(value, str):
            tune = _cpu(value)
        elif key == "target-features" and isinstance(value, str):
            flags = value
        elif (
            key == "frame-pointer"
            and isinstance(value, str)
            and value in ("none", "non-leaf", "non-leaf-no-reserve", "all")
        ):
            frame = value
        else:
            spelling = f'"{key}"' if attr.is_string else key
            raise UnsupportedAttributeError(
                f"@{name}: unsupported function attribute {spelling}"
            )
    features = subtarget_features(cpu, flags)
    # These change the ABI or constrain fixed argument and save registers.
    for feature in sorted(features):
        if (
            feature.startswith(("call-saved-x", "reserve-x"))
            and feature != "reserve-x18"
        ):
            raise UnsupportedAttributeError(
                f"@{name}: unsupported target feature '+{feature}'"
            )
    # llc clears SVE predicate registers under "all" and "all-arg", which
    # nothing here generates, and FP registers with NEON.
    vectors = zero_call_used_regs != "skip" and "gpr" not in zero_call_used_regs
    if vectors and (
        ("sve" in features and zero_call_used_regs.startswith("all"))
        or "neon" not in features
    ):
        raise UnsupportedAttributeError(
            f'@{name}: unsupported "zero-call-used-regs"='
            f'"{zero_call_used_regs}" on this CPU'
        )
    return AArch64Policy(
        darwin,
        cpu,
        tune or cpu,
        features,
        frame,
        uwtable or not nounwind,
        async_unwind,
        minimum_size,
        shared_library,
        static_guard,
        tail_calls,
        fp_registers=implicit and "fp-armv8" in features,
        optimize_size=minimum_size or (optimize_size and not darwin),
        zero_call_used_regs=zero_call_used_regs,
    )


def shared_library(module: Module | None, static: bool) -> bool:
    return not static and not (module and module.module_flag("PIE Level"))


def aarch64_policy(function: Function, *, static: bool = False) -> AArch64Policy:
    """Read group attributes before those on the definition itself."""
    module = function._parent
    check_module_flags(module)
    # Generic MIR reconstructs intrinsic attributes by name. Unknown target
    # intrinsics can lose the attributes that justified an unordered call,
    # so refuse them before transfer and its first state check.
    for block in function.basic_blocks:
        for op in block.instructions:
            if not isinstance(op, CallBase):
                continue
            target = op.operands[CallBase.OP_target]
            if isinstance(target, Function) and target.name:
                name = target.name
                if name.startswith("llvm.aarch64.") and name not in CRC32:
                    raise RefusedInputError(
                        f"@{function.name}: unsupported AArch64 intrinsic {name}"
                    )
    return policy_from_attributes(
        (
            *(a for group in function.attribute_groups for a in group.attributes),
            *function.attributes,
        ),
        name=function.name,
        shared_library=shared_library(module, static),
        static_guard=static,
        triple=module.target_triple if module else b"",
    )


def aarch64_protect_stack(function: Function) -> bool:
    """The default on both systems is an external guard word."""
    module = function._parent
    if module is None:
        return False
    try:
        return protect_stack(
            function, StackGuard(), darwin=is_darwin(module.target_triple)
        )
    except ValueError as error:
        raise RefusedInputError(f"@{function.name}: {error}") from error
