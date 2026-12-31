"""The x86 state of selecting one function: `X86ISel`, which x86/isel/__init__.py and
its helper modules pass around. It lives apart from them so that each can
import it without importing the others.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from graph.loops import Loop, LoopInfo
from ir.ir import Block, Operation, OpOperand, Value
from isel.calling_convention import StackBlock
from isel.isel import ISelContext
from mir.mistack import StackObject
from mir.registers import Register

from ..extension_analysis import KnownExtensions
from ..operands import CCODE
from ..policy import DEFAULT_POLICY, X86Policy
from .divrem import DivisionPair


@dataclass(slots=True)
class VarArgs:
    """Where `va_start` finds a variadic function's arguments: the registers
    saved in the prologue and the ones the caller passed on the stack."""

    save_area: StackObject
    overflow_area: StackObject
    gp_offset: int
    fp_offset: int


@dataclass(slots=True)
class X86ISel(ISelContext):
    # What selected values hold above their source bits.
    extensions: KnownExtensions | None = None
    protected_addresses: frozenset[Value] = field(default_factory=frozenset, repr=False)
    # Loads that open shared pointer sums of their block for latency
    # (`latency_address_folds()`), by the sums.
    latency_folds: dict[Operation, frozenset[Value]] = field(
        default_factory=dict, repr=False
    )
    # The state each operation stands at, a barrier for local patterns
    # (isel/mir_state.py, standing_states()); state wiring follows MIR
    # operands.
    standing: dict[Operation, Value | None] = field(default_factory=dict, repr=False)
    # Local dependency depths for large carry searches (_isel_carry.py).
    carry_depths: dict[Operation, int] = field(default_factory=dict, repr=False)
    divrem_pairs: dict[Operation, DivisionPair] = field(
        default_factory=dict, repr=False
    )
    policy: X86Policy = DEFAULT_POLICY
    # Selecting an operation on 256-bit vectors: vector instructions take
    # their YMM forms (`_isel_vectors.ymm_form()`).
    ymm: bool = False
    # Selecting an operation on 512-bit vectors: they take their EVEX forms
    # of ZMM registers (`_isel_vectors.zmm_form()`); `ymm` is off then.
    zmm: bool = False
    # The mask register of each compare, or logic of masks, selected into
    # one, which the readers of its mask share
    # (`_isel_vectors.compare_into_mask()`, `mask_group_register()`).
    mask_registers: dict[Operation, Value] = field(default_factory=dict, repr=False)
    # Whether each mask seen so far lives in a mask register
    # (x86/isel/mask_groups.py).
    mask_groups: dict[Value, bool] = field(default_factory=dict, repr=False)
    # Set up for a function that calls `va_start`.
    varargs: VarArgs | None = None
    # The argument a function defined with `sret` returns in RAX.
    sret_argument: Value | None = field(default=None, repr=False)
    # The pointer to the memory a result too large for the registers goes to
    # (`CallingConvention.return_pointer`).
    return_pointer: Value | None = field(default=None, repr=False)
    # The frame slot an invoke's result too large for the registers comes
    # back in, or a pointer into it, loaded at the start of its normal
    # destination (`_isel_eh.select_invoke()`).
    invoke_result_slots: dict[Operation, StackObject | Value] = field(
        default_factory=dict, repr=False
    )
    # A state argument whose readers are to read another state instead, but
    # for the one operand that defines that state from it: the loads at the
    # start of an invoke's normal destination, which the destination's
    # other operations follow.
    state_substitutes: list[tuple[Value, OpOperand, Value]] = field(
        default_factory=list, repr=False
    )
    fp80_scratch: StackObject | None = None
    fp80_constants: dict[Value, int] = field(default_factory=dict, repr=False)
    # The incoming argument slot at each offset from the stack pointer of
    # the entry, by offset and size: one object for the load of an argument
    # and the store of a tail call forwarding stack arguments there, so
    # that the two are seen to share their bytes (`_incoming_slot()`).
    incoming_slots: dict[tuple[int, int], StackObject] = field(
        default_factory=dict, repr=False
    )
    # The entry's values of argument registers no named argument takes, for
    # `va_start` and a musttail call forwarding variadic arguments.
    received_registers: dict[Register, Value] = field(default_factory=dict, repr=False)
    # Where each argument passed on the stack arrived: its offset, or its
    # block for a `byval` one; a tail call passing it on at the same place
    # leaves it there.
    stack_arguments: dict[Value, int | StackBlock] = field(
        default_factory=dict, repr=False
    )
    # The frame slot of each static alloca selected so far.
    alloca_slots: dict[Operation, StackObject] = field(default_factory=dict)
    # The `reachable_states()` of the source, once an alloca needs them.
    source_states: set[Value] | None = field(default=None, repr=False)
    # The selected operations of each dynamic alloca, stacksave and
    # stackrestore that its state threads through, in order
    # (x86/isel/_isel_dynamic_stack.py).
    stack_state_chains: dict[Operation, list[Operation]] = field(
        default_factory=dict, repr=False
    )
    # The selected operations that read or write RSP, by the source
    # operation they come from, as `StackAccess` pairs in program order.
    stack_accesses: dict[Operation, list[tuple[Operation, bool]]] = field(
        default_factory=dict, repr=False
    )
    # The `INLINEASM_BR` terminators of `callbr`, whose results go to their
    # successors' arguments once all is selected (`_isel_inline_asm.py`).
    asm_gotos: list[Operation] = field(default_factory=list, repr=False)
    # Instructions with a folded load that got one of its own later
    # (`_isel_load()`); those nothing reads go at the end of selection.
    folded_again: list[Operation] = field(default_factory=list, repr=False)
    # State into the first setup access of calls using the fixed outgoing area.
    stack_argument_starts: dict[Operation, OpOperand] = field(
        default_factory=dict, repr=False
    )
    # The condition and flags of each integer comparison that several users
    # in its block read, selected once (`_isel_icmp_flags()`), and the flags
    # of each such floating-point comparison (`_isel_fcmp_flags()`).
    shared_flags: dict[Operation, tuple[CCODE, Value]] = field(
        default_factory=dict, repr=False
    )
    shared_fcmp_flags: dict[Operation, Value] = field(default_factory=dict, repr=False)
    # The low half of each `g.umul_high` selected so far, in RAX of its
    # `mul` (`_full_product_low()`).
    full_products: dict[Operation, Value] = field(default_factory=dict, repr=False)
    # The result and EFLAGS of each carry chain link selected so far
    # (x86/isel/_isel_carry.py).
    carry_links: dict[Operation, tuple[Value, Value]] = field(
        default_factory=dict, repr=False
    )
    # The loops of the source function, computed when a selection first
    # asks (`_flags_pin_into_loop()`).
    source_loops: LoopInfo[Block] | None = field(default=None, repr=False)
    # Whether each of those loops, with the loops inside it, calls a
    # function (`_loop_calls()`).
    loop_calls: dict[Loop[Block], bool] = field(default_factory=dict, repr=False)
