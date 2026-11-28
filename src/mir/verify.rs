use super::*;
use crate::ir::{FastMap as HashMap, FastSet as HashSet};
use crate::ir::{ValueProducer, VerifyError, VerifyOptions};
use std::collections::VecDeque;

fn report(errors: &mut Vec<VerifyError>, context: &str, message: impl Into<String>) {
    errors.push(VerifyError {
        context: context.into(),
        message: message.into(),
    });
}
/// The unwinder lands in a landing pad from the invoke ending the only predecessor, on the
/// second of that block's two edges, with its arguments set: after instruction selection those
/// of a fixed register, before it every one but the state, the exception value. The edge feeds
/// exactly those `arbitrary` values. Other arguments are ordinary ones, such as a value the
/// allocator keeps in a callee-saved register across the call (Python's `_check_landing_pad`).
fn check_landing_pad(c: &Context, pad: BlockId, ctx: &str, errors: &mut Vec<VerifyError>) {
    let block = c.block(pad);
    let &[edge] = block.incoming() else {
        report(
            errors,
            ctx,
            "A landing pad has exactly one predecessor, its invoke",
        );
        return;
    };
    let outs = c.block(c.edge(edge).source).outgoing();
    if outs.len() != 2 || outs[1] != edge {
        report(
            errors,
            ctx,
            "A landing pad is entered by the second edge of its invoke",
        );
    }
    for (&argument, &operand) in block.arguments().iter().zip(c.edge(edge).operands()) {
        let value = c.operand(operand).value;
        let ty = &c.value(argument).ty;
        if matches!(ty, Type::Scalar { .. } | Type::Llvm(_) | Type::Fixed(..)) {
            // Not selected yet: the value need not stand next to the invoke.
            if !value.is_some_and(|v| state::is_arbitrary_instance(c, v)) {
                report(
                    errors,
                    ctx,
                    "A landing pad's exception value is set by the unwinder",
                );
            }
            continue;
        }
        let fixed = matches!(ty, Type::Register(_));
        if fixed != value.is_some_and(|v| state::is_arbitrary(c, v)) {
            report(
                errors,
                ctx,
                "A landing pad's fixed-register arguments, and only those, are set by the unwinder",
            );
        }
    }
}

