; Selects with an arm that is a load only the select reads. As LLVM's
; X86CmovConverter does with a CMOV that folded a load, they become branches
; with the load in its arm, so the other path skips it.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @grow(ptr, i64)

; libstdc++'s push_back after SimplifyCFG made capacity() a select: the heap
; capacity shares its word with the local buffer the last call stored bytes
; into, so reading it on the local path waits for those stores.
define void @push_back(ptr %s, i8 %c) {
entry:
  %data = load ptr, ptr %s, align 8
  %len.addr = getelementptr inbounds i8, ptr %s, i64 8
  %len = load i64, ptr %len.addr, align 8
  %local = getelementptr inbounds i8, ptr %s, i64 16
  %is.local = icmp eq ptr %data, %local
  %heap.cap = load i64, ptr %local, align 8
  %cap = select i1 %is.local, i64 15, i64 %heap.cap
  %new.len = add i64 %len, 1
  %full = icmp ugt i64 %new.len, %cap
  br i1 %full, label %grow, label %store

grow:
  call void @grow(ptr %s, i64 %new.len)
  %data2 = load ptr, ptr %s, align 8
  br label %store

store:
  %d = phi ptr [ %data, %entry ], [ %data2, %grow ]
  %slot = getelementptr inbounds i8, ptr %d, i64 %len
  store i8 %c, ptr %slot, align 1
  store i64 %new.len, ptr %len.addr, align 8
  %end = getelementptr inbounds i8, ptr %d, i64 %new.len
  store i8 0, ptr %end, align 1
  ret void
}

; Both arms are loads; each goes into its own arm.
define i64 @either(i1 %c, ptr %p, ptr %q) {
  %a = load i64, ptr %p, align 8
  %b = load i64, ptr %q, align 8
  %r = select i1 %c, i64 %a, i64 %b
  ret i64 %r
}

; The store of the result is ordered after the load it overwrites: it
; follows the merge, behind the arm's load.
define i64 @bump(i1 %c, ptr %p, i64 %k) {
  %old = load i64, ptr %p, align 8
  %v = select i1 %c, i64 %k, i64 %old
  %v1 = add i64 %v, 1
  store i64 %v1, ptr %p, align 8
  ret i64 %v
}

; A store ordered after the load goes behind the merge with the select's
; readers, behind the arm's load.
define i64 @clear_after(i1 %c, ptr %p, i64 %k) {
  %old = load i64, ptr %p, align 8
  store i64 0, ptr %p, align 8
  %v = select i1 %c, i64 %k, i64 %old
  ret i64 %v
}

; The condition reads memory after a store that is ordered after the load:
; the store stays in front of the branch, so the load stays too, and the
; select a conditional move.
define i64 @clear_first(ptr %p, ptr %q, i64 %k) {
  %old = load i64, ptr %p, align 8
  store i64 0, ptr %p, align 8
  %flag = load i64, ptr %q, align 8
  %c = icmp ne i64 %flag, 0
  %v = select i1 %c, i64 %k, i64 %old
  ret i64 %v
}

; A volatile load runs on both paths.
define i64 @volatile_arm(i1 %c, ptr %p, i64 %k) {
  %old = load volatile i64, ptr %p, align 8
  %v = select i1 %c, i64 %k, i64 %old
  ret i64 %v
}
