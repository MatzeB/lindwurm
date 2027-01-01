target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of far_pairs.ll and its llc copy (`ref_`) on two
; buffers filled alike and reports each whose bytes or result differ.

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)
declare void @far_fields(ptr, i32, i32, i32, i32)
declare void @ref_far_fields(ptr, i32, i32, i32, i32)
declare i64 @one_far_pair(ptr)
declare i64 @ref_one_far_pair(ptr)
declare void @far_with_store_between(ptr, i64, i64, i64, i64)
declare void @ref_far_with_store_between(ptr, i64, i64, i64, i64)
declare i64 @far_mixed(ptr, ptr)
declare i64 @ref_far_mixed(ptr, ptr)

@fields.name = private constant [11 x i8] c"far_fields\00"
@one.name = private constant [13 x i8] c"one_far_pair\00"
@between.name = private constant [23 x i8] c"far_with_store_between\00"
@mixed.name = private constant [10 x i8] c"far_mixed\00"

define void @fill(ptr %a, ptr %b) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %v = trunc i64 %i to i8
  %w = mul i8 %v, 37
  %pa = getelementptr inbounds i8, ptr %a, i64 %i
  %pb = getelementptr inbounds i8, ptr %b, i64 %i
  store i8 %w, ptr %pa, align 1
  store i8 %w, ptr %pb, align 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 4096
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @check(ptr %a, ptr %b, i1 %same, ptr %name) {
  %c = call i32 @memcmp(ptr %a, ptr %b, i64 4096)
  %eq = icmp eq i32 %c, 0
  %ok = and i1 %eq, %same
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %a = alloca [4096 x i8], align 16
  %b = alloca [4096 x i8], align 16
  %qa = alloca i64, align 8
  %qb = alloca i64, align 8
  call void @fill(ptr %a, ptr %b)
  call void @far_fields(ptr %a, i32 1, i32 2, i32 3, i32 4)
  call void @ref_far_fields(ptr %b, i32 1, i32 2, i32 3, i32 4)
  %r0 = call i32 @check(ptr %a, ptr %b, i1 true, ptr @fields.name)
  %o0 = call i64 @one_far_pair(ptr %a)
  %o1 = call i64 @ref_one_far_pair(ptr %b)
  %oe = icmp eq i64 %o0, %o1
  %r1 = call i32 @check(ptr %a, ptr %b, i1 %oe, ptr @one.name)
  call void @far_with_store_between(ptr %a, i64 5, i64 6, i64 7, i64 8)
  call void @ref_far_with_store_between(ptr %b, i64 5, i64 6, i64 7, i64 8)
  %r2 = call i32 @check(ptr %a, ptr %b, i1 true, ptr @between.name)
  %m0 = call i64 @far_mixed(ptr %a, ptr %qa)
  %m1 = call i64 @ref_far_mixed(ptr %b, ptr %qb)
  %x0 = load i64, ptr %qa, align 8
  %x1 = load i64, ptr %qb, align 8
  %me0 = icmp eq i64 %m0, %m1
  %me1 = icmp eq i64 %x0, %x1
  %me = and i1 %me0, %me1
  %r3 = call i32 @check(ptr %a, ptr %b, i1 %me, ptr @mixed.name)
  %s0 = add i32 %r0, %r1
  %s1 = add i32 %s0, %r2
  %s = add i32 %s1, %r3
  ret i32 %s
}
