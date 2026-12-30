//! One function's assembly (Python `x86/emit.py` from `_AssemblyFormat`'s end: operands,
//! operations, blocks, jump tables, call sites and `x86_emit_function`).
//!
//! The text is written to a `String`; `emit_function` in the parent module adds the pool and the
//! frame-line filter.
use crate::bytes::{ByteStrExt, ByteString, Raw};
use crate::hash::{HashMap, HashSet};
use crate::{bformat, bwrite};
use smallvec::SmallVec;

use super::assembly_format;
use super::fp80::{RegionPlan, plan as fp80_plan};
use super::lsda::{personality_reference, write_lsda};
use super::unwind::{cfi_rows, has_unwind_table, register_name};
use crate::asm_emit::cfi::{CfiDirective, CfiRows};
use crate::asm_emit::format::{
    AssemblyFormat, SymbolNames, begin_function, block_address_assembly_label, fill_function_size,
    function_comdat_group, jump_table_label, quoted,
};
use crate::asm_emit::lsda::{
    CallSite, LsdaPlan, ModuleExceptions, add_call_site, is_invoke, lsda_plan,
};
use crate::ir::{BlockId, EdgeId, OperationId, Trait, ValueId};
use crate::llvm_ir::{Linkage, Visibility};
use crate::mir::emitted_blocks::{is_empty, landing_block};
use crate::mir::generic::GenericOp;
use crate::mir::{Context, FunctionProperty, MIFunction, Module, OperationProperties, Type};
use crate::x86::conditional_tails::{conditional_tails, names_callee};
use crate::x86::features::FeatureAVX;
use crate::x86::instructions::*;
use crate::x86::operands::{
    AddressProps, AddressTarget, AsmOperand, AsmOperandKind, CondCode, ConstantAddress, PropValue,
    Relocation,
};
use crate::x86::policy::X86Policy;
use crate::x86::registers::*;

type Res<T> = Result<T, String>;

// ---------------------------------------------------------------------------------------------
// Pseudo instructions LLVM expands after allocation (Python `_PSEUDO_ASMSTRINGS` and friends).

const TERNLOG_ONES: &str = "vpternlogd\t{$255, $dst, $dst, $dst|$dst, $dst, $dst, 255}";

/// The templates of the pseudo instructions that have none of their own.
fn pseudo_template(opcode: Opcode) -> Option<&'static str> {
    Some(match opcode {
        KSET1W => "kxnorw\t$dst, $dst, $dst",
        MOV32r0 => "xor{l}\t{$dst, $dst|$dst, $dst}",
        SETB_C32r => "sbb{l}\t{$dst, $dst|$dst, $dst}",
        SETB_C64r => "sbb{q}\t{$dst, $dst|$dst, $dst}",
        V_SET0 => "xorps\t{$dst, $dst|$dst, $dst}",
        V_SETALLONES => "pcmpeqd\t{$dst, $dst|$dst, $dst}",
        AVX_SET0 => "vxorps\t{$dst, $dst, $dst|$dst, $dst, $dst}",
        AVX2_SETALLONES => "vpcmpeqd\t{$dst, $dst, $dst|$dst, $dst, $dst}",
        AVX512_128_SET0 => "vpxord\t{$dst, $dst, $dst|$dst, $dst, $dst}",
        AVX512_256_SET0 => "vpxord\t{$dst, $dst, $dst|$dst, $dst, $dst}",
        AVX512_128_SETALLONES | AVX512_256_SETALLONES => TERNLOG_ONES,
        // The zero and all ones of ZMM registers.
        AVX512_512_SET0 => "vpxord\t{$dst, $dst, $dst|$dst, $dst, $dst}",
        AVX512_512_SETALLONES => TERNLOG_ONES,
        // The flags register, through the stack (`x86/select/system.rs`).
        RDFLAGS64 => "pushf{q}\n\tpop{q}\t$dst",
        WRFLAGS64 => "push{q}\t$src\n\tpopf{q}",
        // An abort comes back behind XBEGIN with its status in EAX.
        XBEGIN => "movl\t$-1, %eax\n\txbegin\t1f\n1:",
        MULX64Hrr | MULX64Hrm => "mulx{q}\t{$src, $dst, $dst|$dst, $dst, $src}",
        TLS_addr64 => {
            "data16\n\tleaq\t$sym, %rdi\n\tdata16\n\tdata16\n\trex64\n\tcallq\t__tls_get_addr@PLT"
        }
        TLS_base_addr64 => "leaq\t$sym, %rdi\n\tcallq\t__tls_get_addr@PLT",
        TLSCall_64 => "movq\t$sym, %rdi\n\tcallq\t*(%rdi)",
        TLS_desc64 => "leaq\t$sym, %rax\n\tcallq\t*$tlscall(%rax)",
        _ => return None,
    })
}

/// `__tls_get_addr` through the GOT (`-fno-plt`).
fn got_pseudo_template(opcode: Opcode) -> Option<&'static str> {
    Some(match opcode {
        TLS_addr64 => {
            "data16\n\tleaq\t$sym, %rdi\n\tdata16\n\trex64\n\tcallq\t*__tls_get_addr@GOTPCREL(%rip)"
        }
        TLS_base_addr64 => "leaq\t$sym, %rdi\n\tcallq\t*__tls_get_addr@GOTPCREL(%rip)",
        _ => return None,
    })
}

fn avx_pseudo_template(opcode: Opcode) -> Option<&'static str> {
    Some(match opcode {
        V_SET0 => "vxorps\t{$dst, $dst, $dst|$dst, $dst, $dst}",
        V_SETALLONES => "vpcmpeqd\t{$dst, $dst, $dst|$dst, $dst, $dst}",
        _ => return None,
    })
}

/// The AT&T variant of `template`, the first of each `{...|...}` (Python's `_att_asmstring`), as
/// LLVM's `FlattenAsmStringVariants()` takes it: a brace after `$` or `\` opens no variants, and
/// braces nest within them, so that a masked instruction's `${dst} {${mask}}` keeps its literal
/// braces.
fn att_asmstring(template: &str, result: &mut ByteString) {
    if !template.contains('{') {
        result.push_str(template);
        return;
    }
    let bytes = template.as_bytes();

    let mut rest = 0;
    while rest < bytes.len() {
        let start = (rest..bytes.len())
            .find(|&i| bytes[i] == b'{' && (i == rest || !matches!(bytes[i - 1], b'$' | b'\\')));
        let Some(start) = start else {
            result.push_str(&template[rest..]);
            break;
        };
        result.push_str(&template[rest..start]);
        let (mut depth, mut end) = (1, start + 1);
        while end < bytes.len() {
            if bytes[end] == b'}' && bytes[end - 1] != b'\\' {
                depth -= 1;
                if depth == 0 {
                    break;
                }
            } else if bytes[end] == b'{' {
                depth += 1;
            }
            end += 1;
        }
        let group = &template[start + 1..end.min(bytes.len())];
        result.push_str(group.split('|').next().unwrap_or(""));
        rest = end + 1;
    }
}

/// Replace one spelling at a time, in operand order. Only write to the spare
/// buffer on a hit. In particular, a bare name can be a prefix of another,
/// and a dollar in inserted text can be read by a later substitution.
fn substitute(text: &mut ByteString, spare: &mut ByteString, name: &[u8], value: &[u8]) {
    for braced in [true, false] {
        let mut rest = text.as_bytes();
        let mut start = 0;
        let mut changed = false;
        while let Some(pos) = rest[start..].iter().position(|&b| b == b'$') {
            let at = start + pos;
            start = at + 1;
            let tail = &rest[start..];
            let matched = if braced {
                tail.strip_prefix(b"{")
                    .and_then(|s| s.strip_prefix(name))
                    .and_then(|s| s.strip_prefix(b"}"))
            } else {
                tail.strip_prefix(name)
            };
            if let Some(after) = matched {
                if !changed {
                    spare.clear();
                    changed = true;
                }
                spare.push_bytes(&rest[..at]);
                spare.push_bytes(value);
                rest = after;
                start = 0;
            }
        }
        if changed {
            spare.push_bytes(rest);
            std::mem::swap(text, spare);
        }
    }
}

// ---------------------------------------------------------------------------------------------

/// What the emission of one function reads and keeps (Python's `_EmitContext`).
/// Where an edge leads: its destination, or the block that pops the x87 stack on the way.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Target {
    Block(BlockId),
    Bridge(usize),
}

impl Target {
    fn is(self, block: Option<BlockId>) -> bool {
        matches!((self, block), (Target::Block(a), Some(b)) if a == b)
    }
}

/// The fetch line a line run is kept within (`BlockProperties::line_run`), and the most lines a
/// run may take to be kept within them.
const FETCH_LINE: usize = 64;
const LINE_RUN_LINES: usize = 2;

/// `text` up to its last branch to `label`, the first block's, which closes the cycle: what
/// follows, such as the jump out of the loop, does not run on each round (Python `_cycle_text`).
/// A block's text split after its own alignment directive, which comes first unless it has none.
fn split_alignment(alignment: u32, mut text: ByteString) -> (ByteString, ByteString) {
    if alignment == 1 {
        return (ByteString::new(), text);
    }
    match text.iter().position(|&c| c == b'\n') {
        Some(at) => {
            let rest = text.split_off(at + 1);
            (text, rest)
        }
        None => {
            text.push('\n');
            (text, ByteString::new())
        }
    }
}

/// The estimated length in bytes of the instructions of `text`. Only the instructions count, and
/// they are ASCII: bytes of a symbol that are no UTF-8 do not change it.
fn estimated_length(text: &[u8]) -> Option<usize> {
    crate::x86::instruction_length::estimated_length(&String::from_utf8_lossy(text))
}

/// Move the fetch-line directive before a bounded, branch-only entry (Python
/// `_align_line_run_prefix`).
fn align_line_run_prefix(
    prefix: &[u8],
    entry_alignment: u32,
    row_alignment: u32,
    size: usize,
) -> Option<ByteString> {
    if prefix.is_empty() {
        return None;
    }
    let (mut head, body) = split_alignment(entry_alignment, prefix.into());
    let prefix_size = estimated_length(&body)?;
    let combined = prefix_size + row_alignment as usize - 1 + size;
    if (combined - 1) / FETCH_LINE != (size - 1) / FETCH_LINE {
        return None;
    }
    let skip = (combined - 1) % FETCH_LINE;
    if skip != 0 {
        head.push_str(&format!("\t.p2align\t{},,{skip}\n", FETCH_LINE.ilog2()));
    }
    head.push_bytes(&body);
    Some(head)
}

fn cycle_text<'t>(text: &'t [u8], label: Option<&str>) -> &'t [u8] {
    let Some(label) = label else {
        return text;
    };
    let mut end = text.len();
    for line in text.split_inclusive(|&c| c == b'\n').rev() {
        let fields = line.text_words();
        if fields.len() == 2 && fields[0].starts_with(b"j") && fields[1] == label.as_bytes() {
            return &text[..end];
        }
        end -= line.len();
    }
    text
}

