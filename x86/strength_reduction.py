"""What x86 tells loop strength reduction
(`llvm_transform/strength_reduction.py`).

The answers are LLVM's X86 TTI hooks for the small code model with
position-independent code, the way the benchmarks build: address modes of
`X86TargetLowering::isLegalAddressingMode()`, `getScalingFactorCost()` (a
scaled index costs once a second register is in the address), 32-bit signed
immediates for `add` and `cmp`, free truncation to narrower integers, 16
general purpose registers (32 with APX), macro fusion of compare and branch
from the tuning flags, and `isLSRCostLess()`, which ranks instruction count
first. `x86_strength_reduce()` runs the existing LLVM transformation before
transfer to generic MIR, including its scalar GEP preparation.
"""

from __future__ import annotations

from isel.metadata import MetadataValueIndex
from isel.preparation import lower_geps
from llvm_analysis.loops import function_loops
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.types import Type
from llvm_ir.verify import verify_function
from llvm_transform.lsr_formula import Cost
from llvm_transform.strength_reduction import strength_reduce
from x86.gen.features import X86Feature
from x86.operands import SEGMENT_ADDRESS_SPACES
from x86.policy import X86Policy


def _fits_int32(value: int) -> bool:
    return -(1 << 31) <= value < (1 << 31)


class X86StrengthReductionPolicy:
    def __init__(self, policy: X86Policy) -> None:
        self.policy = policy

    def legal_addressing_mode(
        self,
        access: Type | None,
        base_global: GlobalValue | None,
        offset: int,
        has_base_reg: bool,
        scale: int,
    ) -> bool:
        # A 32-bit displacement; with a symbol, objects end 16MB below 2^31.
        if not _fits_int32(offset):
            return False
        if base_global is not None:
            if offset >= 16 * 1024 * 1024:
                return False
            # Position-independent code reaches other modules' globals
            # through the GOT, a load of its own.
            if not base_global.dso_local:
                return False
            # RIP-relative addressing takes neither offset nor scale.
            if offset or scale > 1:
                return False
        if scale in (0, 1, 2, 4, 8):
            return True
        # 3, 5 and 9 are base + index * 2, 4 or 8 with the same register.
        return scale in (3, 5, 9) and not has_base_reg

    def scaling_factor_cost(
        self,
        access: Type | None,
        base_global: GlobalValue | None,
        offset: int,
        has_base_reg: bool,
        scale: int,
    ) -> int:
        assert self.legal_addressing_mode(
            access, base_global, offset, has_base_reg, scale
        )
        return int(scale != 0)

    def legal_add_immediate(self, value: int) -> bool:
        return _fits_int32(value)

    def legal_icmp_immediate(self, value: int) -> bool:
        return _fits_int32(value)

    def truncate_free(self, from_bits: int, to_bits: int) -> bool:
        return from_bits > to_bits

    def number_of_registers(self) -> int:
        return 32 if self.policy.features & X86Feature.FeatureEGPR else 16

    def can_macro_fuse_compare(self) -> bool:
        fusion = X86Feature.TuningMacroFusion | X86Feature.TuningBranchFusion
        return bool(self.policy.features & fusion)

    def immediate_setup_cost(self, value: int, bits: int) -> int:
        return 0 if value == 0 else 1

    def cost_less(self, a: Cost, b: Cost) -> bool:
        def key(cost: Cost) -> tuple[int, ...]:
            return (
                cost.insns,
                cost.num_regs,
                cost.addrec_cost,
                cost.num_iv_muls,
                cost.num_base_adds,
                cost.scale_cost,
                cost.imm_cost,
                cost.setup_cost,
            )

        return key(a) < key(b)


def x86_strength_reduce(
    function: Function,
    policy: X86Policy,
    metadata_index: MetadataValueIndex | None = None,
) -> bool:
    """Reduce LLVM loop recurrences before transfer to generic MIR.

    Scalar GEP expansion exposes byte-offset recurrences. Vector GEPs remain
    for MIR vector legalization; non-loop functions need no LLVM preparation.
    """
    layout = function.parent.data_layout
    if not function.basic_blocks or not function_loops(function):
        return False
    # Recurrences and their expander currently model pointers as full i64
    # sums. Narrow index arithmetic must not carry into the upper pointer
    # bits; leave these loops for the layout-aware MIR GEP rewrite.
    if any(
        layout.index_size_bits(space) != 64 for space in (0, *SEGMENT_ADDRESS_SPACES)
    ):
        return False
    lowered = lower_geps(function, scalar_only=True, metadata_index=metadata_index)
    reduced = strength_reduce(function, X86StrengthReductionPolicy(policy))
    if lowered or reduced:
        # The transfer reads blocks in order and would take an instruction
        # among the phis without complaint.
        verify_function(function)
    return lowered or reduced
