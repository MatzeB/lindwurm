"""Assembly spelling of allocated AArch64 integer instructions."""

from __future__ import annotations

from collections.abc import Mapping
from dataclasses import replace
from functools import partial
from typing import Protocol, TextIO, cast

from asm_emit.elf_sections import ELFSections, SectionKind, section_symbol
from asm_emit.format import (
    ELF,
    AssemblyFormat,
    begin_function,
    block_address_assembly_label,
    comdat_sections,
    emit_module_footer,
    function_alignment,
    function_comdat_group,
    quoted,
)
from asm_emit.lsda import (
    CallSite,
    LSDAFormat,
    LSDAPlan,
    ModuleExceptions,
    add_call_site,
    is_invoke,
    lsda_plan,
    personality_reference,
    write_lsda,
    write_module_exception_data,
)
from asm_emit.macho import macho_section
from debuginfo.builder import DebugFunction
from debuginfo.module import ModuleDebug
from ir.ir import Block, Operation
from llvm_ir.linkage import Linkage
from llvm_ir.target import ObjectFormat
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.visibility import Visibility
from mir.block_address import block_address_symbol
from mir.emitted_blocks import landing_block
from mir.jump_table import MIJumpTable, jump_tables
from mir.mifunction import (
    BLOCKS_LAYOUTED,
    FRAME_LOWERED,
    REGISTERS_ASSIGNED,
    MIFunction,
    block_address,
)
from mir.mioperation import (
    IS_CALL,
    MIOperationName,
    ReadRegister,
    WriteRegister,
    operand_constraints,
)
from mir.registers import Register, assigned_register
from mir.verify_quick import encoded_register
from passes.refusal import RefusedInputError

from .branches import emits_instruction, plan_branches
from .calls import (
    BL,
    BL_INVOKE,
    BLR,
    BLR_INVOKE,
    BRK,
    READ_FPCR,
    TRAP,
    BreakProperties,
    CallProperties,
    TCRETURNdi,
    TCRETURNri,
)
from .gen import instructions as i
from .gen import registers as r
from .inline_asm import INLINEASM_BR, assembly
from .instruction_lists import (
    BIT_TESTS,
    CONDITIONS,
    INDEX_SHIFT,
    INLINE_ASM,
    LANE_LOAD_SHAPES,
    LANE_OPERATIONS,
    POST_INDEXED,
    REDUCTION_FORMS,
    SMOV_OPERATIONS,
    TLS_LENGTHS,
    VECTOR_FORMS,
    VECTOR_IMMEDIATES,
)
from .isel.atomics import ATOMIC_OPCODES, BARRIERS
from .isel.jump_tables import (
    JUMP_TABLE_DEST32,
    JumpTableDestProperties,
    is_jump_table_dest,
)
from .operands import (
    Displacement,
    ExtendOperand,
    FPImmediateOperand,
    ImmediateOperand,
    LogicalImmediateOperand,
    PageOperand,
    PageReference,
    ShiftOperand,
    decode_logical,
    fp_immediate_value,
)
from .stack import (
    GUARD_DIRECT,
    GUARD_GOT,
    READ_FP,
    READ_LR,
    READ_SP,
    WRITE_SP,
)
from .thread_local import (
    THREAD_POINTER,
    TLS_IE,
    TLS_LE,
    TLSDESC_CALLSEQ,
    TLV_CALL,
    check_tls_calls,
)
from .unwind import cfi_rows, register_name


def _input(op: Operation, index: int) -> Register:
    constraint = operand_constraints(op)[index]
    reg = encoded_register(constraint, assigned_register(op.operands[index].value))
    assert reg is not None
    return reg


def _atomic_register(op: Operation, name: MIOperationName, key: str) -> Register:
    spec = getattr(name, f"OP_{key}", None)
    if isinstance(spec, ReadRegister):
        return _input(op, spec.operand_index)
    spec = getattr(name, f"RES_{key}")
    assert isinstance(spec, WriteRegister)
    result = op.results[spec.result_index]
    # Even an old value nothing reads has its register: an acquiring form
    # writing the zero register need not acquire, so llc never writes it.
    reg = encoded_register(result.type, assigned_register(result))
    assert reg is not None
    return reg


def _atomic(op: Operation, name: MIOperationName) -> str:
    """An instruction of `ATOMIC_OPCODES`, whose operands are the registers
    of its assembly string."""
    assert name.asmstring is not None
    mnemonic = name.asmstring.split("\t")[0]
    base = _atomic_register(op, name, "Rn").asmname
    if hasattr(name, "OP_Rs"):
        rs = _atomic_register(op, name, "Rs").asmname
        rt = _atomic_register(op, name, "Rt").asmname
        return f"{mnemonic}\t{rs}, {rt}, [{base}]"
    if (offset := getattr(op.properties, "offset", 0)) != 0:
        base += f", #{offset}"
    return f"{mnemonic}\t{_atomic_register(op, name, 'Rt').asmname}, [{base}]"


