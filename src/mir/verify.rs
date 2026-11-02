use super::*;
use crate::ir::{ValueProducer, VerifyError, VerifyOptions};
use std::collections::{HashMap, HashSet, VecDeque};

fn report(errors: &mut Vec<VerifyError>, context: &str, message: impl Into<String>) {
    errors.push(VerifyError {
        context: context.into(),
        message: message.into(),
    });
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
        let mut errors = c.verify_region(self.body, options);
        let mut labels = HashSet::new();
        let mut names = HashSet::new();
        let mut stack_names = HashSet::new();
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
                    if let Some(v) = c.operand(operand).value
                        && c.value(v).ty != c.value(arg).ty
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "edge operand type differs from destination argument type",
                        );
                    }
                }
            }
            for &o in block.operations() {
                let op = c.operation(o);
                let ctx = format!("{ctx}, g.{}", c.op_name(op.name).name);
                let Some(generic_op) = GenericOp::from_id(op.name) else {
                    report(&mut errors, &ctx, "only generic operations are supported");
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
                        && &c.value(v).ty != t
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "operand constraint does not match value type",
                        );
                    }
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
                    GenericOp::Unreachable if (!inputs.is_empty() || !outputs.is_empty() || edges != 0) => {
                        report(
                            &mut errors,
                            &ctx,
                            "unreachable cannot have inputs, results or successors",
                        );
                    }
                    GenericOp::Add
                    | GenericOp::Sub
                    | GenericOp::Mul
                    | GenericOp::Udiv
                    | GenericOp::Sdiv
                    | GenericOp::Urem
                    | GenericOp::Srem
                    | GenericOp::Shl
                    | GenericOp::Lshr
                    | GenericOp::Ashr
                    | GenericOp::And
                    | GenericOp::Or
                    | GenericOp::Xor
                    | GenericOp::Fadd
                    | GenericOp::Fsub
                    | GenericOp::Fmul
                    | GenericOp::Fdiv
                    | GenericOp::Frem
                        if (inputs.len() != 2
                            || outputs.len() != 1
                            || inputs[0] != inputs[1]
                            || outputs[0] != inputs[0]) =>
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "binary operation requires two operands and one result of the same type",
                        );
                    }
                    GenericOp::Icmp | GenericOp::Fcmp => {
                        if inputs.len() != 2
                            || outputs.len() != 1
                            || inputs[0] != inputs[1]
                            || !boolean_type(outputs[0])
                        {
                            report(
                                &mut errors,
                                &ctx,
                                "comparison requires two matching inputs and an i1 result",
                            );
                        }
                        if !matches!(p.generic, GenericProps::Compare(_)) {
                            report(
                                &mut errors,
                                &ctx,
                                "comparison requires a symbolic pred attribute",
                            );
                        }
                    }
                    GenericOp::Select
                        if (inputs.len() != 3
                            || outputs.len() != 1
                            || !boolean_type(inputs[0])
                            || inputs[1] != inputs[2]
                            || outputs[0] != inputs[1]) =>
                    {
                        report(
                            &mut errors,
                            &ctx,
                            "select requires an i1 condition and two values matching its result type",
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
                        if (!inputs.is_empty() || outputs.len() != 1 || !matches!(p.generic, GenericProps::Plain(_) | GenericProps::Arbitrary(_))) =>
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
    match t {
        Type::Scalar { bits, source } => source.as_deref().map_or(*bits == 1, |s| s == "i1"),
        Type::Llvm(s) => s == "i1",
        _ => false,
    }
}
fn integer_literal(s: &str) -> bool {
    let s = s.strip_prefix(['-', '+']).unwrap_or(s);
    if let Some(s) = s.strip_prefix("0x") {
        !s.is_empty() && s.bytes().all(|b| b.is_ascii_hexdigit())
    } else {
        !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())
    }
}
fn check_cycles(c: &Context, b: BlockId, ctx: &str, errors: &mut Vec<VerifyError>) {
    let operations = c.block(b).operations();
    let mut degree: HashMap<_, usize> = operations.iter().map(|&o| (o, 0)).collect();
    let mut users: HashMap<_, Vec<_>> = HashMap::new();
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
