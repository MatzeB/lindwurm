//! Balanced x87 expression pseudos as assembly (Python `x86/fp80_expression.py` `assembly`).
use crate::x86::instructions::Opcode;

type Res<T> = Result<T, String>;

/// An assembly template whose input numbers are MIR operand indices. Inputs and private scratch
/// addresses are substituted by the emitter.
pub fn expression_assembly(
    program: &str,
    resident: Option<&str>,
    keep_result: bool,
    consume_resident: bool,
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
            } else if matches!(kind, "f80" | "f64" | "f32") {
                let suffix = match kind {
                    "f80" => "t",
                    "f64" => "l",
                    _ => "s",
                };
                code.push(format!("movups\t$input{number}, $a"));
                code.push(format!("fld{suffix}\t$a"));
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
            let opcode = Opcode::by_name(&format!("X87_CMP80_{predicate}"))
                .ok_or_else(|| format!("no comparison {predicate}"))?;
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
                code.push("fld\t%st(0)".into());
            }
            code.push(format!("fstp{suffix}\t$b"));
            code.push("movups\t$b, $dst".into());
            keep_base(&mut sources);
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
// Costed one-value x87 residency over allocated, laid-out MIR (Python `x86/fp80_regions.py`).
//
// XMM copies remain the allocator's source of truth. A region retains a mirror on the x87
// stack, substitutes stack-register reads, and can consume its last use directly. Across CFG
// edges every predecessor must provide the same value (or the corresponding block argument).
// Edges leaving a region only pop; this planner never introduces memory accesses outside an
// existing scratch pseudo. Calls, inline assembly, opaque x87 operations and deep programs end
// residency. No MIR, scheduling, frame or register-allocation decision is changed here.

use crate::hash::{HashMap, HashSet};

use crate::graph::block_frequency::compute_block_frequencies;
use crate::graph::loops::compute_loopinfo;
use crate::ir::{BlockId, EdgeId, OperationId, ValueId, ValueProducer};
use crate::mir::branch_probability::mir_branch_probabilities;
use crate::mir::{Context, MIFunction};
use crate::x86::extension::opcode_of;
use crate::x86::instructions::{ControlFlow, INLINEASM, OperandSpec, traits};
use crate::x86::regalloc::support::bounded_weight;

#[derive(Default)]
pub struct RegionPlan {
    pub templates: HashMap<OperationId, String>,
    pub before: HashMap<OperationId, String>,
    pub drops: HashSet<EdgeId>,
}

/// The x87 program an operation stands for, if it is one of the pseudos.
fn program_of(cx: &Context, operation: OperationId) -> Option<String> {
    let opcode = opcode_of(cx, operation)?;
    let name = opcode.name().strip_prefix("X87_")?;
    if matches!(name, "EXPR32" | "EXPR64" | "EXPR80") {
        return super::function::property_template(cx, operation, opcode, "program");
    }
    if let Some(mnemonic) = name
        .strip_suffix("80")
        .and_then(|n| n.strip_prefix('F'))
        .filter(|m| matches!(*m, "ADD" | "SUB" | "MUL" | "DIV"))
    {
        return Some(format!("f80:2 f80:1 {} out80", mnemonic.to_lowercase()));
    }
    if let Some(predicate) = name.strip_prefix("CMP80_") {
        return Some(format!("f80:2 f80:1 cmp.{predicate}"));
    }
    Some(
        match name {
            "EXT3280" => "f32:1 out80",
            "EXT6480" => "f64:1 out80",
            "TRUNC8032" => "f80:1 outf32",
            "TRUNC8064" => "f80:1 outf64",
            "SI32TO80" => "s32:1 out80",
            "SI64TO80" => "s64:1 out80",
            "80TOSI32" => "f80:1 outi32",
            "80TOSI64" => "f80:1 outi64",
            "80TOSI32_TRUNCATE" => "f80:1 outi32t",
            "80TOSI64_TRUNCATE" => "f80:1 outi64t",
            "SQRT80" => "f80:1 sqrt out80",
            "LOAD80" => "mem80 out80",
            "STORE80" => "f80:1 outmem80",
            _ => return None,
        }
        .to_string(),
    )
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
        if !matches!(opcode.name(), "MOVAPSrr" | "VMOVAPSrr") {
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
    let name = opcode.name();
    !matches!(
        info.control_flow,
        ControlFlow::None | ControlFlow::Jump | ControlFlow::Conditional
    ) || info.has_trait(traits::IS_CALL)
        || opcode == INLINEASM
        || (name.starts_with("X87_") && !name.starts_with("X87_EXPR"))
        || [
            "FLD", "FST", "FILD", "FIST", "FUCOM", "FCOM", "FXCH", "EMMS",
        ]
        .iter()
        .any(|p| name.starts_with(p))
}

fn peak(code: &str) -> usize {
    let (mut depth, mut peak) = (0usize, 0usize);
    for word in code.split_whitespace() {
        if word.contains(':') || word == "mem80" {
            depth += 1;
            peak = peak.max(depth);
        } else if matches!(word, "add" | "sub" | "mul" | "div") {
            depth = depth.saturating_sub(1);
        }
    }
    peak
}

fn incoming(cx: &Context, edge: EdgeId, wanted: ValueId) -> ValueId {
    if cx.value(wanted).owner == ValueProducer::Block(cx.edge(edge).dest) {
        let operand = cx.edge(edge).operands()[cx.value(wanted).number];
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

/// Static instructions, memory reads and writes in one expanded pseudo (Python
/// `expansion_counts`): labels are free.
fn expansion_cost(template: &str) -> i64 {
    const NAMES: [&str; 5] = ["a", "b", "cw", "trunc_cw", "mem"];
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
    let loops = compute_loopinfo(entry, |b| cx.predecessors(b), |b| cx.successors(b));
    let branches = mir_branch_probabilities(cx, function, &loops);
    let frequencies = compute_block_frequencies(&loops, &branches);
    let (entries, exits) = entries(cx, function, &programs);
    let mut result = RegionPlan::default();
    let mut saving = 0.0f64;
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
            let template = expression_assembly(&code, resident.as_deref(), keep, consume)?;
            let opcode = opcode_of(cx, operation).ok_or("an x87 program of no instruction")?;
            let original = if matches!(opcode.name(), "X87_EXPR32" | "X87_EXPR64" | "X87_EXPR80") {
                expression_assembly(&code, None, false, false)?
            } else {
                if opcode.info().asm.is_empty() {
                    return Err(format!("{} has no template", opcode.name()));
                }
                opcode.info().asm.to_string()
            };
            saving += weight * (expansion_cost(&original) - expansion_cost(&template)) as f64;
            result.templates.insert(operation, template);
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
    // A nonprofitable region falls back to the ordinary balanced templates.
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
