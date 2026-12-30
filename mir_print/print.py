"""Print MIR with generic formatting and machine operand constraints.

Printing is two layers, as verification is: `ir/print.py` does the walk and
calls out through `value_names`, `print_type` and `print_operand_type`; this
module supplies register constraints and the function's own value names. The
format lives entirely in the generic half.

A target's registers, classes and dialect import are spelled the way its
`TargetDialect` says, which the context carries; a context without one, as
for debug printing, writes registers by their bare names, which do not read
back.

setup_dunder_str() enables occasional debug printing with a fresh context per
conversion; pass a target's print_context factory to include its attributes.
Performance-sensitive callers should reuse a context with the print_* functions.
Value names live on the function, so separate contexts agree on their names.
"""

from __future__ import annotations

from collections.abc import Callable
from dataclasses import dataclass, field
from enum import IntEnum
from io import StringIO
from typing import TextIO

from ir.ir import TERMINATOR, Block, Operation, Type, Value, value_block
from ir.print import (
    PrintContext,
    format_name,
    format_string,
    print_block,
    print_operation,
)
from llvm_ir.globals import GlobalVariable
from llvm_ir.metadata import MDNode
from llvm_print.print import print_attributes as llvm_print_attributes
from llvm_print.print import print_context as llvm_print_context
from llvm_print.print import print_global_variable, print_type_and_value
from mir.exceptions import ClauseKind, LandingPadActions
from mir.jump_table import jump_tables
from mir.mifunction import (
    FUNCTION_PROPERTY_KEYWORDS,
    MIBlockProperties,
    MIFunction,
    block_address,
    block_alignment,
    block_line_run,
    get_stack_object_name,
    get_value_name,
    has_no_edge_hoist,
    irr_loop_weight,
    is_abnormal_entry,
    is_landing_pad,
    landing_pad_actions,
    prepare_value_names,
    printed_operations,
)
from mir.mimodule import MIModule
from mir.mioperation import (
    FixedRegisterOperand,
    FixedRegisterResult,
    RegisterClassOperand,
    RegisterClassResult,
    operand_constraints,
)
from mir.mistack import StackObject
from mir.mistate import StateType
from mir.mitarget import MITarget
from mir.module_data import data_block
from mir.pseudo_probe import block_probes, probe_text
from mir.registers import Register, RegisterClass
from mir.stack_model import StackContentsType, StackModel
from mir.target_dialect import TargetDialect
from mir_parse.scan import quote_name, quote_string


@dataclass(slots=True)
class MIPrintContext(PrintContext):
    """A print context that knows the target's dialect."""

    dialect: TargetDialect | None = None


def target_dialect(out: PrintContext) -> TargetDialect | None:
    """The dialect registers and classes print in."""
    return out.dialect if isinstance(out, MIPrintContext) else None


def format_register(out: PrintContext, register: Register) -> str:
    """Canonical spelling for a physical register operand. Without a target,
    as in debug printing (setup_dunder_str()), by its bare name."""
    dialect = target_dialect(out)
    if dialect is None:
        return f"${register.name.lower()}"
    return dialect.register(register)


def format_register_type(out: PrintContext, register: Register) -> str:
    """Canonical spelling for a physical register used as a type constraint."""
    dialect = target_dialect(out)
    if dialect is None:
        return register.name.lower()
    return dialect.register_type(register)


def function_dialects(function: MIFunction, target: str | None) -> set[str]:
    """The dialects `function` needs: generic, the target's named `target`,
    or both. A register needs the target's."""
    # A register marks the target's dialect as used.
    target_name = "" if target is None else target
    known = {"generic", target_name}
    used = {
        operation.name.namespace
        for block in function.blocks
        for operation in block.operations
        if operation.name.namespace in known
    }
    for block in function.blocks:
        values = [*block.arguments]
        for operation in block.operations:
            values.extend(operation.results)
            if any(
                isinstance(constraint, FixedRegisterOperand)
                for constraint in operand_constraints(operation)
            ):
                used.add(target_name)
        for value in values:
            value_type = value.type
            if isinstance(value_type, FixedRegisterResult) or (
                isinstance(value_type, RegisterClassResult)
                and value_type._register is not None
            ):
                used.add(target_name)
            constraint = getattr(value_type, "register_constraint", None)
            if constraint is not None:
                used.add(target_name)
    used.discard("")
    return used


