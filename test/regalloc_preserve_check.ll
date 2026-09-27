; Runs the functions of regalloc_preserve.ll for 199 inputs each, against
; results computed here: a failed check prints its name and input, and the
; exit status counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@ok = private constant [27 x i8] c"register preservation: OK\0A\00"
@failed = private constant [19 x i8] c"%s failed for %ld\0A\00"
@rcx = private constant [13 x i8] c"preserve_rcx\00"
@rdx = private constant [13 x i8] c"preserve_rdx\00"
@perm = private constant [8 x i8] c"permute\00"
@perm_fp = private constant [11 x i8] c"permute_fp\00"
@spill = private constant [20 x i8] c"preserve_then_spill\00"

declare i32 @printf(ptr, ...)
declare i64 @preserve_rcx(i64, i64, i64, i64)
declare i64 @preserve_rdx(i64, i64, i64)
declare i64 @permute(i64, i64)
declare double @permute_fp(double, double)
declare i64 @preserve_then_spill(i64, i64, i64, i64)

define i64 @mix(i64 %a, i64 %b, i64 %c) {
  %a3 = mul i64 %a, 3
  %b5 = mul i64 %b, 5
  %c7 = mul i64 %c, 7
  %ab = add i64 %a3, %b5
  %abc = add i64 %ab, %c7
  ret i64 %abc
}

define double @mix_fp(double %a, double %b, double %c) {
  %a3 = fmul double %a, 3.0
  %b5 = fmul double %b, 5.0
  %c7 = fmul double %c, 7.0
  %ab = fadd double %a3, %b5
  %abc = fadd double %ab, %c7
  ret double %abc
}

; `failures`, or one more after printing `name` and `i` where not `ok`.
define i32 @check(ptr %name, i64 %i, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %p = call i32 (ptr, ...) @printf(ptr @failed, ptr %name, i64 %i)
  %f = add i32 %failures, 1
  ret i32 %f
pass:
  ret i32 %failures
}

define i32 @main() {
entry:
  br label %loop

loop:
  %i = phi i64 [ 1, %entry ], [ %next, %loop ]
  %failures = phi i32 [ 0, %entry ], [ %f5, %loop ]
  %x = mul i64 %i, 81985529216486895
  %amount = urem i64 %i, 32
  %keep = xor i64 %x, -1
  %shifted = shl i64 %x, %amount

  %r1 = call i64 @preserve_rcx(i64 %x, i64 %amount, i64 0, i64 %keep)
  %e1 = add i64 %shifted, %keep
  %c1 = icmp eq i64 %r1, %e1
  %f1 = call i32 @check(ptr @rcx, i64 %i, i1 %c1, i32 %failures)

  %r2 = call i64 @preserve_rdx(i64 %x, i64 %i, i64 %keep)
  %q = udiv i64 %x, %i
  %e2 = add i64 %q, %keep
  %c2 = icmp eq i64 %r2, %e2
  %f2 = call i32 @check(ptr @rdx, i64 %i, i1 %c2, i32 %f1)

  %r3 = call i64 @permute(i64 %x, i64 %keep)
  %e3 = call i64 @mix(i64 %keep, i64 %x, i64 %x)
  %c3 = icmp eq i64 %r3, %e3
  %f3 = call i32 @check(ptr @perm, i64 %i, i1 %c3, i32 %f2)

  %d = uitofp i64 %i to double
  %r4 = call double @permute_fp(double %d, double 0.5)
  %e4 = call double @mix_fp(double 0.5, double %d, double %d)
  %c4 = fcmp oeq double %r4, %e4
  %f4 = call i32 @check(ptr @perm_fp, i64 %i, i1 %c4, i32 %f3)

  %r5 = call i64 @preserve_then_spill(i64 %x, i64 %amount, i64 0, i64 %keep)
  %m5 = call i64 @mix(i64 %shifted, i64 2, i64 3)
  %e5 = add i64 %m5, %keep
  %c5 = icmp eq i64 %r5, %e5
  %f5 = call i32 @check(ptr @spill, i64 %i, i1 %c5, i32 %f4)

  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 200
  br i1 %done, label %exit, label %loop

exit:
  %clean = icmp eq i32 %f5, 0
  br i1 %clean, label %report, label %out
report:
  %p = call i32 (ptr, ...) @printf(ptr @ok)
  br label %out
out:
  ret i32 %f5
}
