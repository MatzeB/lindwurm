; Comparisons only read as booleans stay bytes: `setcc` without `movzx`,
; and/or/xor of them on bytes, and a branch on the result reuses its flags.
; From DOE-ProxyApps-C/Pathfinder's findNextLabel, which returns early unless
; four pointers are all set. byte_booleans_check.ll runs them.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; setne, andb three times, jne on the last andb's flags.
define i32 @all_set(ptr %a, ptr %b, ptr %c, ptr %d) {
  %1 = icmp ne ptr %a, null
  %2 = icmp ne ptr %b, null
  %3 = and i1 %1, %2
  %4 = icmp ne ptr %c, null
  %5 = and i1 %3, %4
  %6 = icmp ne ptr %d, null
  %7 = and i1 %5, %6
  br i1 %7, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 0
}

; orb, branched on.
define i64 @either_negative(i64 %a, i64 %b, i64 %x, i64 %y) {
  %1 = icmp slt i64 %a, 0
  %2 = icmp slt i64 %b, 0
  %3 = or i1 %1, %2
  br i1 %3, label %yes, label %no
yes:
  ret i64 %x
no:
  ret i64 %y
}

; xorb, selected on: the select tests the byte.
define i64 @exactly_one_zero(i64 %a, i64 %b, i64 %x, i64 %y) {
  %1 = icmp eq i64 %a, 0
  %2 = icmp eq i64 %b, 0
  %3 = xor i1 %1, %2
  %r = select i1 %3, i64 %x, i64 %y
  ret i64 %r
}

; xorb, and xorb with true for a negation.
define i32 @differ_not(i32 %a, i32 %b, i32 %c) {
  %1 = icmp ugt i32 %a, %c
  %2 = icmp ugt i32 %b, %c
  %3 = xor i1 %1, %2
  %4 = xor i1 %3, true
  br i1 %4, label %same, label %differ
same:
  ret i32 7
differ:
  ret i32 9
}

; A float comparison that needs one flag test joins as well.
define i32 @ordered_and_positive(double %x, i32 %n) {
  %1 = fcmp ogt double %x, 0.0
  %2 = icmp sgt i32 %n, 0
  %3 = and i1 %1, %2
  br i1 %3, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 0
}

; The boolean is also returned: the movzx stays.
define i32 @returned(ptr %a, ptr %b) {
  %1 = icmp ne ptr %a, null
  %2 = icmp ne ptr %b, null
  %3 = and i1 %1, %2
  %4 = zext i1 %3 to i32
  ret i32 %4
}
