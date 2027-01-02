target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls rounding_in of get_rounding.ll and its llc copy (`ref_`) with
; glibc's FE_TONEAREST, FE_UPWARD, FE_DOWNWARD and FE_TOWARDZERO and
; reports each mode whose results differ.

declare i32 @puts(ptr)
declare i32 @rounding_in(i32)
declare i32 @ref_rounding_in(i32)

@modes = private constant [4 x i32] [i32 0, i32 4194304, i32 8388608, i32 12582912]
@name = private constant [12 x i8] c"rounding_in\00"

define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %fails = phi i32 [ 0, %entry ], [ %fails.next, %next ]
  %p = getelementptr [4 x i32], ptr @modes, i64 0, i64 %i
  %mode = load i32, ptr %p
  %ours = call i32 @rounding_in(i32 %mode)
  %theirs = call i32 @ref_rounding_in(i32 %mode)
  %same = icmp eq i32 %ours, %theirs
  br i1 %same, label %next, label %bad
bad:
  %q = call i32 @puts(ptr @name)
  br label %next
next:
  %add = phi i32 [ 0, %loop ], [ 1, %bad ]
  %fails.next = add i32 %fails, %add
  %i.next = add i64 %i, 1
  %done = icmp eq i64 %i.next, 4
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %fails.next
}
