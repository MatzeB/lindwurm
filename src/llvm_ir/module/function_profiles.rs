//! Native entry-count profiles and the effective queries used by LLVM clients.
use super::*;
use num_traits::ToPrimitive;

/// Explicit profile data. Constants retain native widths and bit patterns;
/// import GUID order and duplicates survive. Synthetic data may retain GUIDs
/// even though LLVM's effective import-set query ignores them.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FunctionEntryProfile {
    pub count: ValueId,
    pub synthetic: bool,
    pub import_guids: Vec<ValueId>,
}

impl Module {
    fn check_entry_profile_integer(&self, value: ValueId) -> Result<(), IrError> {
        let data = self.value(value)?;
        if !matches!(self.types[data.ty], Type::Integer(_)) || data.kind != ValueKind::Constant {
            return Err(IrError::InvalidFunctionProfile);
        }
        match self.fold_integer_constant(value)? {
            IntegerConstantFold::Value(_) => Ok(()),
            _ => Err(IrError::InvalidFunctionProfile),
        }
    }

    /// Decode a completed entry-count tuple. Other named tuple profile families
    /// return None. Values must be scalar integer constants (or foldable integer
    /// expressions). Unknown nodes/unfilled inputs report BrokenLink. No integer
    /// narrowing, GUID sorting/deduplication or sentinel interpretation occurs.
    pub fn entry_count_profile(
        &self,
        node: MetadataId,
    ) -> Result<Option<FunctionEntryProfile>, IrError> {
        let data = self
            .metadata_node(node)?
            .data
            .as_ref()
            .ok_or(IrError::BrokenLink)?;
        let MetadataNodeData::Tuple { operands } = data else {
            return Err(IrError::InvalidFunctionProfile);
        };
        let Some(MetadataValue::String(kind)) = operands.first() else {
            return Err(IrError::InvalidFunctionProfile);
        };
        let synthetic = match kind.as_slice() {
            b"function_entry_count" => false,
            b"synthetic_function_entry_count" => true,
            _ => return Ok(None),
        };
        if operands.len() < 2 {
            return Err(IrError::InvalidFunctionProfile);
        }
        let mut values = vec![];
        for (index, field) in operands.iter().enumerate().skip(1) {
            let MetadataValue::TypedValue { ty, operand } = field else {
                return Err(IrError::InvalidFunctionProfile);
            };
            let Type::Integer(bits) = &self.types[*ty] else {
                return Err(IrError::InvalidFunctionProfile);
            };
            let slot = self.operand(*operand)?;
            if slot.owner != OperandOwner::Metadata(node) || slot.index != index {
                return Err(IrError::BrokenLink);
            }
            let value = slot.value.ok_or(IrError::BrokenLink)?;
            if *self.value_type(value)? != Type::Integer(*bits) {
                return Err(IrError::InvalidFunctionProfile);
            }
            self.check_entry_profile_integer(value)?;
            values.push(value);
        }
        Ok(Some(FunctionEntryProfile {
            count: values[0],
            synthetic,
            import_guids: values[1..].to_vec(),
        }))
    }

    /// Completed function profile, without collapsing real -1 into unknown or
    /// omitting synthetic imports. Absent/other named profiles return None;
    /// multiple prof attachments or an attached profile on a declaration error.
    /// This is an explicit query; generic function-profile validation is separate.
    pub fn function_entry_profile(
        &self,
        function: FunctionId,
    ) -> Result<Option<FunctionEntryProfile>, IrError> {
        let data = self.function(function)?;
        let mut profiles = data
            .metadata()
            .iter()
            .filter(|a| a.kind.as_bytes() == b"prof");
        let Some(profile) = profiles.next() else {
            return Ok(None);
        };
        if data.declaration || profiles.next().is_some() {
            return Err(IrError::InvalidFunctionProfile);
        }
        self.entry_count_profile(profile.node)
    }

    fn entry_profile_u64(&self, value: ValueId) -> Result<u64, IrError> {
        self.check_entry_profile_integer(value)?;
        let Type::Integer(bits) = *self.value_type(value)? else {
            unreachable!()
        };
        let IntegerConstantFold::Value(integer) = self.fold_integer_constant(value)? else {
            unreachable!()
        };
        let mut unsigned = integer.to_bigint();
        if unsigned.sign() == Sign::Minus {
            unsigned += BigInt::from(1u8) << bits;
        }
        unsigned.to_u64().ok_or(IrError::InvalidFunctionProfile)
    }

    /// Effective count following Function::getEntryCount: synthetic counts are
    /// optional; real UINT64_MAX means no samples/unknown, while a synthetic
    /// UINT64_MAX is an actual count. Zero remains Some(0). Values too large
    /// for u64 error instead of narrowing or asserting; use the full snapshot
    /// when wider native integers need to be inspected or preserved.
    pub fn function_entry_count(
        &self,
        function: FunctionId,
        allow_synthetic: bool,
    ) -> Result<Option<u64>, IrError> {
        let Some(profile) = self.function_entry_profile(function)? else {
            return Ok(None);
        };
        if profile.synthetic && !allow_synthetic {
            return Ok(None);
        }
        let count = self.entry_profile_u64(profile.count)?;
        Ok((profile.synthetic || count != u64::MAX).then_some(count))
    }

