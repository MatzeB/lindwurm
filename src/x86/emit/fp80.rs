//! Balanced x87 expression pseudos as assembly (Python `x86/fp80_expression.py` `assembly`).
use crate::x86::gen_tables::folds::fp80_compare;

type Res<T> = Result<T, String>;

/// Convert the value on ST0 to an unsigned 64-bit integer, or load it with `load` first (Python
/// `fp80.unsigned64_result`).
pub fn unsigned64_result(truncate: bool, load: &str) -> String {
    let mut code = String::from("movl\t$1593835520, $b\n\t");
    if !truncate {
        code.push_str(
            "fnstcw\t$cw\n\tfnstcw\t$trunc_cw\n\torw\t$3072, $trunc_cw\n\tfldcw\t$trunc_cw\n\t",
        );
    }
    code.push_str(load);
    code.push_str(
        "flds\t$b\n\tfxch\t%st(1)\n\tfucomi\t%st(1), %st\n\tfldz\n\tfcmovnb\t%st(2), %st\n\t\
         fstp\t%st(2)\n\tfsubp\t%st, %st(1)\n\t",
    );
    code.push_str(if truncate {
        "fisttpll\t$b\n\t"
    } else {
        "fistpll\t$b\n\tfldcw\t$cw\n\t"
    });
    code.push_str("setae\t$a\n\tmovzbq\t$a, $dst\n\tshlq\t$63, $dst\n\txorq\t$b, $dst");
    code
}

/// An assembly template whose input numbers are MIR operand indices. Inputs and private scratch
/// addresses are substituted by the emitter.
pub fn expression_assembly(
    program: &str,
    resident: Option<&str>,
    keep_result: bool,
    consume_resident: bool,
) -> Res<String> {
    expression_assembly_with(
        program,
        resident,
        keep_result,
        consume_resident,
        true,
        None,
        None,
    )
}

