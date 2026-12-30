target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of sibling_calls.ll and its llc copy with a few
; values, and reports a difference by name.

declare i32 @puts(ptr)
declare i32 @g(i32)
declare i32 @only(i32)
declare i32 @ref_only(i32)
declare i32 @after(i32)
declare i32 @ref_after(i32)
declare i32 @indirect(ptr, i32)
declare i32 @ref_indirect(ptr, i32)
declare i32 @either(i32, i32)
declare i32 @ref_either(i32, i32)
declare i32 @eight(i32, i32, i32, i32, i32, i32, i32, i32)
declare i32 @ref_eight(i32, i32, i32, i32, i32, i32, i32, i32)
declare i1 @forward_bool(i32)
declare i1 @ref_forward_bool(i32)
declare i32 @protected(i32)
declare i32 @ref_protected(i32)

@n_only = private constant [5 x i8] c"only\00"
@n_after = private constant [6 x i8] c"after\00"
@n_indirect = private constant [9 x i8] c"indirect\00"
@n_either = private constant [7 x i8] c"either\00"
@n_eight = private constant [6 x i8] c"eight\00"
@n_bool = private constant [13 x i8] c"forward_bool\00"
@n_protected = private constant [10 x i8] c"protected\00"

define i32 @check(i32 %got, i32 %want, ptr %name) {
  %same = icmp eq i32 %got, %want
  br i1 %same, label %ok, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
ok:
  ret i32 0
}

define i32 @main() {
entry:
  br label %loop
loop:
  %x = phi i32 [ -7, %entry ], [ %x.next, %loop ]
  %bad = phi i32 [ 0, %entry ], [ %bad7, %loop ]
  %a1 = call i32 @only(i32 %x)
  %b1 = call i32 @ref_only(i32 %x)
  %c1 = call i32 @check(i32 %a1, i32 %b1, ptr @n_only)
  %a2 = call i32 @after(i32 %x)
  %b2 = call i32 @ref_after(i32 %x)
  %c2 = call i32 @check(i32 %a2, i32 %b2, ptr @n_after)
  %a3 = call i32 @indirect(ptr @g, i32 %x)
  %b3 = call i32 @ref_indirect(ptr @g, i32 %x)
  %c3 = call i32 @check(i32 %a3, i32 %b3, ptr @n_indirect)
  %y = sub i32 3, %x
  %a4 = call i32 @either(i32 %y, i32 %x)
  %b4 = call i32 @ref_either(i32 %y, i32 %x)
  %c4 = call i32 @check(i32 %a4, i32 %b4, ptr @n_either)
  %a5 = call i32 @eight(i32 %x, i32 1, i32 2, i32 %y, i32 4, i32 5, i32 6, i32 7)
  %b5 = call i32 @ref_eight(i32 %x, i32 1, i32 2, i32 %y, i32 4, i32 5, i32 6, i32 7)
  %c5 = call i32 @check(i32 %a5, i32 %b5, ptr @n_eight)
  %a6 = call i1 @forward_bool(i32 %x)
  %b6 = call i1 @ref_forward_bool(i32 %x)
  %a6w = zext i1 %a6 to i32
  %b6w = zext i1 %b6 to i32
  %c6 = call i32 @check(i32 %a6w, i32 %b6w, ptr @n_bool)
  %a7 = call i32 @protected(i32 %x)
  %b7 = call i32 @ref_protected(i32 %x)
  %c7 = call i32 @check(i32 %a7, i32 %b7, ptr @n_protected)
  %bad1 = add i32 %bad, %c1
  %bad2 = add i32 %bad1, %c2
  %bad3 = add i32 %bad2, %c3
  %bad4 = add i32 %bad3, %c4
  %bad5 = add i32 %bad4, %c5
  %bad6 = add i32 %bad5, %c6
  %bad7 = add i32 %bad6, %c7
  %x.next = add i32 %x, 3
  %more = icmp slt i32 %x.next, 9
  br i1 %more, label %loop, label %exit
exit:
  ret i32 %bad7
}
