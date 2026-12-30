//! ELF address-significance metadata, emitted at the end of a module (Python `asm_emit/addrsig.py`):
//! `-addrsig`.

use crate::bytes::ByteString;
use crate::hash::HashSet;
use crate::llvm_ir::{DllStorage, Module, ModuleItem, UnnamedAddr};

/// LLVM AsmPrinter's used, address-significant globals in emission order (Python
/// `address_significant_symbols`): functions, then variables, aliases and ifuncs, each in
/// module order, that have a use (even a direct call) or are among `extra_uses`, have no
/// `unnamed_addr`, are not imported, are no `llvm.` intrinsics and no thread-local variables.
///
/// Take the snapshot before code generation strips the functions' bodies.
pub fn address_significant_symbols(
    module: &Module,
    extra_uses: &HashSet<ByteString>,
) -> Vec<ByteString> {
    let mut functions = Vec::new();
    let mut variables = Vec::new();
    let mut aliases = Vec::new();
    let mut ifuncs = Vec::new();
    for item in module.items() {
        let candidate = match *item {
            ModuleItem::Function(id) => module.function(id).ok().map(|f| {
                let p = f.properties();
                (
                    &mut functions,
                    f.value,
                    p.unnamed_addr,
                    p.dll_storage,
                    false,
                )
            }),
            ModuleItem::Global(id) => module.global(id).ok().map(|g| {
                let p = g.properties();
                (
                    &mut variables,
                    g.value,
                    p.unnamed_addr,
                    p.dll_storage,
                    p.thread_local.is_some(),
                )
            }),
            ModuleItem::IndirectSymbol(id) => module.indirect_symbol(id).ok().map(|s| {
                let p = &s.properties;
                let list = match s.kind {
                    crate::llvm_ir::IndirectSymbolKind::Alias => &mut aliases,
                    crate::llvm_ir::IndirectSymbolKind::IFunc => &mut ifuncs,
                };
                (list, s.value, p.unnamed_addr, p.dll_storage, false)
            }),
            _ => None,
        };
        let Some((list, value, unnamed_addr, dll_storage, thread_local)) = candidate else {
            continue;
        };
        let name: ByteString = module.name(value).ok().flatten().unwrap_or_default().into();
        let used = module.value(value).is_ok_and(|v| v.use_count() > 0);
        if (used || extra_uses.contains(&name))
            && unnamed_addr == UnnamedAddr::None
            && dll_storage != DllStorage::Import
            && !name.starts_with(b"llvm.")
            && !thread_local
        {
            list.push(name);
        }
    }
    functions.extend(variables);
    functions.extend(aliases);
    functions.extend(ifuncs);
    functions
}