struct Emitter<'a> {
    instruction: ByteString,
    spare: ByteString,
    immediate: ByteString,
    /// The least bytes a line run's fetch-line directive must be able to add beyond the block's
    /// own alignment for a fall-through to jump over the padding; 0 jumps wherever it pads, -1
    /// drops the directive on a fall-through entry (`emit_line_run`).
    line_run_entry_jump: i64,
    /// The x87 stack regions (Python `fp80_plan`).
    plan: RegionPlan,
    /// The edges that pop the x87 stack in a block of their own, with the block's label.
    bridges: Vec<(EdgeId, String)>,
    cx: &'a Context,
    function: &'a MIFunction,
    format: &'static AssemblyFormat,
    symbols: &'a SymbolNames,
    out: ByteString,
    block_labels: HashMap<BlockId, String>,
    tail_jumps: HashMap<BlockId, OperationId>,
    uncounted: HashSet<BlockId>,
    emitted_name: &'a [u8],
    avx: bool,
    rtlib_use_got: bool,
    function_number: usize,
    function_name: &'a [u8],
    /// The number of jump tables the blocks own.
    /// The keys of the jump tables, in the order of their blocks.
    jump_tables: Vec<usize>,
    cfi: Option<CfiRows>,
    has_frame_pointer: bool,
    lsda: Option<LsdaPlan>,
    call_sites: Vec<CallSite>,
    gap_start: String,
    gap_has_call: bool,
    /// The module's functions and variables, for what the LLVM declaration of a callee promises.
    data: Option<&'a crate::llvm_ir::Module>,
    labels: usize,
    inline_asm_count: usize,
}

fn properties_of(cx: &Context, operation: OperationId) -> Res<&OperationProperties> {
    cx.properties::<OperationProperties>(operation)
        .ok_or_else(|| "an operation without properties".to_string())
}

fn field<'a>(
    cx: &'a Context,
    operation: OperationId,
    opcode: Opcode,
    name: &str,
) -> Res<&'a PropValue> {
    let position = opcode
        .info()
        .properties()
        .iter()
        .position(|f| f.name == name)
        .ok_or_else(|| format!("{} has no property {name}", opcode.name()))?;
    properties_of(cx, operation)?
        .fields()
        .get(position)
        .ok_or_else(|| format!("{} lacks its property {name}", opcode.name()))
}

/// An uncommitted `arbitrary` (or the `arbitrary_state`): its read names whatever register the
/// operand allows. A committed one has a register of its own.
fn is_arbitrary(cx: &Context, value: ValueId) -> bool {
    crate::mir::state::is_arbitrary(cx, value)
}

/// The register and subregister a value was assigned.
fn assigned(cx: &Context, value: ValueId) -> Option<(Register, Option<SubRegIndex>)> {
    match &cx.value(value).ty {
        Type::Register(fixed) => Some((fixed.register, fixed.subregister)),
        Type::Class(class) => class.assigned.map(|r| (r, class.subregister)),
        _ => None,
    }
}

fn att_register(register: Register) -> Res<&'static str> {
    let name = ATT_NAMES[usize::from(register.0)];
    if name.is_empty() {
        return Err(format!("register {} has no assembly name", register.name()));
    }
    Ok(name)
}

fn selected(register: Register, index: Option<SubRegIndex>) -> Res<Register> {
    match index {
        None => Ok(register),
        Some(index) => register
            .recursive_sub_register(index)
            .ok_or_else(|| format!("{} has no {}", register.name(), index.name())),
    }
}

/// The constraint of operand `index` of an operation.
fn operand_constraint(cx: &Context, operation: OperationId, index: usize) -> Res<Type> {
    properties_of(cx, operation)?
        .operand_constraints
        .get(index)
        .cloned()
        .flatten()
        .filter(|t| matches!(t, Type::Register(_) | Type::Class(_)))
        .ok_or_else(|| format!("operand {index} has no register constraint"))
}

fn operand_value(cx: &Context, operation: OperationId, index: usize) -> Res<ValueId> {
    let operand = *cx
        .operation(operation)
        .operands()
        .get(index)
        .ok_or_else(|| format!("no operand {index}"))?;
    cx.operand(operand)
        .value
        .ok_or_else(|| format!("operand {index} is unresolved"))
}

/// The result an operand constraint of the class form ties to (Python's `tied_to`).
fn tied_result(
    cx: &Context,
    operation: OperationId,
    opcode: Opcode,
    index: usize,
) -> Res<Option<usize>> {
    if opcode == INLINEASM || opcode == INLINEASM_BR {
        for value in properties_of(cx, operation)?.fields() {
            if let PropValue::Asm(asm) = value {
                return Ok(asm
                    .ties
                    .iter()
                    .find(|(o, _)| *o == index as i64)
                    .map(|(_, r)| *r as usize));
            }
        }
        return Ok(None);
    }
    for spec in opcode.info().operands() {
        if let OperandSpec::WriteRegister {
            result,
            tied_to: Some(t),
            ..
        } = spec
            && usize::from(*t) == index
        {
            return Ok(Some(usize::from(*result)));
        }
    }
    Ok(None)
}

/// The register an operand reading an ARBITRARY value names: any the operand allows (Python
/// `_arbitrary_register`).
fn arbitrary_register(
    cx: &Context,
    operation: OperationId,
    opcode: Opcode,
    index: usize,
    constraint: &Type,
) -> Res<Register> {
    match constraint {
        Type::Register(fixed) => Ok(fixed.register),
        Type::Class(class) => {
            if let Some(result) = tied_result(cx, operation, opcode, index)? {
                let value = *cx
                    .operation(operation)
                    .results()
                    .get(result)
                    .ok_or("a tie to a missing result")?;
                return assigned(cx, value)
                    .map(|(r, _)| r)
                    .ok_or_else(|| "a tied result without a register".to_string());
            }
            class
                .class
                .members()
                .next()
                .ok_or_else(|| "an empty register class".to_string())
        }
        _ => Err("an operand without register constraint".into()),
    }
}

/// The register operand `index` names: as the constraint selects it, and as `view` narrows it
/// (Python `_operand_register`).
fn operand_register(
    cx: &Context,
    operation: OperationId,
    opcode: Opcode,
    index: usize,
    view: Option<SubRegIndex>,
) -> Res<Register> {
    let value = operand_value(cx, operation, index)?;
    let constraint = operand_constraint(cx, operation, index)?;
    let mut register = if is_arbitrary(cx, value) {
        arbitrary_register(cx, operation, opcode, index, &constraint)?
    } else {
        assigned(cx, value)
            .ok_or_else(|| format!("operand {index} of {} has no register", opcode.name()))?
            .0
    };
    match &constraint {
        Type::Register(fixed) => register = selected(register, fixed.subregister)?,
        Type::Class(class) => {
            register = selected(register, class.subregister)?;
            if let Some(outer) = class.outer {
                register = outer.outer_register(register).ok_or("no outer register")?;
            }
        }
        _ => {}
    }
    selected(register, view)
}

/// The registers the instruction names, as it names them (Python `_named_registers`).
fn named_registers(cx: &Context, operation: OperationId) -> Res<SmallVec<[Register; 4]>> {
    let mut registers = SmallVec::new();
    let properties = properties_of(cx, operation)?;
    for (index, &operand) in cx.operation(operation).operands().iter().enumerate() {
        let Some(Type::Register(_) | Type::Class(_)) = properties
            .operand_constraints
            .get(index)
            .and_then(|c| c.as_ref())
        else {
            continue;
        };
        let Some(value) = cx.operand(operand).value else {
            continue;
        };
        if is_arbitrary(cx, value) {
            continue;
        }
        let Some((register, _)) = assigned(cx, value) else {
            continue;
        };
        let subregister = match properties.operand_constraints[index].as_ref() {
            Some(Type::Register(fixed)) => fixed.subregister,
            Some(Type::Class(class)) => class.subregister,
            _ => None,
        };
        registers.push(selected(register, subregister)?);
    }
    for &result in cx.operation(operation).results() {
        if let Some((register, subregister)) = assigned(cx, result) {
            registers.push(selected(register, subregister)?);
        }
    }
    Ok(registers)
}

/// An instruction naming AH, BH, CH or DH has no REX prefix, so none of its other registers may
/// need one (Python `_check_high_byte_encoding`).
fn check_high_byte_encoding(cx: &Context, operation: OperationId, opcode: Opcode) -> Res<()> {
    let registers = named_registers(cx, operation)?;
    if !registers.iter().any(|&r| CLS_GR8_ABCD_H.contains(r)) {
        return Ok(());
    }
    let general = [CLS_GR8, CLS_GR16, CLS_GR32, CLS_GR64];
    let no_rex = [
        CLS_GR8_NOREX,
        CLS_GR16_NOREX,
        CLS_GR32_NOREX,
        CLS_GR64_NOREX,
    ];
    for register in registers {
        if general.iter().any(|c| c.contains(register))
            && !no_rex.iter().any(|c| c.contains(register))
        {
            return Err(format!(
                "{} names a high-byte register and {}, which needs a REX prefix",
                opcode.name(),
                register.info().asm_name
            ));
        }
    }
    Ok(())
}

fn write_register(
    cx: &Context,
    operation: OperationId,
    opcode: Opcode,
    result: usize,
) -> Res<&'static str> {
    let value = *cx
        .operation(operation)
        .results()
        .get(result)
        .ok_or("no such result")?;
    let (register, mut subregister) = assigned(cx, value)
        .ok_or_else(|| format!("result {result} of {} has no register", opcode.name()))?;
    if opcode == SETCC32r {
        subregister = Some(sub_8bit);
    }
    att_register(selected(register, subregister)?)
}

fn immediate_suffix(relocation: Relocation) -> Option<&'static str> {
    Some(match relocation {
        Relocation::Absolute => "",
        Relocation::TpOff => "@TPOFF",
        Relocation::DtpOff => "@DTPOFF",
        _ => return None,
    })
}

fn rip_suffix(relocation: Relocation) -> Option<&'static str> {
    Some(match relocation {
        Relocation::RipRel => "",
        Relocation::GotPcRel => "@GOTPCREL",
        Relocation::GotTpOff => "@GOTTPOFF",
        Relocation::TlsGd => "@TLSGD",
        Relocation::TlsLd => "@TLSLD",
        Relocation::Tlvp => "@TLVP",
        Relocation::TlsDesc => "@tlsdesc",
        _ => return None,
    })
}

fn ccode_asmname(hardware: CondCode) -> &'static str {
    match hardware.0 {
        0x0 => "o",
        0x1 => "no",
        0x2 => "b",
        0x3 => "ae",
        0x4 => "e",
        0x5 => "ne",
        0x6 => "be",
        0x7 => "a",
        0x8 => "s",
        0x9 => "ns",
        0xA => "p",
        0xB => "np",
        0xC => "l",
        0xD => "ge",
        0xE => "le",
        _ => "g",
    }
}

fn signed(value: i64) -> String {
    format!("{value:+}")
}

/// Which control flow shape an operation has, for the emitter: machine instructions and the
/// generic `loop_infinite`.
fn shape_of(cx: &Context, operation: OperationId) -> Option<ControlFlow> {
    if let Some(opcode) = crate::x86::extension_analysis::opcode_of(cx, operation) {
        return Some(opcode.info().control_flow);
    }
    if cx.operation(operation).name == GenericOp::LoopInfinite.id() {
        return Some(ControlFlow::Always);
    }
    None
}

fn is_call(cx: &Context, operation: OperationId) -> bool {
    crate::x86::extension_analysis::opcode_of(cx, operation)
        .is_some_and(|o| o.info().has_trait(traits::IS_CALL))
}

fn block_targets(cx: &Context, block: BlockId) -> Vec<BlockId> {
    let Some(&terminator) = cx.block(block).operations().last() else {
        return Vec::new();
    };
    match shape_of(cx, terminator) {
        Some(
            ControlFlow::Jump
            | ControlFlow::Conditional
            | ControlFlow::ConditionalFixed
            | ControlFlow::Invoke
            | ControlFlow::Always
            | ControlFlow::Indirect
            | ControlFlow::AsmGoto,
        ) => cx
            .block(block)
            .outgoing()
            .iter()
            .map(|&e| cx.edge(e).dest)
            .collect(),
        _ => Vec::new(),
    }
}

