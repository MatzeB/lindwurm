target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@a = private constant x86_fp80 0xK40028000000000000000, align 16 ; 8
@b = private constant x86_fp80 0xK4000C000000000000000, align 16 ; 3
@c = private constant x86_fp80 0xK40038000000000000000, align 16 ; 16
@failures = internal global i32 0
@spill_label = private constant [16 x i8] c"fp80 spill slot\00"
@scale_label = private constant [16 x i8] c"fp80 conversion\00"

declare i32 @puts(ptr)
declare double @spill(ptr, ptr)
declare i64 @canonical(i64, double)
declare i64 @canonical_sse3(i64, double)

define internal void @check(i1 %ok, ptr %label) {
  br i1 %ok, label %done, label %bad
bad:
  %unused = call i32 @puts(ptr %label)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %r1 = call double @spill(ptr @c, ptr @b)
  %ok1 = fcmp oeq double %r1, 7.0
  call void @check(i1 %ok1, ptr @spill_label)
  %r2 = call double @spill(ptr @c, ptr @a)
  %ok2 = fcmp oeq double %r2, 12.0
  call void @check(i1 %ok2, ptr @spill_label)
  %r3 = call i64 @canonical(i64 -1, double 1.0)
  %ok3 = icmp eq i64 %r3, -1
  call void @check(i1 %ok3, ptr @scale_label)
  %r4 = call i64 @canonical(i64 -1, double 2.0)
  %ok4 = icmp eq i64 %r4, 9223372036854775807
  call void @check(i1 %ok4, ptr @scale_label)
  %r5 = call i64 @canonical(i64 999, double 4.0)
  %ok5 = icmp eq i64 %r5, 249
  call void @check(i1 %ok5, ptr @scale_label)
  %r6 = call i64 @canonical_sse3(i64 -1, double 1.0)
  %ok6 = icmp eq i64 %r6, -1
  call void @check(i1 %ok6, ptr @scale_label)
  %r7 = call i64 @canonical_sse3(i64 999, double 4.0)
  %ok7 = icmp eq i64 %r7, 249
  call void @check(i1 %ok7, ptr @scale_label)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