def _anchor(table_label: str) -> str:
    return f"{table_label}_anchor"


def _table_label(
    op: Operation, labels: dict[MIJumpTable, str], used: set[MIJumpTable]
) -> str | None:
    """The label of the table `op` names, which its anchor makes the one
    user of (aarch64/isel/jump_tables.py), or None for an address nothing
    reads, left behind by a BR that went away with its table."""
    table = op.props(JumpTableDestProperties).table.table
    if table not in labels and not op.results[0].uses:
        return None
    assert table is not None and table in labels, "table of another function"
    assert table not in used, "a second anchor for one jump table"
    used.add(table)
    return labels[table]


def _jump_table_dest(op: Operation, format: AssemblyFormat, table: str) -> str:
    """The five instructions of aarch64/isel/jump_tables.py."""
    index = _input(op, 0)
    dst, scratch = (
        encoded_register(v.type, assigned_register(v)) for v in op.results[:2]
    )
    assert dst is not None and scratch is not None
    if format.object_format is ObjectFormat.MACHO:
        page, low = f"{table}@PAGE", f"{table}@PAGEOFF"
    else:
        page, low = table, f":lo12:{table}"
    extend = "uxtw" if op.name is JUMP_TABLE_DEST32 else "lsl"
    anchor = _anchor(table)
    d, x = dst.asmname, scratch.asmname
    return (
        f"\tadrp\t{d}, {page}\n"
        f"\tadd\t{d}, {d}, {low}\n"
        f"\tldrsw\t{x}, [{d}, {index.asmname}, {extend} #2]\n"
        f"{anchor}:\n"
        f"\tadr\t{d}, {anchor}\n"
        f"\tadd\t{d}, {d}, {x}\n"
    )


class _VectorShift(Protocol):
    imm: int


class _BitField(Protocol):
    immr: int
    imms: int


class _Lane(Protocol):
    idx: int


class _LanePair(_Lane, Protocol):
    idx2: int


class _VectorImmediate(Protocol):
    imm8: int


class _ShiftedVectorImmediate(_VectorImmediate, Protocol):
    shift: int


class _Index(Protocol):
    signed: int
    doshift: int


def _relocation(
    format: AssemblyFormat, ref: PageReference, *, high: bool = False
) -> str:
    symbol = block_address_assembly_label(format, ref.symbol) or format.symbol_name(
        ref.symbol, Linkage.PRIVATE if ref.private else Linkage.EXTERNAL
    )
    suffix = f"+{ref.addend}" if ref.addend else ""
    if format.object_format is ObjectFormat.MACHO:
        return (
            symbol
            + ("@" if not ref.got else "@GOT")
            + ("PAGE" if high else "PAGEOFF")
            + suffix
        )
    symbol += suffix
    if high:
        return (":got:" if ref.got else "") + symbol
    return (":got_lo12:" if ref.got else ":lo12:") + symbol


def _block_address_label(
    function: MIFunction, format: AssemblyFormat, address: str
) -> str:
    label = block_address_assembly_label(
        format, block_address_symbol(function.name, address)
    )
    assert label is not None
    return label


def _writeback(op: Operation, name: MIOperationName, mnemonic: str) -> str:
    offset = cast(Displacement, op.props(name.properties_type)).offset
    rn = name.OP_Rn
    assert isinstance(rn, ReadRegister)
    base = _input(op, rn.operand_index).asmname
    data = []
    for value in op.results[1:-1]:
        reg = encoded_register(value.type, assigned_register(value))
        assert reg is not None
        data.append(reg.asmname)
    data.extend(_input(op, n).asmname for n in range(rn.operand_index))
    address = (
        f"[{base}], #{offset}" if name in POST_INDEXED else f"[{base}, #{offset}]!"
    )
    return f"{mnemonic}\t{', '.join(data)}, {address}"


class _Prefetch(Protocol):
    Rt: int


def _hint(code: int) -> str:
    kind, level = code >> 3, (code >> 1) & 3
    if kind == 3 or level == 3:
        return f"#{code}"
    operation = ("pld", "pli", "pst")[kind]
    return f"{operation}l{level + 1}{'strm' if code & 1 else 'keep'}"