/// The blocks some branch names, which are the ones that need a label (Python
/// `_referenced_blocks`).
fn referenced_blocks(
    cx: &Context,
    layout: &[BlockId],
    tail_jumps: &HashMap<BlockId, OperationId>,
) -> HashSet<BlockId> {
    let mut referenced = HashSet::default();
    for (index, &block) in layout.iter().enumerate() {
        let next = layout.get(index + 1).copied();
        let mut targets = block_targets(cx, block);
        if targets.is_empty() {
            continue;
        }
        let flow = shape_of(cx, *cx.block(block).operations().last().unwrap()).unwrap();
        if names_callee(flow) {
            targets.retain(|target| !tail_jumps.contains_key(target));
            if targets.is_empty() {
                continue;
            }
        }
        match flow {
            ControlFlow::Indirect => {
                referenced.extend(targets);
                continue;
            }
            ControlFlow::Jump | ControlFlow::Always => {
                if Some(targets[0]) != next {
                    referenced.insert(targets[0]);
                }
                continue;
            }
            ControlFlow::ConditionalFixed => {
                referenced.insert(targets[0]);
            }
            ControlFlow::Invoke => {
                // The call-site table names the landing pad wherever it is.
                referenced.insert(landing_block(cx, targets[1]));
            }
            ControlFlow::AsmGoto => {
                // The template names its indirect targets wherever they are.
                referenced.extend(targets[1..].iter().copied());
            }
            _ => {}
        }
        referenced.extend(targets.iter().copied().filter(|&t| Some(t) != next));
    }
    referenced
}

// ---------------------------------------------------------------------------------------------
// Inline assembly (Python `x86/inline_asm.py` `format_inline_asm`).

fn modifier_sub_register(modifier: &str) -> Option<SubRegIndex> {
    Some(match modifier {
        "b" => sub_8bit,
        "h" => sub_8bit_hi,
        "w" => sub_16bit,
        "k" => sub_32bit,
        _ => return None,
    })
}

/// The part of a 64-bit register `$N` prints, none for all of it: the modifier overrides the
/// register binding's default part.
fn operand_sub_register(
    default: Option<SubRegIndex>,
    modifier: Option<&str>,
) -> Res<Option<SubRegIndex>> {
    match modifier {
        None => Ok(default),
        Some("q") => Ok(None),
        Some(m) => modifier_sub_register(m)
            .map(Some)
            .ok_or_else(|| format!("inline asm operand modifier {m}")),
    }
}

/// The lines of the expanded template, the variants of its dialect chosen (AT&T, or with `intel`
/// the second); `operand(N, modifier)` renders `$N`. An Intel template switches the assembler's
/// dialect for its own lines: generated instructions outside it always use AT&T syntax.
pub(crate) fn format_inline_asm(
    template: &[u8],
    operand: &mut dyn FnMut(usize, Option<&str>) -> Res<ByteString>,
    unique_id: usize,
    intel: bool,
) -> Res<Vec<ByteString>> {
    let bytes = template;
    // The ASCII text of `bytes[from..to]`, which holds only digits or letters.
    let ascii = |from: usize, to: usize| std::str::from_utf8(&bytes[from..to]).unwrap_or_default();
    let mut pieces = ByteString::new();
    let mut position = 0;
    let selected = u32::from(intel);
    // Inside `$(att$|intel$)`: the variant the text belongs to.
    let mut variant: Option<u32> = None;
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] != b'$' || i + 1 >= bytes.len() {
            i += 1;
            continue;
        }
        let start = i;
        // What follows the dollar sign: (end, number, braced, modifier, dollar, marker)
        let next = bytes[i + 1];
        let mut number: Option<usize> = None;
        let mut braced: Option<&str> = None;
        let mut modifier: Option<&str> = None;
        let mut dollar = false;
        let mut marker: Option<u8> = None;
        let end;
        if next.is_ascii_digit() {
            let mut j = i + 1;
            while j < bytes.len() && bytes[j].is_ascii_digit() {
                j += 1;
            }
            number = Some(
                ascii(i + 1, j)
                    .parse()
                    .map_err(|_| "inline asm operand number")?,
            );
            end = j;
        } else if next == b'{' {
            let mut j = i + 2;
            while j < bytes.len() && bytes[j].is_ascii_digit() {
                j += 1;
            }
            let digits = ascii(i + 2, j);
            let mut m = None;
            let mut k = j;
            if k < bytes.len() && bytes[k] == b':' {
                let mut l = k + 1;
                while l < bytes.len() && bytes[l].is_ascii_alphabetic() {
                    l += 1;
                }
                if l > k + 1 {
                    m = Some(ascii(k + 1, l));
                    k = l;
                }
            }
            if k < bytes.len() && bytes[k] == b'}' {
                braced = Some(digits);
                modifier = m;
                end = k + 1;
            } else {
                i += 1;
                continue;
            }
        } else if next == b'$' {
            dollar = true;
            end = i + 2;
        } else if matches!(next, b'(' | b'|' | b')') {
            marker = Some(next);
            end = i + 2;
        } else {
            i += 1;
            continue;
        }
        if variant.is_none_or(|v| v == selected) {
            pieces.push_bytes(&bytes[position..start]);
        }
        position = end;
        i = end;
        if let Some(marker) = marker {
            variant = match marker {
                b'(' => Some(0),
                b'|' => Some(variant.unwrap_or(0) + 1),
                _ => None,
            };
            continue;
        }
        if variant.is_some_and(|v| v != selected) {
            continue;
        }
        if dollar {
            if !intel {
                pieces.push('$');
            }
        } else if let Some(number) = number {
            pieces.push_bytes(&operand(number, None)?);
        } else if let Some(digits) = braced.filter(|d| !d.is_empty()) {
            pieces.push_bytes(&operand(
                digits.parse().map_err(|_| "inline asm operand number")?,
                modifier,
            )?);
        } else {
            match modifier {
                Some("uid") => pieces.push_str(&unique_id.to_string()),
                Some("comment") => pieces.push('#'),
                Some("private") => pieces.push_str(".L"),
                other => return Err(format!("inline asm template ${{:{}}}", other.unwrap_or(""))),
            }
        }
    }
    if variant.is_none_or(|v| v == selected) {
        pieces.push_bytes(&bytes[position..]);
    }
    let mut lines = Vec::new();
    if intel {
        lines.push(ByteString::from(".intel_syntax noprefix"));
    }
    lines.extend(
        pieces
            .split(|&c| c == b'\n')
            .map(ByteStrExt::trim_text)
            .filter(|l| !l.is_empty())
            .map(ByteString::from),
    );
    if intel {
        lines.push(ByteString::from(".att_syntax prefix"));
    }
    Ok(lines)
}

// ---------------------------------------------------------------------------------------------

impl<'a> Emitter<'a> {
    fn symbol_name(&self, name: &[u8]) -> ByteString {
        self.symbols.symbol_name(self.format, name)
    }

    fn block_label(&self, block: BlockId) -> Res<&str> {
        self.block_labels
            .get(&block)
            .map(String::as_str)
            .ok_or_else(|| {
                format!(
                    "block {} has no label",
                    self.cx.block(block).label.escaped()
                )
            })
    }

    fn edge_target(&self, edge: EdgeId) -> Target {
        match self.bridges.iter().position(|&(e, _)| e == edge) {
            Some(index) => Target::Bridge(index),
            None => Target::Block(self.cx.edge(edge).dest),
        }
    }

    fn target_label(&self, target: Target) -> Res<&str> {
        match target {
            Target::Block(block) => self.block_label(block),
            Target::Bridge(index) => Ok(&self.bridges[index].1),
        }
    }

    /// A branch to a tail jump spells the callee exactly as the jump does.
    fn jump_target(&self, target: Target) -> Res<ByteString> {
        if let Target::Block(block) = target
            && let Some(&jump) = self.tail_jumps.get(&block)
        {
            return self.call_target_op(jump, TAILJMPd64, "dst");
        }
        Ok(self.target_label(target)?.into())
    }

    fn jump_table_label(&self, number: usize) -> ByteString {
        jump_table_label(
            self.format,
            self.function_number,
            self.function_name,
            number,
        )
    }

    fn block_address_label(&self, label: &str) -> ByteString {
        let symbol = format!(
            "blockaddress(@{}, %{label})",
            crate::mir_print::format_name(self.function_name)
        );
        block_address_assembly_label(self.format, symbol.as_bytes())
            .expect("a block address symbol splits")
    }

    // ---- operand text

    fn immediate_op(
        &self,
        operation: OperationId,
        opcode: Opcode,
        name: &str,
        result: &mut ByteString,
    ) -> Res<()> {
        use std::fmt::Write;
        result.clear();
        match field(self.cx, operation, opcode, name)? {
            PropValue::Address(constant) => {
                let suffix =
                    immediate_suffix(constant.relocation).ok_or("an immediate relocation")?;
                let AddressTarget::Symbol(symbol) = &constant.target else {
                    return Err("an immediate that is not a symbol".into());
                };
                bwrite!(result, "${}{}", self.symbol_name(symbol), suffix);
                if constant.offset != 0 {
                    result.push_str(&signed(constant.offset));
                }
                Ok(())
            }
            PropValue::Int(value) => {
                write!(result, "${value}").unwrap();
                Ok(())
            }
            _ => Err(format!(
                "immediate {name} of {} is not a number",
                opcode.name()
            )),
        }
    }

    fn call_target_op(
        &self,
        operation: OperationId,
        opcode: Opcode,
        name: &str,
    ) -> Res<ByteString> {
        let PropValue::Address(constant) = field(self.cx, operation, opcode, name)? else {
            return Err("a call target that is no address".into());
        };
        let AddressTarget::Symbol(symbol) = &constant.target else {
            return Err("a call target that is no symbol".into());
        };
        let mut result = self.symbol_name(symbol);
        match constant.relocation {
            // The branch displacement is pc-relative by construction; the assembler picks the
            // relocation (or resolves the target locally).
            Relocation::RipRel => {}
            Relocation::Plt => result.push_str(self.format.plt_suffix),
            other => {
                return Err(format!(
                    "Unsupported/invalid call relocation {}",
                    other.name()
                ));
            }
        }
        if constant.offset != 0 {
            result.push_str(&signed(constant.offset));
        }
        Ok(result)
    }

    fn address_op(&self, operation: OperationId, opcode: Opcode, name: &str) -> Res<ByteString> {
        let PropValue::Mem(props) = field(self.cx, operation, opcode, name)? else {
            return Err(format!("{name} of {} is not an address", opcode.name()));
        };
        self.address_text(operation, opcode, props, false)
    }