/// [`expression_assembly`] with the planner's choices (Python `assembly`): without `materialize`
/// an extended result kept on the stack gets no register copy, `spill_input` names the input
/// read back from the private ten-byte spill, and `xmm_reads` records the inputs read from their
/// registers. Consuming a resident on its first use may still leave a later read of the same
/// input in the program.
pub fn expression_assembly_with(
    program: &str,
    resident: Option<&str>,
    keep_result: bool,
    consume_resident: bool,
    materialize: bool,
    spill_input: Option<&str>,
    mut xmm_reads: Option<&mut HashSet<usize>>,
) -> Res<String> {
    let words: Vec<&str> = program.split_whitespace().collect();
    let mut code: Vec<String> = Vec::new();
    let mut consume = consume_resident;
    if consume && (resident.is_none() || words.first().copied() != resident) {
        return Err("A consumed resident must be the first expression input".into());
    }
    let mut sources: Vec<Option<String>> = if resident.is_none() || consume {
        Vec::new()
    } else {
        vec![resident.map(str::to_string)]
    };
    let base = sources.len();
    let mut depth = base;
    let mut finished = false;
    // `sources[:] = sources[-base:] if base else []`
    let keep_base = |sources: &mut Vec<Option<String>>| {
        if base == 0 {
            sources.clear();
        } else {
            let start = sources.len().saturating_sub(base);
            *sources = sources.split_off(start);
        }
    };
    for word in words {
        if finished {
            return Err("x87 expression continues after its result".into());
        }
        if let Some((kind, number)) = word.split_once(':') {
            if number.is_empty()
                || !number.bytes().all(|b| b.is_ascii_digit())
                || number.parse::<u64>().unwrap_or(0) < 1
            {
                return Err(format!("Invalid x87 expression input: {word}"));
            }
            if consume {
                consume = false;
            } else if let Some(position) = sources.iter().position(|s| s.as_deref() == Some(word)) {
                code.push(format!("fld\t%st({position})"));
            } else if Some(word) == spill_input {
                if kind != "f80" {
                    return Err("Only extended inputs may use the x87 spill".into());
                }
                code.push("fldt\t$b".into());
            } else if matches!(kind, "flds" | "fldl" | "fldt") {
                code.push(format!("{kind}\t$fp80_in{number}"));
            } else if matches!(kind, "fldz" | "fld1") {
                code.push(kind.to_string());
            } else if matches!(kind, "f80" | "f64" | "f32") {
                if let Some(reads) = xmm_reads.as_deref_mut() {
                    reads.insert(number.parse().expect("an input number"));
                }
                let suffix = match kind {
                    "f80" => "t",
                    "f64" => "l",
                    _ => "s",
                };
                code.push(format!("movups\t$input{number}, $a"));
                code.push(format!("fld{suffix}\t$a"));
            } else if kind == "u64" {
                // Interpret the input as signed, then add exactly 2**64 when the original
                // unsigned value was in the upper half.
                code.extend([
                    format!("movq\t$input{number}, $a"),
                    "fildll\t$a".into(),
                    format!("testq\t$input{number}, $input{number}"),
                    "jns\t1f".into(),
                    "movl\t$1602224128, $a".into(),
                    "fadds\t$a".into(),
                    "1:".into(),
                ]);
            } else if matches!(kind, "s32" | "s64") {
                let (movement, suffix) = if kind == "s32" {
                    ("l", "l")
                } else {
                    ("q", "ll")
                };
                code.push(format!("mov{movement}\t$input{number}, $a"));
                code.push(format!("fild{suffix}\t$a"));
            } else {
                return Err(format!("Invalid x87 expression input kind: {kind}"));
            }
            sources.insert(0, Some(word.to_string()));
            depth += 1;
        } else if word == "mem80" {
            code.push("fldt\t$mem".into());
            sources.insert(0, None);
            depth += 1;
        } else if word == "outst0" {
            if depth != 1 || base != 0 || resident.is_some() {
                return Err("An x87 ABI result needs a single resident value".into());
            }
            depth = 0; // Ownership of ST0 passes to the surrounding ABI code.
            finished = true;
        } else if word == "outmem80" {
            if depth != base + 1 || keep_result {
                return Err("x87 memory store needs one value".into());
            }
            code.push("fstpt\t$mem".into());
            depth = base;
            finished = true;
        } else if matches!(word, "add" | "sub" | "mul" | "div" | "subr" | "divr") {
            if depth < base + 2 {
                return Err("x87 expression binary stack underflow".into());
            }
            code.push(format!("f{word}p\t%st, %st(1)"));
            sources.splice(0..2.min(sources.len()), [None]);
            depth -= 1;
        } else if matches!(word, "neg" | "sqrt") {
            if depth < base + 1 {
                return Err("x87 expression unary stack underflow".into());
            }
            code.push(if word == "neg" { "fchs" } else { "fsqrt" }.into());
            sources[0] = None;
        } else if let Some(predicate) = word.strip_prefix("cmp.") {
            if depth != base + 2 {
                return Err("x87 expression comparison needs two values".into());
            }
            // Reuse the standalone predicate's boolean materialization, after its two
            // already-loaded x87 operands.
            let opcode =
                fp80_compare(predicate).ok_or_else(|| format!("no comparison {predicate}"))?;
            let template = opcode.info().asm;
            let start = template
                .find("fucomip")
                .ok_or("a comparison without fucomip")?;
            code.push(template[start..].to_string());
            keep_base(&mut sources);
            depth = base;
            finished = true;
        } else if matches!(word, "out80" | "outf32" | "outf64") {
            if depth != base + 1 {
                return Err("x87 expression result needs one value".into());
            }
            let suffix = match word {
                "out80" => "t",
                "outf32" => "s",
                _ => "l",
            };
            if keep_result {
                if word != "out80" {
                    return Err("Only extended results may remain resident".into());
                }
                if base != 0 {
                    code.push("fstp\t%st(1)".into());
                }
                if materialize {
                    code.push("fld\t%st(0)".into());
                }
            }
            if !keep_result || materialize {
                code.push(format!("fstp{suffix}\t$b"));
            }
            if materialize {
                let movement = match suffix {
                    "t" => "ups",
                    "s" => "ss",
                    _ => "sd",
                };
                code.push(format!("mov{movement}\t$b, $dst"));
            } else if word != "out80" {
                return Err("Only extended results may omit the register copy".into());
            }
            keep_base(&mut sources);
            depth = base;
            finished = true;
        } else if matches!(word, "outui64" | "outui64t") {
            if depth != base + 1 || depth + 2 > 8 {
                return Err("x87 unsigned conversion needs one value and two temporaries".into());
            }
            code.push(unsigned64_result(word.ends_with('t'), ""));
            depth = base;
            finished = true;
        } else if matches!(word, "outi32" | "outi64" | "outi32t" | "outi64t") {
            if depth != base + 1 {
                return Err("x87 expression conversion needs one value".into());
            }
            let truncate = word.ends_with('t');
            let wide = word.contains("64");
            let (suffix, movement) = if wide { ("ll", "q") } else { ("l", "l") };
            if !truncate {
                code.extend(
                    [
                        "fnstcw\t$cw",
                        "fnstcw\t$trunc_cw",
                        "orw\t$3072, $trunc_cw",
                        "fldcw\t$trunc_cw",
                    ]
                    .map(String::from),
                );
            }
            code.push(format!(
                "fist{}p{suffix}\t$b",
                if truncate { "t" } else { "" }
            ));
            if !truncate {
                code.push("fldcw\t$cw".into());
            }
            code.push(format!("mov{movement}\t$b, $dst"));
            keep_base(&mut sources);
            depth = base;
            finished = true;
        } else {
            return Err(format!("Invalid x87 expression word: {word}"));
        }
        if depth > 8 {
            return Err("x87 expression exceeds the register stack".into());
        }
    }
    if !finished || depth != base {
        return Err("x87 expression has no balanced result".into());
    }
    Ok(code.join("\n\t"))
}