def _memory(
    op: Operation, name: MIOperationName, mnemonic: str, format: AssemblyFormat
) -> str:
    if hasattr(name, "RES_wback"):
        return _writeback(op, name, mnemonic)
    rt = getattr(name, "RES_Rt", None)
    if isinstance(rt, WriteRegister):
        data = encoded_register(op.results[0].type, assigned_register(op.results[0]))
        assert data is not None
        registers = data.asmname
    elif isinstance(getattr(name, "OP_Rt", None), ImmediateOperand):
        registers = _hint(cast(_Prefetch, op.props(name.properties_type)).Rt)
    else:
        registers = _input(op, 0).asmname
    rn = name.OP_Rn
    assert isinstance(rn, ReadRegister)
    base = _input(op, rn.operand_index)
    args = [base.asmname]
    props = op.props(name.properties_type)
    if name in INDEX_SHIFT:
        props = cast(_Index, props)
        index = _input(op, rn.operand_index + 1)
        args.append(index.asmname)
        word = index.asmname.startswith("w")
        extend = (
            ("sxtw" if word else "sxtx")
            if props.signed
            else ("uxtw" if word else "lsl")
        )
        if props.doshift:
            args.append(f"{extend} #{INDEX_SHIFT[name]}")
        elif extend != "lsl":
            args.append(extend)
    elif offset := cast(Displacement, props).offset:
        args.append(
            _relocation(format, offset)
            if isinstance(offset, PageReference)
            else f"#{offset}"
        )
    if name in (i.I_STPQi, i.I_STPDi, i.I_STPSi, i.I_STPXi, i.I_STPWi):
        registers += f", {_input(op, 1).asmname}"
    elif name in (i.I_LDPQi, i.I_LDPDi, i.I_LDPSi, i.I_LDPXi, i.I_LDPWi, i.I_LDPSWi):
        second = encoded_register(op.results[1].type, assigned_register(op.results[1]))
        assert second is not None
        registers += f", {second.asmname}"
    return f"{mnemonic}\t{registers}, [{', '.join(args)}]"


def _destination(op: Operation) -> str:
    dest = assigned_register(op.results[0])
    assert dest is not None
    return dest.asmname


def _tls(op: Operation, format: AssemblyFormat) -> str:
    if op.name is THREAD_POINTER:
        return f"mrs\t{_destination(op)}, TPIDR_EL0"
    ref = op.props(i.ADRPProperties).label
    symbol = format.symbol_name(
        ref.symbol, Linkage.PRIVATE if ref.private else Linkage.EXTERNAL
    )
    if op.name is TLS_LE:
        rd = _destination(op)
        return (
            f"add\t{rd}, {_input(op, 0).asmname}, :tprel_hi12:{symbol}\n\t"
            f"add\t{rd}, {rd}, :tprel_lo12_nc:{symbol}"
        )
    if op.name is TLS_IE:
        rd = _destination(op)
        return (
            f"adrp\t{rd}, :gottprel:{symbol}\n\t"
            f"ldr\t{rd}, [{rd}, :gottprel_lo12:{symbol}]"
        )
    if op.name is TLV_CALL:
        return (
            f"adrp\tx0, {symbol}@TLVPPAGE\n\t"
            f"ldr\tx0, [x0, {symbol}@TLVPPAGEOFF]\n\t"
            "ldr\tx16, [x0]\n\tblr\tx16"
        )
    assert op.name is TLSDESC_CALLSEQ
    return (
        f"adrp\tx0, :tlsdesc:{symbol}\n\t"
        f"ldr\tx1, [x0, :tlsdesc_lo12:{symbol}]\n\t"
        f"add\tx0, x0, :tlsdesc_lo12:{symbol}\n\t"
        f".tlsdesccall\t{symbol}\n\tblr\tx1"
    )