impl Module {
    pub fn verify(&self) -> Vec<VerifyError> {
        let mut errors = Vec::new();
        if self.target.triple.trim().is_empty() || self.target.data_layout.trim().is_empty() {
            report(
                &mut errors,
                "module",
                "target triple and datalayout must be nonempty",
            );
        }
        for function in &self.functions {
            errors.extend(function.verify(&self.context));
        }
        errors
    }
}
impl MIFunction {
    pub fn verify(&self, c: &Context) -> Vec<VerifyError> {
        let options = VerifyOptions {
            scheduled: self.properties.contains(&FunctionProperty::Scheduled),
            ..Default::default()
        };
        let registers_assigned = self
            .properties
            .contains(&FunctionProperty::RegistersAssigned);
        let mut errors = c.verify_region(self.body, options);
        let mut labels = HashSet::default();
        let mut names = HashSet::default();
        let mut stack_names = HashSet::default();
        for slot in &self.stack_objects {
            if !stack_names.insert(&slot.name) {
                report(&mut errors, &self.name, "duplicate stack object name");
            }
            if !slot.alignment.is_power_of_two() {
                report(
                    &mut errors,
                    &self.name,
                    "stack alignment must be a positive power of two",
                );
            }
        }
        for &b in self.blocks(c) {
            let block = c.block(b);
            let ctx = format!("func @{}, block ^{}", self.name, block.label);
            if !labels.insert(&block.label) {
                report(&mut errors, &ctx, "duplicate block label");
            }
            if !block.properties.alignment.is_power_of_two() {
                report(&mut errors, &ctx, "invalid block alignment");
            }
            if block.properties.landing_pad {
                check_landing_pad(c, b, &ctx, &mut errors);
            }
            for &v in block.arguments().iter().chain(
                block
                    .operations()
                    .iter()
                    .flat_map(|&o| c.operation(o).results()),
            ) {
                let value = c.value(v);
                if let Some(name) = &value.name
                    && !names.insert((value.numbered, name))
                {
                    report(&mut errors, &ctx, "duplicate SSA name");
                }
                match &value.ty {
                    Type::Scalar { bits: 0, .. } => {
                        report(&mut errors, &ctx, "zero-width integer type")
                    }
                    Type::StackContents(name) if !stack_names.contains(name) => report(
                        &mut errors,
                        &ctx,
                        format!("unknown stack object '{name}' in contents type"),
                    ),
                    Type::Llvm(s) if s.trim().is_empty() => {
                        report(&mut errors, &ctx, "empty LLVM type")
                    }
                    _ => {}
                }
            }
            for &e in block.outgoing() {
                let edge = c.edge(e);
                for (&operand, &arg) in edge.operands().iter().zip(c.block(edge.dest).arguments()) {
                    let machine = |ty: &Type| matches!(ty, Type::Register(_) | Type::Class(_));
                    let operand_machine = c
                        .operand(operand)
                        .value
                        .is_some_and(|v| machine(&c.value(v).ty));
                    if machine(&c.value(arg).ty)
                        || (operand_machine && matches!(c.value(arg).ty, Type::Fixed(..)))
                    {
                        if let Some(v) = c.operand(operand).value
                            && let Err(message) = super::verify_machine::check_edge(
                                &c.value(arg).ty,
                                &c.value(v).ty,
                                registers_assigned,
                            )
                        {
                            report(&mut errors, &ctx, message);
                        }
                        continue;
                    }
                    // Nothing is transferred from an arbitrary value (Python's
                    // `_check_block_edge_operand`).
                    let Some(v) = c.operand(operand).value else {
                        continue;
                    };
                    if state::is_arbitrary(c, v) {
                        continue;
                    }
                    if let Some(message) =
                        crate::isel::generic_type_verify::edge_type_error(c, arg, v)
                    {
                        report(&mut errors, &ctx, message);
                    }
                    if c.value(arg).ty == Type::State && c.value(v).ty != Type::State {
                        report(
                            &mut errors,
                            &ctx,
                            "Expected state value to match block argument",
                        );
                    }
                }
            }
            for &o in block.operations() {
                let op = c.operation(o);
                let ctx =
                    crate::ir::LazyStr::new(|| format!("{ctx}, g.{}", c.op_name(op.name).name));
                let Some(generic_op) = GenericOp::from_id(op.name) else {
                    if let Some(opcode) = super::x86_instructions::instruction_of(c, op.name) {
                        let location = || ctx.to_string();
                        super::verify_machine::MachineCheck {
                            context: c,
                            function: self,
                            registers_assigned,
                            errors: &mut errors,
                            location: &location,
                        }
                        .check_operation(
                            op,
                            opcode,
                            block.outgoing().len(),
                        );
                        continue;
                    }
                    if super::x86_ops::X86Op::from_id(op.name).is_none() {
                        report(
                            &mut errors,
                            &ctx,
                            "only generic and x86 operations are supported",
                        );
                    } else {
                        // The operations of the x86 dialect declare no state.
                        for message in generic_state_errors(c, o, &NO_STATE) {
                            report(&mut errors, &ctx, message);
                        }
                    }
                    continue;
                };
                let Some(p) = op.properties::<OperationProperties>() else {
                    report(
                        &mut errors,
                        &ctx,
                        "wrong property object type for generic MIR",
                    );
                    continue;
                };
                if p.operand_constraints.len() != op.operands().len() {
                    report(
                        &mut errors,
                        &ctx,
                        "operand constraint count differs from operand count",
                    );
                }
                for (&id, constraint) in op.operands().iter().zip(&p.operand_constraints) {
                    if let (Some(v), Some(t)) = (c.operand(id).value, constraint)
                        && !matches!(t, Type::Register(_) | Type::Class(_))
                        && &c.value(v).ty != t
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "operand constraint does not match value type",
                        );
                    }
                }
                for message in generic_state_errors(c, o, generic_op.info()) {
                    report(&mut errors, &ctx, message);
                }
                if !generic_op
                    .info()
                    .traits
                    .contains(&generic::GenericTrait::MiOperation)
                {
                    for message in
                        crate::isel::generic_type_verify::generic_type_errors(c, o, generic_op)
                    {
                        report(&mut errors, &ctx, message);
                    }
                }
                if p.profiled_probabilities && p.successor_probabilities.is_none() {
                    report(
                        &mut errors,
                        &ctx,
                        "Profiled mark without successor probabilities",
                    );
                }
                if let Some(probs) = &p.successor_probabilities {
                    if !generic_op.is_terminator() || probs.len() != block.outgoing().len() {
                        report(
                            &mut errors,
                            &ctx,
                            "probability count must match terminator successor count",
                        );
                    }
                    let sum: u64 = probs.iter().map(|&n| u64::from(n)).sum();
                    if sum.abs_diff(1 << 31) > probs.len() as u64
                        || probs.iter().any(|&p| p > 1 << 31)
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "successor probabilities must sum to 2^31 within rounding",
                        );
                    }
                }
                if let GenericProps::Load(load) = &p.generic
                    && load.extension.is_some()
                {
                    let logical =
                        op.results()
                            .first()
                            .and_then(|&r| match c.value(r).ty.unconstrained() {
                                Type::Llvm(text) => match LlvmType::from_mir_text(text) {
                                    LlvmType::Integer(bits) => Some(bits),
                                    _ => None,
                                },
                                Type::Scalar { bits, source: None } => Some(*bits),
                                Type::Scalar {
                                    source: Some(source),
                                    ..
                                } => match LlvmType::from_mir_text(source) {
                                    LlvmType::Integer(bits) => Some(bits),
                                    _ => None,
                                },
                                _ => None,
                            });
                    if !logical.is_some_and(|bits| {
                        load.memory_bits.is_some_and(|width| {
                            width > 0 && width % 8 == 0 && width < i64::from(bits)
                        })
                    }) {
                        report(
                            &mut errors,
                            &ctx,
                            "Extending load needs a narrower explicit whole-byte width",
                        );
                    }
                    if load.ordering.is_some() || load.elementwise {
                        report(
                            &mut errors,
                            &ctx,
                            "Extending load must be an ordinary scalar load",
                        );
                    }
                }
                // Invalid/unresolved operands were diagnosed structurally; avoid cascading failures.
                let Some(inputs) = op
                    .operands()
                    .iter()
                    .map(|&id| c.operand(id).value.map(|v| &c.value(v).ty))
                    .collect::<Option<Vec<_>>>()
                else {
                    continue;
                };
                let outputs: Vec<_> = op.results().iter().map(|&v| &c.value(v).ty).collect();
                let edges = block.outgoing().len();
                match generic_op {
                    GenericOp::Br => {
                        if !outputs.is_empty()
                            || !((inputs.is_empty() && edges == 1)
                                || (inputs.len() == 1 && edges == 2))
                        {
                            report(
                                &mut errors,
                                &ctx,
                                "br needs one successor, or a condition and two successors, and no results",
                            );
                        }
                        if inputs.len() == 1 && !boolean_type(inputs[0]) {
                            report(
                                &mut errors,
                                &ctx,
                                "branch condition must have logical type i1",
                            );
                        }
                    }
                    GenericOp::Return => {
                        if !inputs.is_empty() || !outputs.is_empty() || edges != 1 {
                            report(
                                &mut errors,
                                &ctx,
                                "return carries its values on one exit edge, without operands or results",
                            );
                        }
                        if block
                            .outgoing()
                            .first()
                            .is_some_and(|&e| Some(c.edge(e).dest) != self.exit(c))
                        {
                            report(
                                &mut errors,
                                &ctx,
                                "return must target the function exit block",
                            );
                        }
                    }
                    GenericOp::Icmp | GenericOp::Fcmp
                        if !matches!(p.generic, GenericProps::Compare(_)) =>
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "comparison requires a symbolic pred attribute",
                        );
                    }
                    GenericOp::Iconst
                    | GenericOp::Fconst
                    | GenericOp::Constant
                    | GenericOp::Global
                    | GenericOp::ThreadLocal => {
                        let has_payload = match &p.generic {
                            GenericProps::IConst(_) | GenericProps::FConst(_) => true,
                            GenericProps::LlvmSource(source) => {
                                source.payload != DataValue::Null
                                    || source.attributes.contains_key("constant")
                            }
                            _ => false,
                        };
                        if !inputs.is_empty() || outputs.len() != 1 || !has_payload {
                            report(
                                &mut errors,
                                &ctx,
                                "constant/global requires a payload, one result and no operands",
                            );
                        }
                        if generic_op == GenericOp::Iconst
                            && !matches!(p.generic, GenericProps::IConst(_))
                        {
                            report(&mut errors, &ctx, "iconst payload must be an integer");
                        }
                    }
                    GenericOp::Undef | GenericOp::Poison | GenericOp::Arbitrary
                        if (!inputs.is_empty()
                            || outputs.len() != 1
                            || !matches!(
                                p.generic,
                                GenericProps::Plain(_) | GenericProps::Arbitrary(_)
                            )) =>
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "undefined/arbitrary value requires one result, no operands and no payload",
                        );
                    }
                    GenericOp::StateJoin
                        if (inputs.is_empty()
                            || inputs.iter().any(|t| **t != Type::State)
                            || outputs != vec![&Type::State]) =>
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "state_join requires state inputs and one state result",
                        );
                    }
                    GenericOp::FrameSetup
                        if (inputs != vec![&Type::State] || outputs != vec![&Type::State]) =>
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "frame_setup requires one state input and one state result",
                        );
                    }
                    _ => {}
                }
            }
            check_cycles(c, b, &ctx, &mut errors);
        }
        errors
    }
}
fn boolean_type(t: &Type) -> bool {
    match t.unconstrained() {
        Type::Scalar { bits, source } => source.as_deref().map_or(*bits == 1, |s| s == "i1"),
        Type::Llvm(s) => s == "i1",
        _ => false,
    }
}
fn check_cycles(c: &Context, b: BlockId, ctx: &str, errors: &mut Vec<VerifyError>) {
    let operations = c.block(b).operations();
    let mut degree: HashMap<_, usize> = operations.iter().map(|&o| (o, 0)).collect();
    let mut users: HashMap<_, Vec<_>> = HashMap::default();
    for &o in operations {
        for &id in c.operation(o).operands() {
            if let Some(v) = c.operand(id).value
                && let ValueProducer::Operation(p) = c.value(v).owner
                && degree.contains_key(&p)
            {
                *degree.get_mut(&o).unwrap() += 1;
                users.entry(p).or_default().push(o);
            }
        }
    }
    let mut queue: VecDeque<_> = operations
        .iter()
        .copied()
        .filter(|o| degree[o] == 0)
        .collect();
    let mut count = 0;
    while let Some(o) = queue.pop_front() {
        count += 1;
        if let Some(users) = users.get(&o) {
            for u in users {
                let d = degree.get_mut(u).unwrap();
                *d -= 1;
                if *d == 0 {
                    queue.push_back(*u);
                }
            }
        }
    }
    if count != operations.len() {
        report(errors, ctx, "cyclic operation dependencies within block");
    }
}

