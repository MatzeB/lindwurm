; Atomic accesses of i128: cmpxchg16b (x86/isel/atomic_pairs.py), and
; aligned vector loads and stores with AVX.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; An atomic unordered load: a compare-exchange of zero with zero.
define i128 @load_unordered(ptr %p) #0 {
  %r = load atomic i128, ptr %p unordered, align 16
  ret i128 %r
}

; An atomic monotonic load: a compare-exchange of zero with zero.
define i128 @load_monotonic(ptr %p) #0 {
  %r = load atomic i128, ptr %p monotonic, align 16
  ret i128 %r
}

; An atomic acquire load: a compare-exchange of zero with zero.
define i128 @load_acquire(ptr %p) #0 {
  %r = load atomic i128, ptr %p acquire, align 16
  ret i128 %r
}

; An atomic seq_cst load: a compare-exchange of zero with zero.
define i128 @load_seq_cst(ptr %p) #0 {
  %r = load atomic i128, ptr %p seq_cst, align 16
  ret i128 %r
}

; An atomic unordered store: an exchange loop.
define void @store_unordered(ptr %p, i128 %v) #0 {
  store atomic i128 %v, ptr %p unordered, align 16
  ret void
}

; An atomic monotonic store: an exchange loop.
define void @store_monotonic(ptr %p, i128 %v) #0 {
  store atomic i128 %v, ptr %p monotonic, align 16
  ret void
}

; An atomic release store: an exchange loop.
define void @store_release(ptr %p, i128 %v) #0 {
  store atomic i128 %v, ptr %p release, align 16
  ret void
}

; An atomic seq_cst store: an exchange loop.
define void @store_seq_cst(ptr %p, i128 %v) #0 {
  store atomic i128 %v, ptr %p seq_cst, align 16
  ret void
}

; An atomic unordered load: an aligned vector load with AVX.
define i128 @avx_load_unordered(ptr %p) #1 {
  %r = load atomic i128, ptr %p unordered, align 16
  ret i128 %r
}

; An atomic monotonic load: an aligned vector load with AVX.
define i128 @avx_load_monotonic(ptr %p) #1 {
  %r = load atomic i128, ptr %p monotonic, align 16
  ret i128 %r
}

; An atomic acquire load: an aligned vector load with AVX.
define i128 @avx_load_acquire(ptr %p) #1 {
  %r = load atomic i128, ptr %p acquire, align 16
  ret i128 %r
}

; An atomic seq_cst load: an aligned vector load with AVX.
define i128 @avx_load_seq_cst(ptr %p) #1 {
  %r = load atomic i128, ptr %p seq_cst, align 16
  ret i128 %r
}

; An atomic unordered store: an aligned vector store with AVX.
define void @avx_store_unordered(ptr %p, i128 %v) #1 {
  store atomic i128 %v, ptr %p unordered, align 16
  ret void
}

; An atomic monotonic store: an aligned vector store with AVX.
define void @avx_store_monotonic(ptr %p, i128 %v) #1 {
  store atomic i128 %v, ptr %p monotonic, align 16
  ret void
}

; An atomic release store: an aligned vector store with AVX.
define void @avx_store_release(ptr %p, i128 %v) #1 {
  store atomic i128 %v, ptr %p release, align 16
  ret void
}

; An atomic seq_cst store: an aligned vector store with AVX, and a fence.
define void @avx_store_seq_cst(ptr %p, i128 %v) #1 {
  store atomic i128 %v, ptr %p seq_cst, align 16
  ret void
}

; The old value of a cmpxchg.
define i128 @cas_old(ptr %p, i128 %e, i128 %n) #0 {
  %pair = cmpxchg ptr %p, i128 %e, i128 %n seq_cst monotonic
  %old = extractvalue { i128, i1 } %pair, 0
  ret i128 %old
}

; The success of a cmpxchg.
define i1 @cas_ok(ptr %p, i128 %e, i128 %n) #0 {
  %pair = cmpxchg ptr %p, i128 %e, i128 %n acq_rel acquire
  %ok = extractvalue { i128, i1 } %pair, 1
  ret i1 %ok
}

