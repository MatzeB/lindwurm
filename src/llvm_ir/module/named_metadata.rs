//! Module-owned named metadata roots with stable identities and checked edits.
use super::*;

impl Module {
    pub fn named_metadata(&self, id: NamedMetadataId) -> Result<&NamedMetadata, IrError> {
        self.check(id.module)?;
        self.named_metadata
            .get(id.slot)
            .and_then(Option::as_ref)
            .ok_or(IrError::InvalidHandle)
    }

    pub fn named_metadata_id(&self, name: impl Into<MetadataName>) -> Option<NamedMetadataId> {
        let name = name.into();
        self.named_metadata_entries()
            .find(|(_, entry)| entry.name == name)
            .map(|(id, _)| id)
    }

    /// Named roots in arena order; retired slots are skipped and never reused.
    pub fn named_metadata_entries(
        &self,
    ) -> impl DoubleEndedIterator<Item = (NamedMetadataId, &NamedMetadata)> {
        self.named_metadata
            .iter()
            .enumerate()
            .filter_map(|(slot, entry)| {
                entry.as_ref().map(|entry| {
                    (
                        NamedMetadataId {
                            module: self.id,
                            slot,
                        },
                        entry,
                    )
                })
            })
    }

    /// Rename a root without changing its handle, operand list or item position.
    /// Names are semantic byte keys; duplicates and empty names are rejected.
    /// Failure and no-ops preserve state/hints; real edits invalidate hints.
    pub fn rename_named_metadata(
        &mut self,
        id: NamedMetadataId,
        name: MetadataName,
    ) -> Result<(), IrError> {
        let original = self.named_metadata(id)?;
        self.check_named_metadata_item(id)?;
        if name.is_empty() {
            return Err(IrError::InvalidMetadata);
        }
        if original.name == name {
            return Ok(());
        }
        if self.named_metadata_id(name.clone()).is_some() {
            return Err(IrError::DuplicateName);
        }
        self.named_metadata[id.slot].as_mut().unwrap().name = name;
        self.discard_use_list_orders();
        Ok(())
    }

    /// Replace ordered metadata-node references, retaining root/node identities.
    /// Duplicates and forward shells are supported. Published descendants must
    /// not contain function-local LLVM values. Validation precedes mutation;
    /// failure and exact no-ops preserve state, use order and formatting hints.
    pub fn set_named_metadata_operands(
        &mut self,
        id: NamedMetadataId,
        operands: Vec<MetadataId>,
    ) -> Result<(), IrError> {
        let original = self.named_metadata(id)?;
        self.check_named_metadata_item(id)?;
        for &node in &operands {
            self.check_metadata_node_class(node, true)?;
            self.check_metadata_attachment_scope(node, None)?;
        }
        if original.operands == operands {
            return Ok(());
        }
        self.named_metadata[id.slot].as_mut().unwrap().operands = operands;
        self.discard_use_list_orders();
        Ok(())
    }

    /// Erase just the named root and its module item. Context metadata nodes and
    /// their LLVM value inputs survive; no dangling nodes or implicit rewrites.
    /// Other roots keep their handles/order. The retired handle becomes invalid
    /// and its name can be reused with a fresh handle. Success invalidates hints.
    pub fn erase_named_metadata(&mut self, id: NamedMetadataId) -> Result<(), IrError> {
        self.named_metadata(id)?;
        self.check_named_metadata_item(id)?;
        self.named_metadata[id.slot] = None;
        self.items
            .retain(|item| *item != ModuleItem::NamedMetadata(id));
        self.discard_use_list_orders();
        Ok(())
    }

    fn check_named_metadata_item(&self, id: NamedMetadataId) -> Result<(), IrError> {
        if self
            .items
            .iter()
            .filter(|&&item| item == ModuleItem::NamedMetadata(id))
            .count()
            != 1
        {
            return Err(IrError::BrokenLink);
        }
        Ok(())
    }

    pub(super) fn verify_named_metadata_links(&self) -> Result<(), IrError> {
        let mut names = HashSet::default();
        for (id, entry) in self.named_metadata_entries() {
            if entry.name.is_empty() || !names.insert(&entry.name) {
                return Err(IrError::InvalidMetadata);
            }
            self.check_named_metadata_item(id)?;
            for &node in &entry.operands {
                self.metadata_node(node)?;
            }
        }
        for item in &self.items {
            if let ModuleItem::NamedMetadata(id) = *item {
                self.named_metadata(id)?;
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn missing_root_items_fail_verification_and_edits_without_mutation() {
        let mut module = Module::new();
        let root = module.add_named_metadata("root".into(), vec![]).unwrap();
        module
            .items
            .retain(|item| *item != ModuleItem::NamedMetadata(root));
        let before = format!("{module:?}");
        assert_eq!(module.verify_links(), Err(IrError::BrokenLink));
        assert_eq!(
            module.rename_named_metadata(root, "new".into()),
            Err(IrError::BrokenLink)
        );
        assert_eq!(
            module.set_named_metadata_operands(root, vec![]),
            Err(IrError::BrokenLink)
        );
        assert_eq!(module.erase_named_metadata(root), Err(IrError::BrokenLink));
        assert_eq!(format!("{module:?}"), before);
    }

    #[test]
    fn retired_or_foreign_root_items_cannot_be_verified_as_local_roots() {
        let mut module = Module::new();
        let root = module.add_named_metadata("root".into(), vec![]).unwrap();
        module.erase_named_metadata(root).unwrap();
        module.items.push(ModuleItem::NamedMetadata(root));
        assert_eq!(module.verify_links(), Err(IrError::InvalidHandle));
        module.items.clear();
        let mut other = Module::new();
        let foreign = other.add_named_metadata("root".into(), vec![]).unwrap();
        module.items.push(ModuleItem::NamedMetadata(foreign));
        assert_eq!(module.verify_links(), Err(IrError::ForeignHandle));
    }
}