    fn address_text(
        &self,
        operation: OperationId,
        opcode: Opcode,
        props: &AddressProps,
        intel: bool,
    ) -> Res<ByteString> {
        let mut result = ByteString::new();
        let mut base_reg: Option<&str> = None;
        if let Some(address) = &props.address {
            match &address.target {
                AddressTarget::Symbol(_) | AddressTarget::JumpTable(_) => {
                    match &address.target {
                        AddressTarget::JumpTable(table) => {
                            if !matches!(
                                address.relocation,
                                Relocation::RipRel | Relocation::Absolute
                            ) {
                                return Err("a jump table without a RIP-relative reference".into());
                            }
                            // The table's number is its position in block order, the order the
                            // data below is written in.
                            let Some(number) = self.jump_tables.iter().position(|key| key == table)
                            else {
                                return Err("a reference to a jump table no block owns".into());
                            };
                            result = self.jump_table_label(number);
                        }
                        AddressTarget::Symbol(symbol) => result = self.symbol_name(symbol),
                        _ => unreachable!(),
                    }
                    if let Some(suffix) = immediate_suffix(address.relocation) {
                        result.push_str(suffix);
                    } else if let Some(suffix) = rip_suffix(address.relocation) {
                        base_reg = Some("%rip");
                        result.push_str(suffix);
                    } else {
                        return Err(format!(
                            "Unsupported/invalid relocation {}",
                            address.relocation.name()
                        ));
                    }
                }
                AddressTarget::None => {
                    if address.relocation != Relocation::Absolute {
                        return Err("a relocation without a symbol".into());
                    }
                }
                AddressTarget::FrameSlot(slot) => {
                    return Err(format!(
                        "the frame slot {} is still an address",
                        slot.escaped()
                    ));
                }
            }
            if address.offset != 0 {
                if result.is_empty() {
                    result = address.offset.to_string().into();
                } else {
                    result.push_str(&signed(address.offset));
                }
            }
        }
        let (base, index) = (props.base, props.index);
        if intel {
            let reg = |number: i32| -> Res<&str> {
                Ok(
                    operand_register(self.cx, operation, opcode, number as usize, None)?
                        .info()
                        .asm_name,
                )
            };
            let mut terms = Vec::new();
            if let Some(base) = base_reg {
                terms.push(ByteString::from(base.trim_start_matches('%')));
            } else if base >= 0 {
                terms.push(reg(base)?.into());
            }
            if index >= 0 {
                let mut term = ByteString::from(reg(index)?);
                if props.scale > 0 {
                    term.push_str(&format!("*{}", 1u32 << props.scale));
                }
                terms.push(term);
            }
            if !result.is_empty() {
                terms.push(result);
            }
            let mut text = ByteString::new();
            if let Some(segment) = props.segment {
                text.push_str(segment.name());
                text.push(':');
            }
            text.push('[');
            if terms.is_empty() {
                text.push('0');
            }
            for (i, term) in terms.iter().enumerate() {
                if i != 0 {
                    text.push_str(" + ");
                }
                text.push_bytes(term);
            }
            text.push(']');
            return Ok(text);
        }
        let absolute = base_reg.is_none() && base < 0 && index < 0;
        if absolute && result.is_empty() {
            result = "0".into();
        }
        if let Some(segment) = props.segment {
            result = bformat!("%{}:{}", segment.name(), result);
        }
        if absolute {
            return Ok(result);
        }
        result.push('(');
        if let Some(reg) = base_reg {
            if base != -1 {
                return Err("a RIP-relative address with a base register".into());
            }
            result.push_str(reg);
        } else if base >= 0 {
            result.push_str(att_register(operand_register(
                self.cx,
                operation,
                opcode,
                base as usize,
                None,
            )?)?);
        }
        if index >= 0 {
            result.push(',');
            result.push_str(att_register(operand_register(
                self.cx,
                operation,
                opcode,
                index as usize,
                None,
            )?)?);
            if props.scale > 0 {
                result.push_str(&format!(",{}", 1u32 << props.scale));
            }
        }
        result.push(')');
        Ok(result)
    }

    // ---- operations

    fn emit_operation(&mut self, operation: OperationId, next_block: Option<BlockId>) -> Res<()> {
        let cx = self.cx;
        let machine = crate::x86::extension_analysis::opcode_of(cx, operation);
        let flow = shape_of(cx, operation);
        if machine.is_none() && flow.is_none() {
            // ARBITRARY and the markers emit no code; anything else generic was never lowered.
            if cx.operation(operation).name == GenericOp::Arbitrary.id()
                || cx.operation(operation).name == GenericOp::ArbitraryState.id()
                || cx.has_trait(operation, &Trait::NoCode)
            {
                return Ok(());
            }
            return Err(format!(
                "Unlowered operation: {}",
                cx.operation_name(operation).name
            ));
        }
        if cx.has_trait(operation, &Trait::NoCode) {
            return Ok(());
        }
        let shape = flow.unwrap_or(ControlFlow::None);
        let block = cx
            .operation(operation)
            .block
            .expect("an operation in a block");
        let edges = cx.block(block).outgoing();
        if let Some(prefix) = self.plan.before.get(&operation) {
            self.out.push_str(&format!("\t{prefix}\n"));
        }
        if cx.block(block).operations().last() == Some(&operation) {
            for edge in edges {
                if self.bridges.iter().any(|(e, _)| e == edge) && self.cfi.is_some() {
                    self.out.push_str("\t.cfi_remember_state\n");
                }
            }
        }
        // An unconditional jump to the block we are about to emit is a no-op.
        let jump = (shape == ControlFlow::Jump).then(|| self.edge_target(edges[0]));
        if jump.is_some_and(|target| target.is(next_block)) {
            return Ok(());
        }
        // A loop's way out that is never taken is only the jump onwards.
        if shape == ControlFlow::Always {
            let target = self.edge_target(edges[0]);
            if !target.is(next_block) {
                let label = self.target_label(target)?;
                self.out.push_str(&format!("\tjmp\t{label}\n"));
            }
            return Ok(());
        }
        if shape == ControlFlow::Conditional {
            let opcode = machine.ok_or("a conditional that is no instruction")?;
            let PropValue::Cond(condition) = field(cx, operation, opcode, "cond")? else {
                return Err("a conditional without condition".into());
            };
            let block = cx.operation(operation).block.ok_or("a placed terminator")?;
            let probabilities = crate::mir::successor_probabilities(cx, block);
            let prefer_not_taken = probabilities.is_some_and(|p| p.len() > 1 && p[1] > p[0]);
            return self.emit_conditional(
                *condition,
                self.edge_target(edges[0]),
                self.edge_target(edges[1]),
                next_block,
                prefer_not_taken,
            );
        }
        let opcode = machine.ok_or("an operation without instruction")?;
        if opcode == INLINEASM {
            return self.emit_inline_asm(operation, &[]);
        }
        if opcode == STACK_PROBE_FIXED || opcode == STACK_PROBE_DYNAMIC {
            return self.emit_stack_probe(operation, opcode);
        }
        if opcode == INLINEASM_BR {
            // A fall-through target may have no label.
            let labels: Vec<Option<String>> = edges
                .iter()
                .map(|&edge| {
                    self.target_label(self.edge_target(edge))
                        .ok()
                        .map(str::to_string)
                })
                .collect();
            self.emit_inline_asm(operation, &labels)?;
            // Running to its end, the template continues at its default target.
            let target = self.edge_target(edges[0]);
            if !target.is(next_block) {
                let label = self.target_label(target)?;
                self.out.push_str(&format!("\tjmp\t{label}\n"));
            }
            return Ok(());
        }

        check_high_byte_encoding(cx, operation, opcode)?;
        if let Some(Target::Block(target)) = jump
            && let Some(&jump) = self.tail_jumps.get(&target)
        {
            if !self.uncounted.contains(&target) {
                for probe in &cx.block(target).properties.pseudo_probes.0 {
                    self.emit_pseudo_probe(probe);
                }
                if let Some(probe) = crate::mir::pseudo_probe::call_probe(cx, jump) {
                    self.emit_pseudo_probe(probe);
                }
            }
        } else if let Some(probe) = crate::mir::pseudo_probe::call_probe(cx, operation)
            && !self.uncounted.contains(&block)
        {
            self.emit_pseudo_probe(probe);
        }
        let invoke_begin = self.begin_call_site(operation)?;
        self.out.push('\t');
        let info = opcode.info();
        let planned = self.plan.templates.contains_key(&operation);
        let program_text;
        let template: &str = if let Some(template) = self.plan.templates.get(&operation) {
            template
        } else if let Some(program) = self.expression_program(operation, opcode)? {
            program_text = super::fp80::expression_assembly(&program, None, false, false)?;
            &program_text
        } else {
            let mut template = (!info.asm.is_empty()).then_some(info.asm);
            if template.is_none() && self.avx {
                template = avx_pseudo_template(opcode);
            }
            if template.is_none() && self.rtlib_use_got {
                template = got_pseudo_template(opcode);
            }
            if template.is_none() {
                template = pseudo_template(opcode);
            }
            template.ok_or_else(|| format!("Unlowered operation: {}", opcode.name()))?
        };
        let mut asmstring = std::mem::take(&mut self.instruction);
        let mut spare = std::mem::take(&mut self.spare);
        let mut immediate = std::mem::take(&mut self.immediate);
        asmstring.clear();
        if info.has_trait(traits::LOCK_PREFIX) {
            asmstring.push_str("lock\t");
        }
        att_asmstring(template, &mut asmstring);
        // Build the operand representations.
        for spec in info.operands() {
            let name = spec.name();
            if name.is_empty() {
                continue;
            }
            let owned;
            let text: &[u8] = match spec {
                OperandSpec::Address { .. } => {
                    owned = self.address_op(operation, opcode, name)?;
                    &owned
                }
                OperandSpec::BranchTarget { .. } => {
                    if !matches!(
                        shape,
                        ControlFlow::Jump
                            | ControlFlow::Conditional
                            | ControlFlow::ConditionalFixed
                    ) {
                        return Err(format!(
                            "{} names a branch target without branching",
                            opcode.name()
                        ));
                    }
                    if names_callee(shape) {
                        owned = self.jump_target(Target::Block(cx.edge(edges[0]).dest))?;
                        &owned
                    } else {
                        self.block_label(cx.edge(edges[0]).dest)?.as_bytes()
                    }
                }
                OperandSpec::CallTarget { .. } => {
                    owned = self.call_target_op(operation, opcode, name)?;
                    &owned
                }
                OperandSpec::Immediate { rounding: true, .. } => {
                    match field(cx, operation, opcode, name)? {
                        PropValue::Int(0) => b"{rn-sae}",
                        PropValue::Int(1) => b"{rd-sae}",
                        PropValue::Int(2) => b"{ru-sae}",
                        PropValue::Int(3) => b"{rz-sae}",
                        _ => return Err(format!("{} without a rounding mode", opcode.name())),
                    }
                }
                OperandSpec::Immediate { .. } => {
                    self.immediate_op(operation, opcode, name, &mut immediate)?;
                    &immediate
                }
                OperandSpec::ConditionCode { .. } => {
                    let PropValue::Cond(condition) = field(cx, operation, opcode, name)? else {
                        return Err("a condition code operand without condition".into());
                    };
                    // Only a branch can test the parity flag besides (emit_conditional()).
                    if condition.needs_parity() {
                        return Err(format!(
                            "{} on {}",
                            opcode.name(),
                            condition.name().unwrap_or("a condition")
                        ));
                    }
                    ccode_asmname(condition.hardware()).as_bytes()
                }
                OperandSpec::ReadRegister { operand, .. } => att_register(operand_register(
                    cx,
                    operation,
                    opcode,
                    usize::from(*operand),
                    None,
                )?)?
                .as_bytes(),
                OperandSpec::WriteRegister { result, .. } => {
                    write_register(cx, operation, opcode, usize::from(*result))?.as_bytes()
                }
                _ => {
                    return Err(format!(
                        "No emit code for operand {name} of {}",
                        opcode.name()
                    ));
                }
            };
            substitute(&mut asmstring, &mut spare, name.as_bytes(), text);
        }
        self.spare = spare;
        self.immediate = immediate;
        if crate::x86::fp80_opcodes::is_expression(opcode) || planned {
            // Input registers are variadic; addresses append only state operands. Descending
            // indices avoid replacing input1 inside input10.
            let count = cx.operation(operation).operands().len();
            for index in (1..count).rev() {
                if operand_constraint(cx, operation, index).is_ok() {
                    let text = att_register(operand_register(cx, operation, opcode, index, None)?)?;
                    asmstring = asmstring
                        .replace_bytes(format!("$input{index}").as_bytes(), text.as_bytes());
                }
            }
        }
        if asmstring.contains_slice(b"$fpresult") {
            // The results the table lacks of the x87 call pseudos: `fpresult<N>` is result
            // N + 1, in an XMM register.
            for number in 0..10 {
                let name = format!("$fpresult{number}");
                if asmstring.contains_slice(name.as_bytes()) {
                    let text = write_register(cx, operation, opcode, number + 1)?;
                    asmstring = asmstring.replace_bytes(name.as_bytes(), text.as_bytes());
                }
            }
        }
        if GUARDED_DIVISIONS.contains(&opcode) {
            // One modeled full-width divisor is read through both register views.
            let divisor = opcode
                .info()
                .operands()
                .iter()
                .find_map(|spec| match *spec {
                    OperandSpec::ReadRegister {
                        name: "src1",
                        operand,
                        ..
                    } => Some(usize::from(operand)),
                    _ => None,
                })
                .ok_or("a guarded division without src1")?;
            let text = att_register(operand_register(
                cx,
                operation,
                opcode,
                divisor,
                Some(sub_32bit),
            )?)?;
            asmstring = asmstring.replace_bytes(b"$divisor32", text.as_bytes());
        }
        if opcode == TLS_desc64 {
            let PropValue::Mem(props) = field(cx, operation, opcode, "sym")? else {
                return Err("TLS_desc64 without sym".into());
            };
            let Some(ConstantAddress {
                target: AddressTarget::Symbol(symbol),
                ..
            }) = &props.address
            else {
                return Err("TLS_desc64 without a symbol".into());
            };
            let tlscall = bformat!("{}@tlscall", self.symbol_name(symbol));
            asmstring = asmstring.replace_bytes(b"$tlscall", &tlscall);
        }
        self.out.push_bytes(&asmstring);
        self.instruction = asmstring;
        self.out.push('\n');
        if let Some(begin) = invoke_begin {
            self.end_call_site(operation, &begin)?;
        }

        // An invoke continues at its normal successor; nothing jumps to the landing pad, the
        // unwinder lands there.
        if shape == ControlFlow::Invoke {
            let target = self.edge_target(edges[0]);
            if !target.is(next_block) {
                let label = self.target_label(target)?;
                self.out.push_str(&format!("\tjmp\t{label}\n"));
            }
        }
        // Conditional branches encode the taken target; the other edge falls through.
        if shape == ControlFlow::ConditionalFixed {
            let target = self.edge_target(edges[1]);
            if !target.is(next_block) {
                let label = self.target_label(target)?;
                self.out.push_str(&format!("\tjmp\t{label}\n"));
            }
        }
        Ok(())
    }

