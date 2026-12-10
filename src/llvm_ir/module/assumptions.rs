//! Native llvm.assume facts, independent of operand-bundle source spelling.
use super::*;
use crate::llvm_ir::{IntegerConstantFold, ValueName};

const NAME: &[u8] = b"llvm.assume";

macro_rules! string_attributes {
    ($($variant:ident => $tag:literal),+ $(,)?) => {
        /// Built-in string attributes recognized as assumption tags by LLVM 21.
        /// Arbitrary quoted function attributes are a separate open namespace.
        #[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
        pub enum AssumeStringAttribute { $($variant),+ }
        impl AssumeStringAttribute {
            pub const ALL: &'static [Self] = &[$(Self::$variant),+];
            pub const fn tag(self) -> &'static [u8] { match self { $(Self::$variant => $tag),+ } }
            pub fn from_tag(tag: &[u8]) -> Option<Self> {
                Self::ALL.iter().copied().find(|kind| kind.tag() == tag)
            }
        }
    };
}
string_attributes! {
    MarkedForWindowsSecureHotPatching => b"marked_for_windows_hot_patching",
    AllowDirectAccessInHotPatchFunction => b"allow_direct_access_in_hot_patch_function",
    LessPreciseFPMAD => b"less-precise-fpmad",
    NoInfsFPMath => b"no-infs-fp-math",
    NoNansFPMath => b"no-nans-fp-math",
    ApproxFuncFPMath => b"approx-func-fp-math",
    NoSignedZerosFPMath => b"no-signed-zeros-fp-math",
    UnsafeFPMath => b"unsafe-fp-math",
    NoJumpTables => b"no-jump-tables",
    NoInlineLineTables => b"no-inline-line-tables",
    ProfileSampleAccurate => b"profile-sample-accurate",
    UseSampleProfile => b"use-sample-profile",
    LoaderReplaceable => b"loader-replaceable",
    DenormalFPMath => b"denormal-fp-math",
    DenormalFPMathF32 => b"denormal-fp-math-f32",
}

/// Owned snapshots of linked assume-bundle inputs. Attribute arguments keep
/// ValueIds and integer widths rather than being truncated to machine integers.
/// Requery after edits; this does not prove facts true or establish dominance.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AssumeFact {
    Alignment {
        pointer: ValueId,
        alignment: ValueId,
        offset: Option<ValueId>,
    },
    SeparateStorage {
        left: ValueId,
        right: ValueId,
    },
    /// Enum/type/range parameter attributes have a subject; function flags do
    /// not. Integer-encoded attributes also have an integral constant argument,
    /// except Dereferenceable, whose integer argument may be dynamic.
    /// Alignment has its dedicated variant above.
    Attribute {
        kind: AttributeKind,
        subject: Option<ValueId>,
        argument: Option<ValueId>,
    },
    StringAttribute {
        kind: AssumeStringAttribute,
        arguments: Vec<ValueId>,
    },
    Ignore(Vec<ValueId>),
}

impl Module {
    fn check_assume_function(&self, function: FunctionId, pending: bool) -> Result<(), IrError> {
        let data = self.function(function)?;
        if !data.declaration
            || data.variadic
            || data.return_type != TypeRef::VOID
            || data.arguments.len() != 1
        {
            return Err(IrError::InvalidAssumption);
        }
        let ty = self.value(data.arguments[0])?.ty;
        if !self.assume_type_matches(ty, pending, |ty| *ty == Type::Integer(1))? {
            return Err(IrError::InvalidAssumption);
        }
        Ok(())
    }

    /// Reuse/create the void(i1) declaration. Conflicting symbols/prototypes
    /// fail before allocation. No intrinsic attributes are inferred.
    pub fn declare_assume_intrinsic(&mut self) -> Result<FunctionId, IrError> {
        if let Some(value) = self.named_global(NAME) {
            let ValueKind::Function(function) = self.value(value)?.kind else {
                return Err(IrError::InvalidAssumption);
            };
            self.check_assume_function(function, false)?;
            return Ok(function);
        }
        let function = self.add_function_signature("llvm.assume", Type::Void, false, true)?;
        self.add_argument(function, Type::Integer(1), None)?;
        Ok(function)
    }

    fn assume_type_matches(
        &self,
        ty: TypeRef,
        pending: bool,
        predicate: impl FnOnce(&Type) -> bool,
    ) -> Result<bool, IrError> {
        Ok(self
            .attribute_type(&self.types[ty])?
            .map_or(pending, predicate))
    }