def dialect_imports(out: PrintContext, function: MIFunction | None) -> dict[str, str]:
    """The dialects `function` needs, in the order they are imported, with
    the alias each is written with; all the context knows with None."""
    target = out.dialect if isinstance(out, MIPrintContext) else None
    imports = {"generic": "g"}
    if target is not None:
        imports[target.name] = target.alias
    if function is None:
        return imports
    used = function_dialects(function, None if target is None else target.name)
    return {dialect: alias for dialect, alias in imports.items() if dialect in used}


@dataclass(slots=True)
class MIValueNames:
    """Names come from the function's own registry rather than print order."""

    function: MIFunction | None = field(default=None, repr=False)

    def get(self, value: Value | Block) -> str:
        block = value if isinstance(value, Block) else value_block(value)
        self.function = block.parent if isinstance(block.parent, MIFunction) else None
        name = get_value_name(value)
        if isinstance(value, Block) and name in ("frame", "jump_tables"):
            return quote_string(name)
        if isinstance(value, Value):
            numbered = (
                self.function is not None and value in self.function.numbered_values
            )
            return name if numbered else format_name(name)
        return quote_name(name)


def format_stack_object_name(function: MIFunction | None, slot: StackObject) -> str:
    """A name in the bare MIR slot grammar, where '-' requires quotes."""
    name = get_stack_object_name(function, slot)
    if name.isascii():
        return quote_name(name)
    return format_string(name.encode("utf-8", errors="surrogateescape"))


def _print_contents_type(out: PrintContext, type: StackContentsType) -> None:
    names = out.value_names
    assert isinstance(names, MIValueNames)
    name = format_stack_object_name(names.function, type.stack_object)
    out.write(f":contents({name})")


def print_subregister_index(
    out: PrintContext, subregister_index: IntEnum | None
) -> None:
    if subregister_index is None:
        return
    out.write(f"<{subregister_index.name}>")


def format_register_class(out: PrintContext, register_class: RegisterClass) -> str:
    """Canonical spelling for a register class in the target's dialect."""
    dialect = target_dialect(out)
    if dialect is None:
        return register_class.name.lower()
    return dialect.register_class(register_class)


def print_operand_constraint(out: PrintContext, type: Type | None) -> None:
    if isinstance(type, FixedRegisterOperand):
        out.write(f":{format_register_type(out, type.expected_register)}")
        print_subregister_index(out, type.subregister_index)
    elif isinstance(type, RegisterClassOperand):
        out.write(f":{format_register_class(out, type.register_class)}")
        print_subregister_index(out, type.subregister_index)
        if type.outer_class is not None:
            out.write(f"<in {format_register_class(out, type.outer_class)}>")
    elif isinstance(type, StateType):
        out.write(":state")
    elif isinstance(type, StackContentsType):
        _print_contents_type(out, type)


def print_operand_type(out: PrintContext, operation: Operation, index: int) -> None:
    """The `print_operand_type` hook: MIR keeps a constraint per operand."""
    constraints = operand_constraints(operation)
    if index < len(constraints):
        print_operand_constraint(out, constraints[index])


def print_type(out: PrintContext, type: Type) -> None:
    """The `print_type` hook, used for results and block arguments.

    Before register allocation a RegisterClassResult prints its class; after,
    the register it was given.
    """
    if isinstance(type, FixedRegisterResult):
        out.write(f":{format_register_type(out, type.register)}")
        print_subregister_index(out, type.subregister_index)
        if type.early_clobber:
            out.write("<early_clobber>")
    elif isinstance(type, RegisterClassResult):
        register = type._register
        out.write(f":{format_register_class(out, type.register_class)}")
        print_subregister_index(out, type.subregister_index)
        if type.early_clobber:
            out.write("<early_clobber>")
        if register is not None:
            out.write(f"[{format_register_type(out, register)}]")
    elif isinstance(type, StateType):
        out.write(":state")
    elif isinstance(type, StackContentsType):
        _print_contents_type(out, type)


def format_probabilities(probabilities: tuple[int, ...]) -> str:
    numerators = ", ".join(f"0x{numerator:08x}" for numerator in probabilities)
    return f"probabilities=({numerators})"


def format_successor_probabilities(operation: Operation) -> str | None:
    """Print block edge metadata in its existing terminator-bracket spelling."""
    properties = operation.block.properties
    if not operation.has_trait(TERMINATOR) or not isinstance(
        properties, MIBlockProperties
    ):
        return None
    probabilities = properties.successor_probabilities
    if probabilities is None:
        return None
    text = format_probabilities(probabilities)
    return f"{text}, profiled=true" if properties.profiled_probabilities else text


