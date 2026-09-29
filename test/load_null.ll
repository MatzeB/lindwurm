; A load from null has an absolute address of 0: no base, no index and no
; displacement, which must still print as an operand.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @load_null() {
  %value = load volatile i64, ptr null, align 8
  ret i64 %value
}
