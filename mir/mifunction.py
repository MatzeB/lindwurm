from __future__ import annotations

from collections.abc import Mapping
from dataclasses import dataclass, field
from typing import TYPE_CHECKING, cast

from ir.ir import (
    INVALID_BLOCK,
    INVALID_VALUE,
    Block,
    Operation,
    Region,
    Value,
    value_block,
)
from ir.print import format_name

from .definition_order import definition_order
from .mitarget import MITarget

if TYPE_CHECKING:
    from isel.phases import GenericPhase
    from llvm_ir.attributes import Attribute
    from llvm_ir.constants import Constant
    from llvm_ir.data_layout import DataLayout
    from llvm_ir.function import Function
    from llvm_ir.metadata import MDNode

    from .exceptions import FunctionExceptions, LandingPadActions
    from .jump_table import MIJumpTable
    from .mimodule import MIModule
    from .mistack import StackObject
    from .pseudo_probe import PseudoProbe


@dataclass(slots=True, frozen=True)
class Property:
    name: str


# Instructions are ordered within each block, with definitions before uses.
SCHEDULED = Property("SCHEDULED")
# Register values have valid physical assignments satisfying constraints and lifetimes.
REGISTERS_ASSIGNED = Property("REGISTERS_ASSIGNED")
# Frame size is known; every referenced stack object has a concrete frame offset.
FRAME_LAYOUTED = Property("FRAME_LAYOUTED")
# FrameSetup and symbolic frame addresses are lowered to ordinary target instructions.
FRAME_LOWERED = Property("FRAME_LOWERED")
# Blocks are ordered for emission; forwarding edges and removable blocks are resolved.
BLOCKS_LAYOUTED = Property("BLOCKS_LAYOUTED")
# The body moves the stack pointer, for dynamic allocas: stack objects are
# addressed through the frame pointer.
DYNAMIC_STACK = Property("DYNAMIC_STACK")
# The body reads its frame's address (`llvm.frameaddress`): the function
# keeps a frame pointer.
FRAME_ADDRESS_TAKEN = Property("FRAME_ADDRESS_TAKEN")
# The function has profile data: its LLVM function carries a
# `function_entry_count` above 0, so its branch weights come from a profile
# rather than from heuristics. LLVM's `Function::hasProfileData()` also
# counts 0, a function training never entered and whose branches the
# profile left without weights.
PROFILED = Property("PROFILED")
# The profile never entered the function: its `function_entry_count` is 0.
# Only `size_push_share` tells it apart from a function without a profile
# (`x86_policy()`), as LLVM's `hasProfileData()` does; its branches keep the
# static estimate.
NEVER_ENTERED = Property("NEVER_ENTERED")
# The profile enters the function at least as often as its module's
# `ProfileSummary` calls hot (`profile_hot_count()`), as LLVM's
# `ProfileSummaryInfo::isFunctionEntryHot()` decides: a function called
# from a hot loop, or a recursion. x86 aligns the entry of a small one
# further (`x86_align_hot_entry()`).
HOT_ENTRY = Property("HOT_ENTRY")
# The profile runs no block of the function more often than its module's
# `ProfileSummary` calls cold (`ProfileCounts`), as LLVM's
# `ProfileSummaryInfo::isFunctionColdInCallGraph()` decides: the function is
# compiled for size (doc/cold_code.md).
COLD = Property("COLD")

# How each property spells itself in the function header. The printer walks
# this in order and the parser matches against it, so the two cannot drift.
FUNCTION_PROPERTY_KEYWORDS: tuple[tuple[Property, str], ...] = (
    (SCHEDULED, "scheduled"),
    (REGISTERS_ASSIGNED, "registers_assigned"),
    (FRAME_LAYOUTED, "frame_layouted"),
    (FRAME_LOWERED, "frame_lowered"),
    (BLOCKS_LAYOUTED, "blocks_layouted"),
    (DYNAMIC_STACK, "dynamic_stack"),
    (FRAME_ADDRESS_TAKEN, "frame_address_taken"),
    (PROFILED, "profiled"),
    (NEVER_ENTERED, "never_entered"),
    (HOT_ENTRY, "hot_entry"),
    (COLD, "cold"),
)


