//! Nonmutating constant normalization and assembly-visible operand census.
use super::*;
use crate::llvm_ir::{IntegerValue, OperandId, OperandOwner, ScalarConstantFold, TypeRef};

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(super) enum LiteralAtom {
    Integer(IntegerValue),
    Floating(u128),
    Bool(bool),
    Null,
    TokenNone,
    Undef,
    Poison,
    Zero,
    Bytes(Vec<u8>),
}

impl LiteralAtom {
    fn new(value: &Constant) -> Option<Self> {
        Some(match value {
            Constant::Integer(v) => Self::Integer(v.clone()),
            Constant::Floating(v) => Self::Floating(*v),
            Constant::Bool(v) => Self::Bool(*v),
            Constant::Null => Self::Null,
            Constant::TokenNone => Self::TokenNone,
            Constant::Undef => Self::Undef,
            Constant::Poison => Self::Poison,
            Constant::ZeroInitializer => Self::Zero,
            Constant::ByteString(v) => Self::Bytes(v.clone()),
            _ => return None,
        })
    }

    pub fn spelling(&self, ty: &Type) -> Result<String, IrError> {
        let value = match self {
            Self::Floating(bits) => {
                return crate::llvm_print::format_floating_bits(ty, *bits)
                    .ok_or(IrError::InvalidConstant);
            }
            Self::Integer(v) => Constant::Integer(v.clone()),
            Self::Bool(v) => Constant::Bool(*v),
            Self::Null => Constant::Null,
            Self::TokenNone => Constant::TokenNone,
            Self::Undef => Constant::Undef,
            Self::Poison => Constant::Poison,
            Self::Zero => Constant::ZeroInitializer,
            Self::Bytes(v) => Constant::ByteString(v.clone()),
        };
        crate::llvm_print::literal_spelling(&value).ok_or(IrError::InvalidConstant)
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub(super) enum CanonicalValue {
    Native(ValueId),
    Literal(TypeRef, LiteralAtom),
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
enum SourceValue {
    Canonical(CanonicalValue),
    Expression(usize),
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
enum RangeKey {
    Index(usize),
    Bounds(IntegerValue, IntegerValue),
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
enum ExpressionKind {
    Aggregate,
    Splat,
    Cast(Opcode),
    Binary(Opcode, [bool; 4]),
    Compare(crate::llvm_ir::ConstantPredicate),
    VectorOperation(Opcode),
    Gep {
        source: TypeRef,
        inbounds: bool,
        nusw: bool,
        nuw: bool,
        range: Option<RangeKey>,
    },
    DsoLocalEquivalent,
    NoCfi,
    PtrAuth,
    BlockAddress,
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
struct ExpressionKey {
    ty: TypeRef,
    kind: ExpressionKind,
    inputs: Vec<SourceValue>,
}

#[derive(Default)]
pub(super) struct ConstantPlan {
    pub keys: HashMap<ValueId, CanonicalValue>,
    classes: HashMap<ValueId, SourceValue>,
    uses: HashMap<SourceValue, HashSet<OperandId>>,
    observations: Vec<(OperandId, CanonicalValue)>,
    /// Whether `uses` was made: only `uselistorder` directives ask for it.
    use_lists: bool,
}

enum Visit {
    Value(ValueId),
    Metadata(MetadataId),
    Leave(ValueId),
}

impl ConstantPlan {
    /// The plan of `module`'s constants; with `use_lists`, also the uses of each that
    /// [`Self::preserves_uses`] compares.
    pub fn new(
        module: &Module,
        metadata: &metadata_slots::MetadataSlots,
        use_lists: bool,
    ) -> Result<Self, IrError> {
        let mut plan = Self {
            use_lists,
            ..Self::default()
        };
        let mut pending = Vec::new();
        // Constants and metadata wrappers are followed only from published roots;
        // unused context graphs do not become source operands merely by existing.
        for (slot, operand) in module.operands() {
            let ordinary = match operand.owner {
                OperandOwner::Constant(_)
                | OperandOwner::Metadata(_)
                | OperandOwner::MetadataAsValue(_) => continue,
                OperandOwner::DebugRecord(_) => false,
                OperandOwner::Instruction(id) => {
                    !(module.instruction(id)?.opcode == Opcode::Phi && operand.index % 2 == 1)
                }
                _ => true,
            };
            plan.observe(module, slot, ordinary, &mut pending)?;
        }
        pending.extend(
            metadata
                .roots
                .iter()
                .chain(&metadata.definitions)
                .copied()
                .map(Visit::Metadata),
        );
        let mut metadata_seen = HashSet::default();
        let mut finished = HashSet::default();
        let mut active = HashSet::default();
        let mut expressions = HashMap::default();
        while let Some(visit) = pending.pop() {
            match visit {
                Visit::Metadata(id) => {
                    if !metadata_seen.insert(id) {
                        continue;
                    }
                    let node = module.metadata_node(id)?;
                    let Some(data) = node.data.as_ref() else {
                        // Unverified diagnostics can spell a numbered forward
                        // reference without inventing its unfinished payload.
                        if node.number.is_some() {
                            continue;
                        }
                        return Err(IrError::InvalidMetadata);
                    };
                    for value in data.values() {
                        match value {
                            MetadataValue::Node(child) => pending.push(Visit::Metadata(*child)),
                            MetadataValue::TypedValue { operand, .. } => {
                                plan.observe(module, *operand, false, &mut pending)?
                            }
                            _ => {}
                        }
                    }
                }
                Visit::Leave(id) => {
                    if module.value(id)?.kind == ValueKind::Constant {
                        plan.classify_expression(module, id, &mut expressions)?;
                    }
                    active.remove(&id);
                    finished.insert(id);
                }
                Visit::Value(value) => {
                    let CanonicalValue::Native(id) = plan.canonical(module, value)? else {
                        continue;
                    };
                    if finished.contains(&id) {
                        continue;
                    }
                    let kind = module.value(id)?.kind;
                    if !matches!(kind, ValueKind::Constant | ValueKind::MetadataAsValue(_)) {
                        continue;
                    }
                    if !active.insert(id) {
                        return Err(IrError::InvalidConstant);
                    }
                    pending.push(Visit::Leave(id));
                    if let ValueKind::MetadataAsValue(wrapper) = kind
                        && let MetadataAsValueData::Node(node) =
                            module.metadata_as_value(wrapper)?.data()
                    {
                        pending.push(Visit::Metadata(*node));
                    }
                    for slot in module.value_operands(id)? {
                        plan.observe(module, slot, kind == ValueKind::Constant, &mut pending)?;
                    }
                }
            }
        }
        // Parsing uniques structurally identical expressions after their
        // children normalize. Each source User has one set of operand slots,
        // even when several native expression handles serialize to that User.
        let mut emitted_inputs = HashSet::default();
        for (slot, key) in std::mem::take(&mut plan.observations) {
            if let OperandOwner::Constant(owner) = module.operand(slot)?.owner {
                let owner_key = plan.keys.get(&owner).ok_or(IrError::InvalidConstant)?;
                let owner_class = plan.source_value(owner_key);
                if !emitted_inputs.insert((owner_class, module.operand(slot)?.index)) {
                    continue;
                }
            }
            let source = plan.source_value(&key);
            plan.uses.entry(source).or_default().insert(slot);
        }
        Ok(plan)
    }

    fn source_value(&self, key: &CanonicalValue) -> SourceValue {
        if let CanonicalValue::Native(id) = key
            && let Some(class) = self.classes.get(id)
        {
            return class.clone();
        }
        SourceValue::Canonical(key.clone())
    }

    fn classify_expression(
        &mut self,
        module: &Module,
        id: ValueId,
        expressions: &mut HashMap<ExpressionKey, usize>,
    ) -> Result<(), IrError> {
        let data = module.value(id)?;
        let constant = data.constant().ok_or(IrError::InvalidConstant)?;
        let kind = match constant {
            Constant::Aggregate(_) => ExpressionKind::Aggregate,
            Constant::Splat(_) => ExpressionKind::Splat,
            Constant::Cast { opcode, .. } => ExpressionKind::Cast(*opcode),
            Constant::Binary { opcode, flags, .. } => {
                ExpressionKind::Binary(*opcode, [flags.nuw, flags.nsw, flags.exact, flags.disjoint])
            }
            Constant::Compare { predicate, .. } => ExpressionKind::Compare(*predicate),
            Constant::VectorOperation { opcode, .. } => ExpressionKind::VectorOperation(*opcode),
            Constant::GetElementPtr { properties, .. } => ExpressionKind::Gep {
                source: properties.source_element_type,
                inbounds: properties.inbounds,
                nusw: !properties.inbounds && properties.nusw,
                nuw: properties.nuw,
                range: properties.inrange.as_ref().map(|range| match range {
                    GepInRange::Index(index) => RangeKey::Index(*index),
                    GepInRange::Range { start, end } => {
                        RangeKey::Bounds(start.clone(), end.clone())
                    }
                }),
            },
            Constant::SymbolModifier { kind, .. } => match kind {
                crate::llvm_ir::SymbolModifierKind::DsoLocalEquivalent => {
                    ExpressionKind::DsoLocalEquivalent
                }
                crate::llvm_ir::SymbolModifierKind::NoCfi => ExpressionKind::NoCfi,
            },
            Constant::PtrAuth(_) => ExpressionKind::PtrAuth,
            Constant::BlockAddress(_) => ExpressionKind::BlockAddress,
            _ => return Err(IrError::InvalidConstant),
        };
        let mut inputs = Vec::new();
        for slot in module.value_operands(id)? {
            let value = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
            let key = self.keys.get(&value).ok_or(IrError::InvalidConstant)?;
            inputs.push(self.source_value(key));
        }
        let key = ExpressionKey {
            ty: data.ty,
            kind,
            inputs,
        };
        let next = expressions.len();
        let index = *expressions.entry(key).or_insert(next);
        self.classes.insert(id, SourceValue::Expression(index));
        Ok(())
    }

    fn observe(
        &mut self,
        module: &Module,
        slot: OperandId,
        ordinary: bool,
        pending: &mut Vec<Visit>,
    ) -> Result<(), IrError> {
        let value = module.operand(slot)?.value.ok_or(IrError::BrokenLink)?;
        let key = self.canonical(module, value)?;
        if ordinary && self.use_lists {
            self.observations.push((slot, key));
        }
        pending.push(Visit::Value(value));
        Ok(())
    }

    fn canonical(&mut self, module: &Module, value: ValueId) -> Result<CanonicalValue, IrError> {
        let mut current = value;
        let mut path = smallvec::SmallVec::<[ValueId; 1]>::new();
        let mut seen = HashSet::default();
        let key = loop {
            if let Some(key) = self.keys.get(&current) {
                break key.clone();
            }
            // The first value is already known. Only a fold to a different
            // value needs a visited set for the rest of the path.
            if !path.is_empty() && (current == value || !seen.insert(current)) {
                return Err(IrError::InvalidConstant);
            }
            path.push(current);
            let data = module.value(current)?;
            if data.kind != ValueKind::Constant {
                break CanonicalValue::Native(current);
            }
            match module.fold_scalar_constant(current)? {
                ScalarConstantFold::Literal(value) => {
                    break CanonicalValue::Literal(
                        data.ty,
                        LiteralAtom::new(&value).ok_or(IrError::InvalidConstant)?,
                    );
                }
                ScalarConstantFold::Value(input) => current = input,
                ScalarConstantFold::Unevaluated => {
                    break if let Some(literal) = data.constant().and_then(LiteralAtom::new) {
                        CanonicalValue::Literal(data.ty, literal)
                    } else {
                        CanonicalValue::Native(current)
                    };
                }
            }
        };
        for value in path {
            self.keys.insert(value, key.clone());
        }
        Ok(key)
    }

    pub fn preserves_uses(&self, module: &Module, value: ValueId) -> Result<bool, IrError> {
        assert!(self.use_lists, "a constant plan made without its use lists");
        // Inline assembly has no standalone address spelling for a directive;
        // its spelling belongs only in a call's callee position.
        if matches!(module.value(value)?.kind, ValueKind::InlineAsm(_)) {
            return Ok(false);
        }
        let Some(key) = self.keys.get(&value) else {
            return Ok(false);
        };
        let source = self.source_value(key);
        let Some(visible) = self.uses.get(&source) else {
            return Ok(false);
        };
        let native: HashSet<_> = module.ordinary_uses(value)?.into_iter().collect();
        Ok(!native.is_empty() && native == *visible)
    }
}
