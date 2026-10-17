use super::{ComdatId, ComdatName, ComdatSelectionKind, IrError, Module, ModuleItem, NamedComdat};
use std::collections::HashSet;

impl Module {
    /// All groups, including unresolved references during staged construction.
    pub fn comdats(&self) -> &[NamedComdat] {
        &self.comdats
    }

    pub fn comdat(&self, name: impl Into<ComdatName>) -> Option<&NamedComdat> {
        self.comdat_id(name)
            .and_then(|id| self.named_comdat(id).ok())
    }

    pub fn comdat_id(&self, name: impl Into<ComdatName>) -> Option<ComdatId> {
        self.comdat_indices.get(&name.into()).copied()
    }

    pub fn named_comdat(&self, id: ComdatId) -> Result<&NamedComdat, IrError> {
        self.check(id.module)?;
        self.comdats.get(id.slot).ok_or(IrError::InvalidHandle)
    }

    /// Reference a group before or after its definition. An unresolved group
    /// has no selection kind or definition item until define_comdat is called.
    pub fn comdat_reference(&mut self, name: impl Into<ComdatName>) -> Result<ComdatId, IrError> {
        let name = name.into();
        if !name.is_valid() {
            return Err(IrError::InvalidName);
        }
        if let Some(id) = self.comdat_id(&name) {
            return Ok(id);
        }
        let id = ComdatId {
            module: self.id,
            slot: self.comdats.len(),
        };
        self.comdats.push(NamedComdat {
            name: name.clone(),
            selection_kind: None,
        });
        self.comdat_indices.insert(name, id);
        Ok(id)
    }

    /// Define an unresolved group once, at the current module item position.
    pub fn define_comdat(
        &mut self,
        id: ComdatId,
        selection_kind: ComdatSelectionKind,
    ) -> Result<(), IrError> {
        if self.named_comdat(id)?.selection_kind.is_some() {
            return Err(IrError::DuplicateName);
        }
        self.comdats[id.slot].selection_kind = Some(selection_kind);
        self.items.push(ModuleItem::Comdat(id));
        Ok(())
    }

    /// Add a new definition or fulfill an earlier reference with this name.
    pub fn add_comdat(
        &mut self,
        name: impl Into<ComdatName>,
        selection_kind: ComdatSelectionKind,
    ) -> Result<ComdatId, IrError> {
        let id = self.comdat_reference(name)?;
        self.define_comdat(id, selection_kind)?;
        Ok(id)
    }

    /// Edit a defined group's selection policy, keeping its handle and item.
    pub fn set_comdat_selection_kind(
        &mut self,
        id: ComdatId,
        selection_kind: ComdatSelectionKind,
    ) -> Result<(), IrError> {
        if self.named_comdat(id)?.selection_kind.is_none() {
            return Err(IrError::InvalidComdat);
        }
        self.comdats[id.slot].selection_kind = Some(selection_kind);
        Ok(())
    }

    /// Rename a group without changing its function/global memberships.
    pub fn rename_comdat(
        &mut self,
        id: ComdatId,
        name: impl Into<ComdatName>,
    ) -> Result<(), IrError> {
        let old = self.named_comdat(id)?.name.clone();
        let name = name.into();
        if !name.is_valid() {
            return Err(IrError::InvalidName);
        }
        if name == old {
            return Ok(());
        }
        if self.comdat_indices.contains_key(&name) {
            return Err(IrError::DuplicateName);
        }
        self.comdat_indices.remove(&old);
        self.comdat_indices.insert(name.clone(), id);
        self.comdats[id.slot].name = name;
        Ok(())
    }

    pub(super) fn verify_comdat_links(&self) -> Result<(), IrError> {
        if self.comdat_indices.len() != self.comdats.len() {
            return Err(IrError::BrokenLink);
        }
        let mut definitions = HashSet::new();
        for item in &self.items {
            if let ModuleItem::Comdat(id) = *item
                && (self.named_comdat(id)?.selection_kind.is_none() || !definitions.insert(id))
            {
                return Err(IrError::BrokenLink);
            }
        }
        for (slot, group) in self.comdats.iter().enumerate() {
            let id = ComdatId {
                module: self.id,
                slot,
            };
            if !group.name.is_valid()
                || self.comdat_id(&group.name) != Some(id)
                || group.selection_kind.is_some() != definitions.contains(&id)
            {
                return Err(IrError::BrokenLink);
            }
        }
        for id in self
            .functions
            .iter()
            .flatten()
            .filter_map(|function| function.properties.comdat)
            .chain(
                self.globals
                    .iter()
                    .flatten()
                    .filter_map(|global| global.properties.comdat),
            )
        {
            self.named_comdat(id)?;
        }
        Ok(())
    }
}
