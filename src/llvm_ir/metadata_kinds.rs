//! LLVM's fixed attachment kind IDs and each module's custom names.
use crate::hash::HashMap;

pub type MetadataKind = u32;

// Keep the name table, constants and parser in the same order.
macro_rules! fixed_kinds {
    ($($id:ident => $name:literal,)+) => {
        #[allow(non_camel_case_types)]
        enum Fixed { $($id,)+ }
        $(pub const $id: MetadataKind = Fixed::$id as MetadataKind;)+
        pub const FIXED_METADATA_KIND_NAMES: &[&[u8]] = &[$($name,)+];
        fn fixed(name: &[u8]) -> Option<MetadataKind> {
            match name { $($name => Some($id),)+ _ => None }
        }
    };
}

// llvm/include/llvm/IR/FixedMetadataKinds.def
fixed_kinds! {
    MD_DBG => b"dbg",
    MD_TBAA => b"tbaa",
    MD_PROF => b"prof",
    MD_FPMATH => b"fpmath",
    MD_RANGE => b"range",
    MD_TBAA_STRUCT => b"tbaa.struct",
    MD_INVARIANT_LOAD => b"invariant.load",
    MD_ALIAS_SCOPE => b"alias.scope",
    MD_NOALIAS => b"noalias",
    MD_NONTEMPORAL => b"nontemporal",
    MD_LLVM_MEM_PARALLEL_LOOP_ACCESS => b"llvm.mem.parallel_loop_access",
    MD_NONNULL => b"nonnull",
    MD_DEREFERENCEABLE => b"dereferenceable",
    MD_DEREFERENCEABLE_OR_NULL => b"dereferenceable_or_null",
    MD_MAKE_IMPLICIT => b"make.implicit",
    MD_UNPREDICTABLE => b"unpredictable",
    MD_INVARIANT_GROUP => b"invariant.group",
    MD_ALIGN => b"align",
    MD_LLVM_LOOP => b"llvm.loop",
    MD_TYPE => b"type",
    MD_SECTION_PREFIX => b"section_prefix",
    MD_ABSOLUTE_SYMBOL => b"absolute_symbol",
    MD_ASSOCIATED => b"associated",
    MD_CALLEES => b"callees",
    MD_IRR_LOOP => b"irr_loop",
    MD_LLVM_ACCESS_GROUP => b"llvm.access.group",
    MD_CALLBACK => b"callback",
    MD_LLVM_PRESERVE_ACCESS_INDEX => b"llvm.preserve.access.index",
    MD_VCALL_VISIBILITY => b"vcall_visibility",
    MD_NOUNDEF => b"noundef",
    MD_ANNOTATION => b"annotation",
    MD_NOSANITIZE => b"nosanitize",
    MD_FUNC_SANITIZE => b"func_sanitize",
    MD_EXCLUDE => b"exclude",
    MD_MEMPROF => b"memprof",
    MD_CALLSITE => b"callsite",
    MD_KCFI_TYPE => b"kcfi_type",
    MD_PCSECTIONS => b"pcsections",
    MD_DIASSIGNID => b"DIAssignID",
    MD_CORO_OUTSIDE_FRAME => b"coro.outside.frame",
    MD_MMRA => b"mmra",
    MD_NOALIAS_ADDRSPACE => b"noalias.addrspace",
    MD_CALLEE_TYPE => b"callee_type",
    MD_NOFREE => b"nofree",
    MD_CAPTURES => b"captures",
    MD_ALLOC_TOKEN => b"alloc_token",
    MD_IMPLICIT_REF => b"implicit.ref",
    MD_NOFPCLASS => b"nofpclass",
    MD_CALL_TARGET => b"call_target",
    MD_INLINE_HISTORY => b"inline_history",
    MD_ELF_SECTION_PROPERTIES => b"elf_section_properties",
    MD_GUID => b"guid",
    MD_MEM_CACHE_HINT => b"mem.cache_hint",
    MD_BLOCK_UNIFORMITY_PROFILE => b"block.uniformity.profile",
    MD_CALLGRAPH => b"callgraph",
}

#[derive(Debug, Default)]
pub struct MetadataKinds {
    custom_ids: HashMap<Vec<u8>, MetadataKind>,
    custom_names: Vec<Vec<u8>>,
}

impl MetadataKinds {
    /// Register custom names in first-use order. LLVM names are byte strings.
    pub fn register(&mut self, name: impl AsRef<[u8]>) -> MetadataKind {
        let name = name.as_ref();
        if let Some(kind) = fixed(name).or_else(|| self.custom_ids.get(name).copied()) {
            return kind;
        }
        let kind =
            MetadataKind::try_from(FIXED_METADATA_KIND_NAMES.len() + self.custom_names.len())
                .expect("too many metadata kinds");
        self.custom_ids.insert(name.to_vec(), kind);
        self.custom_names.push(name.to_vec());
        kind
    }

    pub fn name(&self, kind: MetadataKind) -> &[u8] {
        if let Some(name) = FIXED_METADATA_KIND_NAMES.get(kind as usize) {
            name
        } else {
            &self.custom_names[kind as usize - FIXED_METADATA_KIND_NAMES.len()]
        }
    }

    pub(crate) fn valid(&self, kind: MetadataKind) -> bool {
        (kind as usize) < FIXED_METADATA_KIND_NAMES.len() + self.custom_names.len()
            && !self.name(kind).is_empty()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{llvm_parse, llvm_print};

    #[test]
    fn custom_kinds_follow_the_order_of_each_module() {
        let first = FIXED_METADATA_KIND_NAMES.len() as MetadataKind;
        for (early, late) in [("zeta", "alpha"), ("alpha", "zeta")] {
            let module = llvm_parse::parse_module(format!(
                "
                declare !{early} !0 void @f()
                define void @g() !{late} !0 {{
                    ret void, !{early} !0
                }}
                !0 = !{{}}
            "
            ))
            .unwrap();
            let mut functions = module.functions();
            let declaration = functions.next().unwrap().1;
            let definition = functions.next().unwrap().1;
            let ret = module.block(definition.blocks()[0]).unwrap().instructions()[0];
            assert_eq!(declaration.metadata()[0].kind, first);
            assert_eq!(definition.metadata()[0].kind, first + 1);
            assert_eq!(
                module.instruction(ret).unwrap().metadata(),
                declaration.metadata()
            );
            assert_eq!(module.metadata_kinds.name(first), early.as_bytes());
            assert_eq!(module.metadata_kinds.name(first + 1), late.as_bytes());
            let text = llvm_print::print_module(&module).unwrap();
            assert!(text.contains(&format!("!{early} !0")));
            assert!(text.contains(&format!("!{late} !0")));
        }
    }

    #[test]
    fn fixed_kinds_keep_their_numbers() {
        let mut kinds = MetadataKinds::default();
        kinds.register("custom");
        for (i, name) in FIXED_METADATA_KIND_NAMES.iter().enumerate() {
            assert_eq!(kinds.register(name), i as MetadataKind);
            assert_eq!(kinds.name(i as MetadataKind), *name);
        }
        assert_eq!(kinds.register("tbaa"), MD_TBAA);
        assert_eq!(MD_TBAA, 1);
    }
}
