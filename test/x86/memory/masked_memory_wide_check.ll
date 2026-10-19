; Runs masked_memory_wide.ll (cg.masked_memory_wide.t) on six doubles that
; end at an inaccessible page: the mask turns off the two lanes beyond it,
; which must not be touched, and two more inside, which must keep their
; values. A failed check prints its number; the exit status counts the
; failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@format = private constant [11 x i8] c"failed %d\0A\00"
@b = global [8 x double] [double 1.0, double -1.0, double 2.0, double 0.0, double 3.0, double -2.0, double -5.0, double -6.0], align 8
@initial = global [6 x double] [double 10.0, double 20.0, double 30.0, double 40.0, double 50.0, double 60.0], align 8
@expected = global [6 x double] [double 11.0, double 20.0, double 32.0, double 40.0, double 53.0, double 60.0], align 8

declare i32 @printf(ptr, ...)
declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare void @add_where_positive_v8f64(ptr, ptr)

define i32 @main() {
entry:
  %pages = call ptr @mmap(ptr null, i64 8192, i32 3, i32 34, i32 -1, i64 0)
  %guard = getelementptr inbounds i8, ptr %pages, i64 4096
  %protected = call i32 @mprotect(ptr %guard, i64 4096, i32 0)
  %a = getelementptr inbounds i8, ptr %pages, i64 4048
  call void @llvm.memcpy.p0.p0.i64(ptr %a, ptr @initial, i64 48, i1 false)
  call void @add_where_positive_v8f64(ptr %a, ptr @b)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %done ]
  %failures = phi i32 [ 0, %entry ], [ %counted, %done ]
  %pa = getelementptr inbounds double, ptr %a, i64 %i
  %pe = getelementptr inbounds double, ptr @expected, i64 %i
  %va = load double, ptr %pa
  %ve = load double, ptr %pe
  %ok = fcmp oeq double %va, %ve
  br i1 %ok, label %done, label %fail
fail:
  %number = trunc i64 %i to i32
  %printed = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  br label %done
done:
  %bad = phi i32 [ 0, %loop ], [ 1, %fail ]
  %counted = add i32 %failures, %bad
  %next = add i64 %i, 1
  %end = icmp eq i64 %next, 6
  br i1 %end, label %exit, label %loop
exit:
  ret i32 %counted
}