// ---------------------------------------------------------------------------------------------
// Costed x87 stack and local spill homes over allocated, laid-out MIR (Python
// `x86/fp80_regions.py`).
//
// The planner keeps one stack resident and can keep a second value in private scratch until its
// next x87 read. Across CFG edges every predecessor must provide the same resident value (or the
// corresponding block argument). A register copy can disappear only if every final SSA use reads
// the x87 stack or the exact-width spill instead. Calls, inline assembly, opaque x87 operations
// and deep programs end stack residency. The local spill cannot cross blocks. No MIR,
// scheduling, frame or register-allocation decision is changed here.

use crate::hash::{HashMap, HashSet};

use crate::graph::block_frequency::compute_block_frequencies;
use crate::graph::loops::compute_loopinfo;
use crate::ir::{BlockId, EdgeId, OperandId, OperationId, ValueId, ValueProducer};
use crate::mir::branch_probability::mir_branch_probabilities;
use crate::mir::{Context, MIFunction};
use crate::x86::extension_analysis::opcode_of;
use crate::x86::gen_tables::folds::{fp80_program, is_fp80_pseudo, is_x87_stack_barrier};
use crate::x86::instructions::*;
use crate::x86::regalloc::support::bounded_weight;

#[derive(Default)]
pub struct RegionPlan {
    pub templates: HashMap<OperationId, String>,
    pub before: HashMap<OperationId, String>,
    pub drops: HashSet<EdgeId>,
}

/// The x87 program an operation stands for, if it is one of the pseudos.
pub(crate) fn program_of(cx: &Context, operation: OperationId) -> Option<String> {
    let opcode = opcode_of(cx, operation)?;
    if crate::x86::fp80_opcodes::is_expression(opcode) {
        // A program handing its value to the ABI on ST0 is no region's.
        return super::function::property_template(cx, operation, opcode, "program")
            .filter(|program| !program.ends_with("outst0"));
    }
    fp80_program(opcode).map(str::to_string)
}

fn operand_of(cx: &Context, operation: OperationId, index: usize) -> Option<ValueId> {
    let operand = *cx.operation(operation).operands().get(index)?;
    cx.operand(operand).value
}

