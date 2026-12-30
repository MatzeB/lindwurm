"""AArch64 integer functions in the shared LLVM and MIR compile flow."""

from __future__ import annotations

from collections.abc import Collection
from dataclasses import fields, is_dataclass
from functools import partial
from typing import TYPE_CHECKING

from asm_emit.addrsig import emit_addrsig
from asm_emit.data import emit_globals
from asm_emit.format import (
    ASSEMBLY_FORMATS,
    GENERIC_SYNTAX,
    ObjectFormat,
    TargetSyntax,
    global_symbol_names,
)
from asm_emit.lsda import exception_table_notes, write_module_exception_data
from isel import generic_ops as ops
from llvm_ir.globals import GlobalVariable
from llvm_ir.target import is_darwin
from mir.mifunction import MIFunction
from mir.mitarget import MITarget
from mir.verify import MIVerifyContext
from passes.driver import CGContext, TargetDriver, mark_output
from passes.refusal import RefusedInputError
from passes.stages import AnyStageContext
from regalloc.check import observe_value_flow
from scheduler.edge_moves import hoist_edge_moves

from .debug_info import debug_target
from .dialect import AARCH64_DIALECT
from .emit import aarch64_emit_function, eh_symbol
from .gen import registers as r
from .isel.leaf import CARRIERS, plan_aarch64_abi
from .operands import PageReference
from .parse import parse_mir
from .passes import AArch64Options, pipeline_stages
from .policy import (
    AArch64Policy,
    aarch64_policy,
    check_module_flags,
    policy_from_attributes,
    shared_library,
)
from .print import print_context
from .regalloc import VALUE_FLOW, aarch64_allocate_registers
from .target import resolve_target

if TYPE_CHECKING:
    from argparse import Namespace

    from asm_emit.elf_sections import SectionOptions
    from llvm_ir.globals import GlobalValue
    from llvm_ir.module import Module


ELF = ASSEMBLY_FORMATS[ObjectFormat.ELF].with_syntax(GENERIC_SYNTAX)
MACHO = ASSEMBLY_FORMATS[ObjectFormat.MACHO].with_syntax(
    TargetSyntax(
        GENERIC_SYNTAX.data_directives, private_global_prefix="l", macho_sections=True
    )
)


def _module_target(module: Module) -> MITarget:
    triple, layout = resolve_target(
        module.target_triple, module.data_layout.specification_bytes
    )
    return MITarget(triple.decode(), layout.specification_bytes.decode())


def _static(ctx: CGContext) -> bool:
    assert isinstance(ctx.options, AArch64Options)
    return ctx.options.static_relocation


def _mir_policy(ctx: CGContext, function: MIFunction) -> AArch64Policy:
    assert function.module is not None
    check_module_flags(function.module.data)
    # A capture lacks the LLVM uses needed by requires_stack_protector().
    if any(a.name == "sspreq" for a in function.attributes) or (
        any(a.name in ("ssp", "sspstrong") for a in function.attributes)
        and any(
            op.name is ops.I_Alloca
            for block in function.blocks
            for op in block.operations
        )
    ):
        raise RefusedInputError(
            f"@{function.name}: cannot prove stack protector unnecessary on MIR input"
        )
    return policy_from_attributes(
        function.attributes,
        name=function.name,
        shared_library=shared_library(function.module.data, _static(ctx)),
        static_guard=_static(ctx),
        triple=function.module.target.triple.encode(),
    )


def _verify_context(_function: MIFunction, _full: bool, final: bool) -> MIVerifyContext:
    return MIVerifyContext(
        dialect=AARCH64_DIALECT,
        unspillable=frozenset({r.R_NZCV}),
        scalar_policy=CARRIERS,
        final_register_classes=final,
    )


def _emit_function(ctx: CGContext, state: AnyStageContext) -> None:
    assert isinstance(state.policy, AArch64Policy)
    mark_output(ctx, state.mir().name)
    assert isinstance(ctx.options, AArch64Options)
    sections = ctx.elf_sections
    decl = state.mir().declaration
    if not state.policy.darwin and decl is not None and decl.section is not None:
        sections = sections or ctx.options.named_sections
    format = MACHO if state.policy.darwin else ELF
    # Pool entries are named and emitted with their function, those the
    # final code still reads.
    pool = _read_pool_entries(state.mir())
    ctx.symbol_names.update(global_symbol_names(pool, format))
    aarch64_emit_function(
        ctx.asm_out,
        state.mir(),
        format,
        state.function_number,
        unwind_table=state.policy.unwind_table,
        footer=state.footer,
        debug=ctx.debug,
        module=ctx.options.module_exceptions,
        symbols=ctx.symbol_names,
        sections=sections,
    )
    if pool:
        assert decl is not None
        emit_globals(
            ctx.asm_out,
            pool,
            ctx.symbol_names,
            format=format,
            data_layout=state.layout,
            footer=False,
            sections=ctx.elf_sections,
            pool_function=decl,
        )
    state.emitted = ctx.emitted = True