/// What an opcode that declares no state is held to.
const NO_STATE: generic::GenericInfo = generic::GenericInfo {
    state_slots: &[],
    trailing_state: None,
    ..generic::GENERIC_INFO[0]
};

/// The state a generic opcode declares, and no other: fixed slots, a trailing state, or none
/// (Python's `_check_generic_state`).
fn generic_state_errors(
    c: &Context,
    operation: OperationId,
    info: &generic::GenericInfo,
) -> Vec<String> {
    let op = c.operation(operation);
    let operands: Vec<Option<ValueId>> =
        op.operands().iter().map(|&o| c.operand(o).value).collect();
    let read: Vec<usize> = operands
        .iter()
        .enumerate()
        .filter(|(_, v)| v.is_some_and(|v| c.value(v).ty == Type::State))
        .map(|(i, _)| i)
        .collect();
    let written: Vec<usize> = op
        .results()
        .iter()
        .enumerate()
        .filter(|(_, v)| c.value(**v).ty == Type::State)
        .map(|(i, _)| i)
        .collect();
    let mut errors = Vec::new();
    if info.traits.contains(&generic::GenericTrait::MiOperation) {
        // The MIR layer's own operations (state joins, arbitrary states, frame setup) are held to
        // their operand descriptions, as machine instructions are (Python's
        // `_check_operand_specs`).
        for &(is_result, index) in info.state_slots {
            let index = usize::from(index);
            if is_result {
                match op.results().get(index) {
                    None => errors.push(format!("missing result {index} (None)")),
                    Some(&v) if c.value(v).ty == Type::State => {}
                    Some(_) => errors.push(format!("result {index} (None) must be a state")),
                }
            } else {
                match operands.get(index) {
                    None => errors.push(format!("missing operand {index} (None)")),
                    Some(Some(v)) if c.value(*v).ty == Type::State => {}
                    Some(_) => errors.push(format!("operand {index} (None) must be a state")),
                }
            }
        }
        return errors;
    }
    let (mut reads, mut writes) = (false, false);
    for &(is_result, index) in info.state_slots {
        let index = usize::from(index);
        if is_result {
            writes = true;
            if op.results().len() != index + 1 || written != [index] {
                errors.push(format!(
                    "Expected exactly one state result, at index {index}"
                ));
            }
        } else {
            reads = true;
            if operands.len() != index + 1 || read != [index] {
                errors.push(format!(
                    "Expected exactly one state operand, at index {index}"
                ));
            }
        }
    }
    if let Some(spec) = info.trailing_state {
        reads = true;
        writes = true;
        trailing_state_errors(
            c,
            &operands,
            op.results().len(),
            spec,
            &read,
            &written,
            &mut errors,
        );
    }
    if !reads && !read.is_empty() {
        errors.push("The opcode reads no state".into());
    }
    if !writes && !written.is_empty() {
        errors.push("The opcode writes no state".into());
    }
    errors
}

/// A state last among the operands and, if the opcode writes one, the results; with `optional`
/// none at all. Reading the arbitrary state orders nothing, so the operation then need not write
/// one (Python's `_check_trailing_state`).
fn trailing_state_errors(
    c: &Context,
    operands: &[Option<ValueId>],
    results: usize,
    spec: generic::TrailingState,
    read: &[usize],
    written: &[usize],
    errors: &mut Vec<String>,
) {
    let Some(&last_read) = read.last() else {
        if !spec.optional {
            errors.push("Expected a state operand, the last".into());
        } else if !written.is_empty() {
            errors.push("A state result needs a state operand".into());
        }
        return;
    };
    if read != [operands.len() - 1] {
        errors.push("Expected exactly one state operand, the last".into());
    }
    if !spec.writes {
        if !written.is_empty() {
            errors.push("The opcode writes no state".into());
        }
    } else if written != [results.wrapping_sub(1)]
        && (!written.is_empty() || !operands[last_read].is_some_and(|v| state::is_arbitrary(c, v)))
    {
        errors.push("Expected exactly one state result, the last".into());
    }
}
