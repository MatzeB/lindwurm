; Struct and array constants as call arguments and returned values: lowering
; builds them with insertvalue, member by member, as selection takes
; aggregates (aggregate_constants_asm.mi); the registers are llc's.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i64 @take([2 x i32], { i64, i64 })
declare i64 @take_zero([2 x i32], [2 x i8])

define i64 @arguments() {
  %r = call i64 @take([2 x i32] [i32 3, i32 4], { i64, i64 } { i64 5, i64 6 })
  ret i64 %r
}

define i64 @zeros_and_bytes() {
  %r = call i64 @take_zero([2 x i32] zeroinitializer, [2 x i8] c"ab")
  ret i64 %r
}

define [2 x i32] @returned() {
  ret [2 x i32] [i32 3, i32 4]
}