@dataclass(slots=True)
class MIBlockProperties:
    """What MIR records about a block, in `Block.properties`."""

    # Bytes the block's first instruction is aligned to; block layout sets it
    # for loop blocks worth padding (doc/block_layout.md).
    alignment: int = 1
    # The number of blocks, this one first, that make up a hot loop which
    # emission keeps within as few 64-byte lines as its bytes need, padding
    # in front only where it would cross one more; 0 for none. Block layout
    # sets it (doc/block_layout.md, "Line runs").
    line_run: int = 0
    # Entries index this block's outgoing edges; no separate function registry.
    jump_table: MIJumpTable | None = field(default=None, repr=False)
    # Where the unwinder lands when the invoke ending the only predecessor
    # throws. Its register arguments arrive in fixed registers, set by the
    # unwinder: the edge feeds them ARBITRARY values, which transfer nothing.
    landing_pad: bool = False
    # What the `landingpad` the unwinder lands for catches, for the LSDA
    # (mir/exceptions.py); None where nothing says.
    actions: LandingPadActions | None = None
    # Preparation deliberately made this computation conditional. Do not
    # undo that choice by speculating its instructions in edge-move hoisting.
    no_edge_hoist: bool = False
    # Entered by a second return of a returns-twice call or through the
    # dispatch block of the abnormal edges that lead there, with every
    # register clobbered: what lives into the block other than its fixed
    # arguments is in memory (doc/returns_twice.md).
    abnormal_entry: bool = False
    # Where an indirect branch lands for `blockaddress(@function, %label)`:
    # the label as LLVM writes it after `%` (mir/block_address.py). The
    # block's only in-edge comes from that branch; it is never bypassed.
    block_address: str | None = None
    # One numerator over 2^31 per outgoing edge slot; None if unknown.
    successor_probabilities: tuple[int, ...] | None = None
    # The probabilities are the branch's own `!prof` weights, from a profile
    # or `__builtin_expect`, or follow from such weights where a pass split
    # the branch; False for the static estimate. Only with probabilities.
    profiled_probabilities: bool = False
    # How often a profile saw control enter the block as a header of an
    # irreducible loop, from LLVM's `!irr_loop`; None if it says nothing.
    # It stays with the block's start when the block is split.
    irr_loop_weight: int | None = None
    # What a sampled profile counts this block by (mir/pseudo_probe.py).
    pseudo_probes: tuple[PseudoProbe, ...] = ()


def has_no_edge_hoist(block: Block) -> bool:
    properties = block.properties
    return isinstance(properties, MIBlockProperties) and properties.no_edge_hoist


def set_no_edge_hoist(block: Block) -> None:
    properties = block.properties
    if properties is None:
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.no_edge_hoist = True


def block_line_run(block: Block) -> int:
    properties = block.properties
    if properties is None:
        return 0
    assert isinstance(properties, MIBlockProperties)
    return properties.line_run


def set_block_line_run(block: Block, blocks: int) -> None:
    assert blocks >= 0, blocks
    properties = block.properties
    if properties is None:
        if blocks == 0:
            return
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.line_run = blocks


def block_alignment(block: Block) -> int:
    properties = block.properties
    if properties is None:
        return 1
    assert isinstance(properties, MIBlockProperties)
    return properties.alignment


def is_landing_pad(block: Block) -> bool:
    properties = block.properties
    return isinstance(properties, MIBlockProperties) and properties.landing_pad


def set_landing_pad(block: Block, actions: LandingPadActions | None = None) -> None:
    properties = block.properties
    if properties is None:
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.landing_pad = True
    properties.actions = actions


def is_abnormal_entry(block: Block) -> bool:
    """Whether `block` is entered with every register clobbered, as the
    arrival of a returns-twice call or the dispatch block before it."""
    properties = block.properties
    return isinstance(properties, MIBlockProperties) and properties.abnormal_entry


def set_abnormal_entry(block: Block) -> None:
    properties = block.properties
    if properties is None:
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.abnormal_entry = True


def landing_pad_actions(block: Block) -> LandingPadActions | None:
    properties = block.properties
    if not isinstance(properties, MIBlockProperties):
        return None
    return properties.actions


def landing_pads(function: MIFunction) -> list[LandingPadActions]:
    """What the landing pads of `function` catch, in the order of its
    blocks."""
    return [
        actions
        for block in function.blocks
        if (actions := landing_pad_actions(block)) is not None
    ]


def successor_probabilities(block: Block) -> tuple[int, ...] | None:
    """The block's outgoing-edge probabilities, or None if unknown."""
    properties = block.properties
    if not isinstance(properties, MIBlockProperties):
        return None
    return properties.successor_probabilities