/// The value behind register-to-register copies.
fn root(cx: &Context, mut value: ValueId) -> ValueId {
    loop {
        let ValueProducer::Operation(owner) = cx.value(value).owner else {
            return value;
        };
        let Some(opcode) = opcode_of(cx, owner) else {
            return value;
        };
        if !matches!(opcode, MOVAPSrr | VMOVAPSrr) {
            return value;
        }
        let Some(source) = opcode.info().operands().iter().find_map(|spec| match spec {
            OperandSpec::ReadRegister {
                name: "src",
                operand,
                ..
            } => Some(usize::from(*operand)),
            _ => None,
        }) else {
            return value;
        };
        match operand_of(cx, owner, source) {
            Some(next) => value = next,
            None => return value,
        }
    }
}

/// The register inputs of a program by word, in order of first appearance.
fn inputs(cx: &Context, operation: OperationId, code: &str) -> Vec<(String, ValueId)> {
    let mut result: Vec<(String, ValueId)> = Vec::new();
    for word in code.split_whitespace() {
        if word.starts_with("f80:") && !result.iter().any(|(w, _)| w == word) {
            let index: usize = word[4..].parse().unwrap_or(0);
            if let Some(value) = operand_of(cx, operation, index) {
                result.push((word.to_string(), root(cx, value)));
            }
        }
    }
    result
}

fn output(cx: &Context, operation: OperationId, code: &str) -> Option<ValueId> {
    if !code.ends_with("out80") {
        return None;
    }
    let opcode = opcode_of(cx, operation)?;
    let result = opcode
        .info()
        .operands()
        .iter()
        .find_map(|spec| match spec {
            OperandSpec::WriteRegister {
                name: "dst",
                result,
                ..
            } => Some(usize::from(*result)),
            _ => None,
        })?;
    cx.operation(operation).results().get(result).copied()
}

fn barrier(cx: &Context, operation: OperationId) -> bool {
    let Some(opcode) = opcode_of(cx, operation) else {
        // The generic operations: only a loop's end has a control flow of its own.
        return cx.operation(operation).name == crate::mir::generic::GenericOp::LoopInfinite.id();
    };
    let info = opcode.info();
    !matches!(
        info.control_flow,
        ControlFlow::None | ControlFlow::Jump | ControlFlow::Conditional
    ) || info.has_trait(traits::IS_CALL)
        || opcode == INLINEASM
        || is_fp80_pseudo(opcode)
        || crate::x86::fp80_opcodes::is_expression(opcode)
        || is_x87_stack_barrier(opcode)
}

fn peak(code: &str) -> usize {
    let (mut depth, mut peak) = (0usize, 0usize);
    for word in code.split_whitespace() {
        if word.contains(':') || word == "mem80" {
            depth += 1;
            peak = peak.max(depth);
        } else if matches!(word, "add" | "sub" | "mul" | "div") {
            depth = depth.saturating_sub(1);
        } else if matches!(word, "outui64" | "outui64t") {
            peak = peak.max(depth + 2);
        }
    }
    peak
}

fn incoming(cx: &Context, edge: EdgeId, wanted: ValueId) -> ValueId {
    if cx.value(wanted).owner == ValueProducer::Block(cx.edge(edge).dest) {
        let operand = cx.edge(edge).operands()[cx.value(wanted).number()];
        return root(
            cx,
            cx.operand(operand).value.expect("a resolved edge operand"),
        );
    }
    root(cx, wanted)
}

type Programs = HashMap<OperationId, String>;

fn provides(
    cx: &Context,
    block: BlockId,
    wanted: ValueId,
    entry: Option<ValueId>,
    programs: &Programs,
) -> bool {
    let mut present = entry.is_some_and(|e| root(cx, e) == wanted);
    for &operation in cx.block(block).operations() {
        if let Some(code) = programs.get(&operation) {
            if peak(code) == 8 {
                present = false;
            }
            if output(cx, operation, code) == Some(wanted) {
                present = true;
            }
        } else if barrier(cx, operation) {
            present = false;
        }
    }
    present
}

type Entries = (HashMap<BlockId, ValueId>, HashMap<BlockId, ValueId>);

