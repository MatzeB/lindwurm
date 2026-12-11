//! Fresh alias scopes and selective remapping for cloned instruction regions.
use super::*;

struct ScopeRemap {
    instruction: InstructionId,
    metadata: Vec<MetadataAttachment>,
    lists: Vec<(usize, MetadataId, Vec<MetadataId>)>,
    declaration: Option<(OperandId, MetadataId, MetadataAsValueId, MetadataId)>,
}

impl Module {
    /// Collect native scopes declared by selected instructions, in first-use
    /// order. Repeated scope IDs are returned once; ordinary instructions are
    /// ignored. Known declarations must have complete valid schemas.
    pub fn declared_alias_scopes(
        &self,
        instructions: &[InstructionId],
    ) -> Result<Vec<MetadataId>, IrError> {
        let mut seen = HashSet::default();
        let mut scopes = vec![];
        for &id in instructions {
            if let Some(declaration) = self.noalias_scope_declaration(id)?
                && seen.insert(declaration.scope)
            {
                scopes.push(declaration.scope);
            }
        }
        Ok(scopes)
    }

    /// Create fresh distinct self-identity scopes in their original domains,
    /// retaining descriptions. Return one (old, fresh) pair per distinct input
    /// ID, in input order. Equivalent nondistinct named tuples share one fresh
    /// scope, as they would in LLVM's uniqued metadata context. Each invocation
    /// creates a separate generation. Inputs must be complete; errors preserve
    /// arenas and hints. This does not rewrite existing consumers.
    pub fn clone_alias_scopes(
        &mut self,
        scopes: &[MetadataId],
    ) -> Result<Vec<(MetadataId, MetadataId)>, IrError> {
        let mut seen = HashSet::default();
        let mut planned = vec![];
        for &id in scopes {
            let data = self.alias_scope(id)?;
            let key = self.noalias_scope_key(id)?;
            if seen.insert(id) {
                planned.push((data, key));
            }
        }
        let count = self.metadata_nodes.len();
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|hint| hint.discarded)
            .collect();
        let result = (|| {
            let mut clones = HashMap::default();
            let mut mapping = vec![];
            for (scope, key) in planned {
                let fresh = if let Some(&fresh) = clones.get(&key) {
                    fresh
                } else {
                    let fresh = self.add_alias_scope(
                        AliasScopeIdentity::SelfReference,
                        scope.domain,
                        scope.description,
                    )?;
                    clones.insert(key, fresh);
                    fresh
                };
                mapping.push((scope.node, fresh));
            }
            Ok(mapping)
        })();
        if result.is_err() {
            self.metadata_nodes.truncate(count);
            for (hint, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = discarded;
            }
        }
        result
    }

    /// Remap declarations and alias.scope/noalias attachments on exactly the
    /// selected instructions. Maps apply once, simultaneously (chains/swaps do
    /// not cascade). Equivalent nondistinct named tuples match the same scope;
    /// distinct/self identities match by ID. Order, duplicates, unrelated attachments,
    /// instruction IDs and operand slots survive. Shared source lists/wrappers
    /// remain unchanged; affected consumers get fresh lists/wrappers.
    ///
    /// All mapping entries require complete scopes, including unused entries.
    /// Identical repeated mappings/instruction IDs are allowed; conflicting
    /// mappings error. Changes are atomic across the selection; errors and
    /// no-ops preserve all state. Returns the number of changed instructions.
    /// The caller chooses the cloned region and proves that remapping is valid;
    /// this does not clone instructions or infer lifetimes/no-alias facts.
    pub fn remap_alias_scopes(
        &mut self,
        instructions: &[InstructionId],
        mapping: &[(MetadataId, MetadataId)],
    ) -> Result<usize, IrError> {
        let mut map = HashMap::default();
        let mut identities = HashMap::default();
        for &(old, new) in mapping {
            let old_key = self.noalias_scope_key(old)?;
            let new_key = self.noalias_scope_key(new)?;
            if map.insert(old, new).is_some_and(|previous| previous != new) {
                return Err(IrError::ConflictingMetadataAssignment);
            }
            match identities.entry(old_key) {
                std::collections::hash_map::Entry::Vacant(entry) => {
                    entry.insert((new, new_key));
                }
                std::collections::hash_map::Entry::Occupied(entry) => {
                    if entry.get().1 != new_key {
                        return Err(IrError::ConflictingMetadataAssignment);
                    }
                }
            }
        }
        let remap = |scope: MetadataId| -> Result<MetadataId, IrError> {
            if let Some(&target) = map.get(&scope) {
                return Ok(target);
            }
            let key = self.noalias_scope_key(scope)?;
            Ok(match identities.get(&key) {
                // Identity mappings must not canonicalize other native IDs.
                Some((target, target_key)) if *target_key != key => *target,
                _ => scope,
            })
        };
        let mut seen = HashSet::default();
        let mut plans = vec![];
        for &id in instructions {
            let instruction = self.instruction(id)?;
            if !seen.insert(id) {
                continue;
            }
            // Decode before allocation, including known declarations and lists
            // that are unchanged by this map. Pending schemas cannot be remapped.
            self.instruction_alias_scopes(id)?;
            let mut lists = vec![];
            for (index, attachment) in instruction.metadata().iter().enumerate() {
                if matches!(attachment.kind.as_bytes(), b"alias.scope" | b"noalias") {
                    let old = self.alias_scope_list(attachment.node)?;
                    let new: Vec<_> = old.iter().copied().map(remap).collect::<Result<_, _>>()?;
                    if old != new {
                        lists.push((index, attachment.node, new));
                    }
                }
            }
            let declaration = match self.noalias_scope_declaration(id)? {
                Some(old) => {
                    let new = remap(old.scope)?;
                    (new != old.scope).then(|| {
                        let argument = instruction.call_operands().unwrap().arguments[0];
                        (argument, old.list, old.metadata, new)
                    })
                }
                None => None,
            };
            if lists.is_empty() && declaration.is_none() {
                continue;
            }
            let function = self.block(instruction.parent)?.parent;
            self.check_instruction_metadata_for_function(function, instruction.metadata())?;
            self.check_instruction_metadata_contracts(instruction, instruction.metadata(), false)?;
            plans.push(ScopeRemap {
                instruction: id,
                metadata: instruction.metadata.clone(),
                lists,
                declaration,
            });
        }
        if plans.is_empty() {
            return Ok(0);
        }
        let counts = (
            self.metadata_nodes.len(),
            self.metadata_values.len(),
            self.values.len(),
        );
        let hints: Vec<_> = self
            .use_list_orders
            .iter()
            .map(|hint| hint.discarded)
            .collect();
        let result = (|| {
            let mut lists = HashMap::default();
            let mut wrappers = HashMap::default();
            let mut operands = vec![];
            for plan in &mut plans {
                for (index, old, scopes) in &plan.lists {
                    let new = if let Some(&new) = lists.get(old) {
                        new
                    } else {
                        let new = self.add_alias_scope_list(scopes)?;
                        lists.insert(*old, new);
                        new
                    };
                    plan.metadata[*index].node = new;
                }
                if let Some((argument, old_list, old_wrapper, scope)) = plan.declaration {
                    let wrapper = if let Some(&wrapper) = wrappers.get(&old_wrapper) {
                        wrapper
                    } else {
                        let list = if let Some(&list) = lists.get(&old_list) {
                            list
                        } else {
                            let list = self.add_alias_scope_list(&[scope])?;
                            lists.insert(old_list, list);
                            list
                        };
                        let wrapper =
                            self.add_metadata_as_value(None, MetadataAsValueData::Node(list))?;
                        wrappers.insert(old_wrapper, wrapper);
                        wrapper
                    };
                    operands.push((argument, self.metadata_as_value(wrapper)?.value));
                }
                let instruction = self.instruction(plan.instruction)?;
                let function = self.block(instruction.parent)?.parent;
                self.check_instruction_metadata_for_function(function, &plan.metadata)?;
                self.check_instruction_metadata_contracts(instruction, &plan.metadata, false)?;
            }
            // Last fallible operation. set_operands restores all changed slots
            // and reciprocal use order on failure; attachments install below.
            self.set_operands(&operands)
        })();
        if let Err(error) = result {
            self.metadata_nodes.truncate(counts.0);
            self.metadata_values.truncate(counts.1);
            self.values.truncate(counts.2);
            for (hint, discarded) in self.use_list_orders.iter_mut().zip(hints) {
                hint.discarded = discarded;
            }
            return Err(error);
        }
        self.discard_use_list_orders();
        let changed = plans.len();
        for plan in plans {
            self.instructions[plan.instruction.slot()]
                .as_mut()
                .unwrap()
                .metadata = plan.metadata;
        }
        Ok(changed)
    }
}

