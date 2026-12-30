//! Thread-local properties belong to the referenced symbol. An alias may have
//! different linkage and a different TLS model from its target.
use crate::llvm_ir::{IndirectSymbolKind, Module, ThreadLocalMode, ValueKind};

pub(crate) fn tls_properties(module: &Module, kind: ValueKind) -> Option<(ThreadLocalMode, bool)> {
    match kind {
        ValueKind::Global(id) => {
            let props = module.global(id).ok()?.properties();
            Some((
                props.thread_local?,
                props.dso_local || props.implicit_dso_local(),
            ))
        }
        ValueKind::IndirectSymbol(id) => {
            let alias = module.indirect_symbol(id).ok()?;
            if alias.kind != IndirectSymbolKind::Alias {
                return None;
            }
            Some((
                alias.properties.thread_local?,
                module.global_value_is_dso_local(alias.value).ok()?,
            ))
        }
        _ => None,
    }
}
