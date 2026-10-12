; alloca, load and store with everything they take, and the atomic instructions.
define void @allocas(i32 %n, i64 %m) {
  %plain = alloca i32
  %array = alloca i32, i32 4
  %one_as_i64 = alloca i1, i64 1
  %one_as_i32 = alloca i1, i32 1
  %variable = alloca i8, i64 %m, align 16
  %aligned = alloca { i32, ptr }, align 8
  %argument_memory = alloca inalloca <{ i32, i32 }>
  %error = alloca swifterror ptr
  %elsewhere = alloca i32, addrspace(5)
  %all = alloca inalloca i16, i32 %n, align 2, addrspace(5), !note !0
  ret void
}

define i32 @volatile(ptr %p, i32 %x) {
  %v = load volatile i32, ptr %p, align 4
  store volatile i32 %x, ptr %p, align 4
  %w = load volatile i32, ptr %p, !note !0
  ret i32 %v
}

define i32 @atomic(ptr %p, i32 %x) {
  %a = load atomic i32, ptr %p seq_cst, align 4
  %b = load atomic volatile i32, ptr %p syncscope("singlethread") acquire, align 4
  store atomic i32 %x, ptr %p release, align 4
  store atomic volatile i32 %x, ptr %p syncscope("custom") unordered, align 8, !note !0
  fence seq_cst
  fence syncscope("singlethread") acq_rel
  ret i32 %a
}

define i1 @compare_exchange(ptr %p, i32 %old, i32 %new, ptr %q) {
  %strong = cmpxchg ptr %p, i32 %old, i32 %new seq_cst seq_cst
  %weak = cmpxchg weak volatile ptr %p, i32 %old, i32 %new syncscope("singlethread") acquire monotonic, align 4
  %pointers = cmpxchg ptr %p, ptr %q, ptr null seq_cst monotonic, !note !0
  %loaded = extractvalue { i32, i1 } %strong, 0
  %done = extractvalue { i32, i1 } %weak, 1
  ret i1 %done
}

define i32 @read_modify_write(ptr %p, i32 %x, float %f) {
  %a = atomicrmw xchg ptr %p, i32 %x seq_cst
  %b = atomicrmw add ptr %p, i32 %a monotonic
  %c = atomicrmw volatile nand ptr %p, i32 %b syncscope("singlethread") acq_rel, align 8
  %d = atomicrmw umax ptr %p, i32 %c seq_cst, !note !0
  %e = atomicrmw fadd ptr %p, float %f seq_cst
  %g = atomicrmw usub_sat ptr %p, i32 %d seq_cst
  ret i32 %g
}

define <2 x float> @elementwise(ptr %p, <2 x float> %v) {
  %loaded = load atomic elementwise <2 x float>, ptr %p monotonic, align 4
  %old = atomicrmw elementwise fadd ptr %p, <2 x float> %v seq_cst
  ret <2 x float> %old
}

!0 = !{}
