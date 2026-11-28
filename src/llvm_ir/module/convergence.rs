//! Convergence identities, call promises and static token-region verification.
use super::*;
use crate::graph::dfs::postorder;

/// The three LLVM convergence-control intrinsics. Identification uses a direct
/// function with a matching call-site prototype; names of SSA results do not
/// participate. Extension intrinsics are not inferred from a name prefix.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ConvergenceControlKind {
    Entry,
    Anchor,
    Loop,
}

impl Module {
    /// Identify a convergence-control intrinsic call. Ordinary instructions,
    /// indirect calls, aliases and mismatching prototypes return None.
    pub fn convergence_control(
        &self,
        id: InstructionId,
    ) -> Result<Option<ConvergenceControlKind>, IrError> {
        let instruction = self.instruction(id)?;
        if !instruction.opcode.is_call_like() {
            return Ok(None);
        }
        let Some(function) = self.called_function_for_instruction(instruction)? else {
            return Ok(None);
        };
        self.convergence_function_kind(function)
    }

    fn convergence_function_kind(
        &self,
        function: FunctionId,
    ) -> Result<Option<ConvergenceControlKind>, IrError> {
        Ok(
            match self
                .value_name(self.function(function)?.value)?
                .and_then(super::super::ValueName::as_bytes)
            {
                Some(b"llvm.experimental.convergence.entry") => Some(ConvergenceControlKind::Entry),
                Some(b"llvm.experimental.convergence.anchor") => {
                    Some(ConvergenceControlKind::Anchor)
                }
                Some(b"llvm.experimental.convergence.loop") => Some(ConvergenceControlKind::Loop),
                _ => None,
            },
        )
    }

    /// The linked producer of this call's convergence-control token, if any.
    /// Malformed, duplicate or non-control token bundles are errors. This is a
    /// local query; Module::verify also checks nesting and cycle constraints.
    pub fn call_convergence_token(
        &self,
        id: InstructionId,
    ) -> Result<Option<InstructionId>, IrError> {
        self.convergence_token_for_instruction(self.instruction(id)?)
    }

    fn convergence_token_for_instruction(
        &self,
        instruction: &Instruction,
    ) -> Result<Option<InstructionId>, IrError> {
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        let mut bundles = properties
            .operand_bundles
            .iter()
            .enumerate()
            .filter(|(_, b)| b.kind() == Some(OperandBundleKind::ConvergenceControl));
        let Some((index, _)) = bundles.next() else {
            return Ok(None);
        };
        if bundles.next().is_some() {
            return Err(IrError::InvalidCall);
        }
        let inputs = instruction
            .bundle_inputs(index)
            .ok_or(IrError::InvalidCall)?;
        let [slot] = inputs else {
            return Err(IrError::InvalidCall);
        };
        let token = self.value(self.operand(*slot)?.value.ok_or(IrError::BrokenLink)?)?;
        let ValueKind::Instruction(producer) = token.kind else {
            return Err(IrError::InvalidCall);
        };
        if token.ty != Type::Token || self.convergence_control(producer)?.is_none() {
            return Err(IrError::InvalidCall);
        }
        Ok(Some(producer))
    }

    /// Explicit call-site or direct-callee convergent promise, including groups
    /// and constant constructor identities plus one remaining bitcast. Function attributes are inherited even when
    /// the call-site prototype differs. The three control intrinsics carry
    /// their implicit convergent property; other intrinsic defaults are not
    /// inferred. Non-calls return false; aliases/indirect calls inherit nothing.
    pub fn instruction_is_convergent(&self, id: InstructionId) -> Result<bool, IrError> {
        let instruction = self.instruction(id)?;
        if !instruction.opcode.is_call_like() {
            return Ok(false);
        }
        self.call_has_control_attribute(instruction, AttributeKind::Convergent)
    }

    // LLVM CallBase::hasFnAttrOnCalledFunction strips exactly one constant
    // bitcast and does not require getCalledFunction's prototype equality.
    pub(super) fn call_has_control_attribute(
        &self,
        instruction: &Instruction,
        kind: AttributeKind,
    ) -> Result<bool, IrError> {
        let properties = instruction.call_properties().ok_or(IrError::InvalidCall)?;
        if self
            .resolved_attributes(&properties.attributes, &properties.attribute_groups)?
            .iter()
            .any(|a| a.kind() == Some(kind))
        {
            return Ok(true);
        }
        let operands = instruction.call_operands().ok_or(IrError::InvalidCall)?;
        let mut callee = self
            .operand(operands.callee)?
            .value
            .ok_or(IrError::BrokenLink)?;
        callee = self.strip_constant_identities(callee)?;
        if let Some(Constant::Cast {
            opcode: Opcode::BitCast,
            operand,
        }) = &self.value(callee)?.constant
        {
            callee = self.operand(*operand)?.value.ok_or(IrError::BrokenLink)?;
            callee = self.strip_constant_identities(callee)?;
        }
        let ValueKind::Function(function) = self.value(callee)?.kind else {
            return Ok(false);
        };
        Ok(self
            .function_attributes(function)?
            .iter()
            .any(|a| a.kind() == Some(kind))
            || kind == AttributeKind::Convergent
                && self.convergence_function_kind(function)?.is_some())
    }