// Its test passes handles of another module, which only debug builds detect.
#[cfg(all(test, debug_assertions))]
mod tests {
    use super::*;

    #[test]
    fn late_operand_failure_restores_batch_allocations_attachments_uses_and_hints() {
        let mut module = crate::llvm_parse::parse_module("declare void @llvm.experimental.noalias.scope.decl(metadata)\ndefine void @f(i32 %x, ptr %p) {\nentry:\n %loaded = load i32, ptr %p, !alias.scope !0\n call void @llvm.experimental.noalias.scope.decl(metadata !0)\n %sum = add i32 %x, %x\n ret void\n uselistorder i32 %x, {1, 0}\n}\n!0 = !{!1}\n!1 = distinct !{!1, !2}\n!2 = distinct !{!2}\n!3 = distinct !{!3, !2}\n").unwrap();
        let (_, function) = module.functions().find(|(_, f)| !f.declaration).unwrap();
        let ids = module
            .block(function.blocks()[0])
            .unwrap()
            .instructions()
            .to_vec();
        let hint = function.use_list_orders()[0];
        assert!(module.use_list_order_is_active(hint).unwrap());
        let old = module
            .noalias_scope_declaration(ids[1])
            .unwrap()
            .unwrap()
            .scope;
        let fresh = module.metadata_reference(3);
        let argument = module
            .instruction(ids[1])
            .unwrap()
            .call_operands()
            .unwrap()
            .arguments[0];
        let mut foreign = Module::new();
        let f = foreign.add_function("foreign");
        let block = foreign.append_block(f, None).unwrap();
        let bad_owner = foreign
            .append_instruction_with_operands(block, Opcode::Ret, None, InstructionData::Plain, &[])
            .unwrap();
        // Role/metadata preflight succeeds, but the final operand transaction
        // rejects this owner after all selected attachments/wrappers are staged.
        module.operands[argument.slot()].as_mut().unwrap().owner =
            OperandOwner::Instruction(bad_owner);
        let before = format!("{module:?}");
        assert_eq!(
            module.remap_alias_scopes(&ids[..2], &[(old, fresh)]),
            Err(IrError::ForeignHandle)
        );
        assert_eq!(format!("{module:?}"), before);
        assert!(module.use_list_order_is_active(hint).unwrap());
    }
}