def _read_pool_entries(function: MIFunction) -> list[GlobalVariable]:
    """The constant-pool entries the final code still reads: passes after
    selection remove loads that became dead."""
    if not function.constant_pool:
        return []
    names: set[str] = set()
    for block in function:
        for op in block:
            props = op.properties
            if not is_dataclass(props):
                continue
            for field in fields(props):
                ref = getattr(props, field.name)
                if isinstance(ref, PageReference):
                    names.add(ref.symbol)
    return [
        entry
        for entry in function.constant_pool
        if isinstance(entry, GlobalVariable) and entry.name in names
    ]


def _emit_module(
    ctx: CGContext,
    module: Module,
    defined: Collection[str],
    globals_: list[GlobalValue] | None = None,
) -> None:
    check_module_flags(module)
    mark_output(ctx, None)
    format = MACHO if is_darwin(module.target_triple) else ELF
    assert isinstance(ctx.options, AArch64Options)
    write_module_exception_data(
        ctx.asm_out,
        ctx.options.module_exceptions,
        symbol=partial(eh_symbol, format, ctx.symbol_names),
        private_label=format.private_label,
    )
    emit_globals(
        ctx.asm_out,
        module.globals if globals_ is None else globals_,
        global_symbol_names(module.globals, format),
        format=format,
        data_layout=module.data_layout,
        sections=ctx.elf_sections,
        module=module,
        declarations=(f for f in module.functions if f.name not in defined),
    )
    if ctx.addrsig is not None:
        emit_addrsig(ctx.asm_out, ctx.addrsig, ctx.symbol_names)
    if ctx.debug is not None:
        ctx.debug.finish(ctx.asm_out)


def _observe(ctx: CGContext) -> None:
    options = ctx.options
    assert isinstance(options, AArch64Options)
    if options.check_regalloc:
        observe_value_flow(
            ctx.pass_context,
            options,
            VALUE_FLOW,
            aarch64_allocate_registers,
            hoist_edge_moves,
        )


def _options(args: Namespace, sections: SectionOptions) -> AArch64Options:
    for option, requested in (
        ("-trap-unreachable", args.trap_unreachable),
        ("-stack-size-section", args.stack_size_section),
        ("-stack-usage-file", args.stack_usage_file is not None),
        ("-use-ctors", args.use_ctors),
        ("-align-loops", args.align_loops is not None),
    ):
        if requested:
            raise RefusedInputError(f"unsupported AArch64 option {option}")
    return AArch64Options(
        static_relocation=args.relocation_model == "static",
        check_regalloc=args.check_regalloc,
        regalloc_experiments=frozenset(args.regalloc_experiment),
        strip_definitions=True,
        section_layout=sections.enabled,
    )


AARCH64_DRIVER = TargetDriver(
    name="aarch64",
    options=_options,
    symbol_names=lambda globals_, fmt: global_symbol_names(
        globals_, MACHO if fmt is ObjectFormat.MACHO else ELF
    ),
    debug_target=debug_target,
    pipeline=pipeline_stages,  # ty: ignore[invalid-argument-type]
    print_context=print_context,
    parse_mir=parse_mir,
    module_target=_module_target,
    llvm_policy=lambda ctx, f: aarch64_policy(f, static=_static(ctx)),
    mir_policy=_mir_policy,
    naked=lambda _: False,
    plan_abi=plan_aarch64_abi,
    verify_context=_verify_context,
    observe=_observe,
    emit_function=_emit_function,
    emit_module=_emit_module,
    capture_arguments=lambda ctx: (
        (["--relocation-model=static"] if _static(ctx) else [])
        + (ctx.elf_sections.options.arguments() if ctx.elf_sections else [])
    ),
    pass_aliases={},
    analyses={"aarch64.lsda.exception_table": exception_table_notes},
)
