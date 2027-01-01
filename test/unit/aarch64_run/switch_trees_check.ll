target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each tree of switch_trees.ll and its llc copy (`ref_`) on values
; around every case and reports each tree whose results differ.

declare i32 @puts(ptr)
declare i32 @signed_tree(i32)
declare i32 @ref_signed_tree(i32)
declare i32 @unsigned_tree(i32)
declare i32 @ref_unsigned_tree(i32)
declare i64 @wide_tree(i64)
declare i64 @ref_wide_tree(i64)

@signed.name = private constant [26 x i8] c"signed_tree/unsigned_tree\00"
@wide.name = private constant [10 x i8] c"wide_tree\00"
@wide.values = private constant [11 x i64] [i64 -5000000001, i64 -5000000000, i64 -4999999999, i64 11, i64 12, i64 13, i64 4096, i64 70000, i64 70001, i64 5000000000, i64 5000000001]

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
entry:
  br label %small
small:
  %i = phi i32 [ -60, %entry ], [ %inext, %small ]
  %bad.s = phi i1 [ false, %entry ], [ %bad.s1, %small ]
  %a = call i32 @signed_tree(i32 %i)
  %b = call i32 @ref_signed_tree(i32 %i)
  %c = call i32 @unsigned_tree(i32 %i)
  %d = call i32 @ref_unsigned_tree(i32 %i)
  %ne1 = icmp ne i32 %a, %b
  %ne2 = icmp ne i32 %c, %d
  %ne = or i1 %ne1, %ne2
  %bad.s1 = or i1 %bad.s, %ne
  %inext = add i32 %i, 1
  %done = icmp eq i32 %inext, 1100
  br i1 %done, label %wide, label %small
wide:
  %j = phi i64 [ 0, %small ], [ %jnext, %wide ]
  %bad.w = phi i1 [ false, %small ], [ %bad.w1, %wide ]
  %p = getelementptr inbounds i64, ptr @wide.values, i64 %j
  %v = load i64, ptr %p, align 8
  %e = call i64 @wide_tree(i64 %v)
  %f = call i64 @ref_wide_tree(i64 %v)
  %ne3 = icmp ne i64 %e, %f
  %bad.w1 = or i1 %bad.w, %ne3
  %jnext = add i64 %j, 1
  %wdone = icmp eq i64 %jnext, 11
  br i1 %wdone, label %exit, label %wide
exit:
  %oks = xor i1 %bad.s1, true
  %okw = xor i1 %bad.w1, true
  %r0 = call i32 @check(i1 %oks, ptr @signed.name)
  %r1 = call i32 @check(i1 %okw, ptr @wide.name)
  %r = add i32 %r0, %r1
  ret i32 %r
}
