"""The stack protector: the functions attribute `ssp`, `sspstrong` or
`sspreq` asks to protect (clang's `-fstack-protector`, `-strong` and `-all`)
check a guard value next to the return address before they return.

`protect_stack(function, guard)` is LLVM's StackProtector pass on LLVM IR.
Where `requires_stack_protector()` says so, the entry block stores the
guard into a slot of its own,

    %StackGuardSlot = alloca ptr
    %StackGuard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ...)
    call void @llvm.stackprotector(ptr %StackGuard, ptr %StackGuardSlot)

and each return, `musttail` or `tail` call in front of a return, and
`noreturn` call that may throw compares the guard with the slot first,
calling `__stack_chk_fail` on a difference:

    %Guard = load volatile ptr, ptr addrspace(257) inttoptr (i64 40 to ...)
    %Slot = load volatile ptr, ptr %StackGuardSlot
    %ok = icmp eq ptr %Guard, %Slot
    br i1 %ok, label %SP_return, label %CallStackCheckFailBlk, !prof ...

The target says where the guard is (`StackGuard`). Selection turns the
`llvm.stackprotector` call into the store and marks its slot, which frame
layout puts above every other local, below the saved registers
(`StackObject.protector`): an overflow of a local reaches the slot before
the return address. Both loads are volatile, so nothing keeps the guard
in a register or forwards the stored value.

A `tail` call may not read the caller's allocas, so its check comes before
it and it stays a tail call, as LLVM's SelectionDAG check does. Not done
are LLVM's layout of arrays nearest the slot (large ones, then small ones,
then other address-taken objects), and the protection of a function with
`returns_twice` calls through `setjmp`, which has no special handling.
"""

from __future__ import annotations

from dataclasses import dataclass

from llvm_ir.attributes import Attribute
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantExprOpcode, ConstantInt
from llvm_ir.data_layout import DataLayout
from llvm_ir.function import Function
from llvm_ir.gep import LayoutError, decompose_gep
from llvm_ir.globals import GlobalVariable
from llvm_ir.instructions import (
    AddrSpaceCast,
    Alloca,
    AtomicCmpXchg,
    AtomicRMW,
    BitCast,
    Br,
    Call,
    CallBase,
    DbgRecord,
    GetElementPtr,
    ICmp,
    Load,
    Phi,
    Predicate,
    Return,
    Select,
    Store,
    TailCallKind,
    Unreachable,
)
from llvm_ir.intrinsics import intrinsic_attributes
from llvm_ir.linkage import Linkage
from llvm_ir.metadata import MDString, MDTuple, ValueAsMetadata
from llvm_ir.metadata_kinds import MD_PROF
from llvm_ir.names import Namer
from llvm_ir.transform import insert_before, set_operand
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    StructType,
    Type,
    typ_void,
)
from llvm_ir.values import Value

STACK_CHECK_FAIL = "__stack_chk_fail"

# LLVM's default `stack-protector-buffer-size`.
DEFAULT_BUFFER_SIZE = 8

# LLVM's BranchProbabilityInfo::getBranchProbStackProtector(): the check
# fails one time in 2**20.
_LIKELY_WEIGHT = (1 << 20) - 1
_UNLIKELY_WEIGHT = 1


@dataclass(slots=True, frozen=True)
class StackGuard:
    """Where the guard value is: at `offset` in the segment of
    `address_space` (256 %gs, 257 %fs), or, without one, in the global
    variable `symbol`."""

    address_space: int | None = None
    offset: int = 0
    symbol: str = "__stack_chk_guard"


def protection_level(function: Function) -> str | None:
    """`sspreq`, `sspstrong` or `ssp`, the strongest the function asks
    for, or None."""
    names = {
        attribute.name
        for attribute in (
            *(a for group in function.attribute_groups for a in group.attributes),
            *function.attributes,
        )
        if not attribute.is_string
    }
    if "nossp" in names:
        return None
    for level in ("sspreq", "sspstrong", "ssp"):
        if level in names:
            return level
    return None


