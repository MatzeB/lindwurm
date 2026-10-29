; Reduced from consumer-typeset SearchSym; high bits are defined and arbitrary.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
define i32 @low_bit_or(ptr %p, i32 %other) {
entry:
  %v = load i8, ptr %p
  %bit = trunc i8 %v to i1
  %nz = icmp ne i32 %other, 0
  %c = select i1 %bit, i1 true, i1 %nz
  br i1 %c, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 0
}

define i32 @low_bit_and(ptr %p, i32 %other) {
entry:
  %v = load i8, ptr %p
  %bit = trunc i8 %v to i1
  %nz = icmp ne i32 %other, 0
  %c = select i1 %bit, i1 %nz, i1 false
  br i1 %c, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 0
}

define i32 @nested_low_bit_or(ptr %p, i32 %other) {
entry:
  %v = load i8, ptr %p
  %bit = trunc i8 %v to i1
  %nz = icmp ne i32 %other, 0
  %c = select i1 %bit, i1 true, i1 %nz
  %f = freeze i1 %c
  br i1 %f, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 0
}