def has_profiled_probabilities(block: Block) -> bool:
    """Whether the block's probabilities come from `!prof` weights rather
    than from the static estimate."""
    properties = block.properties
    return (
        isinstance(properties, MIBlockProperties) and properties.profiled_probabilities
    )


def set_successor_probabilities(
    block: Block, probabilities: tuple[int, ...] | None, profiled: bool = False
) -> None:
    """Record one probability per outgoing edge, or forget them with None.
    `profiled` says they come from `!prof` weights."""
    assert probabilities is not None or not profiled
    properties = block.properties
    if properties is None:
        if probabilities is None:
            return
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.successor_probabilities = probabilities
    properties.profiled_probabilities = profiled


def copy_successor_probabilities(source: Block, destination: Block) -> None:
    """Give `destination` the probabilities of `source`, and their origin,
    for outgoing edges in the same order."""
    set_successor_probabilities(
        destination,
        successor_probabilities(source),
        has_profiled_probabilities(source),
    )


def move_successor_probabilities(source: Block, destination: Block) -> None:
    """Move edge metadata along with all of a block's outgoing edges."""
    copy_successor_probabilities(source, destination)
    set_successor_probabilities(source, None)


def block_address(block: Block) -> str | None:
    """The `blockaddress` label that lands in the block, if any."""
    properties = block.properties
    if not isinstance(properties, MIBlockProperties):
        return None
    return properties.block_address


def set_block_address(block: Block, label: str | None) -> None:
    properties = block.properties
    if properties is None:
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.block_address = label


def irr_loop_weight(block: Block) -> int | None:
    """The profile's count of entries into the block as a header of an
    irreducible loop, if any (`!irr_loop`)."""
    properties = block.properties
    if not isinstance(properties, MIBlockProperties):
        return None
    return properties.irr_loop_weight


def set_irr_loop_weight(block: Block, weight: int | None) -> None:
    properties = block.properties
    if properties is None:
        if weight is None:
            return
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.irr_loop_weight = weight


def set_block_alignment(block: Block, alignment: int) -> None:
    assert alignment > 0 and alignment & (alignment - 1) == 0, alignment
    properties = block.properties
    if properties is None:
        properties = MIBlockProperties()
        block.properties = properties
    assert isinstance(properties, MIBlockProperties)
    properties.alignment = alignment


@dataclass(slots=True, eq=False)
class FunctionDebug:
    """What debug information says about a function: its `DISubprogram`,
    the `DILocalVariable`s its records name, the subprograms of which code
    was inlined into it, and the declared subprograms it calls, each in
    first-use order. The nodes are in the module's data."""

    subprogram: MDNode
    variables: tuple[MDNode, ...] = ()
    inlined: tuple[MDNode, ...] = ()
    called: tuple[MDNode, ...] = ()

    def nodes(self) -> tuple[MDNode, ...]:
        return (self.subprogram, *self.variables, *self.inlined, *self.called)


@dataclass(slots=True, frozen=True)
class ProfileCounts:
    """What a profile says about how often the function's code runs: a block
    that runs `f` times per call (analysis/block_frequency.py) ran
    `entry * f` times in training, and is cold at `cold` times or fewer
    (`is_cold_frequency()` of mir/cold_blocks.py)."""

    # The function's `!prof function_entry_count`.
    entry: int
    # The module's cold count for code, `cold_code` of
    # llvm_analysis/profile_summary.py.
    cold: int


