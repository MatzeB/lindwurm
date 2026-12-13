"""The registers a function's features give it.

The register tables are LLVM's and list every register of the architecture.
Some exist only with a feature: R16 to R31 with APX's EGPR, the YMM registers
with AVX, the ZMM registers, XMM16 to XMM31 and the mask registers with
AVX-512, the tiles with AMX. An assembler takes their names all the same, and
the instruction raises SIGILL where it runs.

`missing_register_units()` gives their units for the MIR verifier
(`MIVerifyContext.unavailable`) and for the registers inline assembly names
(x86/isel/_isel_inline_asm.py). For instance, without AVX-512 the units of
XMM16 are among them, and without AVX the upper half of YMM0, so that
YMM0 is missing and XMM0 is not. A clobber mask may name any register: a call
clobbers them all, whatever the caller has.
"""

from __future__ import annotations

from functools import cache

from mir.registers import RegisterUnits

from .gen import registers
from .gen.features import X86Feature
from .gen.registers import (
    CLS_TILE,
    CLS_VK64,
    CLS_VR128,
    CLS_VR128X,
    CLS_VR256,
    CLS_VR256X,
    CLS_VR512,
)

_EXTENDED_GPRS = tuple(getattr(registers, f"R_R{number}") for number in range(16, 32))


def _extended_gpr_units() -> RegisterUnits:
    units = 0
    for register in _EXTENDED_GPRS:
        units |= register.register_units
    return units


@cache
def missing_register_units(features: X86Feature) -> RegisterUnits:
    """The units of the registers that `features` do not provide."""
    missing = 0
    if X86Feature.FeatureEGPR not in features:
        missing |= _extended_gpr_units()
    if X86Feature.FeatureAVX not in features:
        missing |= CLS_VR256.register_units & ~CLS_VR128.register_units
    if X86Feature.FeatureAVX512 not in features:
        low = CLS_VR128.register_units | CLS_VR256.register_units
        missing |= CLS_VK64.register_units | (
            (
                CLS_VR128X.register_units
                | CLS_VR256X.register_units
                | CLS_VR512.register_units
            )
            & ~low
        )
    if X86Feature.FeatureAMXTILE not in features:
        missing |= CLS_TILE.register_units
    return missing