fn entries(cx: &Context, function: &MIFunction, programs: &Programs) -> Entries {
    let blocks = function.blocks(cx);
    let mut entries: HashMap<BlockId, ValueId> = HashMap::default();
    if blocks.len() >= 2 {
        for &block in &blocks[1..blocks.len() - 1] {
            // A counter in insertion order, most common first.
            let mut choices: Vec<(ValueId, usize)> = Vec::new();
            for &operation in cx.block(block).operations() {
                let code = programs.get(&operation);
                if (code.is_none() && barrier(cx, operation)) || code.is_some_and(|c| peak(c) == 8)
                {
                    break;
                }
                if let Some(code) = code {
                    for (_, value) in inputs(cx, operation, code) {
                        let owner = cx.value(value).owner;
                        let counted = owner == ValueProducer::Block(block)
                            || matches!(owner, ValueProducer::Operation(o) if cx.operation(o).block != Some(block));
                        if !counted {
                            continue;
                        }
                        match choices.iter_mut().find(|(v, _)| *v == value) {
                            Some(entry) => entry.1 += 1,
                            None => choices.push((value, 1)),
                        }
                    }
                }
            }
            choices.sort_by_key(|c| std::cmp::Reverse(c.1));
            for (candidate, _) in choices {
                let ins = cx.block(block).incoming();
                if !ins.is_empty()
                    && ins.iter().all(|&edge| {
                        let value = incoming(cx, edge, candidate);
                        let source = cx.edge(edge).source;
                        provides(cx, source, value, None, programs)
                            || cx.value(value).owner == ValueProducer::Block(source)
                    })
                {
                    entries.insert(block, candidate);
                    break;
                }
            }
        }
    }
    // Removing an unimplementable entry may invalidate a predecessor's own incoming mirror. The
    // monotone fixed point terminates after at most as many rounds as blocks.
    loop {
        let mut remove: HashSet<BlockId> = HashSet::default();
        let mut exits: HashMap<BlockId, ValueId> = HashMap::default();
        for &target in blocks {
            let Some(&wanted) = entries.get(&target) else {
                continue;
            };
            for &edge in cx.block(target).incoming() {
                let source = cx.edge(edge).source;
                let source_value = incoming(cx, edge, wanted);
                if !provides(
                    cx,
                    source,
                    source_value,
                    entries.get(&source).copied(),
                    programs,
                ) {
                    remove.insert(target);
                }
                if let Some(&previous) = exits.get(&source)
                    && previous != source_value
                {
                    remove.insert(target);
                    for &other in cx.block(source).outgoing() {
                        let dest = cx.edge(other).dest;
                        if entries.contains_key(&dest) {
                            remove.insert(dest);
                        }
                    }
                }
                exits.insert(source, source_value);
            }
        }
        if remove.is_empty() {
            return (entries, exits);
        }
        for block in remove {
            entries.remove(&block);
        }
    }
}

fn next_use(
    cx: &Context,
    operations: &[OperationId],
    start: usize,
    value: Option<ValueId>,
    programs: &Programs,
    wanted: Option<ValueId>,
) -> usize {
    let Some(value) = value else {
        return operations.len() + 2;
    };
    for (index, &operation) in operations.iter().enumerate().skip(start) {
        if let Some(code) = programs.get(&operation) {
            if inputs(cx, operation, code).iter().any(|(_, v)| *v == value) {
                return index;
            }
            if peak(code) == 8 {
                break;
            }
        } else if barrier(cx, operation) {
            break;
        }
    }
    if Some(value) == wanted {
        operations.len()
    } else {
        operations.len() + 1
    }
}

/// The offset and base value of the local frame scratch area, if `operation`'s scratch
/// addresses have its layout (Python `_scratch_b`).
fn scratch_b(cx: &Context, operation: OperationId) -> Option<(i64, ValueId)> {
    use crate::x86::extension_analysis::memory_property;
    use crate::x86::operands::{AddressTarget, Relocation};
    let b = memory_property(cx, operation, "b")?;
    let address = b.address.as_ref()?;
    if b.base < 0 {
        return None;
    }
    let value = operand_of(cx, operation, b.base as usize)?;
    for (name, offset) in [("a", -16), ("b", 0), ("cw", 16), ("trunc_cw", 18)] {
        let scratch = memory_property(cx, operation, name)?;
        let addr = scratch.address.as_ref()?;
        if scratch.index >= 0
            || scratch.segment.is_some()
            || scratch.base < 0
            || operand_of(cx, operation, scratch.base as usize) != Some(value)
            || addr.relocation != Relocation::Absolute
            || addr.target != AddressTarget::None
            || addr.offset != address.offset + offset
        {
            return None;
        }
    }
    Some((address.offset, value))
}

