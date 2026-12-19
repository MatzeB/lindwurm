//! Detach block probes before any analysis sees them. Read call probes from
//! debug locations during the transfer to MIR.
use crate::debuginfo::metadata::{DI, attachment, is_kind, scope_subprogram};
use crate::hash::HashMap;
use crate::llvm_ir::metadata_kinds::MD_DBG;
use crate::llvm_ir::{
    BlockId, BlockItem, DebugNodeKind, FunctionId, InstructionId, IrError, MetadataId, Module,
};
use crate::mir::pseudo_probe::{ProbeKind, PseudoProbe};
use num_traits::ToPrimitive;

pub type BlockProbes = HashMap<BlockId, Vec<PseudoProbe>>;

pub fn has_pseudo_probes(module: &Module) -> bool {
    module
        .named_metadata_entries()
        .any(|(_, named)| named.name.as_bytes() == b"llvm.pseudo_probe_desc")
}

fn function_guid(name: &[u8]) -> u64 {
    let digest = crate::debuginfo::md5::md5(name);
    u64::from_le_bytes(digest[..8].try_into().unwrap())
}

fn discriminator_probe(d: u64) -> Option<(u64, ProbeKind, i64)> {
    if d & 7 != 7 || d == 7 {
        return None;
    }
    let mask = if d & (1 << 28) != 0 { 0x1fff } else { 0xffff };
    Some((
        d >> 3 & mask,
        ProbeKind::from_number(d >> 26 & 3)?,
        (d >> 29 & 7) as i64,
    ))
}

fn discriminator(location: DI<'_>) -> u64 {
    let scope = location.node("scope");
    if !is_kind(location.module, scope, DebugNodeKind::LexicalBlockFile) {
        return 0;
    }
    DI::new(location.module, scope.unwrap()).integer("discriminator") as u64
}

#[derive(Default)]
pub struct CallProbes {
    guids: HashMap<MetadataId, u64>,
    stacks: HashMap<MetadataId, Vec<(u64, u64)>>,
}

impl CallProbes {
    fn guid(&mut self, location: DI<'_>) -> u64 {
        let Some(subprogram) = scope_subprogram(location.module, location.node("scope")) else {
            return function_guid(b"");
        };
        *self.guids.entry(subprogram).or_insert_with(|| {
            let view = DI::new(location.module, subprogram);
            let mut name = view.string("linkageName");
            if name.is_empty() {
                name = view.string("name");
            }
            for suffix in [b".cleanup".as_slice(), b".destroy", b".resume"] {
                name = name.strip_suffix(suffix).unwrap_or(name);
            }
            if let Some(dot) = name.iter().rposition(|&c| c == b'.')
                && let Some(base) = name[..dot].strip_suffix(b".llvm")
            {
                name = base;
            }
            function_guid(name)
        })
    }

    fn inline_stack(&mut self, module: &Module, site: Option<MetadataId>) -> Vec<(u64, u64)> {
        let Some(site) = site else { return Vec::new() };
        if let Some(stack) = self.stacks.get(&site) {
            return stack.clone();
        }
        let location = DI::new(module, site);
        let mut stack = self.inline_stack(module, location.node("inlinedAt"));
        stack.push((
            self.guid(location),
            discriminator_probe(discriminator(location)).map_or(0, |probe| probe.0),
        ));
        self.stacks.insert(site, stack.clone());
        stack
    }

    pub fn probe(&mut self, module: &Module, call: InstructionId) -> Option<PseudoProbe> {
        let node = attachment(module.instruction(call).ok()?.metadata(), MD_DBG)?;
        let location = DI::new(module, node);
        let (index, kind, attributes) = discriminator_probe(discriminator(location))?;
        if kind == ProbeKind::Block {
            return None;
        }
        Some(PseudoProbe {
            guid: self.guid(location),
            index,
            kind,
            attributes,
            inline_stack: self.inline_stack(module, location.node("inlinedAt")),
        })
    }
}

pub fn detach_pseudo_probes(
    module: &mut Module,
    function: FunctionId,
) -> Result<BlockProbes, IrError> {
    let mut result = BlockProbes::default();
    let Some(intrinsic) = module.named_global(b"llvm.pseudoprobe") else {
        return Ok(result);
    };
    if module.value(intrinsic)?.has_no_uses() {
        return Ok(result);
    }
    let mut reader = has_pseudo_probes(module).then(CallProbes::default);
    let mut erased = Vec::new();
    for &block in module.function(function)?.blocks() {
        for &instruction in module.block(block)?.instructions() {
            let data = module.instruction(instruction)?;
            let Some(call) = data.call_operands() else {
                continue;
            };
            if module.operand(call.callee)?.value != Some(intrinsic) {
                continue;
            }
            erased.push(BlockItem::Instruction(instruction));
            let Some(reader) = reader.as_mut() else {
                continue;
            };
            let site = attachment(data.metadata(), MD_DBG)
                .and_then(|node| DI::new(module, node).node("inlinedAt"));
            let operand = |index: usize| {
                super::llvm2mir::constant_integer(module, call.arguments[index])
                    .and_then(|v| v.to_i128())
                    .expect("constant pseudo probe operand")
            };
            result.entry(block).or_default().push(PseudoProbe {
                guid: operand(0) as u64,
                index: operand(1) as u64,
                kind: ProbeKind::Block,
                attributes: operand(2) as i64,
                inline_stack: reader.inline_stack(module, site),
            });
        }
    }
    if !erased.is_empty() {
        module.erase_block_items(&erased)?;
    }
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn guid() {
        assert_eq!(function_guid(b"main"), 15822663052811949562);
    }
    #[test]
    fn discriminators() {
        assert_eq!(discriminator_probe(0), None);
        assert_eq!(discriminator_probe(7), None);
        assert_eq!(
            discriminator_probe(7 | 3 << 3 | 2 << 26),
            Some((3, ProbeKind::DirectCall, 0))
        );
        assert_eq!(
            discriminator_probe(7 | 0xffff << 3),
            Some((0xffff, ProbeKind::Block, 0))
        );
        assert_eq!(
            discriminator_probe(7 | 0xffff << 3 | 1 << 28 | 1 << 26 | 2 << 29),
            Some((0x1fff, ProbeKind::IndirectCall, 2))
        );
    }
}