    pub(super) fn verify_convergence(&self, cfg: &ControlFlowGraph<'_>) -> Result<(), IrError> {
        use ConvergenceControlKind as Kind;
        let mut controls = HashMap::default();
        let mut tokens = HashMap::default();
        let mut convergence = None;
        let function_convergent = self
            .function_attributes(cfg.function())?
            .iter()
            .any(|a| a.kind() == Some(AttributeKind::Convergent));
        // Per-call rules include unreachable blocks, just like LLVM's visit.
        for &block in cfg.blocks() {
            let mut seen_convergent = false;
            for &id in self.block(block)?.instructions() {
                let instruction = self.instruction(id)?;
                let Some(properties) = instruction.call_properties() else {
                    continue;
                };
                let kind = self.convergence_control(id)?;
                let token = self.convergence_token_for_instruction(instruction)?;
                let convergent = self.instruction_is_convergent(id)?;
                if kind.is_some()
                    && (properties.return_type != Type::Token
                        || !properties.argument_types.is_empty()
                        || properties
                            .function_type
                            .as_ref()
                            .is_some_and(|ty| matches!(ty, Type::Function { variadic: true, .. })))
                {
                    return Err(IrError::InvalidConvergence);
                }
                match kind {
                    Some(Kind::Entry)
                        if !function_convergent
                            || cfg.entry() != Some(block)
                            || seen_convergent =>
                    {
                        return Err(IrError::InvalidConvergence);
                    }
                    Some(Kind::Entry | Kind::Anchor) if token.is_some() => {
                        return Err(IrError::InvalidConvergence);
                    }
                    Some(Kind::Loop) if token.is_none() || seen_convergent => {
                        return Err(IrError::InvalidConvergence);
                    }
                    _ => {}
                }
                let controlled = kind.is_some() || token.is_some();
                if controlled && !convergent {
                    return Err(IrError::InvalidConvergence);
                }
                if convergent {
                    if convergence.is_some_and(|old| old != controlled) {
                        return Err(IrError::InvalidConvergence);
                    }
                    convergence = Some(controlled);
                    seen_convergent = true;
                }
                if let Some(kind) = kind {
                    controls.insert(id, kind);
                }
                if let Some(token) = token {
                    tokens.insert(id, token);
                }
            }
        }
        if convergence != Some(true) {
            return Ok(());
        }
        let cycles = self.cycle_info(cfg.function())?;
        let tree = cfg.dominator_tree().ok_or(IrError::InvalidConvergence)?;
        let mut live_in: HashMap<BlockId, Vec<InstructionId>> = HashMap::default();
        let mut hearts = HashSet::default();
        let order = postorder(cfg.entry(), |b| cfg.successors(b).unwrap().to_vec());
        for block in order.into_iter().rev() {
            let mut live = live_in.remove(&block).unwrap_or_default();
            for &id in self.block(block)?.instructions() {
                if let Some(&token) = tokens.get(&id) {
                    let definition = self.instruction(token)?.parent;
                    if !tree.is_reachable(definition) || !tree.dominates(definition, block) {
                        return Err(IrError::InvalidConvergence);
                    }
                    let position = live
                        .iter()
                        .position(|&t| t == token)
                        .ok_or(IrError::InvalidConvergence)?;
                    live.truncate(position + 1);
                    if let Some(mut cycle) = cycles.innermost_cycle(block)?
                        && !cycle.contains(definition)
                    {
                        if controls.get(&id) != Some(&Kind::Loop) {
                            return Err(IrError::InvalidConvergence);
                        }
                        // Pick the outermost cycle that still excludes the
                        // definition; this is the cycle whose heart we enter.
                        while let Some(parent) = cycle.parent() {
                            let parent = cycles.cycle_for_header(parent)?.unwrap();
                            if parent.contains(definition) {
                                break;
                            }
                            cycle = parent;
                        }
                        if !cycle.is_reducible()
                            || cycle.header() != block
                            || !hearts.insert(cycle.header())
                        {
                            return Err(IrError::InvalidConvergence);
                        }
                    }
                }
                if controls.contains_key(&id) {
                    live.push(id);
                }
            }
            for &successor in cfg.successors(block)? {
                if let Some(incoming) = live_in.get_mut(&successor) {
                    incoming.retain(|token| live.contains(token));
                } else {
                    let prefix = live
                        .iter()
                        .copied()
                        .take_while(|&token| {
                            tree.dominates(self.instruction(token).unwrap().parent, successor)
                        })
                        .collect();
                    live_in.insert(successor, prefix);
                }
            }
        }
        Ok(())
    }
}
