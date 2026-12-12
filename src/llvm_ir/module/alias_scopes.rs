//! Typed alias-scope/domain/list views over context-owned metadata.
use super::*;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AliasScopeIdentity {
    /// A self edge gives a fresh domain/scope its own identity.
    SelfReference,
    /// An actual metadata byte string, not an LLVM symbol/debug name.
    Name(Vec<u8>),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AliasScopeDomain {
    pub node: MetadataId,
    pub identity: AliasScopeIdentity,
    pub description: Option<Vec<u8>>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AliasScope {
    pub node: MetadataId,
    pub identity: AliasScopeIdentity,
    pub domain: MetadataId,
    pub description: Option<Vec<u8>>,
}

/// Ordered lists retain duplicates and distinguish absence from an empty list.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct AliasScopeAttachments {
    pub alias_scope: Option<Vec<MetadataId>>,
    pub noalias: Option<Vec<MetadataId>>,
}

impl Module {
    fn scope_tuple(
        &self,
        node: MetadataId,
        allow_pending: bool,
    ) -> Result<Option<&[MetadataValue]>, IrError> {
        match &self.metadata_node(node)?.data {
            Some(MetadataNodeData::Tuple { operands }) => Ok(Some(operands)),
            None if allow_pending => Ok(None),
            None => Err(IrError::BrokenLink),
            _ => Err(IrError::InvalidAliasScope),
        }
    }

    fn scope_identity(
        node: MetadataId,
        value: &MetadataValue,
    ) -> Result<AliasScopeIdentity, IrError> {
        match value {
            MetadataValue::Node(id) if *id == node => Ok(AliasScopeIdentity::SelfReference),
            MetadataValue::String(name) => Ok(AliasScopeIdentity::Name(name.to_vec())),
            _ => Err(IrError::InvalidAliasScope),
        }
    }

    fn scope_description(value: Option<&MetadataValue>) -> Result<Option<Vec<u8>>, IrError> {
        match value {
            Some(MetadataValue::String(bytes)) => Ok(Some(bytes.to_vec())),
            None => Ok(None),
            _ => Err(IrError::InvalidAliasScope),
        }
    }

    fn read_alias_scope_domain(
        &self,
        node: MetadataId,
        allow_pending: bool,
    ) -> Result<Option<AliasScopeDomain>, IrError> {
        let Some(fields) = self.scope_tuple(node, allow_pending)? else {
            return Ok(None);
        };
        if !(1..=2).contains(&fields.len()) {
            return Err(IrError::InvalidAliasScope);
        }
        Ok(Some(AliasScopeDomain {
            node,
            identity: Self::scope_identity(node, &fields[0])?,
            description: Self::scope_description(fields.get(1))?,
        }))
    }

    pub(super) fn read_alias_scope(
        &self,
        node: MetadataId,
        allow_pending: bool,
    ) -> Result<Option<AliasScope>, IrError> {
        let Some(fields) = self.scope_tuple(node, allow_pending)? else {
            return Ok(None);
        };
        if !(2..=3).contains(&fields.len()) {
            return Err(IrError::InvalidAliasScope);
        }
        let MetadataValue::Node(domain) = fields[1] else {
            return Err(IrError::InvalidAliasScope);
        };
        self.read_alias_scope_domain(domain, allow_pending)?;
        Ok(Some(AliasScope {
            node,
            identity: Self::scope_identity(node, &fields[0])?,
            domain,
            description: Self::scope_description(fields.get(2))?,
        }))
    }

    pub(super) fn read_alias_scope_list(
        &self,
        node: MetadataId,
        allow_pending: bool,
    ) -> Result<Option<Vec<MetadataId>>, IrError> {
        if self
            .metadata_node(node)?
            .data
            .as_ref()
            .is_some_and(Self::metadata_payload_has_no_operands)
        {
            return Ok(Some(vec![]));
        }
        let Some(fields) = self.scope_tuple(node, allow_pending)? else {
            return Ok(None);
        };
        let mut scopes = vec![];
        for field in fields {
            let MetadataValue::Node(scope) = *field else {
                return Err(IrError::InvalidAliasScope);
            };
            self.read_alias_scope(scope, allow_pending)?;
            scopes.push(scope);
        }
        Ok(Some(scopes))
    }

    /// Decode a complete domain. Wrong shapes error; forward shells are BrokenLink.
    pub fn alias_scope_domain(&self, node: MetadataId) -> Result<AliasScopeDomain, IrError> {
        self.read_alias_scope_domain(node, false)?
            .ok_or(IrError::BrokenLink)
    }
    /// Decode a complete scope and validate its linked domain.
    pub fn alias_scope(&self, node: MetadataId) -> Result<AliasScope, IrError> {
        self.read_alias_scope(node, false)?
            .ok_or(IrError::BrokenLink)
    }
    /// Ordered scope IDs, including repeats; every linked domain must be complete.
    pub fn alias_scope_list(&self, node: MetadataId) -> Result<Vec<MetadataId>, IrError> {
        self.read_alias_scope_list(node, false)?
            .ok_or(IrError::BrokenLink)
    }

    // Named identities use ordinary uniqued tuples. Native constructors reuse
    // an existing identical nondistinct payload; self identities always get a
    // fresh distinct node. Generic graph edits retain their stable identities.
    fn add_scope_node(
        &mut self,
        identity: AliasScopeIdentity,
        domain: Option<MetadataId>,
        description: Option<Vec<u8>>,
    ) -> Result<MetadataId, IrError> {
        let unique = identity == AliasScopeIdentity::SelfReference;
        let mut operands = vec![];
        if let AliasScopeIdentity::Name(name) = identity {
            operands.push(MetadataValue::String(name.into()));
        }
        if let Some(domain) = domain {
            operands.push(MetadataValue::Node(domain));
        }
        if let Some(description) = description {
            operands.push(MetadataValue::String(description.into()));
        }
        if !unique {
            let data = MetadataNodeData::Tuple {
                operands: operands.clone(),
            };
            if let Some((id, _)) = self
                .metadata_nodes()
                .find(|(_, node)| !node.distinct && node.data.as_ref() == Some(&data))
            {
                return Ok(id);
            }
        }
        let node = self.reserve_inline_metadata(unique);
        if unique {
            operands.insert(0, MetadataValue::Node(node));
        }
        self.set_metadata_data(node, unique, MetadataNodeData::Tuple { operands })?;
        Ok(node)
    }

    /// Create a fresh distinct self domain or reuse an identical nondistinct
    /// named domain. Descriptions retain arbitrary metadata string bytes.
    pub fn add_alias_scope_domain(
        &mut self,
        identity: AliasScopeIdentity,
        description: Option<Vec<u8>>,
    ) -> Result<MetadataId, IrError> {
        self.add_scope_node(identity, None, description)
    }
    /// Create a self/named scope linked to a known or forward domain. Wrong
    /// domain shapes/foreign handles fail before allocation.
    pub fn add_alias_scope(
        &mut self,
        identity: AliasScopeIdentity,
        domain: MetadataId,
        description: Option<Vec<u8>>,
    ) -> Result<MetadataId, IrError> {
        self.read_alias_scope_domain(domain, true)?;
        self.add_scope_node(identity, Some(domain), description)
    }
    /// Build a list retaining order, duplicates and forward scope/domain links.
    pub fn add_alias_scope_list(&mut self, scopes: &[MetadataId]) -> Result<MetadataId, IrError> {
        for &scope in scopes {
            self.read_alias_scope(scope, true)?;
        }
        self.add_inline_metadata(
            false,
            MetadataNodeData::Tuple {
                operands: scopes.iter().copied().map(MetadataValue::Node).collect(),
            },
        )
    }

    /// Decode both attachments without inferring no-alias proofs or intrinsic
    /// declaration lifetimes. Scope and domain IDs remain ordinary metadata IDs.
    pub fn instruction_alias_scopes(
        &self,
        id: InstructionId,
    ) -> Result<AliasScopeAttachments, IrError> {
        let mut result = AliasScopeAttachments::default();
        for attachment in self.instruction(id)?.metadata() {
            let target = match attachment.kind.as_bytes() {
                b"alias.scope" => &mut result.alias_scope,
                b"noalias" => &mut result.noalias,
                _ => continue,
            };
            if target.is_some() {
                return Err(IrError::InvalidMetadata);
            }
            *target = Some(self.alias_scope_list(attachment.node)?);
        }
        Ok(result)
    }

    /// Replace the two ordered scope lists, preserving other attachments and
    /// unchanged list nodes. Fresh lists leave shared old lists/scopes/domains
    /// alive. Invalid handles/schemas and other attachment errors precede
    /// allocation. Equal lists are exact no-ops; None differs from Some(empty).
    pub fn set_instruction_alias_scopes(
        &mut self,
        id: InstructionId,
        scopes: AliasScopeAttachments,
    ) -> Result<(), IrError> {
        let instruction = self.instruction(id)?;
        for list in [&scopes.alias_scope, &scopes.noalias].into_iter().flatten() {
            for &scope in list {
                self.read_alias_scope(scope, true)?;
            }
        }
        if self.instruction_alias_scopes(id).ok().as_ref() == Some(&scopes) {
            return Ok(());
        }
        let is_scope = |name: &[u8]| matches!(name, b"alias.scope" | b"noalias");
        let others: Vec<_> = instruction
            .metadata()
            .iter()
            .filter(|a| !is_scope(a.kind.as_bytes()))
            .cloned()
            .collect();
        let function = self.block(instruction.parent)?.parent;
        self.check_instruction_metadata_for_function(function, &others)?;
        self.check_instruction_metadata_contracts(instruction, &others, true)?;
        let mut planned = vec![];
        let mut seen = HashSet::default();
        for attachment in instruction.metadata() {
            let desired = match attachment.kind.as_bytes() {
                b"alias.scope" => &scopes.alias_scope,
                b"noalias" => &scopes.noalias,
                _ => {
                    planned.push((attachment.clone(), None));
                    continue;
                }
            };
            if !seen.insert(attachment.kind.clone()) {
                return Err(IrError::InvalidMetadata);
            }
            if let Some(desired) = desired {
                let unchanged = self
                    .read_alias_scope_list(attachment.node, true)
                    .ok()
                    .flatten()
                    .as_ref()
                    == Some(desired);
                planned.push((attachment.clone(), (!unchanged).then_some(desired.clone())));
            }
        }
        let mut metadata = vec![];
        for (mut attachment, replacement) in planned {
            if let Some(list) = replacement {
                attachment.node = self.add_alias_scope_list(&list)?;
            }
            metadata.push(attachment);
        }
        for (name, desired) in [
            ("alias.scope", scopes.alias_scope),
            ("noalias", scopes.noalias),
        ] {
            if let Some(list) = desired
                && !seen.contains(&MetadataName::from(name))
            {
                metadata.push(MetadataAttachment {
                    kind: name.into(),
                    node: self.add_alias_scope_list(&list)?,
                });
            }
        }
        self.set_instruction_metadata(id, metadata)
    }

    pub(super) fn check_alias_scope_attachments(
        &self,
        metadata: &[MetadataAttachment],
        allow_pending: bool,
    ) -> Result<(), IrError> {
        for attachment in metadata {
            if matches!(attachment.kind.as_bytes(), b"alias.scope" | b"noalias") {
                self.read_alias_scope_list(attachment.node, allow_pending)?;
            }
        }
        Ok(())
    }

    // The schema has fixed depth: list -> scope -> domain. Self IDs are leaves,
    // not recursive scope edges. This also terminates for malformed cycles.
    pub(super) fn alias_scope_list_depends_on(
        &self,
        list: MetadataId,
        target: MetadataId,
    ) -> Result<bool, IrError> {
        if list == target {
            return Ok(true);
        }
        let Some(MetadataNodeData::Tuple { operands }) = &self.metadata_node(list)?.data else {
            return Ok(false);
        };
        for field in operands {
            if let MetadataValue::Node(scope) = *field {
                if scope == target {
                    return Ok(true);
                }
                if let Some(MetadataNodeData::Tuple { operands }) = &self.metadata_node(scope)?.data
                    && matches!(operands.get(1), Some(MetadataValue::Node(domain)) if *domain == target)
                {
                    return Ok(true);
                }
            }
        }
        Ok(false)
    }

    pub(super) fn check_alias_scope_consumers(&self, changed: MetadataId) -> Result<(), IrError> {
        for instruction in self
            .instructions
            .iter()
            .flatten()
            .map(|i| self.instruction_ref(i))
        {
            for attachment in instruction.metadata() {
                if matches!(attachment.kind.as_bytes(), b"alias.scope" | b"noalias")
                    && self.alias_scope_list_depends_on(attachment.node, changed)?
                {
                    self.read_alias_scope_list(attachment.node, true)?;
                }
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn final_verification_checks_domain_shape_independently_of_metadata_edges() {
        let mut module = crate::llvm_parse::parse_module("define void @f() {\nentry:\n ret void, !alias.scope !0\n}\n!0 = !{!1}\n!1 = distinct !{!1, !2}\n!2 = distinct !{!2}\n").unwrap();
        let domain = module.metadata_reference(2);
        module.metadata_nodes[domain.slot()].data = Some(MetadataNodeData::Tuple {
            operands: vec![MetadataValue::Null],
        });
        module.verify_links().unwrap();
        assert_eq!(module.verify(), Err(IrError::InvalidAliasScope));
    }
}
