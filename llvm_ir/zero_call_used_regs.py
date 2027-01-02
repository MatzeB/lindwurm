"""The function attribute `"zero-call-used-regs"="KIND"` (clang's
`-fzero-call-used-regs=KIND`, llvm::ZeroCallUsedRegs): which registers a
function zeroes before it returns, on every target.

`ZERO_CALL_USED_REGS_KINDS` holds the kinds LLVM knows; `"skip"` zeroes
none. `ZeroKind.of()` reads a kind as LLVM's three choices, which a target
combines with its own registers:

- `used`: only registers an operation of the function reads or writes;
- `gpr`: only general-purpose registers;
- `arg`: only argument registers, and with `used` only those the function
  receives.
"""

from __future__ import annotations

from dataclasses import dataclass

ZERO_CALL_USED_REGS_KINDS = frozenset(
    (
        "skip",
        "used-gpr-arg",
        "used-gpr",
        "used-arg",
        "used",
        "all-gpr-arg",
        "all-gpr",
        "all-arg",
        "all",
    )
)


@dataclass(frozen=True, slots=True)
class ZeroKind:
    only_used: bool
    only_gpr: bool
    only_arg: bool

    @staticmethod
    def of(kind: str) -> ZeroKind:
        assert kind in ZERO_CALL_USED_REGS_KINDS and kind != "skip", kind
        return ZeroKind(
            only_used=kind.startswith("used"),
            only_gpr="gpr" in kind,
            only_arg=kind.endswith("arg"),
        )
