"""Lower `__builtin_setjmp` and `__builtin_longjmp` on LLVM IR, inside
`llvm2mir()`, before the transfer.

`lower_builtin_sjlj(function)` makes each `llvm.eh.sjlj.setjmp` a store of
the address of a new *receiver* block into the buffer, where a
`__builtin_longjmp` lands, and its result a phi of 0 from the setjmp and 1
from the receiver; each `llvm.eh.sjlj.longjmp` becomes the inline assembly
that restores the frame and stack pointers and jumps, as LLVM's x86 backend
expands it. The receivers are returned: the transfer gives them their
abnormal edges with those of the returns-twice calls (isel/returns_twice.py,
doc/returns_twice.md). For example

    %r = call i32 @llvm.eh.sjlj.setjmp(ptr %buf)
    %c = icmp eq i32 %r, 0

becomes

    %slot = getelementptr inbounds i8, ptr %buf, i64 8
    store ptr blockaddress(@f, %bb.receiver), ptr %slot
    br label %bb.arrival
  bb.arrival:
    %r = phi i32 [ 0, %bb ], [ 1, %bb.receiver ]
    %c = icmp eq i32 %r, 0
    ...
  bb.receiver:
    br label %bb.arrival

The receiver needs a block LLVM can name in a `blockaddress`, which MIR
cannot make, so this stays on LLVM IR.
"""

from __future__ import annotations

from llvm_ir.attributes import Attribute
from llvm_ir.basic_block import BasicBlock
from llvm_ir.constants import BlockAddress
from llvm_ir.function import Function
from llvm_ir.instructions import (
    Br,
    Call,
    CallBase,
    InlineAsm,
    Invoke,
    Phi,
    PtrAdd,
    Store,
)
from llvm_ir.names import Namer
from llvm_ir.transform import (
    erase_instruction,
    insert_before,
    replace_all_uses_with,
    set_operand,
)
from llvm_ir.types import FunctionType, IntegerType, PointerType, typ_void

SJLJ_SETJMP = "llvm.eh.sjlj.setjmp"
SJLJ_LONGJMP = "llvm.eh.sjlj.longjmp"

# Loads the receiver and stack pointer before the frame pointer, which may
# be the buffer's register. isel/returns_twice.py knows the jump by it.
LONGJMP_ASM = (
    b"movq 8($0), %rcx\n\tmovq 16($0), %rdx\n\tmovq ($0), %rbp\n\t"
    b"movq %rdx, %rsp\n\tjmpq *%rcx"
)


def _intrinsic(call: CallBase) -> str | None:
    target = call.operands[CallBase.OP_target]
    if isinstance(target, Function) and target.isIntrinsic():
        return target.name
    return None


def lower_builtin_sjlj(function: Function) -> list[BasicBlock]:
    """Lower as the module docstring says; the receivers, in function
    order."""
    setjmps = [
        instruction
        for block in function.basic_blocks
        for instruction in block.instructions
        if isinstance(instruction, CallBase) and _intrinsic(instruction) == SJLJ_SETJMP
    ]
    receivers = []
    if setjmps:
        namer = Namer(function)
        for call in setjmps:
            if isinstance(call, Invoke):
                raise ValueError("An invoke of llvm.eh.sjlj.setjmp")
            receivers.append(_lower_builtin_setjmp(function, call, namer))
    lower_builtin_longjmp(function)
    return receivers


def lower_builtin_longjmp(function: Function) -> None:
    """Replace each `llvm.eh.sjlj.longjmp(buf)` by its jump, as LLVM's x86
    backend makes it: the frame pointer from `buf[0]`, the stack pointer
    from `buf[2]`, then a jump to the receiver at `buf[1]`."""
    for block in function.basic_blocks:
        for call in list(block.instructions):
            if not isinstance(call, CallBase) or _intrinsic(call) != SJLJ_LONGJMP:
                continue
            module = function._parent
            assert module is not None
            jump = InlineAsm(
                type=PointerType(0),
                asm_string=LONGJMP_ASM,
                constraints=b"r,~{rcx},~{rdx},~{memory}",
                side_effects=True,
            )
            replacement = Call(
                None,
                FunctionType(typ_void, (PointerType(0),), False),
                jump,
                call.arguments[:1],
                False,
            )
            replacement.attributes = (Attribute("noreturn"), Attribute("nounwind"))
            insert_before(call, replacement)
            erase_instruction(call)


def _lower_builtin_setjmp(
    function: Function, call: CallBase, namer: Namer
) -> BasicBlock:
    """`%r = llvm.eh.sjlj.setjmp(buf)`, whose caller has stored the frame
    and stack pointers to `buf[0]` and `buf[2]`, becomes a store of the
    receiver's address to `buf[1]`, and a phi of 0 from here and 1 from the
    receiver, where a `__builtin_longjmp` lands. The receiver."""
    module = function._parent
    assert module is not None
    block = call.parent
    arrival = _split_after(function, call, namer, "arrival")
    receiver = BasicBlock()
    receiver.name = namer(f"{block.name or 'bb'}.receiver")
    receiver._parent = function
    function.basic_blocks.insert(function.basic_blocks.index(arrival) + 1, receiver)
    branch = Br(None, (arrival,))
    branch._parent = receiver
    receiver.instructions.append(branch)
    i64 = IntegerType(64)
    slot = PtrAdd(None, call.arguments[0], module.constants.integer(i64, 8))
    insert_before(call, slot)
    address = BlockAddress(PointerType(0), (function, receiver))
    insert_before(call, Store(None, address, slot, 8))
    typ = call.type
    phi = Phi(
        None,
        typ,
        (
            module.constants.integer(typ, 0),
            block,
            module.constants.integer(typ, 1),
            receiver,
        ),
    )
    phi.name = call.name
    phi._parent = arrival
    arrival.instructions.insert(0, phi)
    replace_all_uses_with(call, phi)
    erase_instruction(call)
    return receiver


def _split_after(
    function: Function, call: CallBase, namer: Namer, suffix: str
) -> BasicBlock:
    """Move what follows `call` in its block into a new block behind it, and
    end the call's block with a branch there; the new block."""
    block = call.parent
    rest = BasicBlock()
    rest.name = namer(f"{block.name or 'bb'}.{suffix}")
    rest._parent = function
    function.basic_blocks.insert(function.basic_blocks.index(block) + 1, rest)
    index = block.instructions.index(call) + 1
    moved = block.instructions[index:]
    del block.instructions[index:]
    for instruction in moved:
        instruction._parent = rest
        rest.instructions.append(instruction)
    # The successors' phis now come from `rest`.
    for successor in dict.fromkeys(_successors(rest)):
        for phi in successor.instructions:
            if not isinstance(phi, Phi):
                break
            for operand_index in range(1, len(phi.operands), 2):
                if phi.operands[operand_index] is block:
                    set_operand(phi, operand_index, rest)
    branch = Br(None, (rest,))
    branch._parent = block
    block.instructions.append(branch)
    return rest


def _successors(block: BasicBlock) -> list[BasicBlock]:
    if not block.instructions:
        return []
    terminator = block.instructions[-1]
    return [
        operand for operand in terminator.operands if isinstance(operand, BasicBlock)
    ]
