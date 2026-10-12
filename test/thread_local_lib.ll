; The shared library half of run.thread_local.t: a "PIC Level" and no "PIE
; Level" make it code for a shared library, so its own variables are reached
; with local dynamic (one __tls_get_addr for the module's block) and the
; exported, preemptable @lib_gd with general dynamic; @lib_ie asks for
; initial exec.

target triple = "x86_64-unknown-linux-gnu"

@lib_gd = thread_local global i32 5, align 4
@lib_ld = internal thread_local global i64 100, align 8
@lib_ld_zero = internal thread_local global [4 x i32] zeroinitializer, align 16
@lib_ie = thread_local(initialexec) global i32 7, align 4

declare ptr @llvm.threadlocal.address.p0(ptr)

; Adds %d to each variable, to element %d & 3 of @lib_ld_zero, and returns
; the sum of the new values.
define i64 @lib_bump(i32 %d) {
entry:
  %d64 = sext i32 %d to i64
  %gd = load i32, ptr @lib_gd
  %gd.1 = add i32 %gd, %d
  store i32 %gd.1, ptr @lib_gd
  %ld = load i64, ptr @lib_ld
  %ld.1 = add i64 %ld, %d64
  store i64 %ld.1, ptr @lib_ld
  %i = and i64 %d64, 3
  %slot = getelementptr [4 x i32], ptr @lib_ld_zero, i64 0, i64 %i
  %z = load i32, ptr %slot
  %z.1 = add i32 %z, %d
  store i32 %z.1, ptr %slot
  %ie = load i32, ptr @lib_ie
  %ie.1 = add i32 %ie, %d
  store i32 %ie.1, ptr @lib_ie
  %gd.64 = sext i32 %gd.1 to i64
  %z.64 = sext i32 %z.1 to i64
  %ie.64 = sext i32 %ie.1 to i64
  %s.1 = add i64 %gd.64, %ld.1
  %s.2 = add i64 %s.1, %z.64
  %s.3 = add i64 %s.2, %ie.64
  ret i64 %s.3
}

; The elements of @lib_ld_zero, summed in a loop that every iteration
; addresses through the module's block.
define i32 @lib_ld_zero_sum() {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.1, %loop ]
  %sum = phi i32 [ 0, %entry ], [ %sum.1, %loop ]
  %slot = getelementptr [4 x i32], ptr @lib_ld_zero, i64 0, i64 %i
  %v = load i32, ptr %slot
  %sum.1 = add i32 %sum, %v
  %i.1 = add i64 %i, 1
  %done = icmp eq i64 %i.1, 4
  br i1 %done, label %exit, label %loop

exit:
  ret i32 %sum.1
}

define ptr @lib_gd_address() {
  ret ptr @lib_gd
}

define ptr @lib_ie_address() {
  %p = call ptr @llvm.threadlocal.address.p0(ptr @lib_ie)
  ret ptr %p
}

define i64 @lib_ld_value() {
  %v = load i64, ptr @lib_ld
  ret i64 %v
}

!llvm.module.flags = !{!0}
!0 = !{i32 8, !"PIC Level", i32 2}

; Shrink wrapping: only the rare path calls __tls_get_addr, and it is the
; only path with a frame.
define i32 @lib_cold(i1 %c) {
entry:
  br i1 %c, label %rare, label %done, !prof !1

rare:
  %v = load i32, ptr @lib_ie
  %w = load i64, ptr @lib_ld
  %w.32 = trunc i64 %w to i32
  %s = add i32 %v, %w.32
  br label %done

done:
  %r = phi i32 [ %s, %rare ], [ 0, %entry ]
  ret i32 %r
}

define ptr @lib_identity(ptr %p) {
  ret ptr %p
}

; The general dynamic call comes before the tail call.
define ptr @lib_tail() {
  %p = tail call ptr @lib_identity(ptr @lib_gd)
  ret ptr %p
}

!1 = !{!"branch_weights", i32 1, i32 1000}