def _type_info(name: str | None) -> str:
    return "null" if name is None else f"@{format_name(name)}"


def format_landing_pad_actions(actions: LandingPadActions) -> str:
    """`cleanup, catch @_ZTIi, catch null, filter [@_ZTIc]`."""
    parts = ["cleanup"] if actions.cleanup else []
    for clause in actions.clauses:
        if clause.kind is ClauseKind.CATCH:
            (type_info,) = clause.type_infos
            parts.append(f"catch {_type_info(type_info)}")
        else:
            infos = ", ".join(_type_info(info) for info in clause.type_infos)
            parts.append(f"filter [{infos}]")
    return ", ".join(parts)


def print_block_attributes(out: PrintContext, block: Block) -> None:
    """`align=16` after the block arguments, when layout aligned the block,
    `line_run=N` where it starts a loop emission keeps within its lines, and
    `landing_pad` for an unwind target, `abnormal_entry` for one entered
    with every register clobbered, `no_edge_hoist` for deliberately
    conditional computation that edge-move hoisting must preserve,
    `block_address="label"` where an indirect branch lands for that label,
    `irr_loop_weight=N` for a profile's irreducible loop header weight,
    and `pseudo_probes=("...")` for what a sampled profile counts by."""
    alignment = block_alignment(block)
    if alignment != 1:
        out.write(f" align={alignment}")
    line_run = block_line_run(block)
    if line_run:
        out.write(f" line_run={line_run}")
    if is_landing_pad(block):
        out.write(" landing_pad")
        actions = landing_pad_actions(block)
        if actions is not None:
            out.write(f"({format_landing_pad_actions(actions)})")
    if has_no_edge_hoist(block):
        out.write(" no_edge_hoist")
    if is_abnormal_entry(block):
        out.write(" abnormal_entry")
    label = block_address(block)
    if label is not None:
        out.write(f" block_address={quote_string(label)}")
    weight = irr_loop_weight(block)
    if weight is not None:
        out.write(f" irr_loop_weight={weight}")
    probes = block_probes(block)
    if probes:
        texts = ", ".join(quote_string(probe_text(probe)) for probe in probes)
        out.write(f" pseudo_probes=({texts})")


def print_context(out: TextIO, dialect: TargetDialect | None = None) -> PrintContext:
    return MIPrintContext(
        out=out,
        value_names=MIValueNames(),
        print_block_attributes=print_block_attributes,
        print_type=print_type,
        print_operand_type=print_operand_type,
        dialect=dialect,
    )


def print_frame(out: PrintContext, function: MIFunction) -> None:
    """The slots the function spills into, and the frame the prologue reserves.

    This comes after the blocks because that is the earliest it can: a slot is
    named the first time an address referring to it prints, so the set is only
    complete once every operation has been through. Printing it first would
    mean walking every address property up front, which is x86 knowledge this
    layer does not have.
    """
    stack_objects = function.stack_objects
    frame_size = function.frame_size
    if not stack_objects and frame_size == 0:
        return

    out.write("  frame {\n")
    for stack_object in stack_objects:
        name = format_stack_object_name(function, stack_object)
        out.write(
            f"    {name}: size={stack_object.size_bytes}, "
            f"align={stack_object.alignment}"
        )
        if stack_object.does_not_escape:
            out.write(", does_not_escape=true")
        if stack_object.lifetime_scoped:
            out.write(", lifetime_scoped=true")
        if stack_object.model is not StackModel.OPAQUE:
            out.write(f", model={stack_object.model.value}")
        if stack_object.incoming_offset is not None:
            out.write(f", incoming={stack_object.incoming_offset}")
        if stack_object.outgoing_offset is not None:
            out.write(f", outgoing={stack_object.outgoing_offset}")
        if stack_object.offset is not None:
            out.write(f", offset={stack_object.offset}")
        if stack_object.pushed is not None:
            out.write(f", pushed={format_register(out, stack_object.pushed)}")
        if stack_object.pushed_store:
            out.write(", pushed_store=true")
        if stack_object.protected_array:
            out.write(f", protected_array={stack_object.protected_array}")
        if stack_object.protector:
            out.write(", protector=true")
        out.write("\n")
    if frame_size != 0:
        out.write(f"    size={frame_size}\n")
    out.write("  }\n")


def print_target(out: PrintContext, target: MITarget) -> None:
    out.write(f"target triple = {quote_string(target.triple)}\n")
    out.write(f"target datalayout = {quote_string(target.data_layout)}\n")


