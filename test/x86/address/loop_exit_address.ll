target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"

define ptr @probe_slot(ptr %base, i64 %mask, i64 %seed, ptr %needle) {
entry:
  br label %loop
loop:
  %position = phi i64 [%seed, %entry], [%next, %again]
  %index = and i64 %position, %mask
  %slot = getelementptr [16 x i8], ptr %base, i64 %index
  %key = load ptr, ptr %slot, align 8
  %empty = icmp eq ptr %key, null
  br i1 %empty, label %exit, label %check
check:
  %found = icmp eq ptr %key, %needle
  br i1 %found, label %exit, label %again
again:
  %next = add i64 %position, 1
  br label %loop
exit:
  %result = phi ptr [%slot, %loop], [%slot, %check]
  ret ptr %result
}

define ptr @keep_carried_pointer(ptr %base, ptr %needle) {
entry:
  br label %loop
loop:
  %p = phi ptr [%base, %entry], [%next, %loop]
  %next = getelementptr i8, ptr %p, i64 16
  %key = load ptr, ptr %next, align 8
  %found = icmp eq ptr %key, %needle
  br i1 %found, label %exit, label %loop
exit:
  ret ptr %next
}

define i64 @keep_local_materialization(ptr %base, i64 %mask, i64 %seed, ptr %needle, ptr %out) {
entry:
  br label %loop
loop:
  %position = phi i64 [%seed, %entry], [%next, %loop]
  %index = and i64 %position, %mask
  %slot = getelementptr [16 x i8], ptr %base, i64 %index
  %bits = ptrtoint ptr %slot to i64
  store volatile i64 %bits, ptr %out, align 8
  %key = load ptr, ptr %slot, align 8
  %found = icmp eq ptr %key, %needle
  %next = add i64 %position, 1
  br i1 %found, label %exit, label %loop
exit:
  ret i64 %bits
}

define ptr @keep_invariant_sum(ptr %base, i64 %index, ptr %needle) {
entry:
  br label %loop
loop:
  %slot = getelementptr [16 x i8], ptr %base, i64 %index
  %key = load volatile ptr, ptr %slot, align 8
  %found = icmp eq ptr %key, %needle
  br i1 %found, label %exit, label %loop
exit:
  ret ptr %slot
}

define ptr @probe_with_perturb(ptr %base, i64 %mask, i64 %seed, ptr %needle) {
entry:
  br label %loop
loop:
  %position = phi i64 [%seed, %entry], [%next_position, %again]
  %perturb = phi i64 [%seed, %entry], [%next_perturb, %again]
  %index = and i64 %position, %mask
  %slot = getelementptr [16 x i8], ptr %base, i64 %index
  %key = load ptr, ptr %slot, align 8
  %empty = icmp eq ptr %key, null
  br i1 %empty, label %exit, label %check, !prof !0
check:
  %found = icmp eq ptr %key, %needle
  br i1 %found, label %exit, label %again, !prof !0
again:
  %scaled = mul i64 %position, 5
  %plus_one = add i64 %scaled, 1
  %next_position = add i64 %plus_one, %perturb
  %next_perturb = lshr i64 %perturb, 5
  br label %loop
exit:
  %result = phi ptr [%slot, %loop], [%slot, %check]
  ret ptr %result
}
!0 = !{!"branch_weights", i32 1, i32 63}