@dataclass(slots=True, eq=False, repr=False)
class MIFunction(Region):
    generic_phase: GenericPhase | None = field(init=False, default=None)
    # The stage of the pipeline that establishes each phase, by its short
    # name, for the messages of the phase checks (isel/phases.py).
    phase_stages: Mapping[GenericPhase, str] | None = field(
        init=False, default=None, repr=False
    )
    name: str = field(init=False, default="")
    # The compilation unit, which holds the target; MIModule.add() sets it.
    module: MIModule | None = field(init=False, default=None, repr=False)
    # The function's declaration among the module's data: its linkage,
    # visibility, signature and calling convention, what references to it
    # need (doc/mir_self_contained.md).
    declaration: Function | None = field(init=False, default=None, repr=False)
    # The function attributes that code generation reads, such as the target
    # CPU, and the personality, a constant of the module's data or None.
    attributes: tuple[Attribute, ...] = field(init=False, default=(), repr=False)
    section_prefix: str | None = field(init=False, default=None)
    # None without a profile of this function or a summary of its module.
    profile_counts: ProfileCounts | None = field(init=False, default=None)
    personality: Constant | None = field(init=False, default=None, repr=False)
    names: set[str] = field(init=False, default_factory=set)
    # Block labels and SSA names occupy separate namespaces in MIR text, but
    # their spellings are stored together in value_names.
    block_names: set[str] = field(init=False, default_factory=set)
    # Block labels stay reserved for the life of the function.
    _block_name_suffixes: dict[str, int] = field(
        init=False, default_factory=dict, repr=False
    )
    # Keyed by the values and blocks themselves, which keeps them alive: a
    # key of `id()` would hand a deleted value's name to whatever is
    # allocated in its place.
    value_names: dict[Value | Block, str] = field(init=False, default_factory=dict)
    numbered_values: set[Value] = field(init=False, default_factory=set)
    stack_object_names: dict[StackObject, str] = field(init=False, default_factory=dict)
    # The slots that have been named, in naming order.
    stack_objects: list[StackObject] = field(init=False, default_factory=list)
    properties: set[Property] = field(init=False, default_factory=set)
    _frame_setup: Operation | None = field(init=False, default=None, repr=False)
    # Bytes the prologue subtracts from rsp; set by the frame layout pass.
    frame_size: int = field(init=False, default=0)
    # Read-only data owned by this MIR function, including constants created
    # during legalization. Selection preserves the entries and emission writes
    # them beside the function; they are not added to the source LLVM module.
    constant_pool: list[object] = field(init=False, default_factory=list, repr=False)
    # The target's policy for this function, with what depends on the selected
    # code decided; instruction selection sets it (x86: function_policy()).
    policy: object = field(init=False, default=None, repr=False)
    # The source-signature ABI classification, before body types are legalized.
    abi_plan: object = field(init=False, default=None, repr=False)
    # The personality and type infos of a function with landing pads, for
    # its exception table (mir/exceptions.py); selection sets it.
    exceptions: FunctionExceptions | None = field(init=False, default=None, repr=False)
    # The labels of the function's LLVM blocks that a `blockaddress` refers
    # to, anywhere in the module. Each one is defined: at the block an
    # indirect branch lands in (MIBlockProperties.block_address), or at the
    # end of the function when no branch can land there any more.
    block_addresses: tuple[str, ...] = field(init=False, default=(), repr=False)
    # What the builders of generic MIR ask before they build an operation
    # (isel/generic_build.py, build_value()); isel/generic_simplify.py makes
    # it on first use, from the function's layout and attributes.
    simplification: object = field(init=False, default=None, repr=False)
    # The function's DISubprogram and the variables its debug records name,
    # which the transfer keeps before the definition is stripped
    # (doc/debug_info.md); None without debug information.
    debug: FunctionDebug | None = field(init=False, default=None, repr=False)

    def __repr__(self) -> str:
        return f"<MIFunction {self.name} of {len(self.blocks)} blocks>"

    @property
    def target(self) -> MITarget | None:
        return self.module.target if self.module is not None else None

    @property
    def data_layout(self) -> DataLayout:
        """The owning module's layout, required by layout-dependent passes."""
        if self.module is None:
            raise ValueError(f"Function @{self.name} requires a module for data layout")
        return self.module.data_layout

    def entry(self) -> Block:
        return self.blocks[0]

    def exit(self) -> Block:
        return self.blocks[-1]

    def add_property(self, property: Property) -> None:
        self.properties.add(property)

    def has_property(self, property: Property) -> bool:
        return property in self.properties


def _block_function(block: Block) -> MIFunction | None:
    region = block.parent
    if region is None:
        return None
    assert isinstance(region, MIFunction)
    return region


def operation_function(operation: Operation) -> MIFunction | None:
    """The function an operation currently sits in, if any.

    A pass that has taken an operation out of its block still has something to
    print, not least in the message of whatever went wrong, so this returns
    None rather than asserting.
    """
    return _block_function(operation.block)


def _get_function(value: Value | Block) -> MIFunction | None:
    return _block_function(value if isinstance(value, Block) else value_block(value))


def _unique_name(
    names: set[str], name: str, suffixes: dict[str, int] | None = None
) -> str:
    """Reserve `name`, adding a numeric suffix if it is taken already."""
    name_try = name
    if name in names:
        index = 0 if suffixes is None else suffixes.get(name, 0)
        name_try = f"{name}.{index}"
        while name_try in names:
            index += 1
            name_try = f"{name}.{index}"
        if suffixes is not None:
            suffixes[name] = index + 1
    names.add(name_try)
    return name_try


