"""What a call passes and promises, read from its generic MIR and callee.

The readers every target's ABI planning needs alike: the types a call
passes its arguments as (`call_argument_types()`), and the attributes of an
argument or of the result, the call's own together with those of a callee
it names (`call_argument_attributes()`, `call_return_attributes()`).
"""

from __future__ import annotations

from ir.ir import Operation
from isel import matchers as g
from llvm_ir.attributes import Attribute
from llvm_ir.function import Function
from llvm_ir.types import IntegerType
from llvm_ir.types import Type as LLVMType


def call_argument_types(call: Operation) -> list[LLVMType]:
    """The types a call passes its arguments as. An operand has its type but
    for an extended narrow integer, which is 32 bits wide by then: that one
    has its parameter's type, as preserve_none chooses registers by width."""
    types = [g.value_type(argument) for argument in g.call_arguments(call)]
    parameters = g.call_properties(call).function_type.parameter_types
    # A variadic call has more arguments than parameters.
    for index, parameter in enumerate(parameters):
        if (
            isinstance(parameter, IntegerType)
            and parameter.bits < 32
            and isinstance(types[index], IntegerType)
        ):
            types[index] = parameter
    return types


def call_argument_attributes(call: Operation, index: int) -> tuple[Attribute, ...]:
    """The attributes of argument `index`: the call's, then the callee's."""
    all_attributes = g.call_properties(call).argument_attributes
    attributes = all_attributes[index] if index < len(all_attributes) else ()
    target = g.payload(call.operands[0].value)
    if isinstance(target, Function) and index < len(target.arguments):
        attributes += target.arguments[index].attributes
    return attributes


def call_return_attributes(call: Operation) -> tuple[Attribute, ...]:
    """The attributes of the result: the call's, then the callee's."""
    target = g.payload(call.operands[0].value)
    return g.call_properties(call).return_attributes + (
        target.return_attributes if isinstance(target, Function) else ()
    )