/// How the plan expands one pseudo (Python `_Expansion`).
struct Expansion {
    operation: OperationId,
    code: String,
    resident: Option<String>,
    keep: bool,
    consume: bool,
    omit_copy: bool,
    spill_input: Option<String>,
}

impl Expansion {
    fn assembly(&self, xmm_reads: Option<&mut HashSet<usize>>) -> Res<String> {
        expression_assembly_with(
            &self.code,
            self.resident.as_deref(),
            self.keep,
            self.consume,
            !self.omit_copy,
            self.spill_input.as_deref(),
            xmm_reads,
        )
    }
}

fn may_store(cx: &Context, operation: OperationId) -> bool {
    opcode_of(cx, operation).is_some_and(|opcode| opcode.info().has_trait(traits::MAY_STORE))
}

/// The second scratch slot can hold one otherwise nonresident value, local to a block (Python
/// `_spill_homes`). A kept value whose register copy is already redundant does not overwrite
/// this slot. Unknown memory writes invalidate the home.
fn spill_homes(
    cx: &Context,
    function: &MIFunction,
    expansions: &mut [Expansion],
    positions: &HashMap<OperationId, usize>,
    x87_uses: &mut HashSet<OperandId>,
) -> Res<()> {
    let blocks = function.blocks(cx);
    let mut spilled: Vec<(ValueId, usize)> = Vec::new();
    for &block in &blocks[..blocks.len() - 1] {
        let mut spill: Option<ValueId> = None;
        let mut address: Option<(i64, ValueId)> = None;
        for &operation in cx.block(block).operations() {
            let Some(&position) = positions.get(&operation) else {
                if barrier(cx, operation) || may_store(cx, operation) {
                    spill = None;
                }
                continue;
            };
            let slot = scratch_b(cx, operation);
            if spill.is_some() && (slot.is_none() || slot != address) {
                spill = None;
            }
            if let Some(spilled_value) = spill {
                let expansion = &mut expansions[position];
                for (word, value) in inputs(cx, operation, &expansion.code) {
                    if value == spilled_value {
                        expansion.spill_input = Some(word.clone());
                        let mut reads = HashSet::default();
                        expansion.assembly(Some(&mut reads))?;
                        let index: usize = word[4..].parse().expect("an input number");
                        if !reads.contains(&index) {
                            x87_uses.insert(cx.operation(operation).operands()[index]);
                        }
                        break;
                    }
                }
            }
            let expansion = &expansions[position];
            let out = output(cx, operation, &expansion.code);
            if let Some(out) = out
                && !expansion.keep
                && slot.is_some()
            {
                spill = Some(out);
                address = slot;
                match spilled.iter_mut().find(|(v, _)| *v == out) {
                    Some(entry) => entry.1 = position,
                    None => spilled.push((out, position)),
                }
            } else if may_store(cx, operation)
                || expansion
                    .assembly(None)?
                    .replace("fldt\t$b", "")
                    .contains("$b")
            {
                spill = None;
            }
        }
    }
    for (value, position) in spilled {
        if cx.value(value).uses().iter().all(|u| x87_uses.contains(u)) {
            expansions[position].omit_copy = true;
        }
    }
    Ok(())
}