    /// The program of a fused x87 expression.
    fn expression_program(&self, operation: OperationId, opcode: Opcode) -> Res<Option<String>> {
        if !crate::x86::fp80_opcodes::is_expression(opcode) {
            return Ok(None);
        }
        match field(self.cx, operation, opcode, "program")? {
            PropValue::Template(program) => Ok(Some(program.to_text())),
            _ => Err("an x87 expression without program".into()),
        }
    }

    /// `labels`: those of the destinations of an `INLINEASM_BR`'s edges, as emission has them.
    fn emit_inline_asm(&mut self, operation: OperationId, labels: &[Option<String>]) -> Res<()> {
        let cx = self.cx;
        let mut template = None;
        let mut asm = None;
        for value in properties_of(cx, operation)?.fields() {
            match value {
                PropValue::Template(t) => template = Some(t),
                PropValue::Asm(a) => asm = Some(a),
                _ => {}
            }
        }
        let (template, asm) = template.zip(asm).ok_or("INLINEASM without template")?;
        self.inline_asm_count += 1;
        self.out.push_str("\t#APP\n");
        let unique = self.function_number * 1000 + self.inline_asm_count;
        let (symbols, format) = (&self.symbols, self.format);
        let mut render = |number: usize, modifier: Option<&str>| -> Res<ByteString> {
            let Some(entry) = asm.entries.get(number) else {
                return Err(format!("inline asm template refers to operand {number}"));
            };
            if entry.kind == AsmOperandKind::FlagOutput {
                return Err(format!(
                    "inline asm template refers to flag output {number}"
                ));
            }
            if entry.kind == AsmOperandKind::Label {
                // The block the edge leads to, as far as emission has it.
                let label = labels
                    .get(entry.index as usize)
                    .cloned()
                    .flatten()
                    .ok_or("an inline asm label without its block's label")?;
                if !matches!(modifier, None | Some("l")) {
                    return Err(format!(
                        "inline asm modifier {} of a label",
                        modifier.unwrap_or_default()
                    ));
                }
                return Ok(label.into());
            }
            inline_asm_operand(
                self,
                operation,
                entry,
                modifier,
                &|name| symbols.symbol_name(format, name),
                asm.intel_dialect,
                (self.function_name, template),
            )
        };
        for line in format_inline_asm(template, &mut render, unique, asm.intel_dialect)? {
            self.out.push('\t');
            self.out.push_bytes(&line);
            self.out.push('\n');
        }
        self.out.push_str("\t#NO_APP\n");
        // Keep every read adjacent to the opaque flags producer. Both SETcc and MOVZX leave the
        // flags intact for any other outputs from this template.
        for entry in &asm.entries {
            if entry.kind != AsmOperandKind::FlagOutput {
                continue;
            }
            let condition = entry.condition.ok_or("a flag output without condition")?;
            let register = inline_asm_register(cx, operation, entry)?;
            let low = register
                .recursive_sub_register(sub_8bit)
                .ok_or("a flag output without a byte register")?;
            let byte = att_register(low)?;
            self.out
                .push_str(&format!("\tset{}\t{byte}\n", ccode_asmname(condition)));
            if entry.bits > 8 {
                let wide = register
                    .recursive_sub_register(sub_32bit)
                    .ok_or("a flag output without a 32-bit register")?;
                self.out
                    .push_str(&format!("\tmovzbl\t{byte}, {}\n", att_register(wide)?));
            }
        }
        Ok(())
    }

    // ---- call sites

    fn call_site_label(&mut self) -> String {
        self.labels += 1;
        let label = self
            .format
            .private_label(&format!("eh{}_{}", self.function_number, self.labels));
        self.out.push_str(&format!("{label}:\n"));
        label
    }

    /// Label the start of an invoke's call; note a call that may throw between invokes.
    fn begin_call_site(&mut self, operation: OperationId) -> Res<Option<String>> {
        if self.lsda.is_none() {
            return Ok(None);
        }
        if !is_invoke(self.cx, operation) {
            if is_call(self.cx, operation) && !self.cannot_unwind(operation)? {
                self.gap_has_call = true;
            }
            return Ok(None);
        }
        let begin = self.call_site_label();
        if self.gap_has_call {
            let gap = CallSite {
                begin: self.gap_start.clone(),
                end: begin.clone(),
                pad: None,
                action: 0,
            };
            add_call_site(&mut self.call_sites, gap);
        }
        Ok(Some(begin))
    }

    /// Whether `call` names a function declared `nounwind`. An indirect call, a runtime function
    /// without a declaration and `_Unwind_Resume`, which unwinds this very frame again, may all
    /// unwind.
    fn cannot_unwind(&self, call: OperationId) -> Res<bool> {
        let opcode = crate::x86::extension_analysis::opcode_of(self.cx, call)
            .ok_or("a call without an opcode")?;
        let Some(name) = opcode.info().operands().iter().find_map(|spec| match spec {
            OperandSpec::CallTarget { name } => Some(name),
            _ => None,
        }) else {
            return Ok(false);
        };
        let PropValue::Address(target) = field(self.cx, call, opcode, name)? else {
            return Err("a call target that is no address".into());
        };
        let AddressTarget::Symbol(symbol) = &target.target else {
            return Ok(false);
        };
        let Some(data) = self.data else {
            return Ok(false);
        };
        let Some(callee) = crate::isel::calls::declared_function(data, symbol) else {
            return Ok(false);
        };
        let attributes =
            crate::llvm_analysis::branch_probability::function_attributes(data, callee)
                .map_err(|error| format!("{error:?}"))?;
        Ok(attributes.iter().any(|a| a.is_flag("nounwind")))
    }

    fn end_call_site(&mut self, operation: OperationId, begin: &str) -> Res<()> {
        let end = self.call_site_label();
        let block = self
            .cx
            .operation(operation)
            .block
            .expect("an operation in a block");
        let pad = self.cx.edge(self.cx.block(block).outgoing()[1]).dest;
        let action = self.lsda.as_ref().and_then(|l| l.action(pad));
        let label = match action {
            None => None,
            Some(_) => Some(self.block_label(landing_block(self.cx, pad))?.to_string()),
        };
        let site = CallSite {
            begin: begin.to_string(),
            end: end.clone(),
            pad: label,
            action: action.unwrap_or(0),
        };
        add_call_site(&mut self.call_sites, site);
        self.gap_start = end;
        self.gap_has_call = false;
        Ok(())
    }

    // ---- control flow

    /// A branch on `condition`, using whichever target comes next as the fall through: when that
    /// is the taken one, branch on the opposite condition to the other target instead. If
    /// neither target follows, branch directly to the more probable target and put the jump on
    /// the less probable path.
    fn emit_conditional(
        &mut self,
        condition: CondCode,
        mut taken: Target,
        mut not_taken: Target,
        next_block: Option<BlockId>,
        prefer_not_taken: bool,
    ) -> Res<()> {
        if taken == not_taken {
            // Both edges lead to the same place, for instance after forwarding.
            if !taken.is(next_block) {
                let label = self.jump_target(taken)?;
                bwrite!(&mut self.out, "\tjmp\t{}\n", label);
            }
            return Ok(());
        }
        let mut condition = condition;
        if taken.is(next_block) || (!not_taken.is(next_block) && prefer_not_taken) {
            condition = CondCode(condition.0 ^ CondCode::NEGATED);
            std::mem::swap(&mut taken, &mut not_taken);
        }
        let hardware = ccode_asmname(condition.hardware());
        if !condition.needs_parity() {
            let label = self.jump_target(taken)?;
            bwrite!(&mut self.out, "\tj{}\t{}\n", hardware, label);
        } else if condition.is_negated() {
            // Taken for an unordered pair as well: the rest or PF=1. Test the ordinary
            // comparison first so it can bypass the parity test.
            let label = self.jump_target(taken)?;
            bwrite!(
                &mut self.out,
                "\tj{}\t{}\n\tjp\t{}\n",
                hardware,
                label,
                label
            );
        } else {
            // Both the ordinary comparison and PF=0 must hold. A failed comparison bypasses the
            // parity test, including for nonzero row guards. The fall-through target may have
            // no label; use a local one.
            let opposite = ccode_asmname(CondCode(condition.0 ^ CondCode::NEGATED).hardware());
            let falls = not_taken.is(next_block);
            let target = if falls {
                "1f".into()
            } else {
                self.jump_target(not_taken)?
            };
            let label = self.jump_target(taken)?;
            bwrite!(
                &mut self.out,
                "\tj{}\t{}\n\tjnp\t{}\n",
                opposite,
                target,
                label
            );
            if falls {
                self.out.push_str("1:\n");
            }
        }
        if !not_taken.is(next_block) {
            let label = self.jump_target(not_taken)?;
            bwrite!(&mut self.out, "\tjmp\t{}\n", label);
        }
        Ok(())
    }