; A branch on a weak cmpxchg's success.
define i32 @cas_weak_branch(ptr %p, i128 %e, i128 %n) #0 {
  %pair = cmpxchg weak ptr %p, i128 %e, i128 %n acquire acquire
  %ok = extractvalue { i128, i1 } %pair, 1
  br i1 %ok, label %done, label %failed
done:
  ret i32 1
failed:
  ret i32 2
}

; atomicrmw xchg: a compare-exchange loop.
define i128 @rmw_xchg(ptr %p, i128 %v) #0 {
  %old = atomicrmw xchg ptr %p, i128 %v seq_cst
  ret i128 %old
}

; atomicrmw add: a compare-exchange loop.
define i128 @rmw_add(ptr %p, i128 %v) #0 {
  %old = atomicrmw add ptr %p, i128 %v seq_cst
  ret i128 %old
}

; atomicrmw sub: a compare-exchange loop.
define i128 @rmw_sub(ptr %p, i128 %v) #0 {
  %old = atomicrmw sub ptr %p, i128 %v acquire
  ret i128 %old
}

; atomicrmw and: a compare-exchange loop.
define i128 @rmw_and(ptr %p, i128 %v) #0 {
  %old = atomicrmw and ptr %p, i128 %v release
  ret i128 %old
}

; atomicrmw or: a compare-exchange loop.
define i128 @rmw_or(ptr %p, i128 %v) #0 {
  %old = atomicrmw or ptr %p, i128 %v acq_rel
  ret i128 %old
}

; atomicrmw xor: a compare-exchange loop.
define i128 @rmw_xor(ptr %p, i128 %v) #0 {
  %old = atomicrmw xor ptr %p, i128 %v monotonic
  ret i128 %old
}

; atomicrmw nand: a compare-exchange loop.
define i128 @rmw_nand(ptr %p, i128 %v) #0 {
  %old = atomicrmw nand ptr %p, i128 %v seq_cst
  ret i128 %old
}

; atomicrmw max: a compare-exchange loop.
define i128 @rmw_max(ptr %p, i128 %v) #0 {
  %old = atomicrmw max ptr %p, i128 %v seq_cst
  ret i128 %old
}

; atomicrmw min: a compare-exchange loop.
define i128 @rmw_min(ptr %p, i128 %v) #0 {
  %old = atomicrmw min ptr %p, i128 %v acquire
  ret i128 %old
}

; atomicrmw umax: a compare-exchange loop.
define i128 @rmw_umax(ptr %p, i128 %v) #0 {
  %old = atomicrmw umax ptr %p, i128 %v release
  ret i128 %old
}

; atomicrmw umin: a compare-exchange loop.
define i128 @rmw_umin(ptr %p, i128 %v) #0 {
  %old = atomicrmw umin ptr %p, i128 %v monotonic
  ret i128 %old
}

; atomicrmw uinc_wrap: a compare-exchange loop.
define i128 @rmw_uinc_wrap(ptr %p, i128 %v) #0 {
  %old = atomicrmw uinc_wrap ptr %p, i128 %v seq_cst
  ret i128 %old
}

; atomicrmw udec_wrap: a compare-exchange loop.
define i128 @rmw_udec_wrap(ptr %p, i128 %v) #0 {
  %old = atomicrmw udec_wrap ptr %p, i128 %v acq_rel
  ret i128 %old
}

; atomicrmw usub_cond: a compare-exchange loop.
define i128 @rmw_usub_cond(ptr %p, i128 %v) #0 {
  %old = atomicrmw usub_cond ptr %p, i128 %v seq_cst
  ret i128 %old
}

; atomicrmw usub_sat: a compare-exchange loop.
define i128 @rmw_usub_sat(ptr %p, i128 %v) #0 {
  %old = atomicrmw usub_sat ptr %p, i128 %v monotonic
  ret i128 %old
}

attributes #0 = { "target-features"="+cx16" }
attributes #1 = { "target-features"="+cx16,+avx" }