def buffer_size(function: Function) -> int:
    """`"stack-protector-buffer-size"`: the bytes from which `ssp` protects a
    character array."""
    for attribute in (
        *(a for group in function.attribute_groups for a in group.attributes),
        *function.attributes,
    ):
        if attribute.name == "stack-protector-buffer-size" and isinstance(
            attribute.argument, str
        ):
            if attribute.argument.isascii() and attribute.argument.isdecimal():
                return int(attribute.argument)
            raise ValueError(
                f"@{function.name}: invalid stack-protector-buffer-size "
                f'"{attribute.argument}"'
            )
    return DEFAULT_BUFFER_SIZE


def requires_stack_protector(
    function: Function, layout: DataLayout, *, darwin: bool = False
) -> bool:
    """As LLVM's `StackProtector::requiresStackProtector()`: `sspreq`
    always; `ssp` for an alloca of a size known only at run time, an array
    of `stack-protector-buffer-size` bytes or more counted out by the
    alloca, or a character array (also in a struct) of that size;
    `sspstrong` also for smaller arrays of any type and for allocas whose
    address is taken (`_address_taken()`)."""
    level = protection_level(function)
    if level is None:
        return False
    if level == "sspreq":
        return True
    strong = level == "sspstrong"
    size = buffer_size(function)
    for block in function.basic_blocks:
        for instruction in block.instructions:
            if not isinstance(instruction, Alloca):
                continue
            count = instruction.operands[Alloca.OP_num_elements]
            if not isinstance(count, ConstantInt):
                return True
            if count.value != 1:
                # An array allocation; LLVM reads the count as unsigned.
                elements = count.value & ((1 << count.type.bits) - 1)  # ty: ignore[unresolved-attribute]
                if elements >= size or strong:
                    return True
            if _protectable_array(
                instruction.allocated_type, layout, size, strong, darwin
            ):
                return True
            if strong and _address_taken(
                instruction, layout.alloc_size(instruction.allocated_type), set()
            ):
                return True
    return False


def _protectable_array(
    typ: Type,
    layout: DataLayout,
    size: int,
    strong: bool,
    darwin: bool = False,
) -> bool:
    """LLVM's `ContainsProtectableArray()` for `ssp`. Darwin also counts
    non-character arrays outside structs when large enough."""
    if isinstance(typ, ArrayType):
        element = typ.element_type
        if not darwin and not (isinstance(element, IntegerType) and element.bits == 8):
            return strong
        return strong or layout.alloc_size(typ) >= size
    if isinstance(typ, StructType):
        return any(
            _protectable_array(member, layout, size, strong)
            for member in typ.contained_types
        )
    return False


def _address_taken(value: Value, size: int, visited: set[Value]) -> bool:
    """As LLVM's `HasAddressTaken()`: whether an alloca's address `value`,
    with `size` bytes from it inside the alloca, escapes or reaches an
    access that may leave the alloca."""
    for use in value.uses:
        user = use.user
        if isinstance(user, Store):
            if use.index == Store.OP_value:
                return True
            if _store_size(user) > size:
                return True
        elif isinstance(user, Load):
            if (user.type.size_bytes() or 0) > size:
                return True
        elif isinstance(user, AtomicCmpXchg | AtomicRMW):
            if use.index != 0:
                return True
        elif isinstance(user, CallBase):
            if not _ignored_call(user):
                return True
        elif isinstance(user, GetElementPtr):
            offset = _constant_offset(user)
            if offset is None or not 0 <= offset <= size:
                return True
            if _address_taken(user, size - offset, visited):
                return True
        elif isinstance(user, BitCast | AddrSpaceCast | Select):
            if _address_taken(user, size, visited):
                return True
        elif isinstance(user, Phi):
            if user not in visited:
                visited.add(user)
                if _address_taken(user, size, visited):
                    return True
        elif isinstance(user, DbgRecord):
            continue
        else:
            # Any other instruction that takes an address, `ptradd`,
            # `ptrtoint` and comparisons included, as LLVM's conservative
            # default.
            return True
    return False


