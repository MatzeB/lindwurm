/// Intrinsics LLVM's SelectionDAGBuilder discards: optimizer facts and markers without code.
pub(crate) fn is_discarded_intrinsic(name: &str) -> bool {
    matches!(
        name,
        "llvm.assume"
            | "llvm.experimental.noalias.scope.decl"
            | "llvm.sideeffect"
            | "llvm.var.annotation"
    ) || name.starts_with("llvm.var.annotation.")
        || name.starts_with("llvm.invariant.end.")
}
