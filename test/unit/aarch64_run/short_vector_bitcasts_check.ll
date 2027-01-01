target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of short_vector_bitcasts.ll and its llc copy (`ref_`)
; on edge values and reports each function whose results differ.

declare i32 @puts(ptr)
declare float @from_v2i16(i32, i32)
declare float @ref_from_v2i16(i32, i32)
declare float @from_v4i8(i32, i32)
declare float @ref_from_v4i8(i32, i32)
declare i32 @to_v2i16(float)
declare i32 @ref_to_v2i16(float)
declare float @loaded_v2i16(ptr)
declare float @ref_loaded_v2i16(ptr)

@values = private constant [6 x i32] [i32 0, i32 1, i32 -1, i32 32769, i32 2143363909, i32 -8388608]
@n_from_v2i16 = private constant [11 x i8] c"from_v2i16\00"
@n_from_v4i8 = private constant [10 x i8] c"from_v4i8\00"
@n_to_v2i16 = private constant [9 x i8] c"to_v2i16\00"
@n_loaded = private constant [13 x i8] c"loaded_v2i16\00"

define internal i32 @check(i1 %same, ptr %name) {
  br i1 %same, label %ok, label %bad
ok:
  ret i32 0
bad:
  %p = call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
entry:
  %slot = alloca i32, align 4
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.next ]
  %fails = phi i32 [ 0, %entry ], [ %fails.outer, %outer.next ]
  %pa = getelementptr [6 x i32], ptr @values, i64 0, i64 %i
  %a = load i32, ptr %pa
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %inner ]
  %f0 = phi i32 [ %fails, %outer ], [ %f4, %inner ]
  %pb = getelementptr [6 x i32], ptr @values, i64 0, i64 %j
  %b = load i32, ptr %pb
  %r1 = call float @from_v2i16(i32 %a, i32 %b)
  %e1 = call float @ref_from_v2i16(i32 %a, i32 %b)
  %r1i = bitcast float %r1 to i32
  %e1i = bitcast float %e1 to i32
  %s1 = icmp eq i32 %r1i, %e1i
  %c1 = call i32 @check(i1 %s1, ptr @n_from_v2i16)
  %r2 = call float @from_v4i8(i32 %a, i32 %b)
  %e2 = call float @ref_from_v4i8(i32 %a, i32 %b)
  %r2i = bitcast float %r2 to i32
  %e2i = bitcast float %e2 to i32
  %s2 = icmp eq i32 %r2i, %e2i
  %c2 = call i32 @check(i1 %s2, ptr @n_from_v4i8)
  %fa = bitcast i32 %a to float
  %r3 = call i32 @to_v2i16(float %fa)
  %e3 = call i32 @ref_to_v2i16(float %fa)
  %s3 = icmp eq i32 %r3, %e3
  %c3 = call i32 @check(i1 %s3, ptr @n_to_v2i16)
  store i32 %b, ptr %slot
  %r4 = call float @loaded_v2i16(ptr %slot)
  %e4 = call float @ref_loaded_v2i16(ptr %slot)
  %r4i = bitcast float %r4 to i32
  %e4i = bitcast float %e4 to i32
  %s4 = icmp eq i32 %r4i, %e4i
  %c4 = call i32 @check(i1 %s4, ptr @n_loaded)
  %f1 = add i32 %f0, %c1
  %f2 = add i32 %f1, %c2
  %f3 = add i32 %f2, %c3
  %f4 = add i32 %f3, %c4
  %j.next = add i64 %j, 1
  %j.done = icmp eq i64 %j.next, 6
  br i1 %j.done, label %outer.next, label %inner
outer.next:
  %fails.outer = phi i32 [ %f4, %inner ]
  %i.next = add i64 %i, 1
  %i.done = icmp eq i64 %i.next, 6
  br i1 %i.done, label %exit, label %outer
exit:
  ret i32 %fails.outer
}