    /// The loops of `STACK_PROBE_FIXED` and `STACK_PROBE_DYNAMIC`.
    fn emit_stack_probe(&mut self, operation: OperationId, opcode: Opcode) -> Res<()> {
        let cx = self.cx;
        let property = |name| match field(cx, operation, opcode, name)? {
            PropValue::Int(value) => Ok(*value as i64),
            _ => Err(format!("{} without its {name}", opcode.name())),
        };
        let step = property("step")?;
        if opcode == STACK_PROBE_FIXED {
            let size = property("size")?;
            let tail = size % step;
            let cfa = self.function.frame_size as i64 + 8;
            let rsp_cfa = self.cfi.is_some() && !self.has_frame_pointer;
            self.out
                .push_str(&format!("\tleaq\t-{}(%rsp), %r11\n", size - tail));
            if rsp_cfa {
                self.out
                    .push_str(&format!("\t.cfi_def_cfa %r11, {}\n", cfa - tail));
            }
            self.out.push_str(&format!(
                "1:\n\tsubq\t${step}, %rsp\n\tmovq\t$0, (%rsp)\n\tcmpq\t%r11, %rsp\n\tjne\t1b\n"
            ));
            if tail != 0 {
                self.out.push_str(&format!("\tsubq\t${tail}, %rsp\n"));
            }
            if rsp_cfa {
                self.out.push_str(&format!("\t.cfi_def_cfa %rsp, {cfa}\n"));
            }
            return Ok(());
        }
        let target = att_register(operand_register(cx, operation, opcode, 1, None)?)?;
        let scratch = write_register(cx, operation, opcode, 1)?;
        self.out.push_str(&format!(
            // Close any short, unprobed tail from the previous allocation.
            "\tcmpq\t%rsp, {target}\n\tje\t3f\n\ttestb\t$0, (%rsp)\n\
             1:\n\tleaq\t-{step}(%rsp), {scratch}\n\
             \tcmpq\t{target}, {scratch}\n\tjbe\t2f\n\
             \tmovq\t{scratch}, %rsp\n\tmovq\t$0, (%rsp)\n\tjmp\t1b\n\
             2:\n\tmovq\t{target}, %rsp\n\tmovq\t$0, (%rsp)\n3:\n"
        ));
        Ok(())
    }

    fn emit_cfi(&mut self, directives: &[CfiDirective]) {
        for directive in directives {
            self.out.push('\t');
            self.out.push_str(&directive.assembly(register_name));
            self.out.push('\n');
        }
    }

    /// Emit `count` blocks from `layout[start]`, a loop that block layout marked, behind a
    /// `.p2align` whose maximum skip pads exactly where the loop's estimated bytes, up to its last
    /// branch back to the first block, would otherwise take one more fetch line than they need:
    /// the assembler knows where the loop begins, layout does not (Python `_emit_line_run`).
    ///
    /// A run of S bytes starting at offset o of a line takes one more line than ceil(S / line)
    /// when o is more than line - ((S - 1) % line + 1), that is, when padding to the next line
    /// takes at most (S - 1) % line bytes.
    fn emit_line_run(
        &mut self,
        layout: &[BlockId],
        entry: usize,
        start: usize,
        count: usize,
    ) -> Res<()> {
        let out = std::mem::take(&mut self.out);
        let mut emitted = Ok(());
        let mut prefix_end = 0;
        for index in entry..start + count {
            if index == start {
                prefix_end = self.out.len();
            }
            emitted = self.emit_block(layout[index], layout.get(index + 1).copied());
            if emitted.is_err() {
                break;
            }
        }
        let mut prefix = std::mem::replace(&mut self.out, out);
        emitted?;
        let text = prefix.split_off(prefix_end);
        let alignment = self.cx.block(layout[start]).properties.alignment;
        // The first block's own alignment directive comes first, unless it has none.
        let (mut head, mut body) = split_alignment(alignment, text);
        let first = layout[start];
        let label = self.block_labels.get(&first).cloned();
        let size = estimated_length(cycle_text(&body, label.as_deref()));
        if let Some(size) = size
            && (alignment as usize) < size
            && size <= FETCH_LINE * LINE_RUN_LINES
        {
            let skip = (size - 1) % FETCH_LINE;
            // Behind the block's own alignment the directive pads in multiples of it, so
            // `reach` is the most it can add.
            let reach = skip - skip % alignment as usize;
            if skip != 0 {
                let entry_alignment = self.cx.block(layout[entry]).properties.alignment;
                if let Some(relocated) =
                    align_line_run_prefix(&prefix, entry_alignment, alignment, size)
                {
                    prefix = relocated;
                } else if self.line_run_entry_jump != 0 && reach == 0 {
                    // The directive could never pad: neither it nor the jump.
                } else if self.line_run_entry_jump < 0
                    && start != 0
                    && alignment != 1
                    && self.falls_into_line_run(layout[start - 1], first)
                {
                    // A fall-through entry keeps only the row's own alignment.
                } else {
                    let previous = start.checked_sub(1).map(|i| layout[i]);
                    // A row without an alignment of its own pads only where it would cross a
                    // line, by at most `skip` bytes, and mostly not at all: a jump would mostly
                    // go to the next instruction.
                    if previous.is_none_or(|previous| self.falls_into_line_run(previous, first))
                        && alignment != 1
                        && reach as i64 >= self.line_run_entry_jump
                    {
                        // Preserve the alignment, but skip all its padding on the entry edge.
                        // The rest of the loop already branches here.
                        let label = match &label {
                            Some(label) => label.clone(),
                            None => {
                                let name = self
                                    .format
                                    .private_label(&format!("BB{}_{start}", self.function_number));
                                body.insert_bytes(0, format!("{name}:\n").as_bytes());
                                name
                            }
                        };
                        prefix.push_str(&format!("\tjmp\t{label}\n"));
                    }
                    head.push_str(&format!("\t.p2align\t{},,{skip}\n", FETCH_LINE.ilog2()));
                }
            }
        }
        self.out.push_bytes(&prefix);
        self.out.push_bytes(&head);
        self.out.push_bytes(&body);
        Ok(())
    }

    /// Map each emission start to the first block and length of its line run (Python
    /// `_line_run_entries`).
    fn line_run_entries(
        &self,
        layout: &[BlockId],
        lengths: &HashMap<BlockId, usize>,
    ) -> HashMap<usize, (usize, usize)> {
        let mut runs = HashMap::default();
        let mut end = 0;
        for (start, &block) in layout.iter().enumerate() {
            let count = lengths.get(&block).copied().unwrap_or(0);
            if start < end || count == 0 {
                continue;
            }
            let mut entry = start;
            // Let a prefix of up to three blocks share the row's fetch lines if control already
            // branches to its entry.
            let lowest = end.max(start.saturating_sub(3)).max(1);
            let mut previous = start;
            while previous > lowest {
                previous -= 1;
                if !self.falls_into_line_run(layout[previous], layout[previous + 1]) {
                    break;
                }
                if !self.falls_into_line_run(layout[previous - 1], layout[previous]) {
                    entry = previous;
                    break;
                }
            }
            end = (start + count).min(layout.len());
            runs.insert(entry, (start, end - start));
        }
        runs
    }

    /// Whether `source` enters `dest`, placed right after it, without a jump (Python
    /// `_falls_into_line_run`): an x87 bridge edge goes elsewhere first.
    fn falls_into_line_run(&self, source: BlockId, dest: BlockId) -> bool {
        self.cx
            .block(source)
            .outgoing()
            .iter()
            .enumerate()
            .any(|(index, &edge)| {
                self.cx.edge(edge).dest == dest
                    && !self.bridges.iter().any(|(e, _)| *e == edge)
                    && crate::scheduler::block_layout::can_fall_through(self.cx, source, index)
            })
    }

    fn emit_block(&mut self, block: BlockId, next_block: Option<BlockId>) -> Res<()> {
        let cx = self.cx;
        let alignment = cx.block(block).properties.alignment;
        if alignment != 1 {
            // No fill byte, as llc: the assembler then pads code with a few long nops rather
            // than up to 15 single-byte 0x90, which matters because a fall-through into the
            // block executes the padding.
            self.out
                .push_str(&format!("\t.p2align\t{}\n", alignment.ilog2()));
        }
        if let Some(label) = self.block_labels.get(&block) {
            self.out.push_str(&format!("{label}:\n"));
        }
        if let Some(address) = &cx.block(block).properties.block_address {
            let label = self.block_address_label(address);
            bwrite!(&mut self.out, "{}:\n", label);
        }
        if let Some(top) = self.cfi.as_ref().and_then(|c| c.at_top.get(&block)) {
            let top = top.clone();
            self.emit_cfi(&top);
        }
        let start = self.out.len();
        for &operation in cx.block(block).operations() {
            self.emit_operation(operation, next_block)?;
            if let Some(after) = self.cfi.as_ref().and_then(|c| c.after.get(&operation)) {
                let after = after.clone();
                self.emit_cfi(&after);
            }
        }
        let probes = &cx.block(block).properties.pseudo_probes.0;
        if !probes.is_empty()
            && !self.uncounted.contains(&block)
            && holds_instruction(&self.out[start..])
        {
            let body = self.out.split_off(start);
            for probe in probes {
                self.emit_pseudo_probe(probe);
            }
            self.out.push_bytes(&body);
        }
        Ok(())
    }

    fn emit_pseudo_probe(&mut self, probe: &crate::mir::pseudo_probe::PseudoProbe) {
        bwrite!(
            &mut self.out,
            "\t.pseudoprobe\t{} {}\n",
            probe.text(),
            Raw(self.emitted_name)
        );
    }
}

/// Inline assembly might be empty or in another section. A probe with
/// no instruction of ours behind it would count the following block.
fn holds_instruction(text: &[u8]) -> bool {
    let mut assembly = false;
    for line in text.split(|&b| b == b'\n') {
        let line = line.trim_ascii();
        if line.starts_with(b"#") {
            assembly = line == b"#APP" || (assembly && line != b"#NO_APP");
        } else if !assembly && !line.is_empty() && !line.starts_with(b".") && !line.ends_with(b":")
        {
            return true;
        }
    }
    false
}

/// The whole register an operand or result of `INLINEASM` is in (Python
/// `_inline_asm_register`).
fn inline_asm_register(cx: &Context, operation: OperationId, entry: &AsmOperand) -> Res<Register> {
    let index = entry.index as usize;
    if matches!(
        entry.kind,
        AsmOperandKind::Result | AsmOperandKind::FlagOutput
    ) {
        let value = *cx
            .operation(operation)
            .results()
            .get(index)
            .ok_or("inline asm result out of range")?;
        return Ok(assigned(cx, value)
            .ok_or("an inline asm result without register")?
            .0);
    }
    let value = operand_value(cx, operation, index)?;
    let constraint = operand_constraint(cx, operation, index)?;
    if is_arbitrary(cx, value) {
        let opcode = crate::x86::extension_analysis::opcode_of(cx, operation).unwrap_or(INLINEASM);
        arbitrary_register(cx, operation, opcode, index, &constraint)
    } else {
        Ok(assigned(cx, value)
            .ok_or("an inline asm operand without register")?
            .0)
    }
}

/// The part of its register an operand or result of `INLINEASM` prints without a modifier.
fn default_sub_register(
    cx: &Context,
    operation: OperationId,
    entry: &AsmOperand,
) -> Res<Option<SubRegIndex>> {
    if entry.spelling.is_some() {
        return Ok(entry.spelling);
    }
    let index = entry.index as usize;
    let constraint = if entry.kind == AsmOperandKind::Result {
        let value = *cx
            .operation(operation)
            .results()
            .get(index)
            .ok_or("inline asm result out of range")?;
        cx.value(value).ty.clone()
    } else {
        operand_constraint(cx, operation, index)?
    };
    Ok(crate::x86::inline_asm::constraint_part(&constraint))
}