def print_addrsig(out: PrintContext, names: tuple[str, ...] | None) -> None:
    if names is not None:
        symbols = ", ".join(
            format_string(name.encode("utf-8", "surrogateescape")) for name in names
        )
        out.write(f"addrsig [{symbols}]\n")


def print_file(
    out: PrintContext, module: MIModule, *, only: MIFunction | None = None
) -> None:
    """A complete MIR file; print_function() alone is a diagnostic fragment."""
    print_target(out, module.target)
    print_addrsig(out, module.addrsig)
    functions = module.functions if only is None else [only]
    out.write(data_block(module, functions))
    used: set[str] = set()
    for function in functions:
        used.update(dialect_imports(out, function))
    for dialect, alias in dialect_imports(out, None).items():
        if dialect in used:
            out.write(f"{alias} = import {dialect}\n")
    for function in functions:
        print_function(out, function)


def print_function(out: PrintContext, function: MIFunction) -> None:
    operations = printed_operations(function)
    prepare_value_names(function, operations)
    out.write(f"func @{format_name(function.name)}")
    for property, keyword in FUNCTION_PROPERTY_KEYWORDS:
        if function.has_property(property):
            out.write(f" {keyword}")
    out.write(" {\n")
    if function.section_prefix is not None:
        prefix = function.section_prefix.encode("utf-8", "surrogateescape")
        out.write(f"  section_prefix {format_string(prefix)}\n")
    if (counts := function.profile_counts) is not None:
        out.write(f"  profile entry={counts.entry} cold={counts.cold}\n")
    if function.attributes:
        text = StringIO()
        llvm_print_attributes(llvm_print_context(text), function.attributes)
        out.write(f"  attributes {text.getvalue()}\n")
    if function.personality is not None:
        text = StringIO()
        print_type_and_value(llvm_print_context(text), function.personality)
        out.write(f"  personality {text.getvalue()}\n")
    if function.exceptions is not None:
        infos = ", ".join(map(_type_info, function.exceptions.type_infos))
        out.write(f"  type_infos [{infos}]\n")
    if function.debug is not None and function.debug.subprogram.number is not None:
        out.write(f"  debug !{function.debug.subprogram.number}")
        for name in ("variables", "inlined", "called"):
            nodes: tuple[MDNode, ...] = getattr(function.debug, name)
            numbers = ", ".join(f"!{n.number}" for n in nodes if n.number is not None)
            if numbers:
                out.write(f" {name} [{numbers}]")
        out.write("\n")
    if function.block_addresses:
        labels = ", ".join(map(quote_string, function.block_addresses))
        out.write(f"  block_addresses [{labels}]\n")
    if function.constant_pool:
        out.write("  constant_pool {\n")
        for entry in function.constant_pool:
            assert isinstance(entry, GlobalVariable)
            text = StringIO()
            context = llvm_print_context(text)
            context.block_positions = True
            print_global_variable(context, entry, attachments=False)
            out.write(f"    {text.getvalue()}")
        out.write("  }\n")
    for block in function:
        print_block(out, block, operations[block])
    print_frame(out, function)
    tables = list(jump_tables(function))
    if tables:
        out.write("  jump_tables {\n")
        for index, (dispatch, table) in enumerate(tables):
            out.write(f"    {index}: ^{out.value_names.get(dispatch)}")
            for slot in table.entries:
                out.write(f", {slot}")
            out.write("\n")
        out.write("  }\n")
    out.write("}\n")


def setup_dunder_str(
    context_factory: Callable[[TextIO], PrintContext] = print_context,
) -> None:
    """Enable MIR syntax for str() while keeping repr() short.

    The context factory selects the target's printing hooks and is called for
    every conversion. For x86, pass x86.print.print_context. Values retain
    their existing name-only strings; blocks and operations print their bodies.
    Calling this again replaces the previously installed printing hooks.
    """

    def function_str(self: MIFunction) -> str:
        out = StringIO()
        print_function(context_factory(out), self)
        return out.getvalue()

    def block_str(self: Block) -> str:
        out = StringIO()
        print_block(context_factory(out), self)
        return out.getvalue()

    def operation_str(self: Operation) -> str:
        out = StringIO()
        print_operation(context_factory(out), self)
        return out.getvalue().strip()

    # ty treats these inherited methods as bound when assigning to the class.
    MIFunction.__str__ = function_str  # ty: ignore[invalid-assignment]
    Block.__str__ = block_str  # ty: ignore[invalid-assignment]
    Operation.__str__ = operation_str  # ty: ignore[invalid-assignment]
