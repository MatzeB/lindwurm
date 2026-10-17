//! Checked ThinLTO summary publication and editing.
use super::*;
use crate::llvm_ir::{GlobalSummaryData, SummaryField, SummaryKind, SummaryTypeId};

impl Module {
    pub fn summary_entry(&self, id: SummaryId) -> Result<&SummaryEntry, IrError> {
        self.check(id.module)?;
        self.summaries.get(id.slot).ok_or(IrError::InvalidHandle)
    }

    pub fn summary_entries(&self) -> impl Iterator<Item = (SummaryId, &SummaryEntry)> {
        self.summaries.iter().enumerate().map(|(slot, entry)| {
            (
                SummaryId {
                    module: self.id,
                    slot,
                },
                entry,
            )
        })
    }

    pub fn summary_reference(&mut self, number: u64) -> SummaryId {
        if let Some(&id) = self.summary_numbers.get(&number) {
            return id;
        }
        let id = SummaryId {
            module: self.id,
            slot: self.summaries.len(),
        };
        self.summaries.push(SummaryEntry {
            number,
            definition: None,
        });
        self.summary_numbers.insert(number, id);
        id
    }

    fn check_summary_value(
        &self,
        value: &SummaryValue,
        require_definitions: bool,
        replacement: Option<(SummaryId, &SummaryDefinition)>,
    ) -> Result<(), IrError> {
        match value {
            SummaryValue::Reference { target: id, .. } => {
                self.check_summary_target(*id, None, require_definitions, replacement)?;
            }
            SummaryValue::Tuple(fields) => {
                self.check_summary_fields(fields, require_definitions, replacement)?;
            }
            SummaryValue::Keyword(keyword)
                if keyword.is_empty()
                    || !keyword.bytes().all(|byte| {
                        byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'-')
                    }) =>
            {
                return Err(IrError::InvalidSummary);
            }
            _ => {}
        }
        Ok(())
    }

    fn check_summary_fields(
        &self,
        fields: &[SummaryField],
        require_definitions: bool,
        replacement: Option<(SummaryId, &SummaryDefinition)>,
    ) -> Result<(), IrError> {
        for field in fields {
            if field.name.as_ref().is_some_and(|name| {
                name.is_empty()
                    || !name.bytes().all(|byte| {
                        byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'.' | b'-')
                    })
            }) {
                return Err(IrError::InvalidSummary);
            }
            self.check_summary_value(&field.value, require_definitions, replacement)?;
        }
        Ok(())
    }

    pub(super) fn check_summary_definition(
        &self,
        definition: &SummaryDefinition,
        require_definitions: bool,
    ) -> Result<(), IrError> {
        self.check_summary_definition_with_replacement(definition, require_definitions, None)
    }

    fn check_summary_definition_with_replacement(
        &self,
        definition: &SummaryDefinition,
        require_definitions: bool,
        replacement: Option<(SummaryId, &SummaryDefinition)>,
    ) -> Result<(), IrError> {
        match definition {
            SummaryDefinition::Module { .. }
            | SummaryDefinition::Flags(_)
            | SummaryDefinition::BlockCount(_) => Ok(()),
            SummaryDefinition::GlobalValue(value) => {
                for summary in &value.summaries {
                    self.check_summary_target(
                        summary.module,
                        Some(SummaryKind::Module),
                        require_definitions,
                        replacement,
                    )?;
                    match &summary.data {
                        GlobalSummaryData::Function(function) => {
                            for reference in function
                                .references
                                .iter()
                                .chain(function.calls.iter().map(|call| &call.callee))
                            {
                                self.check_summary_target(
                                    reference.target,
                                    Some(SummaryKind::GlobalValue),
                                    require_definitions,
                                    replacement,
                                )?;
                            }
                            if let Some(info) = &function.type_id_info {
                                for id in info.type_ids() {
                                    if let SummaryTypeId::Reference(target) = id {
                                        match self.summary_target(target, replacement)? {
                                            Some(definition)
                                                if !matches!(
                                                    definition.kind(),
                                                    SummaryKind::TypeId
                                                        | SummaryKind::CompatibleVTable
                                                ) =>
                                            {
                                                return Err(IrError::InvalidSummary);
                                            }
                                            None if require_definitions => {
                                                return Err(IrError::InvalidSummary);
                                            }
                                            _ => {}
                                        }
                                    }
                                }
                            }
                            for allocation in &function.allocations {
                                if allocation.versions.is_empty()
                                    || allocation.contexts.is_empty()
                                    || allocation
                                        .contexts
                                        .iter()
                                        .any(|context| context.stack_ids.is_empty())
                                {
                                    return Err(IrError::InvalidSummary);
                                }
                            }
                            for callsite in &function.callsites {
                                if callsite.clones.is_empty() || callsite.stack_ids.is_empty() {
                                    return Err(IrError::InvalidSummary);
                                }
                                if let Some(callee) = callsite.callee {
                                    self.check_summary_target(
                                        callee.target,
                                        Some(SummaryKind::GlobalValue),
                                        require_definitions,
                                        replacement,
                                    )?;
                                }
                            }
                            for parameter in &function.parameters {
                                for call in &parameter.calls {
                                    self.check_summary_target(
                                        call.callee.target,
                                        Some(SummaryKind::GlobalValue),
                                        require_definitions,
                                        replacement,
                                    )?;
                                }
                            }
                        }
                        GlobalSummaryData::Variable(variable) => {
                            for reference in variable.references.iter().chain(
                                variable
                                    .vtable_functions
                                    .iter()
                                    .map(|function| &function.function),
                            ) {
                                self.check_summary_target(
                                    reference.target,
                                    Some(SummaryKind::GlobalValue),
                                    require_definitions,
                                    replacement,
                                )?;
                            }
                        }
                        GlobalSummaryData::Alias { aliasee } => {
                            self.check_summary_target(
                                aliasee.target,
                                Some(SummaryKind::GlobalValue),
                                require_definitions,
                                replacement,
                            )?;
                            if let Some(SummaryDefinition::GlobalValue(value)) =
                                self.summary_target(aliasee.target, replacement)?
                            {
                                let mut found = false;
                                for target in &value.summaries {
                                    if self.same_summary_module(
                                        summary.module,
                                        target.module,
                                        replacement,
                                    )? {
                                        found = true;
                                        break;
                                    }
                                }
                                if !found {
                                    return Err(IrError::InvalidSummary);
                                }
                            }
                        }
                    }
                }
                Ok(())
            }
            SummaryDefinition::TypeId(fields) | SummaryDefinition::CompatibleVTable(fields) => {
                self.check_summary_fields(fields, require_definitions, replacement)
            }
        }
    }

    fn summary_target<'a>(
        &'a self,
        target: SummaryId,
        replacement: Option<(SummaryId, &'a SummaryDefinition)>,
    ) -> Result<Option<&'a SummaryDefinition>, IrError> {
        self.check(target.module)?;
        if let Some((_, definition)) = replacement.filter(|(id, _)| *id == target) {
            return Ok(Some(definition));
        }
        Ok(self.summary_entry(target)?.definition.as_ref())
    }

    fn check_summary_target(
        &self,
        target: SummaryId,
        kind: Option<SummaryKind>,
        require_definition: bool,
        replacement: Option<(SummaryId, &SummaryDefinition)>,
    ) -> Result<(), IrError> {
        match self.summary_target(target, replacement)? {
            Some(definition) if kind.is_some_and(|kind| definition.kind() != kind) => {
                Err(IrError::InvalidSummary)
            }
            None if require_definition => Err(IrError::InvalidSummary),
            _ => Ok(()),
        }
    }

    fn same_summary_module(
        &self,
        left: SummaryId,
        right: SummaryId,
        replacement: Option<(SummaryId, &SummaryDefinition)>,
    ) -> Result<bool, IrError> {
        if left == right {
            return Ok(true);
        }
        Ok(
            match (
                self.summary_target(left, replacement)?,
                self.summary_target(right, replacement)?,
            ) {
                (None, _) | (_, None) => true, // Defer until both forward modules are defined.
                (
                    Some(SummaryDefinition::Module { path: a, .. }),
                    Some(SummaryDefinition::Module { path: b, .. }),
                ) => a == b,
                _ => false,
            },
        )
    }

    fn check_summary_edit(
        &self,
        id: SummaryId,
        definition: &SummaryDefinition,
    ) -> Result<(), IrError> {
        let replacement = Some((id, definition));
        self.check_summary_definition_with_replacement(definition, false, replacement)?;
        // Validate incoming typed references too, including previously unresolved
        // forward links, before publishing a new kind or payload.
        for (other, entry) in self.summary_entries() {
            if other != id
                && let Some(definition) = &entry.definition
            {
                self.check_summary_definition_with_replacement(definition, false, replacement)?;
            }
        }
        Ok(())
    }

    pub fn define_summary(
        &mut self,
        number: u64,
        definition: SummaryDefinition,
    ) -> Result<SummaryId, IrError> {
        let candidate = self
            .summary_numbers
            .get(&number)
            .copied()
            .unwrap_or(SummaryId {
                module: self.id,
                slot: self.summaries.len(),
            });
        if self.summary_numbers.contains_key(&number)
            && self.summary_entry(candidate)?.definition.is_some()
        {
            return Err(IrError::InvalidSummary);
        }
        self.check_summary_edit(candidate, &definition)?;
        let id = self.summary_reference(number);
        self.summaries[id.slot].definition = Some(definition);
        self.items.push(ModuleItem::Summary(id));
        Ok(id)
    }

    pub fn set_summary_definition(
        &mut self,
        id: SummaryId,
        definition: SummaryDefinition,
    ) -> Result<(), IrError> {
        if self.summary_entry(id)?.definition.is_none() {
            return Err(IrError::InvalidSummary);
        }
        self.check_summary_edit(id, &definition)?;
        self.summaries[id.slot].definition = Some(definition);
        Ok(())
    }
}