/// `$number` of an `INLINEASM` template, with its modifier (Python `_inline_asm_operand`).
fn inline_asm_operand(
    emitter: &Emitter,
    operation: OperationId,
    entry: &AsmOperand,
    modifier: Option<&str>,
    symbol_name: &dyn Fn(&[u8]) -> ByteString,
    intel: bool,
    (function, template): (&[u8], &[u8]),
) -> Res<ByteString> {
    let cx = emitter.cx;
    if entry.kind == AsmOperandKind::Symbol {
        let symbol = entry
            .symbol
            .as_deref()
            .ok_or("an inline asm symbol without name")?;
        let mut text = symbol_name(symbol);
        if entry.index != 0 {
            text.push_str(&signed(entry.index));
        }
        return match modifier {
            Some("c" | "P" | "p") => Ok(text),
            Some("a") if intel => Ok(bformat!("[rip + {}]", text)),
            Some("a") => Ok(bformat!("{}(%rip)", text)),
            Some(m) => Err(format!("inline asm modifier {m} of a symbol")),
            None if intel => Ok(bformat!("offset {}", text)),
            None => Ok(bformat!("${}", text)),
        };
    }
    if entry.kind == AsmOperandKind::Immediate {
        return crate::x86::inline_asm::format_immediate(i128::from(entry.index), modifier, intel)
            .map(Into::into);
    }
    if entry.kind == AsmOperandKind::Memory {
        if let Some(m) = modifier
            && !(intel && matches!(m, "b" | "h" | "w" | "k" | "q"))
        {
            return Err(format!("inline asm modifier {m} of memory"));
        }
        let opcode = crate::x86::extension_analysis::opcode_of(cx, operation).unwrap();
        return emitter.address_text(
            operation,
            opcode,
            entry.address.as_ref().expect("memory address"),
            intel,
        );
    }
    let mut register = inline_asm_register(cx, operation, entry)?;
    if entry.kind == AsmOperandKind::Address {
        if modifier != Some("a") {
            return Err("inline asm address operand requires modifier a".into());
        }
        return Ok(if intel {
            format!("[{}]", register.info().asm_name).into()
        } else {
            format!("({})", att_register(register)?).into()
        });
    }
    let modifier = match modifier {
        Some("V") if intel => Some("q"),
        Some("A" | "c") if intel => None,
        other => other,
    };
    if CLS_GR64.contains(register) {
        let default = default_sub_register(cx, operation, entry)?;
        if let Some(sub) = operand_sub_register(default, modifier)? {
            register = register.recursive_sub_register(sub).unwrap_or_else(|| {
                // A high byte requested from a register without one.
                crate::raise::raise(crate::raise::Raised::RefusedInput(format!(
                    "@{}: invalid operand in inline asm: {}",
                    function.escaped(),
                    crate::bytes::python_repr(template, false)
                )))
            });
        }
    } else if let Some(modifier) = modifier {
        register = vector_register_width(register, modifier)?;
    }
    if intel {
        return Ok(register.info().asm_name.into());
    }
    att_register(register).map(Into::into)
}

/// The register classes of the vector register modifiers.
const VECTOR_WIDTHS: [(&str, RegisterClass); 3] =
    [("x", CLS_VR128X), ("t", CLS_VR256X), ("g", CLS_VR512)];

/// The XMM (`x`), YMM (`t`) or ZMM (`g`) register of the same number as the vector register
/// `register`, as LLVM's x86 printer has them (Python's `_vector_register_width`).
fn vector_register_width(register: Register, modifier: &str) -> Res<Register> {
    let width = VECTOR_WIDTHS
        .iter()
        .find(|(name, _)| *name == modifier)
        .map(|&(_, class)| class);
    if let Some(width) = width {
        for (_, class) in VECTOR_WIDTHS {
            if let Some(index) = class.members().position(|member| member == register) {
                return Ok(width
                    .members()
                    .nth(index)
                    .expect("a register of each width"));
            }
        }
    }
    Err(format!(
        "inline asm modifier {modifier} of {}",
        register.info().asm_name
    ))
}

/// The alignment a function is emitted with: its preferred alignment, `prefalign(N)`, or else the
/// target's `default` (the policy's, 1 when optimizing for size), raised to its minimum `align N`.
///
/// As llc emits for an assembler other than its own, `.p2align` of that value: llc's integrated
/// assembler takes the minimum, and pads to the preferred one only as far as the function's size
/// calls for (`.prefalign`, which neither GNU as nor older clang know).
fn function_alignment(module: &Module, name: &[u8], default: u64) -> u64 {
    let (mut preferred, mut minimum) = (None, 0);
    if let Some(data) = module.data.as_ref()
        && let Some(value) = data.named_global(name)
        && let Ok(value) = data.value(value)
        && let crate::llvm_ir::ValueKind::Function(id) = value.kind
        && let Ok(function) = data.function(id)
    {
        let properties = function.properties();
        preferred = properties.preferred_alignment;
        minimum = properties.alignment.unwrap_or(0);
    }
    preferred.unwrap_or(default).max(minimum).max(1)
}

/// The linkage, visibility and comdat group of the function's declaration in the module's data.
fn declaration(module: &Module, name: &[u8]) -> (Linkage, Visibility, Option<ByteString>) {
    let mut result = (Linkage::External, Visibility::Default, None);
    let Some(data) = module.data.as_ref() else {
        return result;
    };
    let Some(value) = data.named_global(name) else {
        return result;
    };
    let Ok(value) = data.value(value) else {
        return result;
    };
    if let crate::llvm_ir::ValueKind::Function(id) = value.kind
        && let Ok(function) = data.function(id)
    {
        let properties = function.properties();
        result = (
            properties.linkage,
            properties.visibility,
            function_comdat_group(data, properties.comdat),
        );
    }
    result
}

/// The section the module's declaration of function `name` names, if any.
fn declared_section(module: &Module, name: &[u8]) -> Option<ByteString> {
    let data = module.data.as_ref()?;
    let value = data.value(data.named_global(name)?).ok()?;
    let crate::llvm_ir::ValueKind::Function(id) = value.kind else {
        return None;
    };
    let section = data.function(id).ok()?.properties().section.as_ref()?;
    Some(section.as_slice().into())
}

/// The `Template` property `name` of an instruction.
pub fn property_template(
    cx: &Context,
    operation: OperationId,
    opcode: Opcode,
    name: &str,
) -> Option<String> {
    match field(cx, operation, opcode, name).ok()? {
        PropValue::Template(text) => Some(text.to_text()),
        _ => None,
    }
}

/// What `emit_function` needs from the writer.
pub struct FunctionContext<'a> {
    pub symbols: &'a SymbolNames,
    pub exceptions: &'a mut ModuleExceptions,
    pub function_number: usize,
    /// The module's debug information, and the data its nodes are in: a function with a
    /// subprogram gets its entry's line-table row and is recorded for the debug sections.
    pub debug: Option<&'a mut crate::debuginfo::module::ModuleDebug>,
    pub data: Option<&'a crate::llvm_ir::Module>,
    /// Plan the x87 stack regions; without, none.
    pub fp80_stack_regions: bool,
    /// The module's ELF section layout, when one is asked for.
    pub sections: Option<&'a mut crate::asm_emit::elf_sections::ElfSections>,
    /// `-stack-size-section`: the module's stack-size records.
    pub stack_sizes: Option<&'a mut crate::asm_emit::stack_metadata::StackSizeSections>,
}

