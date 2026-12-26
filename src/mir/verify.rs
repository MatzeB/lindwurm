use super::invoke_results::{invoke_result_reaches, is_invoke_result};
use super::*;
use crate::ir::{FastMap as HashMap, FastSet as HashSet};
use crate::ir::{LazyStr, ValueProducer, VerifyError, VerifyOptions};
use crate::x86::registers::RegisterUnits;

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
fn check_landing_pad(
    c: &Context,
    pad: BlockId,
    ctx: &LazyStr<impl Fn() -> String>,
    errors: &mut Vec<VerifyError>,
) {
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
    if !matches!(outs.len(), 2 | 3) || outs[1] != edge {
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

/// CFG edits preserve outgoing slots or update their probabilities. Rounding permits one
/// numerator of error per edge in their sum (Python's `_check_successor_probabilities`).
fn check_successor_probabilities(
    c: &Context,
    block: BlockId,
    ctx: &LazyStr<impl Fn() -> String>,
    errors: &mut Vec<VerifyError>,
) {
    let properties = &c.block(block).properties;
    let Some(probabilities) = &properties.successor_probabilities else {
        if properties.profiled_probabilities {
            report(errors, ctx, "Profiled mark without successor probabilities");
        }
        return;
    };
    let edges = c.block(block).outgoing().len();
    if probabilities.len() != edges || probabilities.len() < 2 {
        report(
            errors,
            ctx,
            format!(
                "{} successor probabilities for {edges} outgoing edges",
                probabilities.len()
            ),
        );
    } else {
        let sum: i64 = probabilities.iter().map(|&p| i64::from(p)).sum();
        if (sum - (1 << 31)).abs() > probabilities.len() as i64 {
            report(errors, ctx, "Successor probabilities do not sum to 1");
        }
    }
}

/// Verify the cumulative type guarantees in one walk over definitions.
pub(crate) fn check_generic_phase(
    c: &Context,
    f: &MIFunction,
    data: Option<&crate::llvm_ir::Module>,
    target: Option<&MIRTarget>,
    errors: &mut Vec<VerifyError>,
) {
    use crate::isel::{
        aggregates::{splits_argument, splits_operation},
        phases::GenericPhase::*,
        rewrite::matchers,
        vector_legalize::illegal_vector_result,
        wide_integers::{wide_bitcast_integer, wide_computation},
    };
    let Some(phase) = f.generic_phase.get() else {
        return;
    };
    if phase == Transferred {
        return;
    }
    let vectors = phase >= VectorPieces;
    // Captures are checked before the driver installs the full module policy.
    let fallback = if vectors && f.policy.is_none() {
        crate::x86::policy::X86Policy::of_function(f).ok()
    } else {
        None
    };
    let policy = f
        .policy
        .as_ref()
        .or(fallback.as_ref())
        .map(crate::x86::vector_legalize::widest_vector_policy);
    let scalars = phase >= ScalarCarriers;
    let layout = std::cell::OnceCell::new();
    let carrier = |value: ValueId, block: BlockId, errors: &mut Vec<VerifyError>| {
        let v = c.value(value);
        let Type::Llvm(text) = &v.ty else { return };
        if !text.starts_with(['i', 'p']) {
            return;
        }
        let ty = LlvmType::from_mir_text(text);
        let Some(width) = crate::isel::legalize::required_carrier(
            &ty,
            crate::x86::legalize::x86_scalar_legalization().policy,
            layout.get_or_init(|| match target {
                Some(target) => crate::isel::rewrite::module_layout(target, data),
                None => data
                    .map(crate::llvm_ir::DataLayout::for_module)
                    .unwrap_or_default(),
            }),
        ) else {
            return;
        };
        let place = match v.owner {
            ValueProducer::Block(_) => format!("argument {}", v.number()),
            ValueProducer::Operation(op) => c.operation_name(op).to_string(),
        };
        report(
            errors,
            &format!(
                "^{} {place} in phase SCALAR_CARRIERS",
                c.block(block).label.to_text()
            ),
            format!("expected {width}-bit carrier after legalize_scalar_types"),
        );
    };
    crate::mir::identified_types(data).with(|| {
        for &b in f.blocks(c) {
            let block = c.block(b);
            for &arg in block.arguments() {
                if scalars {
                    carrier(arg, b, errors);
                }
                if splits_argument(c, f, b, arg) {
                    report(
                        errors,
                        &format!(
                            "^{} argument {} in phase {}",
                            block.label.to_text(),
                            c.value(arg).number(),
                            phase.name()
                        ),
                        "aggregate after split_aggregates",
                    );
                }
            }
            for &op in block.operations() {
                let operation = c.operation(op);
                let name = GenericOp::from_id(operation.name);
                let problem = if name.is_some_and(|name| splits_operation(c, op, name)) {
                    Some("aggregate after split_aggregates")
                } else if vectors
                    && name == Some(GenericOp::Bitcast)
                    && wide_bitcast_integer(
                        &matchers::value_type(
                            c,
                            matchers::operand_value(c, operation.operands()[0]),
                        ),
                        &matchers::value_type(c, operation.results()[0]),
                    )
                    .is_some()
                {
                    Some("wide vector bitcast after legalize_x86_vectors")
                } else if vectors
                    && name
                        .zip(policy.as_ref())
                        .is_some_and(|(name, policy)| illegal_vector_result(c, op, name, policy))
                {
                    Some("illegal vector piece after legalize_x86_vectors")
                } else if phase >= WideIntegersLowered && wide_computation(c, op) {
                    Some("wide integer computation after lower_wide_integers")
                } else {
                    None
                };
                if let Some(problem) = problem {
                    report(
                        errors,
                        &format!(
                            "^{} {} in phase {}",
                            block.label.to_text(),
                            c.operation_name(op),
                            phase.name()
                        ),
                        problem,
                    );
                }
                if scalars {
                    for &value in operation.results() {
                        carrier(value, b, errors);
                    }
                }
            }
        }
    });
}

impl Module {
    pub fn verify(&self) -> Vec<VerifyError> {
        self.verify_with(&[], |_| RegisterUnits::EMPTY)
    }
    /// [`Module::verify`], also checking that scheduled values of the `unspillable` registers
    /// (x86's flags) are not overwritten while still read, and that no value is in a register of
    /// the units that `unavailable` gives for its function.
    pub fn verify_with(
        &self,
        unspillable: &[crate::x86::registers::Register],
        unavailable: impl Fn(&MIFunction) -> RegisterUnits,
    ) -> Vec<VerifyError> {
        self.verify_functions(unspillable, unavailable, false)
    }

    /// The driver checks parsed MIR one function at a time, stopping after the
    /// first function with errors (Python's cg_mir).
    pub(crate) fn verify_parsed(
        &self,
        unspillable: &[crate::x86::registers::Register],
        unavailable: impl Fn(&MIFunction) -> RegisterUnits,
    ) -> Vec<VerifyError> {
        self.verify_functions(unspillable, unavailable, true)
    }

    fn verify_functions(
        &self,
        unspillable: &[crate::x86::registers::Register],
        unavailable: impl Fn(&MIFunction) -> RegisterUnits,
        stop_on_error: bool,
    ) -> Vec<VerifyError> {
        let mut errors = Vec::new();
        // What a call's callee says of it is in the module's data, which parsed MIR has in its
        // `data` blocks until the driver reads them.
        let parsed;
        let data = match &self.data {
            Some(data) => Some(data),
            None => {
                parsed = self.parse_data_blocks();
                parsed.as_ref()
            }
        };
        if self.target.triple.trim().is_empty() || self.target.data_layout.trim().is_empty() {
            report(
                &mut errors,
                "module",
                "target triple and datalayout must be nonempty",
            );
        }
        for (context, function) in self.contexts.iter().zip(&self.functions) {
            if stop_on_error && !errors.is_empty() {
                break;
            }
            errors.extend(function.verify_full(
                context,
                data,
                Some(&self.target),
                unspillable,
                &unavailable(function),
                false,
                true,
                &mut analyses::Manager::new(&mut Default::default()),
            ));
        }
        errors
    }
}
impl MIFunction {
    pub fn verify(&self, c: &Context) -> Vec<VerifyError> {
        self.verify_with(c, None, &[], &RegisterUnits::EMPTY, false)
    }
    /// [`MIFunction::verify`] with the registers whose values can be neither copied nor spilled,
    /// as the scheduler gets them (Python's `MIVerifyContext.unspillable`): once scheduled, the
    /// values of one such register cannot overlap; none skips that check. `unavailable` holds the
    /// units of the registers the function's target does not have, as its tables may list more
    /// than its features give it: no value may be in one, a clobber mask may name them. With
    /// `final_register_classes` the registers must be in the classes of their opcodes: the target
    /// has resolved the forms that allow wider allocation classes (x86's EVEX forms).
    pub fn verify_with(
        &self,
        c: &Context,
        data: Option<&crate::llvm_ir::Module>,
        unspillable: &[crate::x86::registers::Register],
        unavailable: &RegisterUnits,
        final_register_classes: bool,
    ) -> Vec<VerifyError> {
        self.verify_asking(
            c,
            data,
            unspillable,
            unavailable,
            final_register_classes,
            true,
        )
    }
    fn check_function_structure(&self, c: &Context, errors: &mut Vec<VerifyError>) {
        use FunctionProperty::*;
        let blocks = self.blocks(c);
        let mut seen = vec![false; c.block_bound()];
        if blocks.is_empty() {
            report(errors, "function", "Function has no blocks");
        }
        if self.properties.contains(&FrameLowered) {
            for property in [Scheduled, RegistersAssigned, FrameLayouted] {
                if !self.properties.contains(&property) {
                    report(
                        errors,
                        "function",
                        format!(
                            "FRAME_LOWERED requires {}",
                            property.keyword().to_uppercase()
                        ),
                    );
                }
            }
        }
        if blocks
            .iter()
            .any(|b| std::mem::replace(&mut seen[b.index()], true))
        {
            report(errors, "function", "Function lists a block more than once");
        }
    }

    fn check_reachability(&self, c: &Context, errors: &mut Vec<VerifyError>) {
        if errors.is_empty() {
            for block in super::unreachable::unreachable_blocks(c, self) {
                report(
                    errors,
                    &format!("Block ^{}", c.block(block).label.to_text()),
                    "Not reachable from the entry (mir/unreachable.py)",
                );
            }
        }
    }

    /// Check the CFG after a pass without walking ordinary instructions, use
    /// lists or analysis results. Both endpoints are counted once per edge.
    pub fn verify_light(&self, c: &Context) -> Vec<VerifyError> {
        let mut errors = Vec::new();
        self.check_function_structure(c, &mut errors);
        let blocks = self.blocks(c);
        let links = c.edge_links(blocks);
        for &b in blocks {
            let block = c.block(b);
            let ctx = LazyStr::new(|| format!("Block ^{}", block.label.to_text()));
            if block.parent != self.body {
                report(
                    &mut errors,
                    &ctx,
                    "Block parent is not the region being checked",
                );
            }
            if block
                .incoming()
                .iter()
                .chain(block.outgoing())
                .any(|e| links[e.index()] != (1, 1))
            {
                report(
                    &mut errors,
                    &ctx,
                    "Inconsistent incoming and outgoing edges",
                );
            }
            for &e in block.outgoing() {
                let edge = c.edge(e);
                if edge.operands().len() != c.block(edge.dest).arguments().len() {
                    report(
                        &mut errors,
                        &ctx,
                        "Edge operand count differs from destination arity",
                    );
                }
            }
            check_successor_probabilities(c, b, &ctx, &mut errors);
            if Some(b) == self.exit(c) {
                if !block.outgoing().is_empty() {
                    report(&mut errors, &ctx, "End block has outgoing edges");
                }
                if !block.operations().is_empty() {
                    report(&mut errors, &ctx, "End block must be empty");
                }
                continue;
            }
            let Some(&last) = block.operations().last() else {
                report(&mut errors, &ctx, "Block should not be empty");
                continue;
            };
            let op = c.operation(last);
            if op.block != Some(b) {
                report(&mut errors, &ctx, "bad operation block link");
            }
            if !c.op_has_trait(op.name, &crate::ir::Trait::Terminator) {
                report(&mut errors, &ctx, "last operation must terminate");
                continue;
            }
            if let Some(generic) = GenericOp::from_id(op.name) {
                for message in self.generic_control_flow_errors(c, b, last, generic) {
                    report(&mut errors, &ctx, message);
                }
            } else if let Some(opcode) = super::x86_instructions::instruction_of(c, op.name) {
                super::verify_machine::MachineCheck {
                    context: c,
                    function: self,
                    registers_assigned: false,
                    final_register_classes: false,
                    unavailable: &RegisterUnits::EMPTY,
                    errors: &mut errors,
                    location: &|| ctx.to_string(),
                }
                .check_control_flow(op, opcode, block.outgoing().len());
            }
        }
        self.check_reachability(c, &mut errors);
        errors
    }

    /// [`MIFunction::verify_with`]; without `ask_first` the checks run for everything
    /// (`verify_quick.rs`), and give the same errors.
    pub fn verify_asking(
        &self,
        c: &Context,
        data: Option<&crate::llvm_ir::Module>,
        unspillable: &[crate::x86::registers::Register],
        unavailable: &RegisterUnits,
        final_register_classes: bool,
        ask_first: bool,
    ) -> Vec<VerifyError> {
        self.verify_full(
            c,
            data,
            None,
            unspillable,
            unavailable,
            final_register_classes,
            ask_first,
            &mut analyses::Manager::new(&mut Default::default()),
        )
    }

    /// The pipeline supplies its live cache. Standalone callers start cold.
    #[allow(clippy::too_many_arguments)] // The target checks and the cache are independent.
    pub(crate) fn verify_full(
        &self,
        c: &Context,
        data: Option<&crate::llvm_ir::Module>,
        target: Option<&MIRTarget>,
        unspillable: &[crate::x86::registers::Register],
        unavailable: &RegisterUnits,
        final_register_classes: bool,
        ask_first: bool,
        am: &mut analyses::Manager<'_>,
    ) -> Vec<VerifyError> {
        let options = VerifyOptions {
            scheduled: self.properties.contains(&FunctionProperty::Scheduled),
            ask_first,
            ..Default::default()
        };
        let registers_assigned = self
            .properties
            .contains(&FunctionProperty::RegistersAssigned);
        let mut errors = c.verify_region_with_dominance(
            self.body,
            options,
            || {
                let view = (c, self);
                let mut cache = Default::default();
                let mut fresh = analyses::Manager::new(&mut cache);
                if let Some(diff) = am.audit(view, &mut fresh) {
                    return Err(diff);
                }
                Ok(fresh
                    .get_cached_analysis(analyses::dominators)
                    .unwrap_or_else(|| am.get_analysis(view, analyses::dominators)))
            },
            |tree, def, block, value, owner| {
                let available = if def != block {
                    !is_invoke_result(c, value) || invoke_result_reaches(c, tree, def, block)
                } else if let OperandOwner::Edge(edge) = owner {
                    c.block(block).outgoing().first() == Some(&edge) || !is_invoke_result(c, value)
                } else {
                    true
                };
                (!available).then_some("An invoke's results exist only on its normal edge")
            },
        );
        self.check_function_structure(c, &mut errors);
        let mut labels = HashSet::default();
        let mut names = HashSet::default();
        let mut stack_names = HashSet::default();
        for slot in &self.stack_objects {
            if !stack_names.insert(&slot.name) {
                report(
                    &mut errors,
                    &self.name.to_text(),
                    "duplicate stack object name",
                );
            }
            if !slot.alignment.is_power_of_two() {
                report(
                    &mut errors,
                    &self.name.to_text(),
                    "stack alignment must be a positive power of two",
                );
            }
        }
        for &b in self.blocks(c) {
            let block = c.block(b);
            let ctx = LazyStr::new(|| format!("Block ^{}", block.label.to_text()));
            if !block.properties.pseudo_probes.0.is_empty() && Some(b) == self.exit(c) {
                report(
                    &mut errors,
                    &ctx,
                    "The exit block has no code a pseudo probe could count",
                );
            }
            for probe in &block.properties.pseudo_probes.0 {
                if probe.kind != super::pseudo_probe::ProbeKind::Block {
                    report(
                        &mut errors,
                        &ctx,
                        format!("Pseudo probe {} is not a block's", probe.text()),
                    );
                }
                if probe.index == 0 {
                    report(&mut errors, &ctx, "Pseudo probes are numbered from 1");
                }
            }
            if !labels.insert(&block.label) {
                report(&mut errors, &ctx, "duplicate block label");
            }
            if !block.properties.alignment.is_power_of_two() {
                report(&mut errors, &ctx, "invalid block alignment");
            }
            if block.properties.landing_pad {
                check_landing_pad(c, b, &ctx, &mut errors);
            }
            check_successor_probabilities(c, b, &ctx, &mut errors);
            // The register of each argument, as of a result (Python's `_check_result_constraint`
            // of `check_block`).
            for &argument in block.arguments() {
                let location =
                    || format!("{}: Block argument {}", &*ctx, c.value(argument).number());
                super::verify_machine::MachineCheck {
                    context: c,
                    function: self,
                    registers_assigned,
                    final_register_classes,
                    unavailable,
                    errors: &mut errors,
                    location: &location,
                }
                .check_result_constraint(&c.value(argument).ty);
            }
            for &v in block.arguments().iter().chain(
                block
                    .operations()
                    .iter()
                    .flat_map(|&o| c.operation(o).results()),
            ) {
                let value = c.value(v);
                if let Some(name) = c.value_name(v)
                    && !names.insert(name)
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
                        format!("unknown stack object '{}' in contents type", name.escaped()),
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
                    let ctx = LazyStr::new(|| {
                        format!(
                            "{}: BlockEdge operand {}",
                            &*ctx,
                            c.operand(operand).number()
                        )
                    });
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
                let ctx = LazyStr::new(|| format!("{}: Operation {}", &*ctx, c.operation_name(o)));
                if let Some(probe) = super::pseudo_probe::call_probe(c, o)
                    && probe.kind == super::pseudo_probe::ProbeKind::Block
                {
                    report(
                        &mut errors,
                        &ctx,
                        format!("Pseudo probe {} is not a call's", probe.text()),
                    );
                }
                let Some(generic_op) = GenericOp::from_id(op.name) else {
                    if let Some(opcode) = super::x86_instructions::instruction_of(c, op.name) {
                        let location = || ctx.to_string();
                        super::verify_machine::MachineCheck {
                            context: c,
                            function: self,
                            registers_assigned,
                            final_register_classes,
                            unavailable,
                            errors: &mut errors,
                            location: &location,
                        }
                        .check_operation(
                            op,
                            o,
                            opcode,
                            block.outgoing().len(),
                        );
                        continue;
                    }
                    if let Some(x86_op) = super::x86_ops::X86Op::from_id(op.name) {
                        // The operations of the x86 dialect declare their state as generic
                        // ones do.
                        let info = generic::GenericInfo {
                            state_slots: x86_op.state_slots(),
                            ..NO_STATE
                        };
                        for message in generic_state_errors(c, data, o, &info) {
                            report(&mut errors, &ctx, message);
                        }
                    } else {
                        report(
                            &mut errors,
                            &ctx,
                            "only generic and x86 operations are supported",
                        );
                    }
                    continue;
                };
                let Some(p) = c.properties::<OperationProperties>(o) else {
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
                for message in generic_state_errors(c, data, o, generic_op.info()) {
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
                if let GenericProps::Load(load) = p.generic()
                    && load.extension.is_some()
                {
                    if load.extension == Some(generic::ExtensionKind::Both) {
                        report(&mut errors, &ctx, "Load extension must be sign or zero");
                    }
                    let logical =
                        op.results()
                            .first()
                            .and_then(|&r| match c.value(r).ty.unconstrained() {
                                Type::Llvm(text) => match LlvmType::from_mir_text(text) {
                                    LlvmType::Integer(bits) => Some(bits),
                                    _ => None,
                                },
                                Type::Scalar {
                                    bits, source: None, ..
                                } => Some(*bits),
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
                if generic_op.is_terminator() {
                    for message in self.generic_control_flow_errors(c, b, o, generic_op) {
                        report(&mut errors, &ctx, message);
                    }
                }
                match generic_op {
                    GenericOp::Icmp | GenericOp::Fcmp | GenericOp::WideCompare
                        if !matches!(p.generic(), GenericProps::Compare(_)) =>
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
                        let has_payload = match p.generic() {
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
                            && !matches!(p.generic(), GenericProps::IConst(_))
                        {
                            report(&mut errors, &ctx, "iconst payload must be an integer");
                        }
                    }
                    GenericOp::Undef | GenericOp::Poison | GenericOp::Arbitrary
                        if (!inputs.is_empty()
                            || outputs.len() != 1
                            || !matches!(
                                p.generic(),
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
        }
        self.check_reachability(c, &mut errors);
        if errors.is_empty() {
            check_generic_phase(c, self, data, target, &mut errors);
        }
        if !options.scheduled && errors.is_empty() {
            check_cycles(c, self, &mut errors);
        }
        if !unspillable.is_empty() && options.scheduled && !registers_assigned && errors.is_empty()
        {
            self.unspillable_lifetime_errors(c, unspillable, &mut errors);
        }
        if registers_assigned && errors.is_empty() {
            self.register_lifetime_errors(c, ask_first, &mut errors);
        }
        errors
    }
}

/// Follow operands to their defining operations, in operand order. Block arguments
/// terminate the walk, even when a loop carries a value around its back edge.
fn check_cycles(c: &Context, function: &MIFunction, errors: &mut Vec<VerifyError>) {
    // Every other entry indexes the active path. Operation IDs are dense arena slots.
    const UNSEEN: usize = usize::MAX;
    const FINISHED: usize = usize::MAX - 1;
    let mut position = vec![UNSEEN; c.operation_bound()];
    let mut path = Vec::new();
    let names = std::cell::OnceCell::new();
    for &block in function.blocks(c) {
        for &root in c.block(block).operations() {
            if position[root.index()] == FINISHED {
                continue;
            }
            position[root.index()] = 0;
            path.push((root, 0));
            while let Some((op, next)) = path.last_mut() {
                let Some(&operand) = c.operation(*op).operands().get(*next) else {
                    position[op.index()] = FINISHED;
                    path.pop();
                    continue;
                };
                *next += 1;
                let value = c.operand(operand).value.expect("verified operand");
                let ValueProducer::Operation(owner) = c.value(value).owner else {
                    continue;
                };
                match position[owner.index()] {
                    FINISHED => {}
                    UNSEEN => {
                        position[owner.index()] = path.len();
                        path.push((owner, 0));
                    }
                    start => {
                        let reads = path[start..]
                            .iter()
                            .map(|&(id, _)| describe_definition(c, function, id, &names))
                            .collect::<Vec<_>>();
                        let first = c.operation(owner).block.expect("verified definition");
                        report(
                            errors,
                            &format!(
                                "Block ^{}: Operation {}",
                                c.block(first).label.to_text(),
                                c.operation_name(owner)
                            ),
                            format!(
                                "Dependency cycle: {} reads {}",
                                reads.join(" reads "),
                                reads[0]
                            ),
                        );
                        // Only the cycle is finished. Earlier readers may still
                        // reach a different cycle when visited as roots.
                        for (i, (id, _)) in path.drain(..).enumerate() {
                            position[id.index()] = if i < start { UNSEEN } else { FINISHED };
                        }
                        break;
                    }
                }
            }
        }
    }
}

/// Format only on a cycle. Preserve explicit names, even numeric ones. For
/// unnamed results use the numbering of a dump, computed once per function.
fn describe_definition(
    c: &Context,
    function: &MIFunction,
    id: OperationId,
    names: &std::cell::OnceCell<crate::hash::HashMap<ValueId, String>>,
) -> String {
    let name = c.operation_name(id).to_string();
    let results = c.operation(id).results();
    if results.is_empty() {
        return name;
    }
    let values = results
        .iter()
        .map(|&v| match c.value_name(v) {
            Some((label, _)) => format!("%{}", label.to_text()),
            None => names.get_or_init(|| crate::mir_print::value_names(c, function))[&v].clone(),
        })
        .collect::<Vec<_>>();
    format!("{name} ({})", values.join(", "))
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
    data: Option<&crate::llvm_ir::Module>,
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
                    None => errors.push(format!("missing result {index} (state)")),
                    Some(&v) if c.value(v).ty == Type::State => {}
                    Some(_) => errors.push(format!("result {index} (state) must be a state")),
                }
            } else {
                match operands.get(index) {
                    None => errors.push(format!("missing operand {index} (state)")),
                    Some(Some(v)) if c.value(*v).ty == Type::State => {}
                    Some(_) => errors.push(format!("operand {index} (state) must be a state")),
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
        let unordered = spec.unordered.then(|| {
            crate::isel::call_state::generic_call_order(c, data, operation)
                != crate::isel::call_state::CallOrder::Ordered
        });
        trailing_state_errors(
            c,
            &operands,
            op.results().len(),
            spec,
            unordered,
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
/// one. Where the opcode says which operations have nothing to order (`unordered`), only those may
/// go without a state or read the arbitrary one (Python's `_check_trailing_state`).
// Python's parameters.
#[allow(clippy::too_many_arguments)]
fn trailing_state_errors(
    c: &Context,
    operands: &[Option<ValueId>],
    results: usize,
    spec: generic::TrailingState,
    unordered: Option<bool>,
    read: &[usize],
    written: &[usize],
    errors: &mut Vec<String>,
) {
    let Some(&last_read) = read.last() else {
        if spec.optional || unordered == Some(true) {
            if !written.is_empty() {
                errors.push("A state result needs a state operand".into());
            }
        } else if unordered.is_some() {
            errors.push("Its attributes leave the call ordered: expected a state operand".into());
        } else {
            errors.push("Expected a state operand, the last".into());
        }
        return;
    };
    if read != [operands.len() - 1] {
        errors.push("Expected exactly one state operand, the last".into());
    }
    let arbitrary = operands[last_read].is_some_and(|v| state::is_arbitrary(c, v));
    if arbitrary && unordered == Some(false) {
        errors.push("Its attributes leave the call ordered: it reads the arbitrary state".into());
    }
    if !spec.writes {
        if !written.is_empty() {
            errors.push("The opcode writes no state".into());
        }
    } else if written != [results.wrapping_sub(1)] && (!written.is_empty() || !arbitrary) {
        errors.push("Expected exactly one state result, the last".into());
    }
}

/// The outgoing edges a terminator of each control-flow shape has (Python's `EDGE_COUNTS`).
fn edge_count(shape: generic::ControlFlow) -> Option<usize> {
    use generic::ControlFlow::*;
    match shape {
        Jump | Exit => Some(1),
        Conditional | ConditionalFixed | Invoke | Always => Some(2),
        Noreturn => Some(0),
        None | Indirect | Dispatch | AsmGoto => Option::None,
    }
}

fn shape_name(shape: generic::ControlFlow) -> &'static str {
    use generic::ControlFlow::*;
    match shape {
        None => "NONE",
        Jump => "JUMP",
        Indirect => "INDIRECT",
        Conditional => "CONDITIONAL",
        ConditionalFixed => "CONDITIONAL_FIXED",
        Exit => "EXIT",
        Noreturn => "NORETURN",
        Always => "ALWAYS",
        Dispatch => "DISPATCH",
        Invoke => "INVOKE",
        AsmGoto => "ASM_GOTO",
    }
}

impl MIFunction {
    /// The edges of the block a generic terminator ends, as its opcode's control-flow shape
    /// says; `br` and `switch` by their operands (Python's `_check_control_flow`).
    fn generic_control_flow_errors(
        &self,
        c: &Context,
        block: BlockId,
        terminator: OperationId,
        op: GenericOp,
    ) -> Vec<String> {
        let shape = op.info().control_flow;
        if shape == generic::ControlFlow::None {
            return crate::isel::generic_type_verify::generic_branch_errors(c, terminator, op);
        }
        let mut errors = Vec::new();
        let outs = c.block(block).outgoing();
        let expected = edge_count(shape);
        let name = shape_name(shape);
        if matches!(
            shape,
            generic::ControlFlow::Indirect | generic::ControlFlow::AsmGoto
        ) && outs.is_empty()
        {
            errors.push(format!("{name} requires at least one outgoing edge"));
        } else if shape == generic::ControlFlow::Dispatch {
            dispatch_errors(c, block, &mut errors);
            return errors;
        } else if let Some(expected) = expected
            && outs.len() != expected
            // An invoke that may jump back has its abnormal edge last.
            && !(shape == generic::ControlFlow::Invoke
                && outs.len() == 3
                && returns_twice::is_dispatch(c, c.edge(outs[2]).dest))
        {
            errors.push(format!(
                "{name} requires {expected} outgoing edges, got {}",
                outs.len()
            ));
            return errors;
        }
        let exit = self.exit(c);
        if shape == generic::ControlFlow::Exit {
            if Some(c.edge(outs[0]).dest) != exit {
                errors.push("EXIT edge must target the function's exit block".to_string());
            }
            return errors;
        }
        // The exit block stands for the ABI boundary and is never laid out, so a branch has
        // nothing there to jump to.
        if outs.iter().any(|&e| Some(c.edge(e).dest) == exit) {
            errors.push(format!(
                "{name} edge must not target the function's exit block"
            ));
        }
        let landing_pads: Vec<bool> = outs
            .iter()
            .map(|&e| c.block(c.edge(e).dest).properties.landing_pad)
            .collect();
        let dispatches: Vec<bool> = outs
            .iter()
            .map(|&e| returns_twice::is_dispatch(c, c.edge(e).dest))
            .collect();
        if shape == generic::ControlFlow::Invoke {
            // A normal successor, then a landing pad, the dispatch block of abnormal edges or
            // both, in this order (doc/returns_twice.md).
            let kinds: Vec<u8> = landing_pads
                .iter()
                .zip(&dispatches)
                .map(|(&pad, &dispatch)| {
                    if pad {
                        1
                    } else if dispatch {
                        2
                    } else {
                        0
                    }
                })
                .collect();
            if !matches!(kinds.as_slice(), [0, 1] | [0, 2] | [0, 1, 2]) {
                errors.push("INVOKE needs a normal successor, then a landing pad".to_string());
            }
        } else if dispatches.iter().any(|&dispatch| dispatch) {
            errors.push(format!("{name} edge must not target the dispatch block"));
        } else if landing_pads.iter().any(|&pad| pad) {
            errors.push(format!("{name} edge must not target a landing pad"));
        }
        if shape == generic::ControlFlow::Always {
            never_taken_errors(c, c.edge(outs[1]).dest, &mut errors);
        }
        errors
    }
}

/// The dispatch block of abnormal edges: entered only by the abnormal edges of invokes, leaving
/// only to arrivals, both sides abnormal_entry (Python's `_check_dispatch`, doc/returns_twice.md).
fn dispatch_errors(c: &Context, block: BlockId, errors: &mut Vec<String>) {
    let target = c.block(block);
    if !target.properties.abnormal_entry {
        errors.push("The dispatch block must be abnormal_entry".to_string());
    }
    if target.outgoing().is_empty() {
        errors.push("DISPATCH requires at least one outgoing edge".to_string());
    }
    for &edge in target.incoming() {
        let outs = c.block(c.edge(edge).source).outgoing();
        if !matches!(outs.len(), 2 | 3) || outs.last() != Some(&edge) {
            errors.push("The dispatch block is entered by the last edge of invokes".to_string());
        }
    }
    for &edge in target.outgoing() {
        let dest = c.edge(edge).dest;
        if !c.block(dest).properties.abnormal_entry || returns_twice::is_dispatch(c, dest) {
            errors.push("A DISPATCH edge must lead to an abnormal_entry arrival".to_string());
        }
    }
    // Emission leaves the block out: an ARBITRARY there is an edge's, which transfers nothing.
    if target.operations().iter().any(|&o| {
        !c.has_trait(o, &Trait::Terminator)
            && !c.has_trait(o, &Trait::Unscheduled)
            && c.opcode(o) != GenericOp::Arbitrary.id()
    }) {
        errors.push("The dispatch block holds code, which is never emitted".to_string());
    }
}

/// What the never-taken edge of an ALWAYS terminator leads to: a block of its own, holding
/// nothing but a trap, a terminator without edges, which keeps values alive and does nothing
/// else. Nothing may move there, as it never runs (Python's `_check_never_taken`).
fn never_taken_errors(c: &Context, block: BlockId, errors: &mut Vec<String>) {
    let target = c.block(block);
    if target.incoming().len() != 1 {
        errors.push("the never-taken ALWAYS edge must be its target's only edge in".to_string());
    }
    // An ARBITRARY there is the trap's own read.
    let operations: Vec<OperationId> = target
        .operations()
        .iter()
        .copied()
        .filter(|&o| {
            !c.has_trait(o, &Trait::Unscheduled) && c.opcode(o) != GenericOp::Arbitrary.id()
        })
        .collect();
    if operations.len() != 1
        || !target.outgoing().is_empty()
        || !c.has_trait(operations[0], &Trait::Terminator)
    {
        errors.push(
            "the never-taken ALWAYS edge must lead to a block holding a trap and nothing else"
                .to_string(),
        );
    }
}

impl MIFunction {
    /// Scheduled and not yet allocated, a value of an unspillable register lives from its
    /// definition to its last use with nothing in between writing that register: no other value
    /// of it, no clobber. No copy can save it, so the allocator could only fail, or worse, emit
    /// the overwritten flags. Liveness is solved for these values only (Python's
    /// `_check_unspillable_lifetimes`).
    fn unspillable_lifetime_errors(
        &self,
        c: &Context,
        unspillable: &[crate::x86::registers::Register],
        errors: &mut Vec<VerifyError>,
    ) {
        use crate::x86::registers::RegisterUnits;
        let units = |value: ValueId| -> RegisterUnits {
            match &c.value(value).ty {
                Type::Register(fixed) if unspillable.contains(&fixed.register) => {
                    fixed.register.units()
                }
                _ => RegisterUnits::EMPTY,
            }
        };
        let blocks = self.blocks(c).to_vec();
        let mut defined: HashMap<BlockId, Vec<ValueId>> = HashMap::default();
        for &block in &blocks {
            let produced = c.block(block).arguments().iter().copied().chain(
                c.block(block)
                    .operations()
                    .iter()
                    .flat_map(|&o| c.operation(o).results().iter().copied()),
            );
            for value in produced {
                if !units(value).is_empty() {
                    defined.entry(block).or_default().push(value);
                }
            }
        }
        if defined.is_empty() {
            return;
        }
        let values: HashSet<ValueId> = defined.values().flatten().copied().collect();
        let operand_values = |operands: &[OperandId]| -> Vec<ValueId> {
            operands
                .iter()
                .filter_map(|&o| c.operand(o).value)
                .filter(|v| values.contains(v))
                .collect()
        };
        // The values each block reads that it does not define first, and the blocks to which
        // they are live in, solved backwards.
        let mut live_in: HashMap<BlockId, HashSet<ValueId>> = HashMap::default();
        for &block in &blocks {
            let mut reads: HashSet<ValueId> = HashSet::default();
            for &edge in c.block(block).outgoing() {
                reads.extend(operand_values(c.edge(edge).operands()));
            }
            for &operation in c.block(block).operations().iter().rev() {
                for result in c.operation(operation).results() {
                    reads.remove(result);
                }
                reads.extend(operand_values(c.operation(operation).operands()));
            }
            for argument in c.block(block).arguments() {
                reads.remove(argument);
            }
            live_in.insert(block, reads);
        }
        let mut pending: Vec<BlockId> = blocks
            .iter()
            .copied()
            .filter(|b| !live_in[b].is_empty())
            .collect();
        while let Some(block) = pending.pop() {
            for &edge in c.block(block).incoming() {
                let source = c.edge(edge).source;
                // Defined in the source, they start there.
                let starting: HashSet<ValueId> = defined
                    .get(&source)
                    .map(|found| found.iter().copied().collect())
                    .unwrap_or_default();
                let incoming: Vec<ValueId> = live_in[&block]
                    .iter()
                    .copied()
                    .filter(|v| !starting.contains(v))
                    .collect();
                let into = live_in.get_mut(&source).expect("a block of the function");
                let before = into.len();
                into.extend(incoming);
                if into.len() != before {
                    pending.push(source);
                }
            }
        }
        let names = crate::mir_print::value_names(c, self);
        for &block in &blocks {
            let mut live: HashSet<ValueId> = HashSet::default();
            for &edge in c.block(block).outgoing() {
                live.extend(live_in[&c.edge(edge).dest].iter().copied());
                live.extend(operand_values(c.edge(edge).operands()));
            }
            if live.is_empty() && !defined.contains_key(&block) {
                continue;
            }
            let ctx = format!("Block ^{}", c.block(block).label.to_text());
            for &operation in c.block(block).operations().iter().rev() {
                let results = c.operation(operation).results();
                let clobbers =
                    super::x86_instructions::instruction_of(c, c.operation(operation).name)
                        .is_some_and(|opcode| {
                            opcode
                                .info()
                                .has_trait(crate::x86::instructions::traits::CLOBBERS)
                        });
                let written = if clobbers || results.iter().any(|&r| !units(r).is_empty()) {
                    crate::x86::schedule::normal::clobbered_register_units(c, operation)
                } else {
                    RegisterUnits::EMPTY
                };
                if !written.is_empty() {
                    let mut overwritten: Vec<ValueId> = live
                        .iter()
                        .copied()
                        .filter(|&value| {
                            !matches!(c.value(value).owner, ValueProducer::Operation(o) if o == operation)
                                && written.intersects(&units(value))
                        })
                        .collect();
                    overwritten.sort_by_key(|value| names.get(value).cloned());
                    for value in overwritten {
                        report(
                            errors,
                            &format!("{ctx}: Operation {}", c.operation_name(operation)),
                            format!(
                                "Overwrites {}, which cannot be copied and is still read",
                                names.get(&value).map_or("?", String::as_str)
                            ),
                        );
                    }
                }
                for result in results {
                    live.remove(result);
                }
                live.extend(operand_values(c.operation(operation).operands()));
            }
        }
    }
}