def set_value_name(value: Value | Block, name: str, *, numbered: bool = False) -> str:
    function = _get_function(value)
    assert function is not None
    if numbered:
        name_try = name
    elif isinstance(value, Block):
        name_try = _unique_name(
            function.block_names, name, function._block_name_suffixes
        )
    else:
        name_try = _unique_name(function.names, name)
    function.value_names[value] = name_try
    if isinstance(value, Value) and numbered:
        function.numbered_values.add(value)
    elif isinstance(value, Value):
        function.numbered_values.discard(value)
    return name_try


def inherit_value_name(old: Value, new: Value) -> None:
    """Hand the name of `old`, which `new` replaces, to `new` unless that
    has a name of its own. A number is not a name: definitions are numbered
    anew whenever the function is printed."""
    function = _get_function(old)
    if function is None:
        return
    names = function.value_names
    numbered = function.numbered_values
    name = names.pop(old, None)
    if name is None or old in numbered:
        numbered.discard(old)
        return
    if new in names and new not in numbered:
        return
    names[new] = name
    numbered.discard(new)


def printed_operations(function: MIFunction) -> dict[Block, list[Operation]]:
    """The operations of each block in the order a dump shows them: that of
    the lists once the function is scheduled, and before that an order with
    definitions in front of their uses (mir/definition_order.py), since the
    lists of unscheduled MIR mean nothing."""
    if function.has_property(SCHEDULED):
        return {block: block.operations for block in function.blocks}
    return definition_order(function.blocks)


def prepare_value_names(
    function: MIFunction, operations: dict[Block, list[Operation]] | None = None
) -> None:
    """Number unnamed definitions in the order a dump shows them
    (`operations`, or printed_operations()), independent of first use."""
    if operations is None:
        operations = printed_operations(function)
    number = 0
    for block in function:
        values = (
            *block.arguments,
            *(v for op in operations[block] for v in op.results),
        )
        for value in values:
            if value in function.value_names and value not in function.numbered_values:
                continue
            name = str(number)
            number += 1
            function.value_names[value] = name
            function.numbered_values.add(value)


def get_value_name(value: Value | Block) -> str:
    if value is INVALID_VALUE:
        return "$INVALID_VALUE"
    if value is INVALID_BLOCK:
        return "$INVALID_BLOCK"
    function = _get_function(value)
    if function is None:
        return "$disconnected$"
    value_names = function.value_names
    name = value_names.get(value)
    if name is None:
        if isinstance(value, Block):
            name = set_value_name(value, "block")
        else:
            prepare_value_names(function)
            name = value_names.get(value)
            if name is None:
                number = 1 + max(
                    (
                        int(value_names[i])
                        for i in function.numbered_values
                        if i in value_names and value_names[i].isdecimal()
                    ),
                    default=-1,
                )
                name = set_value_name(value, str(number), numbered=True)
    return name


def get_stack_object_name(
    function: MIFunction | None, stack_object: StackObject
) -> str:
    """Get the unquoted name of a frame slot, assigned lazily per function.

    The spiller creates slots before they need a printable name. On first use,
    the function records both the object and its name, keeping the association
    alive across passes. Two dumps of the function therefore agree on which
    slot is which.
    """
    if function is None:
        return "$disconnected$"
    stack_object_names = function.stack_object_names
    name = stack_object_names.get(stack_object)
    if name is None:
        name = _unique_name(function.names, stack_object.name or "stack")
        stack_object_names[stack_object] = name
        function.stack_objects.append(stack_object)
    return name


def register_stack_object(
    function: MIFunction, stack_object: StackObject, name: str
) -> None:
    """Give a slot a name that was decided elsewhere, e.g. read from a file."""
    function.stack_objects.append(stack_object)
    function.stack_object_names[stack_object] = name
    function.names.add(name)


def _value__str__(value: object) -> str:
    name = get_value_name(cast(Value, value))
    if value is INVALID_VALUE:
        return name
    function = _get_function(cast(Value, value))
    numbered = function is not None and value in function.numbered_values
    return "%" + (name if numbered else format_name(name))


Value.__str__ = _value__str__  # ty: ignore[invalid-assignment]


def _block__str__(value: object) -> str:
    return get_value_name(cast(Block, value))


Block.__str__ = _block__str__  # ty: ignore[invalid-assignment]