    fn assume_target(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
        pending: bool,
    ) -> Result<Option<FunctionId>, IrError> {
        let instruction = self.instruction(id)?;
        if !instruction.opcode.is_call_like() {
            return Ok(None);
        }
        let Some(properties) = view.call(self, id)? else {
            return if pending {
                Ok(None)
            } else {
                Err(IrError::InvalidCall)
            };
        };
        let Some(callee) = view.input(self, instruction.operands[0])? else {
            return if pending {
                Ok(None)
            } else {
                Err(IrError::BrokenLink)
            };
        };
        let target = match self.strip_constant_identities(callee) {
            Ok(value) => value,
            Err(IrError::BrokenLink) if pending => return Ok(None),
            Err(error) => return Err(error),
        };
        let ValueKind::Function(function) = self.value(target)?.kind else {
            return Ok(None);
        };
        if view.name(self, target)?.and_then(ValueName::as_bytes) != Some(NAME) {
            return Ok(None);
        }
        self.check_assume_function(function, pending)?;
        if instruction.opcode != Opcode::Call || properties.return_type != TypeRef::VOID
            || properties.argument_types.len() != 1
            || !self.assume_type_matches(properties.argument_types[0], pending, |ty| *ty == Type::Integer(1))?
            || properties.function_type.is_some_and(|ty| !matches!(&self.types[ty], Type::Function {result,parameters,variadic:false} if *result == TypeRef::VOID && parameters == &[TypeRef::I1])) {
            return Err(IrError::InvalidAssumption);
        }
        Ok(Some(function))
    }

    fn decode_assume_fact(
        &self,
        bundle: &OperandBundle,
        values: &[Option<ValueId>],
        pending: bool,
    ) -> Result<Option<AssumeFact>, IrError> {
        use AssumeFact as Fact;
        let count = bundle.input_types.len();
        if values.len() != count {
            return Err(IrError::InvalidCall);
        }
        let pointer = |index: usize| {
            self.assume_type_matches(bundle.input_types[index], pending, |ty| {
                matches!(ty, Type::Pointer { .. } | Type::TypedPointer { .. })
            })
        };
        let integer = |index: usize| {
            self.assume_type_matches(bundle.input_types[index], pending, |ty| {
                matches!(ty, Type::Integer(_) | Type::Byte(_))
            })
        };
        let kind = AttributeKind::ALL
            .iter()
            .copied()
            .find(|kind| kind.as_str().as_bytes() == bundle.tag);
        let string = AssumeStringAttribute::from_tag(&bundle.tag);
        match bundle.tag.as_slice() {
            b"align"
                if (count == 2 || count == 3)
                    && pointer(0)?
                    && integer(1)?
                    && (count == 2 || integer(2)?) => {}
            b"separate_storage" if count == 2 && pointer(0)? && pointer(1)? => {}
            b"dereferenceable" if count == 2 && pointer(0)? && integer(1)? => {}
            b"dereferenceable" => return Err(IrError::InvalidAssumption),
            b"ignore" if count <= 2 => {}
            b"align" | b"separate_storage" | b"ignore" => return Err(IrError::InvalidAssumption),
            _ if string.is_some() && count <= 2 => {}
            _ if kind.is_some() => {
                let kind = kind.unwrap();
                let expected = if kind.is_integer_encoded() {
                    2
                } else if kind.supports_position(AttributePosition::Parameter) {
                    1
                } else {
                    0
                };
                if count != expected || kind.is_integer_encoded() && !integer(1)? {
                    return Err(IrError::InvalidAssumption);
                }
                if kind.is_integer_encoded()
                    && let Some(value) = values[1]
                {
                    if self.value(value)?.kind != ValueKind::Constant {
                        return Err(IrError::InvalidAssumption);
                    }
                    match self.fold_integer_constant(value) {
                        Ok(IntegerConstantFold::Value(_)) => {}
                        Err(IrError::BrokenLink | IrError::InvalidType) if pending => {
                            return Ok(None);
                        }
                        _ => return Err(IrError::InvalidAssumption),
                    }
                }
            }
            _ => return Err(IrError::InvalidAssumption),
        }
        let values = values.iter().copied().collect::<Option<Vec<_>>>();
        let Some(values) = values else {
            return if pending {
                Ok(None)
            } else {
                Err(IrError::BrokenLink)
            };
        };
        Ok(Some(match bundle.tag.as_slice() {
            b"align" => Fact::Alignment {
                pointer: values[0],
                alignment: values[1],
                offset: values.get(2).copied(),
            },
            b"separate_storage" => Fact::SeparateStorage {
                left: values[0],
                right: values[1],
            },
            b"ignore" => Fact::Ignore(values),
            _ if string.is_some() => Fact::StringAttribute {
                kind: string.unwrap(),
                arguments: values,
            },
            _ => Fact::Attribute {
                kind: kind.unwrap(),
                subject: values.first().copied(),
                argument: values.get(1).copied(),
            },
        }))
    }

    fn read_assume_facts(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
        pending: bool,
    ) -> Result<Option<Vec<AssumeFact>>, IrError> {
        if self.assume_target(id, view, pending)?.is_none() {
            return Ok(None);
        }
        let instruction = self.instruction(id)?;
        let properties = view.call(self, id)?.ok_or(IrError::InvalidCall)?;
        let mut facts = vec![];
        let mut start = 1 + properties.argument_types.len();
        for bundle in &properties.operand_bundles {
            let end = start
                .checked_add(bundle.input_types.len())
                .ok_or(IrError::InvalidOperandCount)?;
            let slots = instruction
                .operands
                .get(start..end)
                .ok_or(IrError::InvalidCall)?;
            let values = slots
                .iter()
                .map(|&slot| view.input(self, slot))
                .collect::<Result<Vec<_>, _>>()?;
            if let Some(fact) = self.decode_assume_fact(bundle, &values, pending)? {
                facts.push(fact);
            }
            start = end;
        }
        Ok(Some(facts))
    }

