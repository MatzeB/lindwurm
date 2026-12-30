"""AArch64 answers to LLVM loop strength reduction before MIR transfer.

Follow LLVM's scalar AArch64 TTI, including its default of no preference
for pre- or post-indexed addresses. Selection may fold writeback later.
"""

from __future__ import annotations

from dataclasses import dataclass

from isel.metadata import MetadataValueIndex
from isel.preparation import lower_geps, record_object_offsets
from llvm_analysis.loops import function_loops
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.function import Function
from llvm_ir.globals import GlobalValue
from llvm_ir.types import Type
from llvm_ir.verify import verify_function
from llvm_transform.lsr_formula import Cost
from llvm_transform.strength_reduction import strength_reduce


def _cost_key(cost: Cost) -> tuple[int, ...]:
    return (
        cost.num_regs,
        cost.insns,
        cost.num_base_adds,
        cost.addrec_cost,
        cost.num_iv_muls,
        cost.scale_cost,
        cost.imm_cost,
        cost.setup_cost,
    )


@dataclass(frozen=True, slots=True)
class AArch64StrengthReductionPolicy:
    layout: DataLayout

    def legal_addressing_mode(
        self,
        access: Type | None,
        base_global: GlobalValue | None,
        offset: int,
        has_base_reg: bool,
        scale: int,
    ) -> bool:
        if base_global is not None:
            return False
        if not has_base_reg:
            # A lone index is the base. Twice an index can use it twice.
            if scale not in (1, 2):
                return False
            scale -= 1
        if scale and offset:
            return False
        if scale == 1 or (scale == 0 and -256 <= offset <= 255):
            return True
        if access is None:
            return False
        try:
            bits = self.layout.size_in_bits(access)
        except LayoutError:
            return False
        if bits < 8 or bits.bit_count() != 1:
            return False
        size = bits // 8
        if scale:
            return scale == size
        return 0 <= offset < 4096 * size and offset % size == 0

    def scaling_factor_cost(
        self,
        access: Type | None,
        base_global: GlobalValue | None,
        offset: int,
        has_base_reg: bool,
        scale: int,
    ) -> int:
        return int(scale not in (0, 1))

    def legal_add_immediate(self, value: int) -> bool:
        magnitude = abs(value)
        return magnitude < 4096 or (magnitude < 1 << 24 and magnitude % 4096 == 0)

    def legal_icmp_immediate(self, value: int) -> bool:
        return self.legal_add_immediate(value)

    def truncate_free(self, from_bits: int, to_bits: int) -> bool:
        return from_bits > to_bits

    def number_of_registers(self) -> int:
        return 31

    def can_macro_fuse_compare(self) -> bool:
        # AArch64 inherits the TTI default even for cores with fusion.
        return False

    def immediate_setup_cost(self, value: int, bits: int) -> int:
        # getIntImmCost(APInt) charges at least one, even for zero.
        return 1

    def cost_less(self, a: Cost, b: Cost) -> bool:
        return _cost_key(a) < _cost_key(b)


def aarch64_strength_reduce(
    function: Function, metadata_index: MetadataValueIndex | None = None
) -> bool:
    """Expose scalar GEP recurrences in the supported LP64 address space.

    Only space zero needs the index-width guard. The AArch64 type check
    after transfer refuses pointers in nonzero address spaces.
    """
    layout = function.parent.data_layout
    if layout.index_size_bits() != 64 or not function.basic_blocks:
        return False
    if not function_loops(function):
        record_object_offsets(function)
        return False
    lowered = lower_geps(
        function,
        scalar_only=True,
        keep_object_offsets=True,
        metadata_index=metadata_index,
    )
    reduced = strength_reduce(function, AArch64StrengthReductionPolicy(layout))
    if lowered or reduced:
        verify_function(function)
    return lowered or reduced
