define i32 @atomic(ptr %p, i32 %x) {
entry:
  %a = load atomic volatile i32, ptr %p syncscope("singlethread") acquire, align 4
  store atomic i32 %x, ptr %p release, align 4
  fence syncscope("singlethread") acq_rel
  %pair = cmpxchg weak volatile ptr %p, i32 %a, i32 %x syncscope("singlethread") acquire monotonic, align 4
  %old = atomicrmw volatile nand ptr %p, i32 %x syncscope("singlethread") acq_rel, align 8
  ret i32 %old
}
define <2 x float> @elementwise(ptr %p, <2 x float> %v) {
entry:
  %loaded = load atomic elementwise <2 x float>, ptr %p monotonic, align 4
  %old = atomicrmw elementwise fadd ptr %p, <2 x float> %v seq_cst, align 8
  ret <2 x float> %old
}
