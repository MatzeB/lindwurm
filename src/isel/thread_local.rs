//! Thread-local properties belong to the referenced symbol. An alias may have
//! different linkage and a different TLS model from its target.
use crate::isel::generic_rewrite::GenericExtra;
use crate::isel::rewrite::{RewriteContext, matchers};
use crate::llvm_ir::{IndirectSymbolKind, Module, ThreadLocalMode, ValueKind};
use crate::mir::DataValue;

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

/// The TLS model to access `variable` with, as LLVM's TargetMachine::getTLSModel(): code for a
/// shared library cannot know the offset of a variable from the thread pointer, only its offset in
/// the module's block if the variable is in this module (`dso_local`); an executable can have the
/// offset of its own variables as a constant and that of the others from the GOT. A model the IR
/// asks for wins where it is more specific. The models are ranked as LLVM numbers them.
pub(crate) fn tls_model(
    cx: &RewriteContext<'_, GenericExtra>,
    thread_local: crate::ir::ValueId,
    variable: &[u8],
    shared_library: bool,
) -> u8 {
    let mut declared = 1u8;
    // A variable the module's data does not define has the attributes of the operation itself.
    let mut local = matchers::global_declares_dso_local(cx.context, thread_local);
    if let Some(DataValue::Enum(name)) =
        matchers::source(cx.context, thread_local).and_then(|s| s.attributes.get("tls"))
    {
        declared = match name.rsplit('.').next() {
            Some("local_dynamic") => 2,
            Some("initial_exec") => 3,
            Some("local_exec") => 4,
            _ => 1,
        };
    }
    if let Some(data) = cx.data.as_ref()
        && let Some(value) = data.named_global(variable)
        && let Ok(symbol) = data.value(value)
        && let Some((mode, dso_local)) = tls_properties(data, symbol.kind)
    {
        local = dso_local;
        declared = match mode {
            ThreadLocalMode::GeneralDynamic => 1,
            ThreadLocalMode::LocalDynamic => 2,
            ThreadLocalMode::InitialExec => 3,
            ThreadLocalMode::LocalExec => 4,
        };
    }
    let model = match (shared_library, local) {
        (true, true) => 2,
        (true, false) => 1,
        (false, true) => 4,
        (false, false) => 3,
    };
    declared.max(model)
}