/// Static instructions, memory reads and writes in one expanded pseudo (Python
/// `expansion_counts`): labels are free.
fn expansion_cost(template: &str) -> i64 {
    const NAMES: [&str; 6] = ["a", "b", "cw", "trunc_cw", "mem", "fp80_in"];
    let (mut instructions, mut loads, mut stores) = (0i64, 0i64, 0i64);
    for line in template.lines() {
        let line = line.trim();
        if line.is_empty() || line.ends_with(':') {
            continue;
        }
        instructions += 1;
        let (mnemonic, operands) = match line.split_once(char::is_whitespace) {
            Some((m, rest)) => (m, rest.trim_start()),
            None => (line, ""),
        };
        if !NAMES.iter().any(|n| operands.contains(&format!("${n}"))) {
            continue;
        }
        let destination = operands.rsplit(',').next().unwrap_or("").trim();
        let to_memory = NAMES.iter().any(|n| destination == format!("${n}"));
        if ["fst", "fist", "fnst", "set"]
            .iter()
            .any(|p| mnemonic.starts_with(p))
        {
            stores += 1;
        } else if ["fld", "fild", "fadd", "fsub", "fmul", "fdiv"]
            .iter()
            .any(|p| mnemonic.starts_with(p))
        {
            loads += 1;
        } else if mnemonic.starts_with("mov") {
            if to_memory {
                stores += 1;
            } else {
                loads += 1;
            }
        } else {
            loads += 1;
            if to_memory {
                stores += 1;
            }
        }
    }
    instructions + loads + stores
}

