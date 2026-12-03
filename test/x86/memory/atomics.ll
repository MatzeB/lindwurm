; Atomic memory operations: compare-exchange, exchange, fetch-add/sub, the
; locked forms whose old value is unread, fences and seq_cst stores.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; The old value, or -1 where the exchange failed.
define i32 @cas32(ptr %p, i32 %expected, i32 %new) {
  %pair = cmpxchg ptr %p, i32 %expected, i32 %new seq_cst seq_cst
  %old = extractvalue { i32, i1 } %pair, 0
  %ok = extractvalue { i32, i1 } %pair, 1
  %result = select i1 %ok, i32 %old, i32 -1
  ret i32 %result
}

define i1 @cas8(ptr %p, i8 %expected, i8 %new) {
  %pair = cmpxchg ptr %p, i8 %expected, i8 %new acq_rel monotonic
  %ok = extractvalue { i8, i1 } %pair, 1
  ret i1 %ok
}

define i16 @cas16(ptr %p, i16 %expected, i16 %new) {
  %pair = cmpxchg weak ptr %p, i16 %expected, i16 %new seq_cst seq_cst
  %old = extractvalue { i16, i1 } %pair, 0
  ret i16 %old
}

define ptr @cas_ptr(ptr %p, ptr %expected, ptr %new) {
  %pair = cmpxchg ptr %p, ptr %expected, ptr %new seq_cst seq_cst
  %old = extractvalue { ptr, i1 } %pair, 0
  ret ptr %old
}

define i64 @exchange(ptr %p, i64 %v) {
  %old = atomicrmw xchg ptr %p, i64 %v seq_cst
  ret i64 %old
}

define i32 @fetch_add(ptr %p, i32 %v) {
  %old = atomicrmw add ptr %p, i32 %v seq_cst
  ret i32 %old
}

define i16 @fetch_sub(ptr %p, i16 %v) {
  %old = atomicrmw sub ptr %p, i16 %v seq_cst
  ret i16 %old
}

; Unread old values: `lock` arithmetic on memory, immediate or register.
define void @locked(ptr %p, i64 %v) {
  %1 = atomicrmw add ptr %p, i64 5 monotonic
  %2 = atomicrmw sub ptr %p, i64 %v monotonic
  %3 = atomicrmw or ptr %p, i64 256 release
  %4 = atomicrmw and ptr %p, i64 -2 acquire
  %5 = atomicrmw xor ptr %p, i64 %v seq_cst
  ret void
}

define void @locked_byte(ptr %p) {
  %1 = atomicrmw or ptr %p, i8 16 seq_cst
  ret void
}

; Only seq_cst between threads emits mfence; the others order the
; compiler alone.
define void @fences() {
  fence acquire
  fence release
  fence acq_rel
  fence syncscope("singlethread") seq_cst
  fence seq_cst
  ret void
}

; A seq_cst store is xchg; a release store a plain move.
define void @stores(ptr %p, ptr %q, i32 %v) {
  store atomic i32 %v, ptr %p seq_cst, align 4
  store atomic i32 %v, ptr %q release, align 4
  ret void
}

; A counter in a local slot, addressed from the stack pointer.
define i32 @local_counter(i32 %n) {
  %slot = alloca i32, align 4
  store i32 %n, ptr %slot
  %old = atomicrmw add ptr %slot, i32 10 seq_cst
  %pair = cmpxchg ptr %slot, i32 0, i32 1 seq_cst seq_cst
  %now = load atomic i32, ptr %slot seq_cst, align 4
  %sum = add i32 %old, %now
  ret i32 %sum
}

; The success of a compare-exchange read by branches after a comparison,
; in both successors: the scheduler restores the flags there as `cmp` of
; the expected value with the old one, as it cannot repeat the exchange.
define i64 @cas_branch_later(ptr %p, i64 %e, i64 %n, i64 %a, i64 %b) {
  %pair = cmpxchg ptr %p, i64 %e, i64 %n seq_cst seq_cst
  %ok = extractvalue { i64, i1 } %pair, 1
  %less = icmp slt i64 %a, %b
  br i1 %less, label %left, label %right
left:
  br i1 %ok, label %yes, label %no
right:
  br i1 %ok, label %yes, label %no
yes:
  %which = select i1 %less, i64 1, i64 2
  ret i64 %which
no:
  ret i64 0
}

; ... read after a call, which clobbers the flags.
declare void @clobber_flags()

define i32 @cas_branch_after_call(ptr %p, i16 %e, i16 %n) {
  %pair = cmpxchg ptr %p, i16 %e, i16 %n acq_rel monotonic
  %ok = extractvalue { i16, i1 } %pair, 1
  call void @clobber_flags()
  br i1 %ok, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 0
}

; ... and read by the loop's exit after a comparison of the old value.
define i32 @cas_retry_compare(ptr %p, ptr %q) {
entry:
  %init = load atomic i32, ptr %p monotonic, align 4
  br label %loop
loop:
  %current = phi i32 [ %init, %entry ], [ %old, %loop ]
  %new = add i32 %current, 1
  %pair = cmpxchg ptr %p, i32 %current, i32 %new seq_cst seq_cst
  %old = extractvalue { i32, i1 } %pair, 0
  %ok = extractvalue { i32, i1 } %pair, 1
  %seven = icmp eq i32 %old, 7
  %flag = zext i1 %seven to i32
  store i32 %flag, ptr %q
  br i1 %ok, label %done, label %loop
done:
  ret i32 %old
}