    /// Read all linked facts in order. Non-assume instructions/callees return
    /// None. Malformed facts are InvalidAssumption; missing links are errors.
    /// Every bundle is checked, including ones after ignore/string attributes.
    pub fn assume_facts(&self, id: InstructionId) -> Result<Option<Vec<AssumeFact>>, IrError> {
        self.read_assume_facts(id, StorageContractView::default(), false)
    }

    /// Replace all facts using native values. The condition, callee constructor
    /// root, call attributes and instruction identity survive. Slots are reused
    /// by bundle position through the checked call transaction. Errors and exact
    /// no-ops preserve the graph, arena lengths, uses and hints.
    pub fn set_assume_facts(
        &mut self,
        id: InstructionId,
        facts: &[AssumeFact],
    ) -> Result<(), IrError> {
        if self
            .assume_target(id, StorageContractView::default(), false)?
            .is_none()
        {
            return Err(IrError::InvalidAssumption);
        }
        let instruction = self.instruction(id)?;
        let mut properties = instruction
            .call_properties()
            .ok_or(IrError::InvalidCall)?
            .clone();
        let mut inputs = instruction.operands[..2]
            .iter()
            .map(|&slot| self.operand(slot)?.value.ok_or(IrError::BrokenLink))
            .collect::<Result<Vec<_>, _>>()?;
        properties.operand_bundles.clear();
        for fact in facts {
            use AssumeFact as Fact;
            let (tag, values) = match fact {
                Fact::Alignment {
                    pointer,
                    alignment,
                    offset,
                } => (
                    b"align".to_vec(),
                    [Some(*pointer), Some(*alignment), *offset]
                        .into_iter()
                        .flatten()
                        .collect::<Vec<_>>(),
                ),
                Fact::SeparateStorage { left, right } => {
                    (b"separate_storage".to_vec(), vec![*left, *right])
                }
                Fact::Ignore(values) => (b"ignore".to_vec(), values.clone()),
                Fact::StringAttribute { kind, arguments } => {
                    (kind.tag().to_vec(), arguments.clone())
                }
                Fact::Attribute {
                    kind,
                    subject,
                    argument,
                } => {
                    if *kind == AttributeKind::Alignment || subject.is_none() && argument.is_some()
                    {
                        return Err(IrError::InvalidAssumption);
                    }
                    (
                        kind.as_str().as_bytes().to_vec(),
                        [subject, argument].into_iter().filter_map(|v| *v).collect(),
                    )
                }
            };
            let bundle = OperandBundle {
                tag,
                input_types: values
                    .iter()
                    .map(|&v| self.value(v).map(|v| v.ty))
                    .collect::<Result<Vec<_>, _>>()?,
            };
            self.decode_assume_fact(
                &bundle,
                &values.iter().copied().map(Some).collect::<Vec<_>>(),
                false,
            )?;
            properties.operand_bundles.push(bundle);
            inputs.extend(values);
        }
        self.set_call_properties_and_operands(id, properties, &inputs)
    }

    pub(super) fn check_assume_call(
        &self,
        id: InstructionId,
        view: StorageContractView<'_>,
        pending: bool,
    ) -> Result<(), IrError> {
        self.read_assume_facts(id, view, pending).map(|_| ())
    }

    pub(super) fn check_assume_name_change(
        &self,
        value: ValueId,
        name: Option<&ValueName>,
    ) -> Result<(), IrError> {
        let ValueKind::Function(function) = self.value(value)?.kind else {
            return Ok(());
        };
        let Some(Some(_)) = self.functions.get(function.slot) else {
            return Ok(());
        };
        let view = StorageContractView {
            name: Some((value, name)),
            ..StorageContractView::default()
        };
        if name.and_then(ValueName::as_bytes) != Some(NAME)
            && self.value_name(value)?.and_then(ValueName::as_bytes) != Some(NAME)
        {
            return Ok(());
        }
        let mut pending = vec![value];
        let mut seen = HashSet::default();
        while let Some(value) = pending.pop() {
            if !seen.insert(value) {
                continue;
            }
            for &slot in self.value(value)?.uses() {
                match self.operand(slot)?.owner {
                    OperandOwner::Constant(owner) => pending.push(owner),
                    OperandOwner::Instruction(id) => self.check_assume_call(id, view, true)?,
                    _ => {}
                }
            }
        }
        Ok(())
    }

    pub(super) fn verify_assumptions(&self) -> Result<(), IrError> {
        for (slot, data) in self.instructions.iter().enumerate() {
            if data.is_some() {
                self.check_assume_call(
                    InstructionId {
                        module: self.id,
                        slot,
                    },
                    StorageContractView::default(),
                    false,
                )?;
            }
        }
        Ok(())
    }
}
