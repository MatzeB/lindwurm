target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i1 @plain_bool(i32)
declare zeroext i1 @zero_bool(i32)
declare signext i8 @signed_char(i32)

; The caller promises a byte of 0 or 1, which the callee does not: a call.
define zeroext i1 @promises_bool(i32 %x) {
  %r = tail call i1 @plain_bool(i32 %x)
  ret i1 %r
}

; The callee promises it too: a jump.
define zeroext i1 @passes_bool(i32 %x) {
  %r = tail call zeroext i1 @zero_bool(i32 %x)
  ret i1 %r
}

; x86 callers extend an i8 result again whatever it promises, as GCC's do:
; a jump, where llc calls.
define zeroext i8 @promises_char(i32 %x) {
  %r = tail call signext i8 @signed_char(i32 %x)
  ret i8 %r
}
