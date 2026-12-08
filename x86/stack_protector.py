"""Where the stack protector's guard is on x86-64, and the stage that
inserts the protector (llvm_transform/stack_protector.py).

As LLVM's `X86TargetLowering::getIRStackGuard()`: glibc and Android keep
the guard in the thread control block at `%fs:0x28`, Fuchsia at
`%fs:0x10`; elsewhere, musl included, it is the global
`__stack_chk_guard`. The module flags of `-mstack-protector-guard=...`
that move it are refused.
"""

from __future__ import annotations

from llvm_ir.function import Function
from llvm_ir.metadata import MDString, MDTuple
from llvm_ir.module import Module
from llvm_transform.stack_protector import StackGuard, protect_stack

_FS = 257


def x86_stack_guard(module: Module) -> StackGuard:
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
                raise ValueError(
                    f'Unsupported module flag "{key.value.decode(errors="replace")}"'
                )
    components = module.target_triple.lower().split(b"-")
    if any(component.startswith(b"fuchsia") for component in components):
        return StackGuard(address_space=_FS, offset=0x10)
    environment = components[3:]
    if not module.target_triple or (
        any(component.startswith(b"linux") for component in components[1:])
        and not any(component.startswith(b"musl") for component in environment)
    ):
        # glibc, and Android, whose environment component is `android`.
        return StackGuard(address_space=_FS, offset=0x28)
    return StackGuard()


def x86_protect_stack(function: Function) -> bool:
    module = function._parent
    if module is None:
        return False
    return protect_stack(function, x86_stack_guard(module))
