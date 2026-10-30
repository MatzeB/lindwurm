"""What parsing x86 MIR adds that the text does not spell out
(doc/mir_self_contained.md).

A function whose declaration the module's data lacks gets one recovered from
its block arguments, and every function gets its policy, which follows from
its attributes and personality, the triple and the module flags, with the
frame pointer of a selected function decided from its code.
"""

from __future__ import annotations

from isel.generic_ops import LegalizedScalarType, LLVMValueType
from llvm_ir.attributes import Attribute
from llvm_ir.function import Argument, Function
from llvm_ir.globals import GlobalValue
from llvm_ir.linkage import Linkage
from llvm_ir.module import Module
from llvm_ir.types import FunctionType, PointerType, Type, typ_void
from mir.mifunction import MIFunction
from mir.mioperation import MIOperationName
from mir.mistate import StateType
from x86.isel.legalize import pool_name_prefix
from x86.policy import decide_frame_pointer, mir_policy


def _synthetic_source(function: MIFunction, data: Module | None) -> Function:
    """Recover the scalar signature represented by pre-isel block arguments,
    for a function whose declaration the module's data does not hold. It is
    alone in a module of its own, with the symbols of the data that its pool
    names have to step around."""
    assert function.target is not None
    module = Module("mir", target_triple=function.target.triple.encode())
    assert function.module is not None
    module.data_layout = function.module.data_layout
    prefix = pool_name_prefix(function.name)
    for name in data.symbols if data is not None else ():
        if name.startswith(prefix):
            module.symbols[name] = GlobalValue(
                type=PointerType(0), name=name, linkage=Linkage.EXTERNAL
            )
    source_types = []
    source_arguments = []
    for value in function.entry().arguments:
        if isinstance(value.type, StateType):
            continue
        typ = value.type
        if isinstance(typ, LLVMValueType):
            source_type = typ.llvm_type
            extension = typ.abi_extension
        elif isinstance(typ, LegalizedScalarType):
            source_type = typ.source_type
            extension = typ.abi_extension
        else:
            break
        source_types.append(source_type)
        attributes = (Attribute(f"{extension.kind.value}ext"),) if extension else ()
        source_arguments.append(
            Argument(
                type=source_type,
                number=len(source_arguments),
                attributes=attributes,
            )
        )
    # An exit taking nothing but state returns from a void function.
    return_type: Type = typ_void
    for value in function.exit().arguments:
        if isinstance(value.type, StateType):
            continue
        typ = value.type
        if isinstance(typ, LLVMValueType):
            return_type = typ.llvm_type
        elif isinstance(typ, LegalizedScalarType):
            return_type = typ.source_type
        break
    source = Function(
        type=PointerType(0),
        name=function.name,
        linkage=Linkage.EXTERNAL,
        value_type=FunctionType(return_type, tuple(source_types), False),
        arguments=source_arguments,
    )
    module.add_global(source)
    return source


def _has_generic_mir(function: MIFunction) -> bool:
    """Generic opcodes still need selection, even without LLVM-typed values."""
    for block in function:
        values = [*block.arguments]
        for operation in block:
            if not isinstance(operation.name, MIOperationName):
                return True
            values.extend(operation.results)
        if any(
            isinstance(value.type, (LLVMValueType, LegalizedScalarType))
            for value in values
        ):
            return True
    return False


def complete_parsed_function(function: MIFunction) -> None:
    """Add the declaration and the policy to a function the parser read."""
    if not function.blocks:
        return
    data = function.module.data if function.module is not None else None
    if function.declaration is None:
        function.declaration = _synthetic_source(function, data)
    policy = mir_policy(function)
    # Selection decided the frame pointer from the code it selected.
    selected = not _has_generic_mir(function)
    function.policy = decide_frame_pointer(function, policy) if selected else policy
