//! Where the stack protector's guard is on x86-64, and the stage that inserts the protector
//! (Python's `x86/stack_protector.py`; the transform is `llvm_transform::stack_protector`).
//!
//! As LLVM's `X86TargetLowering::getIRStackGuard()`: glibc and Android keep the guard in the
//! thread control block at `%fs:0x28`, Fuchsia at `%fs:0x10`; elsewhere, musl included, it is
//! the global `__stack_chk_guard`. The module flags of `-mstack-protector-guard=...` that move
//! it are refused.
use crate::llvm_ir::{FunctionId, Module};
use crate::llvm_transform::stack_protector::{StackGuard, protect_stack};

const FS: u32 = 257;

pub fn x86_stack_guard(module: &Module) -> Result<StackGuard, String> {
    for flag in module.module_flags().unwrap_or_default() {
        if flag.key.starts_with(b"stack-protector-guard") {
            // Python decodes the key with "replace".
            return Err(format!(
                "Unsupported module flag \"{}\"",
                String::from_utf8_lossy(&flag.key)
            ));
        }
    }
    let triple = module
        .target_triple()
        .unwrap_or_default()
        .to_ascii_lowercase();
    let components: Vec<&[u8]> = triple.split(|&b| b == b'-').collect();
    if components.iter().any(|c| c.starts_with(b"fuchsia")) {
        return Ok(StackGuard {
            address_space: Some(FS),
            offset: 0x10,
            ..StackGuard::default()
        });
    }
    let environment = components.get(3..).unwrap_or_default();
    if triple.is_empty()
        || (components[1..].iter().any(|c| c.starts_with(b"linux"))
            && !environment.iter().any(|c| c.starts_with(b"musl")))
    {
        // glibc, and Android, whose environment component is `android`.
        return Ok(StackGuard {
            address_space: Some(FS),
            offset: 0x28,
            ..StackGuard::default()
        });
    }
    Ok(StackGuard::default())
}

/// Insert the stack protector into `function` where its attributes ask for one.
pub fn x86_protect_stack(module: &mut Module, function: FunctionId) -> Result<bool, String> {
    let guard = x86_stack_guard(module)?;
    protect_stack(module, function, &guard)
}