def _store_size(store: Store) -> int:
    return store.operands[Store.OP_value].type.size_bytes() or 0


def _ignored_call(call: CallBase) -> bool:
    """Lifetime markers, which LLVM's analysis passes over."""
    target = call.operands[CallBase.OP_target]
    return isinstance(target, Function) and target.name.startswith(
        ("llvm.lifetime.", "llvm.dbg.")
    )


def _constant_offset(gep: GetElementPtr) -> int | None:
    function = gep.parent.parent
    module = function._parent
    if module is None:
        return None
    try:
        offset = decompose_gep(gep, module.data_layout)
    except LayoutError:
        return None
    return None if offset.terms else offset.constant


def protect_stack(
    function: Function, guard: StackGuard, *, darwin: bool = False
) -> bool:
    """Insert the stack protector where `requires_stack_protector()` says
    so; whether it did."""
    module = function._parent
    if module is None or not function.basic_blocks:
        return False
    layout = module.data_layout
    if not requires_stack_protector(function, layout, darwin=darwin):
        return False
    namer = Namer(function)
    pointer = PointerType(0)
    entry = function.basic_blocks[0]
    first = entry.instructions[0]
    slot = Alloca(None, module.constants.integer(IntegerType(32), 1), pointer, 8)
    slot.name = namer("StackGuardSlot")
    insert_before(first, slot)
    value = _load_guard(function, guard, namer("StackGuard"))
    insert_before(first, value)
    store = Call(
        None,
        FunctionType(typ_void, (pointer, pointer), False),
        _declaration(
            function,
            "llvm.stackprotector",
            FunctionType(typ_void, (pointer, pointer), False),
            intrinsic_attributes("llvm.stackprotector") or (),
        ),
        (value, slot),
        tail=False,
    )
    insert_before(first, store)
    failure: BasicBlock | None = None
    for block in list(function.basic_blocks):
        check = _check_location(block)
        if check is None:
            continue
        if failure is None:
            failure = _failure_block(function, namer)
        _insert_check(function, block, check, slot, guard, failure, namer)
    if failure is not None:
        # Behind every other block, as LLVM puts it.
        function.basic_blocks.remove(failure)
        function.basic_blocks.append(failure)
    return True


def _check_location(block: BasicBlock) -> Instruction | None:
    """What the check goes in front of: the return, or a `musttail` or
    `tail` call that returns right after it, or a `noreturn` call that may
    throw, whose unwinding skips the returns' checks."""
    terminator = block.instructions[-1]
    if isinstance(terminator, Return):
        instructions = [i for i in block.instructions if not isinstance(i, DbgRecord)]
        if len(instructions) >= 2:
            call = instructions[-2]
            if (
                isinstance(call, Call)
                and call.tail_kind in (TailCallKind.TAIL, TailCallKind.MUSTTAIL)
                and _returns_result(terminator, call)
            ):
                return call
        return terminator
    for instruction in block.instructions:
        if isinstance(instruction, CallBase) and _may_throw_without_return(instruction):
            return instruction
    return None


def _returns_result(ret: Return, call: Call) -> bool:
    return not ret.operands or ret.operands[0] is call


def _may_throw_without_return(call: CallBase) -> bool:
    names = {a.name for a in _call_attributes(call)}
    return "noreturn" in names and "nounwind" not in names


def _call_attributes(call: CallBase) -> list[Attribute]:
    attributes = [*call.attributes]
    for group in call.attribute_groups:
        attributes += group.attributes
    target = call.operands[CallBase.OP_target]
    if isinstance(target, Function):
        attributes += target.attributes
        for group in target.attribute_groups:
            attributes += group.attributes
    return attributes