/// Emit the assembly of function `index` (Python `x86_emit_function` with `footer=False`).
pub fn emit_function_text(
    module: &Module,
    index: usize,
    policy: &X86Policy,
    mut writer: FunctionContext<'_>,
) -> Res<ByteString> {
    let cx = &module.contexts[index];
    let function = &module.functions[index];
    // The format of the output; for MIR input the policy may have another (`driver.rs`).
    let object_format = crate::x86::policy::module_object_format(&module.target.triple);
    let format = assembly_format(object_format)?;
    // Naked functions contain verified generic MIR and have no frame or CFI.
    let naked = crate::x86::naked::is_naked(function);
    for property in [
        FunctionProperty::Scheduled,
        FunctionProperty::RegistersAssigned,
        FunctionProperty::BlocksLayouted,
    ] {
        if !naked && !function.properties.contains(&property) {
            return Err(format!("x86_emit_function needs {}", property.keyword()));
        }
    }
    let name: &[u8] = &function.name;
    let number = writer.function_number;
    let (linkage, visibility, comdat) = declaration(module, name);
    let emitted_name = writer
        .symbols
        .names
        .get(name)
        .cloned()
        .unwrap_or_else(|| format.symbol_name(name, linkage));
    let mut text_section = ByteString::from(".text");
    let mut table_section = ByteString::from(format.constant_section);
    let mut lsda_section = ByteString::from(format.lsda_section);
    let group = comdat
        .as_deref()
        .filter(|_| format.comdat_groups)
        .map(|comdat| bformat!("{},comdat", quoted(comdat)));
    if let Some(group) = &group {
        let stem = name.strip_prefix(b"\x01").unwrap_or(name);
        text_section = bformat!(
            ".section\t{},\"axG\",@progbits,{}",
            quoted(&bformat!(".text.{}", Raw(stem))),
            group
        );
        table_section = bformat!(
            ".section\t{},\"aG\",@progbits,{}",
            quoted(&bformat!(".rodata.{}", Raw(stem))),
            group
        );
        lsda_section = bformat!(
            ".section\t{},\"aG\",@progbits,{}",
            quoted(&bformat!(".gcc_except_table.{}", Raw(stem))),
            group
        );
    }
    // Python `jump_tables(function)`; a naked function has none.
    let has_tables = !naked
        && function
            .blocks(cx)
            .iter()
            .any(|&b| cx.block(b).properties.jump_table.is_some());
    let mut sectioned = false;
    // The group of the stack-size record; with the section layout also a non-deduplicating one.
    let mut group = group;
    if let Some(sections) = writer.sections.as_deref_mut()
        && let Some(data) = writer.data
        && let Some(value) = data.named_global(name)
        && let Ok(crate::llvm_ir::ValueKind::Function(id)) = data.value(value).map(|v| v.kind)
        && let Ok(declaration) = data.function(id)
    {
        use crate::asm_emit::elf_sections::{
            DirectiveOptions, SectionComdat, SectionKind, SectionSymbol,
        };
        let properties = declaration.properties();
        let symbol = SectionSymbol {
            name: name.into(),
            linkage: properties.linkage,
        };
        let comdat = SectionComdat::of(data, properties.comdat);
        if let Some(comdat) = &comdat {
            let mut text = quoted(&comdat.name);
            if !comdat.no_deduplicate {
                text.push_str(",comdat");
            }
            group = Some(text);
        }
        let separate = sections.options.functions;
        text_section = sections.for_symbol(
            &SectionKind::new(".text", "ax"),
            &symbol,
            separate,
            properties.section.as_deref(),
            comdat.as_ref(),
            function.section_prefix.as_deref(),
            true,
        );
        if has_tables {
            table_section = sections.for_symbol(
                &SectionKind::new(".rodata", "a"),
                &symbol,
                separate,
                None,
                comdat.as_ref(),
                None,
                false,
            );
        }
        if separate || comdat.is_some() {
            let mut lsda_name = ByteString::from(".gcc_except_table");
            if sections.options.unique_names {
                lsda_name.push('.');
                lsda_name.push_bytes(name);
            }
            lsda_section = sections.directive(
                &SectionKind::new(lsda_name, "a"),
                DirectiveOptions {
                    comdat: comdat.as_ref(),
                    linked_to: separate.then_some(&emitted_name[..]),
                    ..Default::default()
                },
            );
        }
        sectioned = true;
    }
    if !sectioned
        && naked
        && let Some(section) = declared_section(module, name)
    {
        if object_format != crate::x86::policy::ObjectFormat::Elf {
            return Err("a custom section on a non-ELF naked function".into());
        }
        let suffix = match &group {
            None => ByteString::from("\"ax\",@progbits"),
            Some(group) => bformat!("\"axG\",@progbits,{}", group),
        };
        text_section = bformat!(".section\t{},{}", quoted(&section), suffix);
    }
    let mut out = ByteString::new();
    begin_function(
        &mut out,
        &emitted_name,
        linkage,
        function_alignment(module, name, policy.function_alignment as u64),
        format,
        visibility,
        &text_section,
    );
    let function_begin = format.private_label(&format!("func_begin{number}"));
    let mut stack_sizes = writer.stack_sizes.take();
    if naked {
        if stack_sizes.is_some() {
            out.push_str(&format!("{function_begin}:\n"));
        }
        for line in crate::x86::naked::naked_body(module, index, number)? {
            out.push('\t');
            out.push_bytes(&line);
            out.push('\n');
        }
        let end_label = format.private_label(&format!("func_end{number}"));
        out.push_str(&format!("{end_label}:\n"));
        out.push_bytes(&fill_function_size(
            format.function_size,
            &emitted_name,
            end_label.as_bytes(),
        ));
        if let Some(stack_sizes) = stack_sizes.as_deref_mut() {
            stack_sizes.emit(
                &mut out,
                function,
                &text_section,
                &function_begin,
                group.as_deref(),
            );
        }
        return Ok(out);
    }
    // No address is in an empty function, so nothing can ask for its frame description, which would
    // only hide that of the function behind it (doc/x86_isel.md, "Unreachable").
    let unwind_table = has_unwind_table(function) && !is_empty(cx, function);
    let lsda = if unwind_table {
        lsda_plan(cx, function)
    } else {
        None
    };
    let mut debug = writer.debug.zip(writer.data);
    let subprogram = debug
        .as_ref()
        .and(function.debug.as_ref())
        .and_then(|d| d.subprogram.id);
    let stack_record = stack_sizes.is_some()
        && !function
            .properties
            .contains(&crate::mir::FunctionProperty::DynamicStack);
    if lsda.is_some() || subprogram.is_some() || stack_record {
        out.push_str(&format!("{function_begin}:\n"));
    }
    if let (Some((debug, data)), Some(subprogram)) = (&mut debug, subprogram) {
        debug.begin_function(&mut out, data, subprogram);
    }
    if unwind_table {
        out.push_str("\t.cfi_startproc\n");
    }
    if let Some(plan) = &lsda {
        let mut personality = writer
            .symbols
            .names
            .get(plan.personality.as_bytes())
            .cloned()
            .unwrap_or_else(|| bformat!("{}{}", format.global_prefix, plan.personality));
        if format.eh_stubs {
            personality = personality_reference(&personality);
        }
        let exception_label = format.private_label(&format!("exception{number}"));
        bwrite!(
            &mut out,
            "\t.cfi_personality 155, {}\n\t.cfi_lsda {}, {}\n",
            personality,
            format.lsda_encoding,
            exception_label
        );
    }

    let blocks = function.blocks(cx);
    let mut region_plan = if writer.fp80_stack_regions {
        fp80_plan(cx, function)?
    } else {
        RegionPlan::default()
    };
    let tails = conditional_tails(cx, function, region_plan.drops.iter().copied());
    let layout = tails.layout;
    // Where the stack still holds a mirror on the way out: the block pops it in front of its
    // terminator, or a block of its own does on the edges that leave the region.
    let mut bridge_edges: Vec<EdgeId> = Vec::new();
    for &block in &layout {
        let outs = cx.block(block).outgoing();
        let dropping: Vec<EdgeId> = outs
            .iter()
            .copied()
            .filter(|e| region_plan.drops.contains(e))
            .collect();
        if !dropping.is_empty() && dropping.len() == outs.len() {
            let terminator = *cx
                .block(block)
                .operations()
                .last()
                .ok_or("an empty block")?;
            region_plan
                .before
                .insert(terminator, "fstp\t%st(0)".to_string());
        } else {
            bridge_edges.extend(dropping);
        }
    }
    let mut referenced = referenced_blocks(cx, &layout, &tails.jumps);
    referenced.extend(bridge_edges.iter().map(|&e| cx.edge(e).dest));
    let block_labels: HashMap<BlockId, String> = layout
        .iter()
        .enumerate()
        .filter(|(_, b)| referenced.contains(b))
        .map(|(i, &b)| (b, format.private_label(&format!("BB{number}_{i}"))))
        .collect();
    let bridges: Vec<(EdgeId, String)> = bridge_edges
        .iter()
        .enumerate()
        .map(|(i, &e)| (e, format.private_label(&format!("x87_edge{number}_{i}"))))
        .collect();
    let tables: Vec<BlockId> = blocks
        .iter()
        .copied()
        .filter(|&b| cx.block(b).properties.jump_table.is_some())
        .collect();
    let cfi = if unwind_table {
        Some(cfi_rows(cx, function, &layout)?)
    } else {
        None
    };
    let mut emitter = Emitter {
        instruction: ByteString::new(),
        spare: ByteString::new(),
        immediate: ByteString::new(),
        line_run_entry_jump: policy.line_run_entry_jump,
        plan: region_plan,
        bridges,
        cx,
        function,
        format,
        symbols: writer.symbols,
        out,
        block_labels,
        // A conditional branch runs more often than it takes its tail jump.
        uncounted: tails
            .jumps
            .keys()
            .copied()
            .filter(|&block| {
                cx.predecessors_iter(block).any(|b| {
                    shape_of(cx, cx.block(b).terminator().unwrap())
                        == Some(ControlFlow::Conditional)
                })
            })
            .collect(),
        emitted_name: &emitted_name,
        tail_jumps: tails.jumps,
        avx: policy.features.contains(FeatureAVX),
        rtlib_use_got: policy.rtlib_use_got,
        function_number: number,
        function_name: name,
        jump_tables: tables
            .iter()
            .map(|&b| cx.block(b).properties.jump_table.as_ref().unwrap().key)
            .collect(),
        cfi,
        has_frame_pointer: policy.decide_frame_pointer(cx, function)
            == crate::x86::policy::FramePointerKind::All,
        lsda,
        call_sites: Vec::new(),
        gap_start: function_begin.clone(),
        gap_has_call: false,
        data: writer.data,
        labels: 0,
        inline_asm_count: 0,
    };
    let runs = emitter.line_run_entries(&layout, &tails.line_runs);
    let mut index = 0;
    while index < layout.len() {
        if let Some(&(start, count)) = runs.get(&index) {
            emitter.emit_line_run(&layout, index, start, count)?;
            index = start + count;
            continue;
        }
        emitter.emit_block(layout[index], layout.get(index + 1).copied())?;
        index += 1;
    }
    // Undo saved CFI rows in the reverse of their emission order. Edge pops change neither RSP
    // nor saved registers; the row is that of their source.
    for i in (0..emitter.bridges.len()).rev() {
        let (edge, label) = emitter.bridges[i].clone();
        emitter.out.push_str(&format!("{label}:\n"));
        if emitter.cfi.is_some() {
            emitter.out.push_str("\t.cfi_restore_state\n");
        }
        let target = emitter.block_label(cx.edge(edge).dest)?.to_string();
        emitter
            .out
            .push_str(&format!("\tfstp\t%st(0)\n\tjmp\t{target}\n"));
    }
    // Labels whose block went away, which nothing can jump to any more, still need a definition
    // for what refers to them, as llc gives them.
    let landed: HashSet<&str> = layout
        .iter()
        .filter_map(|&b| cx.block(b).properties.block_address.as_deref())
        .collect();
    for label in &function.block_addresses {
        if !landed.contains(label.as_str()) {
            let text = emitter.block_address_label(label);
            bwrite!(&mut emitter.out, "{}:\n", text);
        }
    }
    let end_label = format.private_label(&format!("func_end{number}"));
    emitter.out.push_str(&format!("{end_label}:\n"));
    if emitter.lsda.is_some() && emitter.gap_has_call {
        let gap = CallSite {
            begin: emitter.gap_start.clone(),
            end: end_label.clone(),
            pad: None,
            action: 0,
        };
        add_call_site(&mut emitter.call_sites, gap);
    }
    emitter.out.push_bytes(&fill_function_size(
        format.function_size,
        &emitted_name,
        end_label.as_bytes(),
    ));
    if let (Some((debug, _)), Some(subprogram)) = (&mut debug, subprogram) {
        debug.add_function(crate::debuginfo::builder::DebugFunction {
            subprogram,
            variables: function
                .debug
                .iter()
                .flat_map(|d| d.variables.iter().filter_map(|v| v.id))
                .collect(),
            inlined: function
                .debug
                .iter()
                .flat_map(|d| d.inlined.iter().filter_map(|v| v.id))
                .collect(),
            called: function
                .debug
                .iter()
                .flat_map(|d| d.called.iter().filter_map(|v| v.id))
                .collect(),
            begin: function_begin.clone(),
            end: end_label.clone(),
            section: text_section.clone(),
            number,
        });
    }
    if unwind_table {
        emitter.out.push_str("\t.cfi_endproc\n");
    }
    if let Some(stack_sizes) = stack_sizes {
        stack_sizes.emit(
            &mut emitter.out,
            function,
            &text_section,
            &function_begin,
            group.as_deref(),
        );
    }
    if let Some(plan) = emitter.lsda.take() {
        writer
            .exceptions
            .personalities
            .insert(plan.personality.clone());
        let symbol = |name: &[u8]| emitter.symbol_name(name);
        let private = |name: &[u8]| format.private_symbol(name);
        let mut tail = ByteString::new();
        write_lsda(
            &mut tail,
            &plan,
            &emitter.call_sites,
            number,
            &function_begin,
            &symbol,
            &private,
            &lsda_section,
            writer.exceptions,
            format.eh_stubs,
        );
        emitter.out.push_bytes(&tail);
    }
    if !tables.is_empty() {
        bwrite!(&mut emitter.out, "{}\n", table_section);
        for (i, &dispatch) in tables.iter().enumerate() {
            let label = emitter.jump_table_label(i);
            // A memory jump through the owned table reads full addresses. The register dispatch
            // instead adds the base to a signed offset.
            let absolute = cx.block(dispatch).operations().last().is_some_and(|&jump| {
                crate::x86::extension_analysis::opcode_of(cx, jump) == Some(JMP64m)
            });
            let alignment = if absolute { 3 } else { 2 };
            bwrite!(&mut emitter.out, ".p2align\t{}\n{}:\n", alignment, label);
            let outs = cx.block(dispatch).outgoing();
            for &slot in &cx
                .block(dispatch)
                .properties
                .jump_table
                .as_ref()
                .unwrap()
                .entries
            {
                let target = emitter.block_label(cx.edge(outs[slot]).dest)?.to_string();
                if absolute {
                    emitter.out.push_str(&format!("\t.quad\t{target}\n"));
                } else {
                    bwrite!(&mut emitter.out, "\t.long\t{}-{}\n", target, label);
                }
            }
        }
    }
    let _ = emitter.function;
    Ok(emitter.out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn substitutions_follow_the_two_replacements_in_operand_order() {
        let mut text = ByteString::from("$1 $10 ${1} ${10} $1");
        let mut spare = ByteString::new();
        substitute(&mut text, &mut spare, b"missing", b"unused");
        assert!(spare.is_empty());
        for (name, value) in [("1", "$1$10"), ("10", "X"), ("X", "ignored")] {
            let expected = text
                .replace_bytes(format!("${{{name}}}").as_bytes(), value.as_bytes())
                .replace_bytes(format!("${name}").as_bytes(), value.as_bytes());
            substitute(&mut text, &mut spare, name.as_bytes(), value.as_bytes());
            assert_eq!(text, expected);
        }
    }

    #[test]
    fn att_register_spellings() {
        for (i, info) in REGISTERS.iter().enumerate() {
            let name = att_register(Register(i as u16));
            if info.asm_name.is_empty() {
                assert!(name.is_err());
            } else {
                assert_eq!(name.unwrap(), format!("%{}", info.asm_name));
            }
        }
    }
}
