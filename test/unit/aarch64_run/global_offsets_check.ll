target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Defines the globals of global_offsets.ll and compares each of its
; functions with its llc copy (`ref_`): the addresses they return or
; store, the word a lone load reads and the words stores leave.

@g = dso_local global [400000 x i32] zeroinitializer, align 16
@h = dso_local global [2000000 x i8] zeroinitializer, align 16

@far_value.name = private constant [10 x i8] c"far_value\00"
@far_values.name = private constant [11 x i8] c"far_values\00"
@near_values.name = private constant [12 x i8] c"near_values\00"
@beyond.name = private constant [7 x i8] c"beyond\00"
@one.name = private constant [4 x i8] c"one\00"
@two.name = private constant [4 x i8] c"two\00"

declare i32 @puts(ptr)
declare ptr @far_value()
declare ptr @ref_far_value()
declare void @far_values(ptr)
declare void @ref_far_values(ptr)
declare void @near_values(ptr)
declare void @ref_near_values(ptr)
declare ptr @beyond(i1)
declare ptr @ref_beyond(i1)
declare i32 @one()
declare i32 @ref_one()
declare void @two(i32)
declare void @ref_two(i32)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @pair(ptr %a, ptr %b, ptr %name) {
  %a0 = load i64, ptr %a, align 8
  %b0 = load i64, ptr %b, align 8
  %a1p = getelementptr inbounds i8, ptr %a, i64 8
  %b1p = getelementptr inbounds i8, ptr %b, i64 8
  %a1 = load i64, ptr %a1p, align 8
  %b1 = load i64, ptr %b1p, align 8
  %e0 = icmp eq i64 %a0, %b0
  %e1 = icmp eq i64 %a1, %b1
  %e = and i1 %e0, %e1
  %r = call i32 @check(i1 %e, ptr %name)
  ret i32 %r
}

define i32 @words(ptr %name) {
  %p0 = getelementptr inbounds i8, ptr @g, i64 300004
  %p1 = getelementptr inbounds i8, ptr @g, i64 700008
  %p2 = getelementptr inbounds i8, ptr @g, i64 8
  %w0 = load i32, ptr %p0, align 4
  %w1 = load i32, ptr %p1, align 4
  %w2 = load i32, ptr %p2, align 4
  %e0 = icmp eq i32 %w0, 7
  %e1 = icmp eq i32 %w1, 8
  %e2 = icmp eq i32 %w2, 9
  %e01 = and i1 %e0, %e1
  %e = and i1 %e01, %e2
  store i32 0, ptr %p0, align 4
  store i32 0, ptr %p1, align 4
  store i32 0, ptr %p2, align 4
  %r = call i32 @check(i1 %e, ptr %name)
  ret i32 %r
}

define i32 @main() {
  %a = alloca [2 x i64], align 8
  %b = alloca [2 x i64], align 8
  %f0 = call ptr @far_value()
  %f1 = call ptr @ref_far_value()
  %fe = icmp eq ptr %f0, %f1
  %r0 = call i32 @check(i1 %fe, ptr @far_value.name)
  call void @far_values(ptr %a)
  call void @ref_far_values(ptr %b)
  %r1 = call i32 @pair(ptr %a, ptr %b, ptr @far_values.name)
  call void @near_values(ptr %a)
  call void @ref_near_values(ptr %b)
  %r2 = call i32 @pair(ptr %a, ptr %b, ptr @near_values.name)
  %y0 = call ptr @beyond(i1 true)
  %y1 = call ptr @ref_beyond(i1 true)
  %n0 = call ptr @beyond(i1 false)
  %n1 = call ptr @ref_beyond(i1 false)
  %ye = icmp eq ptr %y0, %y1
  %ne = icmp eq ptr %n0, %n1
  %be = and i1 %ye, %ne
  %r3 = call i32 @check(i1 %be, ptr @beyond.name)
  %slot = getelementptr inbounds i8, ptr @g, i64 300000
  store i32 12345, ptr %slot, align 4
  %o0 = call i32 @one()
  %o1 = call i32 @ref_one()
  %oe0 = icmp eq i32 %o0, %o1
  %oe1 = icmp eq i32 %o0, 12345
  %oe = and i1 %oe0, %oe1
  %r4 = call i32 @check(i1 %oe, ptr @one.name)
  call void @two(i32 7)
  %t0 = call i32 @words(ptr @two.name)
  call void @ref_two(i32 7)
  %t1 = call i32 @words(ptr @two.name)
  %s0 = add i32 %r0, %r1
  %s1 = add i32 %s0, %r2
  %s2 = add i32 %s1, %r3
  %s3 = add i32 %s2, %r4
  %s4 = add i32 %s3, %t0
  %s5 = add i32 %s4, %t1
  ret i32 %s5
}