def _load_guard(function: Function, guard: StackGuard, name: str) -> Load:
    module = function._parent
    assert module is not None
    pointer = PointerType(0)
    address: Value
    if guard.address_space is not None:
        address = module.constants.expression(
            PointerType(guard.address_space),
            ConstantExprOpcode.INTTOPTR,
            (module.constants.integer(IntegerType(64), guard.offset),),
        )
    else:
        existing = module.symbols.get(guard.symbol)
        if existing is None:
            existing = GlobalVariable(
                pointer, guard.symbol, Linkage.EXTERNAL, None, False, None
            )
            module.add_global(existing)
        address = existing
    load = Load(None, pointer, address, 8)
    load.volatile = True
    load.name = name
    return load


def _declaration(
    function: Function,
    name: str,
    function_type: FunctionType,
    attributes: tuple[Attribute, ...],
) -> Function:
    module = function._parent
    assert module is not None
    existing = module.symbols.get(name)
    if isinstance(existing, Function):
        if existing.value_type != function_type:
            raise ValueError(f"@{name} is declared with another type")
        return existing
    if existing is not None:
        raise ValueError(f"@{name} is declared as a variable")
    declaration = Function(
        type=PointerType(0),
        name=name,
        linkage=Linkage.EXTERNAL,
        value_type=function_type,
        attributes=attributes,
    )
    module.add_global(declaration)
    return declaration


def _failure_block(function: Function, namer: Namer) -> BasicBlock:
    """`call void @__stack_chk_fail()` and `unreachable`."""
    block = _new_block(function, namer("CallStackCheckFailBlk"))
    noreturn = (Attribute("noreturn"), Attribute("nounwind"))
    call = Call(
        None,
        FunctionType(typ_void, (), False),
        _declaration(
            function, STACK_CHECK_FAIL, FunctionType(typ_void, (), False), noreturn
        ),
        (),
        tail=False,
    )
    call.attributes = noreturn
    _append(block, call)
    _append(block, Unreachable(None))
    return block


def _insert_check(
    function: Function,
    block: BasicBlock,
    location: Instruction,
    slot: Alloca,
    guard: StackGuard,
    failure: BasicBlock,
    namer: Namer,
) -> None:
    """Split `block` at `location` and compare in front of it."""
    rest = _new_block(function, namer("SP_return"))
    function.basic_blocks.remove(rest)
    function.basic_blocks.insert(function.basic_blocks.index(block) + 1, rest)
    index = block.instructions.index(location)
    moved = block.instructions[index:]
    del block.instructions[index:]
    for instruction in moved:
        instruction._parent = rest
        rest.instructions.append(instruction)
    # The successors' phis now come from `rest`.
    for successor in dict.fromkeys(_successors(rest.instructions[-1])):
        for phi in successor.instructions:
            if not isinstance(phi, Phi):
                break
            for operand_index in range(1, len(phi.operands), 2):
                if phi.operands[operand_index] is block:
                    set_operand(phi, operand_index, rest)
    expected = _load_guard(function, guard, namer("Guard"))
    _append(block, expected)
    stored = Load(None, PointerType(0), slot, 8)
    stored.volatile = True
    stored.name = namer("StackGuardSlotValue")
    _append(block, stored)
    same = ICmp(None, Predicate.EQ, expected, stored)
    same.name = namer("SSPCheck")
    _append(block, same)
    branch = Br(None, (same, rest, failure))
    module = function._parent
    assert module is not None
    weights = [
        ValueAsMetadata(module.constants.integer(IntegerType(32), weight))
        for weight in (_LIKELY_WEIGHT, _UNLIKELY_WEIGHT)
    ]
    branch.metadata.append(
        (MD_PROF, MDTuple(operands=[MDString(b"branch_weights"), *weights]))
    )
    _append(block, branch)


def _successors(terminator: Instruction) -> list[BasicBlock]:
    return [
        operand for operand in terminator.operands if isinstance(operand, BasicBlock)
    ]


def _new_block(function: Function, name: str) -> BasicBlock:
    block = BasicBlock()
    block.name = name
    block._parent = function
    function.basic_blocks.append(block)
    return block


def _append(block: BasicBlock, instruction: Instruction) -> None:
    instruction._parent = block
    block.instructions.append(instruction)