def instruction_text(op: Operation, format: AssemblyFormat = ELF) -> str:
    """The first result is Rd. MOVK's tied input and NZCV are implicit."""
    name = op.name
    if name in TLS_LENGTHS:
        return _tls(op, format)
    if name is TRAP:
        return "brk\t#1"
    if name is BRK:
        return f"brk\t#{op.props(BreakProperties).imm:#x}"
    if name is READ_FP:
        return f"mov\t{_destination(op)}, x29"
    if name is READ_FPCR:
        return f"mrs\t{_destination(op)}, FPCR"
    if name in (READ_LR, READ_SP, WRITE_SP):
        return f"mov\t{_destination(op)}, {_input(op, 0).asmname}"
    if name in (GUARD_DIRECT, GUARD_GOT):
        dst = _destination(op)
        symbol = format.symbol_name("__stack_chk_guard", Linkage.EXTERNAL)
        if name is GUARD_DIRECT:
            return f"adrp\t{dst}, {symbol}\n\tldr\t{dst}, [{dst}, :lo12:{symbol}]"
        if format.object_format is ObjectFormat.MACHO:
            page, low = f"{symbol}@GOTPAGE", f"{symbol}@GOTPAGEOFF"
        else:
            page, low = f":got:{symbol}", f":got_lo12:{symbol}"
        return (
            f"adrp\t{dst}, {page}\n\tldr\t{dst}, [{dst}, {low}]\n\tldr\t{dst}, [{dst}]"
        )
    if name in VECTOR_IMMEDIATES:
        assert isinstance(name, MIOperationName)
        mnemonic, shape, kind = VECTOR_IMMEDIATES[name]
        byte = cast(_VectorImmediate, op.props(name.properties_type)).imm8
        immediate = str(byte)
        if mnemonic == "fmov":
            immediate = f"{fp_immediate_value(byte):.8f}"
        elif shape == "2d":
            immediate = hex(sum(255 << (8 * k) for k in range(8) if byte >> k & 1))
        suffix = ""
        if kind:
            shift = cast(_ShiftedVectorImmediate, op.properties).shift
            if kind == "msl":
                shift = (shift + 1) * 8
            if shift:
                suffix = f", {kind} #{shift}"
        return f"{mnemonic}\tv{_destination(op)[1:]}.{shape}, #{immediate}{suffix}"
    if isinstance(name, MIOperationName) and name in SMOV_OPERATIONS:
        _, lane, _ = SMOV_OPERATIONS[name]
        elem = {8: "b", 16: "h", 32: "s"}[lane]
        idx = cast(_Lane, op.props(name.properties_type)).idx
        rd = encoded_register(op.results[0].type, assigned_register(op.results[0]))
        assert rd is not None
        source = _input(op, 0).asmname
        return f"smov\t{rd.asmname}, v{source[1:]}.{elem}[{idx}]"
    if isinstance(name, MIOperationName) and name in LANE_LOAD_SHAPES:
        mnemonic, size, lane = LANE_LOAD_SHAPES[name]
        elem = {8: "b", 16: "h", 32: "s", 64: "d"}[lane]
        rd = encoded_register(op.results[0].type, assigned_register(op.results[0]))
        assert rd is not None
        base = _input(op, 1 if mnemonic == "ld1" else 0).asmname
        if mnemonic == "ld1r":
            return f"ld1r\t{{ v{rd.asmname[1:]}.{size // lane}{elem} }}, [{base}]"
        idx = cast(_Lane, op.props(name.properties_type)).idx
        return f"ld1\t{{ v{rd.asmname[1:]}.{elem} }}[{idx}], [{base}]"
    if isinstance(name, MIOperationName) and name in LANE_OPERATIONS:
        mnemonic, size, lane, source_width = LANE_OPERATIONS[name]
        elem = {8: "b", 16: "h", 32: "s", 64: "d"}[lane]
        rd = encoded_register(op.results[0].type, assigned_register(op.results[0]))
        assert rd is not None
        dst = rd.asmname
        source = _input(op, 0).asmname
        if mnemonic == "dup" and not source_width:
            return f"dup\tv{dst[1:]}.{size // lane}{elem}, {source}"
        idx = cast(_Lane, op.props(name.properties_type)).idx
        if mnemonic in ("fmul", "fmla", "fmls"):
            factor = 0 if mnemonic == "fmul" else 1
            shape = f"{size // lane}{elem}"
            left = _input(op, factor).asmname
            right = _input(op, factor + 1).asmname
            return (
                f"{mnemonic}\tv{dst[1:]}.{shape}, v{left[1:]}.{shape}, "
                f"v{right[1:]}.{elem}[{idx}]"
            )
        if mnemonic == "ins" and source_width:
            idx2 = cast(_LanePair, op.props(name.properties_type)).idx2
            src = _input(op, 1).asmname
            return f"ins\tv{dst[1:]}.{elem}[{idx}], v{src[1:]}.{elem}[{idx2}]"
        if mnemonic == "ins":
            return f"ins\tv{dst[1:]}.{elem}[{idx}], {_input(op, 1).asmname}"
        if mnemonic == "dup":
            dst = f"v{dst[1:]}.{size // lane}{elem}"
        return f"{mnemonic}\t{dst}, v{source[1:]}.{elem}[{idx}]"
    if isinstance(name, MIOperationName) and name in REDUCTION_FORMS:
        kind, size, bits = REDUCTION_FORMS[name]
        suffix = {8: "b", 16: "h", 32: "s", 64: "d"}[bits]
        dst = _destination(op)[1:]
        src = f"v{_input(op, 0).asmname[1:]}.{size // bits}{suffix}"
        if kind.startswith("f"):
            form = "p" if size == 2 * bits else "v"
            return f"{kind}{form}\t{suffix}{dst}, {src}"
        if size == 64 and bits == 32:
            other = _input(op, 1).asmname[1:]
            return f"{kind}p\tv{dst}.2s, {src}, v{other}.2s"
        form = "p" if bits == 64 else "v"
        return f"{kind}{form}\t{suffix}{dst}, {src}"
    if isinstance(name, MIOperationName) and name in VECTOR_FORMS:
        mnemonic, size, bits = VECTOR_FORMS[name]
        suffix = {8: "b", 16: "h", 32: "s", 64: "d"}[bits]
        regs = [
            _destination(op),
            *(_input(op, k).asmname for k in range(len(op.operands))),
        ]
        if mnemonic in ("fcvtl", "fcvtn"):
            dst, src = ("2d", "2s") if mnemonic == "fcvtl" else ("2s", "2d")
            return f"{mnemonic}\tv{regs[0][1:]}.{dst}, v{regs[1][1:]}.{src}"
        if mnemonic in ("smlal", "umlal", "smlsl", "umlsl"):
            # The accumulator is tied to the destination.
            narrow = f"{size // bits}{suffix}"
            wide = f"{64 // bits}{ {8: 'h', 16: 's', 32: 'd'}[bits] }"
            high = "2" if size == 128 else ""
            return (
                f"{mnemonic}{high}\tv{regs[0][1:]}.{wide}, "
                f"v{regs[2][1:]}.{narrow}, v{regs[3][1:]}.{narrow}"
            )
        if mnemonic in ("xtn", "shrn", "sshll", "ushll", "smull", "umull"):
            narrow = f"{size // bits}{suffix}"
            wide = f"{64 // bits}{ {8: 'h', 16: 's', 32: 'd'}[bits] }"
            if mnemonic == "xtn":
                return f"xtn\tv{regs[0][1:]}.{narrow}, v{regs[1][1:]}.{wide}"
            if mnemonic == "shrn":
                # SHRN2 writes the high half of its tied destination.
                count = cast(_VectorShift, op.properties).imm
                high, source = ("2", regs[2]) if size == 128 else ("", regs[1])
                return (
                    f"shrn{high}\tv{regs[0][1:]}.{narrow}, v{source[1:]}.{wide}, "
                    f"#{count + 1}"
                )
            if mnemonic in ("smull", "umull"):
                high = "2" if size == 128 else ""
                return (
                    f"{mnemonic}{high}\tv{regs[0][1:]}.{wide}, "
                    f"v{regs[1][1:]}.{narrow}, v{regs[2][1:]}.{narrow}"
                )
            if size == 128:
                mnemonic += "2"
            count = cast(_VectorShift, op.properties).imm
            return (
                f"{mnemonic}\tv{regs[0][1:]}.{wide}, v{regs[1][1:]}.{narrow}, #{count}"
            )
        if mnemonic == "uaddlp":
            # Pairs of half-width lanes, summed into the destination's.
            half = {16: "b", 32: "h", 64: "s"}[bits]
            return (
                f"uaddlp\tv{regs[0][1:]}.{size // bits}{suffix}, "
                f"v{regs[1][1:]}.{2 * size // bits}{half}"
            )
        if size != bits:
            regs = [f"v{reg[1:]}.{size // bits}{suffix}" for reg in regs]
        if mnemonic in (
            "bsl",
            "bif",
            "bit",
            "fmla",
            "fmls",
            "mla",
            "mls",
            "sri",
            "ssra",
            "usra",
        ):
            # The first input is tied to the destructive destination.
            del regs[1]
        if mnemonic == "orr" and regs[1] == regs[2]:
            return f"mov\t{regs[0]}, {regs[1]}"
        if mnemonic in ("tbl", "tbx"):
            if mnemonic == "tbx":
                # The destination keeps its lanes past the table: tied.
                del regs[1]
            # One table register, always all of a Q.
            regs[1] = "{" + regs[1].rsplit(".", 1)[0] + ".16b}"
        if mnemonic == "ext":
            regs.append(f"#{cast(_VectorShift, op.properties).imm}")
        if mnemonic.endswith("0"):
            # A compare with zero.
            mnemonic = mnemonic[:-1]
            regs.append("#0.0" if mnemonic.startswith("f") else "#0")
        if mnemonic in ("shl", "sshr", "ushr", "sri", "ssra", "usra"):
            count = cast(_VectorShift, op.props(name.properties_type)).imm
            regs.append(f"#{count + (mnemonic != 'shl')}")
        return f"{mnemonic}\t{', '.join(regs)}"
    if name in (BLR, BLR_INVOKE):
        return f"blr\t{_input(op, 1).asmname}"
    if name in (BL, BL_INVOKE):
        props = op.props(CallProperties)
        assert props.symbol is not None
        target = format.symbol_name(
            props.symbol, Linkage.PRIVATE if props.private else Linkage.EXTERNAL
        )
        return f"bl\t{target}"
    if name is TCRETURNri:
        return f"br\t{_input(op, 1).asmname}"
    if name is TCRETURNdi:
        props = op.props(CallProperties)
        assert props.symbol is not None
        target = format.symbol_name(
            props.symbol, Linkage.PRIVATE if props.private else Linkage.EXTERNAL
        )
        return f"b\t{target}"
    if name is i.I_BR:
        return f"br\t{_input(op, 0).asmname}"
    if name is i.I_RET:
        rn = _input(op, 0)
        return "ret" if rn is r.R_LR else f"ret\t{rn.asmname}"
    assert isinstance(name, MIOperationName) and name.asmstring
    mnemonic = name.asmstring.split("\t", 1)[0]
    if name in ATOMIC_OPCODES:
        return _atomic(op, name)
    if name is i.I_DMB:
        return f"dmb\t{BARRIERS[op.props(i.DMBProperties).CRm]}"
    if hasattr(name, "OP_state"):
        return _memory(op, name, mnemonic, format)
    rd = encoded_register(op.results[0].type, assigned_register(op.results[0]))
    assert rd is not None
    inputs = [_input(op, n) for n in range(len(op.operands))]
    if inputs and inputs[-1] is r.R_NZCV:
        inputs.pop()  # implicit NZCV
    if name in (i.I_MOVKWi, i.I_MOVKXi, i.I_XPACI):
        inputs.clear()
    if name in (i.I_BFMWri, i.I_BFMXri):
        # The tied input is implicit; llc's aliases BFXIL and BFI.
        props = cast(_BitField, op.properties)
        width = 64 if name is i.I_BFMXri else 32
        rn = inputs[1].asmname
        if props.imms >= props.immr:
            size = props.imms - props.immr + 1
            return f"bfxil\t{rd.asmname}, {rn}, #{props.immr}, #{size}"
        lsb = (width - props.immr) % width
        return f"bfi\t{rd.asmname}, {rn}, #{lsb}, #{props.imms + 1}"
    if name in (i.I_FCMPHri, i.I_FCMPSri, i.I_FCMPDri):
        # The zero is part of the encoding, no operand.
        return f"fcmp\t{inputs[0].asmname}, #0.0"
    args = [] if rd is r.R_NZCV else [rd.asmname]
    args.extend(reg.asmname for reg in inputs)
    props = op.props(name.properties_type)
    for spec in name.operands_results:
        if not isinstance(
            spec, (ImmediateOperand, LogicalImmediateOperand, ShiftOperand, PageOperand)
        ):
            continue
        assert spec.name is not None
        field = getattr(props, spec.name)
        if isinstance(field, PageReference):
            args.append(_relocation(format, field, high=isinstance(spec, PageOperand)))
            continue
        assert not isinstance(spec, PageOperand)
        if not spec.accepts(field):
            raise ValueError(f"{name.name}: invalid {spec.name} {field}")
        if isinstance(spec, ShiftOperand):
            if field:
                kind = ("lsl", "lsr", "asr", "ror")[field >> 6]
                args.append(f"{kind} #{field & 63}")
            elif name in (i.I_ORRWrs, i.I_ORRXrs) and inputs[0] in (r.R_WZR, r.R_XZR):
                return f"mov\t{rd.asmname}, {inputs[1].asmname}"
        elif name is i.I_MOVID:
            mask = sum(0xFF << (8 * k) for k in range(8) if field >> k & 1)
            args.append(f"#{mask:#018x}")
        elif isinstance(spec, FPImmediateOperand):
            args.append(f"#{fp_immediate_value(field):.8f}")
        elif isinstance(spec, ExtendOperand):
            kind = "sxt" if field & 32 else "uxt"
            suffix = "bhw"[(field >> 3) & 3]
            shift = field & 7
            args.append(kind + suffix + (f" #{shift}" if shift else ""))
        elif isinstance(spec, LogicalImmediateOperand):
            mask = decode_logical(field, spec.width)
            assert mask is not None
            args.append(f"#{mask:#x}")
        elif spec.name == "cond":
            if name is i.I_CSINCWr and field < 14 and inputs == [r.R_WZR, r.R_WZR]:
                return f"cset\t{rd.asmname}, {CONDITIONS[field ^ 1]}"
            args.append(CONDITIONS[field])
        elif spec.name == "shift":
            if field:
                args.append(f"lsl #{field}")
        else:
            args.append(f"#{field}")
    if writes_zero_register(op) and mnemonic != "bics":
        mnemonic = {"subs": "cmp", "adds": "cmn", "ands": "tst"}[mnemonic]
        args.pop(0)
    elif writes_zero_register(op):
        # No alias: the flags alone, written to the zero register.
        args[0] = "xzr" if args[0].startswith("x") else "wzr"
    return f"{mnemonic}\t{', '.join(args)}"


