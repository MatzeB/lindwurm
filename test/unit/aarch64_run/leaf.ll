; A leaf function for the AArch64 run tests (test_aarch64_run.py): what
; leaf_check.ll calls.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

define i64 @add_shifted(i64 %x, i64 %y) {
  %shifted = shl i64 %y, 3
  %sum = add i64 %x, %shifted
  ret i64 %sum
}