/// The plan of a laid-out function (Python `plan`).
pub fn plan(cx: &Context, function: &MIFunction) -> Result<RegionPlan, String> {
    let blocks = function.blocks(cx);
    let mut programs: Programs = HashMap::default();
    for &block in blocks {
        for &operation in cx.block(block).operations() {
            if let Some(code) = program_of(cx, operation) {
                programs.insert(operation, code);
            }
        }
    }
    if programs.is_empty() {
        return Ok(RegionPlan::default());
    }
    let entry = function.entry(cx).ok_or("a function without blocks")?;
    let loops = compute_loopinfo(
        entry,
        |b| cx.predecessors_iter(b),
        |b| cx.successors_iter(b),
    );
    let branches = mir_branch_probabilities(cx, function, &loops);
    let frequencies = compute_block_frequencies(&loops, &branches);
    let (entries, exits) = entries(cx, function, &programs);
    let mut result = RegionPlan::default();
    let mut saving = 0.0f64;
    let mut x87_uses: HashSet<OperandId> = HashSet::default();
    let mut expansions: Vec<Expansion> = Vec::new();
    let mut positions: HashMap<OperationId, usize> = HashMap::default();
    let mut retained: Vec<(ValueId, usize)> = Vec::new();
    for &block in &blocks[..blocks.len() - 1] {
        let weight = bounded_weight(&frequencies, block);
        let mut cache = entries.get(&block).copied();
        let wanted = exits.get(&block).copied();
        let operations: Vec<OperationId> = cx.block(block).operations().to_vec();
        for (index, &operation) in operations.iter().enumerate() {
            let code = programs.get(&operation);
            if cache.is_some()
                && (code.is_some_and(|c| peak(c) == 8)
                    || (code.is_none() && barrier(cx, operation)))
            {
                result.before.insert(operation, "fstp\t%st(0)".into());
                saving -= weight;
                cache = None;
            }
            let Some(code) = code else { continue };
            let inputs = inputs(cx, operation, code);
            let resident: Option<String> = inputs
                .iter()
                .find(|(_, v)| Some(*v) == cache)
                .map(|(w, _)| w.clone())
                .or_else(|| cache.map(|_| "__resident".to_string()));
            let next_cache = next_use(cx, &operations, index + 1, cache, &programs, wanted);
            let mut words: Vec<String> = code.split_whitespace().map(str::to_string).collect();
            if let Some(resident) = &resident
                && words.len() == 4
                && &words[1] == resident
                && words[0].contains(':')
                && matches!(words[2].as_str(), "add" | "sub" | "mul" | "div")
            {
                // Put the last use of the mirror first. Reversing subtraction or division
                // preserves operand order through the reverse op.
                words.swap(0, 1);
                if matches!(words[2].as_str(), "sub" | "div") {
                    words[2].push('r');
                }
            }
            let code = words.join(" ");
            let consume = resident
                .as_ref()
                .is_some_and(|r| code.split_whitespace().next() == Some(r.as_str()))
                && next_cache > operations.len();
            let out = output(cx, operation, &code);
            let next_output = next_use(cx, &operations, index + 1, out, &programs, wanted);
            let keep = out.is_some()
                && next_output <= operations.len()
                && (cache != wanted || wanted.is_none() || consume)
                && (next_output <= next_cache || out == wanted);
            let expansion = Expansion {
                operation,
                code: code.clone(),
                resident: resident.clone(),
                keep,
                consume,
                omit_copy: false,
                spill_input: None,
            };
            let mut xmm_reads = HashSet::default();
            expansion.assembly(Some(&mut xmm_reads))?;
            for (word, _) in &inputs {
                let operand_index: usize = word[4..].parse().expect("an input number");
                if !xmm_reads.contains(&operand_index) {
                    x87_uses.insert(cx.operation(operation).operands()[operand_index]);
                }
            }
            positions.insert(operation, expansions.len());
            if keep {
                let out = out.expect("a kept output");
                match retained.iter_mut().find(|(v, _)| *v == out) {
                    Some(entry) => entry.1 = expansions.len(),
                    None => retained.push((out, expansions.len())),
                }
            }
            expansions.push(expansion);
            if keep {
                cache = out;
            } else if consume {
                cache = None;
            }
        }
        if wanted.is_some() && cache != wanted {
            return Err("invalid x87 region exit".into());
        }
        if cache.is_some() {
            let outs: Vec<EdgeId> = cx.block(block).outgoing().to_vec();
            let dropping: Vec<EdgeId> = outs
                .iter()
                .copied()
                .filter(|&e| !entries.contains_key(&cx.edge(e).dest))
                .collect();
            result.drops.extend(dropping.iter().copied());
            if dropping.len() == outs.len() {
                saving -= weight;
            } else {
                for (index, edge) in outs.iter().enumerate() {
                    if result.drops.contains(edge) {
                        // Taken trampoline: pop + jump. Also conservatively charge a lost
                        // fallthrough to every branch execution.
                        saving -= 2.0 * weight * branches.probabilities[&block][index];
                    }
                }
                if !dropping.is_empty() {
                    saving -= weight;
                }
            }
            if outs.is_empty() {
                return Err("resident x87 value at a return".into());
            }
        }
    }
    for (value, position) in retained {
        // A surviving copy, spill, block argument, or opaque consumer still reads the physical
        // XMM register. Check exact SSA uses, not roots.
        if cx.value(value).uses().iter().all(|u| x87_uses.contains(u)) {
            expansions[position].omit_copy = true;
        }
    }
    spill_homes(cx, function, &mut expansions, &positions, &mut x87_uses)?;
    for expansion in &expansions {
        let operation = expansion.operation;
        let opcode = opcode_of(cx, operation).ok_or("an x87 program of no instruction")?;
        let original = if crate::x86::fp80_opcodes::is_expression(opcode) {
            let program = super::function::property_template(cx, operation, opcode, "program")
                .ok_or("an expression without its program")?;
            expression_assembly(&program, None, false, false)?
        } else {
            if opcode.info().asm.is_empty() {
                return Err(format!("{} has no template", opcode.name()));
            }
            opcode.info().asm.to_string()
        };
        let template = expansion.assembly(None)?;
        let block = cx.operation(operation).block.ok_or("an unplaced pseudo")?;
        saving += bounded_weight(&frequencies, block)
            * (expansion_cost(&original) - expansion_cost(&template)) as f64;
        result.templates.insert(operation, template);
    }
    // Count expanded instructions and memory accesses, including every exit. A nonprofitable
    // region falls back to the ordinary balanced templates.
    if saving <= 0.0 {
        return Ok(RegionPlan::default());
    }
    for &block in &blocks[..blocks.len() - 1] {
        let outs = cx.block(block).outgoing();
        let dropping: Vec<EdgeId> = outs
            .iter()
            .copied()
            .filter(|e| result.drops.contains(e))
            .collect();
        if !dropping.is_empty() && dropping.len() == outs.len() {
            let terminator = *cx
                .block(block)
                .operations()
                .last()
                .ok_or("an empty block")?;
            result.before.insert(terminator, "fstp\t%st(0)".into());
            for edge in dropping {
                result.drops.remove(&edge);
            }
        }
    }
    Ok(result)
}
