; Syntax of LLVM's main branch, newer than the pinned 23.1, which the parser
; reads already: combinespec's examples use it. This is the one input that
; llvm-as 23 rejects.

define ptr addrspace(1) @nonnull(ptr %p) {
  %cast = addrspacecast nonnull ptr %p to ptr addrspace(1)
  ret ptr addrspace(1) %cast
}

define <2 x float> @elementwise(ptr %p, <2 x float> %v) {
  %loaded = load atomic elementwise <2 x float>, ptr %p monotonic, align 4
  %old = atomicrmw elementwise fadd ptr %p, <2 x float> %v seq_cst
  ret <2 x float> %old
}