    /// Effective sorted unique GUIDs following Function::getImportGUIDs. Only
    /// real profiles contribute. The full snapshot retains synthetic GUIDs and
    /// original order/duplicates. Oversized unsigned values report an error.
    pub fn function_import_guids(&self, function: FunctionId) -> Result<Vec<u64>, IrError> {
        let Some(profile) = self.function_entry_profile(function)? else {
            return Ok(vec![]);
        };
        if profile.synthetic {
            return Ok(vec![]);
        }
        let mut guids = profile
            .import_guids
            .into_iter()
            .map(|value| self.entry_profile_u64(value))
            .collect::<Result<Vec<_>, _>>()?;
        guids.sort_unstable();
        guids.dedup();
        Ok(guids)
    }

    fn with_entry_profile_allocation<T>(
        &mut self,
        profile: &FunctionEntryProfile,
        edit: impl FnOnce(&mut Self) -> Result<T, IrError>,
    ) -> Result<T, IrError> {
        let mut uses = HashMap::default();
        for &value in std::iter::once(&profile.count).chain(&profile.import_guids) {
            self.check_entry_profile_integer(value)?;
            uses.entry(value)
                .or_insert_with(|| self.values[value.slot()].uses.clone());
        }
        let counts = (self.metadata_nodes.len(), self.operands.len());
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|hint| hint.discarded)
            .collect();
        let result = edit(self);
        if result.is_err() {
            self.metadata_nodes.truncate(counts.0);
            self.operands.truncate(counts.1);
            for (value, original) in uses {
                self.values[value.slot()].uses = original;
            }
            for (hint, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = discarded;
            }
        }
        result
    }

    fn build_entry_profile(
        &mut self,
        profile: &FunctionEntryProfile,
    ) -> Result<MetadataId, IrError> {
        let node = self.reserve_inline_metadata(false);
        let kind = if profile.synthetic {
            b"synthetic_function_entry_count".as_slice()
        } else {
            b"function_entry_count".as_slice()
        };
        let mut fields = vec![MetadataValue::String(kind.to_vec())];
        let mut assignments = vec![];
        for &value in std::iter::once(&profile.count).chain(&profile.import_guids) {
            let ty = self.value(value)?.ty;
            let operand = self.add_metadata_value_operand(node, fields.len())?;
            fields.push(MetadataValue::TypedValue { ty, operand });
            assignments.push((operand, value));
        }
        self.rewrite_metadata_data(
            node,
            false,
            MetadataNodeData::Tuple { operands: fields },
            &assignments,
        )?;
        Ok(node)
    }

    /// Build a fresh profile from native integer handles. Unlike LLVM's set
    /// builder, this preserves explicit import order/duplicates and scalar widths.
    /// Failure preserves arenas, reverse-use order and formatting hints.
    pub fn add_function_entry_profile(
        &mut self,
        profile: &FunctionEntryProfile,
    ) -> Result<MetadataId, IrError> {
        self.with_entry_profile_allocation(profile, |module| module.build_entry_profile(profile))
    }

    /// Replace a definition's prof attachment with a fresh entry-count tuple;
    /// None removes all prof attachments, including malformed/duplicate records
    /// on definitions or declarations. Other attachment order/multiplicity and
    /// shared source tuples survive. Duplicate old prof attachments are repaired
    /// at their first position. An equal single profile is an exact no-op.
    /// Failures restore all fresh graph state; existing constants are reused.
    pub fn set_function_entry_profile(
        &mut self,
        function: FunctionId,
        profile: Option<&FunctionEntryProfile>,
    ) -> Result<(), IrError> {
        let data = self.function(function)?;
        if let Some(profile) = profile {
            if data.declaration {
                return Err(IrError::InvalidFunctionProfile);
            }
            for &value in std::iter::once(&profile.count).chain(&profile.import_guids) {
                self.check_entry_profile_integer(value)?;
            }
            if self
                .function_entry_profile(function)
                .ok()
                .flatten()
                .as_ref()
                == Some(profile)
            {
                return Ok(());
            }
        } else if !data.metadata().iter().any(|a| a.kind.as_bytes() == b"prof") {
            return Ok(());
        }
        let position = data
            .metadata()
            .iter()
            .position(|a| a.kind.as_bytes() == b"prof");
        let mut metadata: Vec<_> = data
            .metadata()
            .iter()
            .filter(|a| a.kind.as_bytes() != b"prof")
            .cloned()
            .collect();
        for attachment in &metadata {
            if attachment.kind.is_empty() {
                return Err(IrError::InvalidMetadata);
            }
            self.check_metadata_node_class(attachment.node, true)?;
            self.check_metadata_attachment_scope(attachment.node, Some(function))?;
        }
        match profile {
            Some(profile) => self.with_entry_profile_allocation(profile, |module| {
                let node = module.build_entry_profile(profile)?;
                metadata.insert(
                    position.unwrap_or(metadata.len()),
                    MetadataAttachment {
                        kind: "prof".into(),
                        node,
                    },
                );
                module.set_function_metadata(function, metadata)
            }),
            None => self.set_function_metadata(function, metadata),
        }
    }
}