def writes_zero_register(op: Operation) -> bool:
    """Whether `op` sets flags and its register result, which nothing
    reads, is emitted as the zero register instead of the one it was
    given."""
    name = op.name
    if not isinstance(name, MIOperationName) or name.asmstring is None:
        return False
    mnemonic = name.asmstring.split("\t", 1)[0]
    return (
        mnemonic in ("subs", "adds", "ands", "bics")
        and bool(op.results)
        and not op.results[0].uses
    )


def _conditional(term: Operation, cond: int, target: str) -> str:
    if term.name is i.I_Bcc:
        return f"b.{CONDITIONS[cond]}\t{target}"
    register = _input(term, 0).asmname
    if term.name in BIT_TESTS:
        props = term.properties
        assert isinstance(
            props,
            (i.TBZWProperties, i.TBZXProperties, i.TBNZWProperties, i.TBNZXProperties),
        )
        mnemonic = "tbnz" if cond else "tbz"
        return f"{mnemonic}\t{register}, #{props.bit_off}, {target}"
    mnemonic = "cbnz" if cond else "cbz"
    return f"{mnemonic}\t{register}, {target}"


_ELF_LSDA = LSDAFormat(
    '.section\t.gcc_except_table,"a",@progbits',
    encoding=0x1C,
    indirect=0x9C,
)


