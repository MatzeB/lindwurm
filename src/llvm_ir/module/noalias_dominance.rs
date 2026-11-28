//! Optional noalias-declaration domination checks without quadratic pair scans.
use super::*;

/// One pair of declarations with equivalent scopes for which dominance holds.
/// `scope` is the dominator's actual native scope ID. Equivalent nondistinct
/// named scopes may retain different IDs; this query never rewrites metadata.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct NoAliasScopeConflict {
    pub scope: MetadataId,
    pub dominator: InstructionId,
    pub dominated: InstructionId,
}

#[derive(PartialEq, Eq, Hash)]
pub(super) enum DomainKey {
    Unique(MetadataId),
    Named(Vec<u8>, Option<Vec<u8>>),
}
#[derive(PartialEq, Eq, Hash)]
pub(super) enum ScopeKey {
    Unique(MetadataId),
    Named(Vec<u8>, DomainKey, Option<Vec<u8>>),
}

#[derive(Clone, Copy)]
struct Declaration {
    instruction: InstructionId,
    scope: MetadataId,
    block: BlockId,
    position: usize,
}

impl Declaration {
    fn conflict_with(self, other: Self) -> NoAliasScopeConflict {
        NoAliasScopeConflict {
            scope: self.scope,
            dominator: self.instruction,
            dominated: other.instruction,
        }
    }
}

impl Module {
    // Model ordinary tuple uniquing for these bounded schemas without merging
    // context handles. Distinct nodes and self identities remain separate.
    pub(super) fn noalias_scope_key(&self, scope: MetadataId) -> Result<ScopeKey, IrError> {
        let data = self.alias_scope(scope)?;
        if self.metadata_node(scope)?.distinct || data.identity == AliasScopeIdentity::SelfReference
        {
            return Ok(ScopeKey::Unique(scope));
        }
        let AliasScopeIdentity::Name(name) = data.identity else {
            unreachable!()
        };
        let domain = self.alias_scope_domain(data.domain)?;
        let domain_key = if self.metadata_node(domain.node)?.distinct
            || domain.identity == AliasScopeIdentity::SelfReference
        {
            DomainKey::Unique(domain.node)
        } else {
            let AliasScopeIdentity::Name(name) = domain.identity else {
                unreachable!()
            };
            DomainKey::Named(name, domain.description)
        };
        Ok(ScopeKey::Named(name, domain_key, data.description))
    }

    /// Find a declaration dominating another declaration of an equivalent
    /// scope. Requires a linked function CFG and complete declaration schemas;
    /// other instruction semantics need not be verified. No state is changed.
    ///
    /// Follows LLVM's unreachable-use rule: any other declaration of the same
    /// scope dominates an unreachable declaration, including unreachable defs.
    /// Scope grouping honors distinct/self identities and equivalently uniqued
    /// named tuples without changing native IDs. Groups follow first occurrence
    /// in function layout; reachable witnesses use dominator preorder and local
    /// instruction position. All group sizes are checked, without LLVM's
    /// optional verifier cutoff at 32. This is not a lifetime/no-alias proof.
    pub fn noalias_scope_declaration_conflict(
        &self,
        function: FunctionId,
    ) -> Result<Option<NoAliasScopeConflict>, IrError> {
        let cfg = self.control_flow_graph(function)?;
        let mut groups: Vec<Vec<Declaration>> = vec![];
        let mut indices = HashMap::default();
        let mut encountered = HashSet::default();
        for &block in cfg.blocks() {
            for (position, &instruction) in self.block(block)?.instructions().iter().enumerate() {
                let data = self.instruction(instruction)?;
                if data.parent != block || !encountered.insert(instruction) {
                    return Err(IrError::BrokenLink);
                }
                let Some(declaration) = self.noalias_scope_declaration(instruction)? else {
                    continue;
                };
                let key = self.noalias_scope_key(declaration.scope)?;
                let index = *indices.entry(key).or_insert_with(|| {
                    groups.push(vec![]);
                    groups.len() - 1
                });
                groups[index].push(Declaration {
                    instruction,
                    scope: declaration.scope,
                    block,
                    position,
                });
            }
        }
        let Some(tree) = cfg.dominator_tree() else {
            return Ok(None);
        };
        for mut group in groups {
            if group.len() < 2 {
                continue;
            }
            if let Some(&unreachable) = group.iter().find(|decl| !tree.is_reachable(decl.block)) {
                let other = *group
                    .iter()
                    .find(|decl| decl.instruction != unreachable.instruction)
                    .unwrap();
                return Ok(Some(other.conflict_with(unreachable)));
            }
            group.sort_by_key(|decl| (tree.nodes[&decl.block].pre, decl.position));
            // Dominator-subtree intervals are nested or disjoint. If any two
            // intervals overlap, an adjacent pair in preorder must overlap.
            // Same-block declarations sort by position and the earlier wins.
            for pair in group.windows(2) {
                if tree.nodes[&pair[1].block].pre <= tree.nodes[&pair[0].block].last {
                    return Ok(Some(pair[0].conflict_with(pair[1])));
                }
            }
        }
        Ok(None)
    }

    /// Opt into the declaration-domination invariant independently of the
    /// default module verifier, matching LLVM's optional verifier policy.
    pub fn verify_noalias_scope_declaration_dominance(
        &self,
        function: FunctionId,
    ) -> Result<(), IrError> {
        if self.noalias_scope_declaration_conflict(function)?.is_some() {
            return Err(IrError::InvalidNoAliasScopeDomination);
        }
        Ok(())
    }
}