_WEAK_HIDDEN = ".globl\t{name}\n.weak_def_can_be_hidden\t{name}\n"
_MACHO_LSDA = LSDAFormat(
    ".section\t__TEXT,__gcc_except_tab",
    encoding=0x10,
    indirect=0x9B,
    got_entry="{field}:\n\t.long\t{symbol}@GOT-{field}\n",
)


def eh_symbol(format: AssemblyFormat, symbols: Mapping[str, str], name: str) -> str:
    return symbols.get(name) or format.symbol_name(name, Linkage.EXTERNAL)


def _call_site(
    sites: list[CallSite],
    plan: LSDAPlan,
    op: Operation,
    labels: dict[Block, str],
    begin: str,
    end: str,
) -> None:
    """Include ordinary calls too. A throw through a missing range
    terminates unwinding instead of propagating past this frame."""
    pad = op.block.outs[1].dest if is_invoke(op) else None
    if pad is None or pad not in plan.action:
        site = CallSite(begin, end, None, 0)
    else:
        site = CallSite(begin, end, labels[landing_block(pad)], plan.action[pad])
    add_call_site(sites, site)


def aarch64_emit_function(
    out: TextIO,
    function: MIFunction,
    format: AssemblyFormat,
    function_number: int = 0,
    *,
    unwind_table: bool,
    module: ModuleExceptions,
    sections: ELFSections | None,
    symbols: Mapping[str, str],
    footer: bool = True,
    debug: ModuleDebug | None = None,
) -> None:
    """Write one allocated function with the module's symbol and section syntax."""
    if function.stack_objects and not function.has_property(FRAME_LOWERED):
        raise RefusedInputError(f"@{function.name}: AArch64 stack frame needs lowering")
    decl = function.declaration
    if not function.has_property(REGISTERS_ASSIGNED) or not function.has_property(
        BLOCKS_LAYOUTED
    ):
        raise RefusedInputError(
            f"@{function.name}: AArch64 emission needs allocation and layout"
        )
    if decl is not None and decl.comdat and not format.comdat_groups:
        raise RefusedInputError(
            f"@{function.name}: unsupported AArch64 section or comdat"
        )
    check_tls_calls(function)
    plan = lsda_plan(function)
    lsda = _MACHO_LSDA if format.object_format is ObjectFormat.MACHO else _ELF_LSDA
    linkage = decl.linkage if decl is not None else Linkage.EXTERNAL
    name = format.symbol_name(function.name, linkage)
    tables = {
        block: (format.private_label(f"JTI{function_number}_{n}"), table)
        for n, (block, table) in enumerate(jump_tables(function))
    }
    # The table each JUMP_TABLE_DEST names, wherever it went, and those
    # whose anchor has been emitted, which a table has one of.
    labels_of = {table: label for label, table in tables.values()}
    used: set[MIJumpTable] = set()
    text_section = ".text"
    table_section = format.constant_section
    lsda_section = lsda.section
    if sections is not None and decl is not None:
        separate = sections.options.functions
        text_section = sections.for_symbol(
            SectionKind(".text", "ax"),
            decl,
            separate=separate,
            comdat=decl.comdat,
            explicit=decl.section,
            prefix=function.section_prefix,
        )
        if tables:
            table_section = sections.for_symbol(
                SectionKind(".rodata", "a"),
                decl,
                separate=separate,
                comdat=decl.comdat,
                retain=False,
            )
        if plan is not None and (separate or decl.comdat is not None):
            suffix = "." + section_symbol(decl) if sections.options.unique_names else ""
            lsda_section = sections.directive(
                SectionKind(".gcc_except_table" + suffix, "a"), comdat=decl.comdat
            )
    elif decl is not None and decl.section:
        text_section = macho_section(decl.section)
    elif decl is not None and (group := function_comdat_group(decl)) is not None:
        text_section, table_section, lsda_section = comdat_sections(
            function.name, f"{quoted(group)},comdat"
        )
    # Darwin can hide an ODR copy whose address need not be unique
    # (GlobalValue::canBeOmittedFromSymbolTable).
    if (
        format.object_format is ObjectFormat.MACHO
        and decl is not None
        and linkage is Linkage.LINKONCE_ODR
        and decl.unnamed_addr is not UnnamedAddr.NONE
    ):
        format = replace(format, weak_definition=_WEAK_HIDDEN)
    begin_function(
        out,
        name,
        linkage,
        function_alignment(decl, 4) if decl is not None else 4,
        format,
        decl.visibility if decl is not None else Visibility.DEFAULT,
        text_section,
    )
    func_end = format.private_label(f"func_end{function_number}")
    info = function.debug
    record = None
    if debug is not None and info is not None and info.subprogram is not None:
        record = DebugFunction(
            info.subprogram,
            variables=info.variables,
            inlined=info.inlined,
            called=info.called,
            begin=format.private_label(f"func_begin{function_number}"),
            end=func_end,
            # Mach-O atoms can move apart even inside the same text section.
            section=name
            if format.object_format is ObjectFormat.MACHO
            else text_section,
            number=function_number,
        )
        out.write(f"{record.begin}:\n")
        debug.begin_function(out, info.subprogram)
    cfi = unwind_table or function.personality is not None or plan is not None
    branches = plan_branches(function)
    rows = cfi_rows(function, list(branches)) if cfi else None
    if cfi:
        out.write("\t.cfi_startproc\n")
    sites: list[CallSite] = []
    if plan is not None:
        ref = eh_symbol(format, symbols, plan.exceptions.personality)
        if lsda.stubs:
            module.personalities.add(plan.exceptions.personality)
            ref = personality_reference(ref)
        table_label = format.private_label(f"exception{function_number}")
        out.write(f"\t.cfi_personality {lsda.indirect}, {ref}\n")
        out.write(f"\t.cfi_lsda {lsda.encoding}, {table_label}\n")
    labels = {
        block: format.private_label(f"BB{function_number}_{index}")
        for index, block in enumerate(branches)
    }
    # A branch to a bare RET already has the right register and frame
    # state. Emit that exact RET in the four bytes reserved for B. Keep
    # fallthroughs, conditional targets and unwind rows as planned.
    returns = {
        block: instruction_text(block.terminator(), format)
        for block in branches
        if block.terminator().name is i.I_RET
        and not any(emits_instruction(op) for op in block.operations[:-1])
    }
    targets = {branch.target for group in branches.values() for branch in group}
    if plan is not None:
        targets.update(landing_block(pad) for pad in plan.pads)
    for block in tables:
        targets.update(edge.dest for edge in block.outs)
    for block in branches:
        if block.outs and block.terminator().name is INLINEASM_BR:
            targets.update(edge.dest for edge in block.outs[1:])
    asm_index = 0
    for block, group in branches.items():
        if block in targets:
            out.write(f"{labels[block]}:\n")
        if (address := block_address(block)) is not None:
            out.write(f"{_block_address_label(function, format, address)}:\n")
        if rows is not None:
            out.writelines(
                f"\t{directive.assembly(register_name)}\n"
                for directive in rows.at_top.get(block, ())
            )
        for index, op in enumerate(block):
            if op.name in INLINE_ASM:
                out.write(
                    assembly(op, format, (function_number << 32) + asm_index, labels)
                )
                asm_index += 1
            elif is_jump_table_dest(op):
                if (label := _table_label(op, labels_of, used)) is not None:
                    out.write(_jump_table_dest(op, format, label))
            elif plan is not None and op.has_trait(IS_CALL):
                begin = labels[block] + f"_call{index}"
                end = begin + "_end"
                _call_site(sites, plan, op, labels, begin, end)
                out.write(f"{begin}:\n\t{instruction_text(op, format)}\n{end}:\n")
            elif emits_instruction(op):
                out.write(f"\t{instruction_text(op, format)}\n")
            if rows is not None:
                out.writelines(
                    f"\t{directive.assembly(register_name)}\n"
                    for directive in rows.after.get(op, ())
                )
        for branch in group:
            target = labels[branch.target]
            if branch.cond is None:
                instruction = returns.get(branch.target, f"b\t{target}")
                out.write(f"\t{instruction}\n")
            elif branch.expanded:
                skip = labels[block] + "_skip"
                out.write(
                    f"\t{_conditional(block.terminator(), branch.cond ^ 1, skip)}\n"
                    f"\tb\t{target}\n{skip}:\n"
                )
            else:
                out.write(
                    f"\t{_conditional(block.terminator(), branch.cond, target)}\n"
                )
    # Labels whose block went away still need a definition for what refers
    # to them, as llc gives them.
    landed = {block_address(block) for block in branches}
    for address in function.block_addresses:
        if address not in landed:
            out.write(f"{_block_address_label(function, format, address)}:\n")
    if format.function_size or record is not None:
        out.write(f"{func_end}:\n")
    if format.function_size:
        out.write(format.function_size.format(name=name, end_label=func_end))
    if debug is not None and record is not None:
        debug.add_function(record)
    if cfi:
        out.write("\t.cfi_endproc\n")
    if plan is not None:
        write_lsda(
            out,
            plan,
            sites,
            number=function_number,
            function_begin=name,
            symbol=partial(eh_symbol, format, symbols),
            private_label=format.private_label,
            section=lsda_section,
            module=module,
            format=lsda,
        )
        if footer:
            write_module_exception_data(
                out,
                module,
                symbol=partial(eh_symbol, format, symbols),
                private_label=format.private_label,
            )
    if tables:
        out.write(f"{table_section}\n")
    for block, (label, table) in tables.items():
        # Each entry is its target's distance from the anchor of the ADR.
        anchor = _anchor(label)
        out.write(f"\t.p2align\t2, 0x0\n{label}:\n")
        out.writelines(
            f"\t.word\t{labels[block.outs[slot].dest]}-{anchor}\n"
            for slot in table.entries
        )
    if footer:
        emit_module_footer(out, format)
