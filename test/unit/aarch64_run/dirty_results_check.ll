target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls each function of dirty_results.ll and its llc copy, and reports a
; difference by name. The callees set bits above 31, as AAPCS64 allows
; for a result declared zeroext or signext.

module asm ".text"
module asm ".globl zero_char, zero_short, sign_char, zero_bool"
module asm "zero_char:"
module asm "  movz x0, #0x81"
module asm "  movk x0, #0xdead, lsl #32"
module asm "  ret"
module asm "zero_short:"
module asm "  movz x0, #0x8123"
module asm "  movk x0, #0xdead, lsl #32"
module asm "  ret"
module asm "sign_char:"
module asm "  movn w0, #4"
module asm "  movk x0, #0xdead, lsl #32"
module asm "  ret"
module asm "zero_bool:"
module asm "  movz x0, #1"
module asm "  movk x0, #0xdead, lsl #32"
module asm "  ret"

declare i32 @puts(ptr)
declare i64 @joined(i1, i16)
declare i64 @ref_joined(i1, i16)
declare i64 @frozen(i32)
declare i64 @ref_frozen(i32)
declare i64 @stored_word(i32, ptr)
declare i64 @ref_stored_word(i32, ptr)
declare i64 @selected(i32, i1, i8 zeroext)
declare i64 @ref_selected(i32, i1, i8 zeroext)
declare i64 @masked(i32)
declare i64 @ref_masked(i32)
declare i64 @indexed(i32, ptr)
declare i64 @ref_indexed(i32, ptr)
declare i64 @signed_twice(i32)
declare i64 @ref_signed_twice(i32)
declare i64 @signed_then_zero(i32)
declare i64 @ref_signed_then_zero(i32)
declare i64 @negated_bool(i32)
declare i64 @ref_negated_bool(i32)
declare i64 @looped(i32)
declare i64 @ref_looped(i32)

@bytes = constant [256 x i8] zeroinitializer
@n_joined = private constant [7 x i8] c"joined\00"
@n_frozen = private constant [7 x i8] c"frozen\00"
@n_stored_word = private constant [12 x i8] c"stored_word\00"
@n_selected = private constant [9 x i8] c"selected\00"
@n_masked = private constant [7 x i8] c"masked\00"
@n_indexed = private constant [8 x i8] c"indexed\00"
@n_signed_twice = private constant [13 x i8] c"signed_twice\00"
@n_signed_then_zero = private constant [17 x i8] c"signed_then_zero\00"
@n_negated_bool = private constant [13 x i8] c"negated_bool\00"
@n_looped = private constant [7 x i8] c"looped\00"

define i32 @check(i64 %got, i64 %want, ptr %name) {
  %same = icmp eq i64 %got, %want
  br i1 %same, label %ok, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
ok:
  ret i32 0
}

define i32 @main() {
  %slot = alloca i32
  %a1 = call i64 @joined(i1 true, i16 0)
  %b1 = call i64 @ref_joined(i1 true, i16 0)
  %c1 = call i32 @check(i64 %a1, i64 %b1, ptr @n_joined)
  %a2 = call i64 @frozen(i32 1)
  %b2 = call i64 @ref_frozen(i32 1)
  %c2 = call i32 @check(i64 %a2, i64 %b2, ptr @n_frozen)
  %a3 = call i64 @stored_word(i32 1, ptr %slot)
  %b3 = call i64 @ref_stored_word(i32 1, ptr %slot)
  %c3 = call i32 @check(i64 %a3, i64 %b3, ptr @n_stored_word)
  %a4 = call i64 @selected(i32 1, i1 true, i8 zeroext 3)
  %b4 = call i64 @ref_selected(i32 1, i1 true, i8 zeroext 3)
  %c4 = call i32 @check(i64 %a4, i64 %b4, ptr @n_selected)
  %a5 = call i64 @masked(i32 1)
  %b5 = call i64 @ref_masked(i32 1)
  %c5 = call i32 @check(i64 %a5, i64 %b5, ptr @n_masked)
  %a6 = call i64 @indexed(i32 1, ptr @bytes)
  %b6 = call i64 @ref_indexed(i32 1, ptr @bytes)
  %c6 = call i32 @check(i64 %a6, i64 %b6, ptr @n_indexed)
  %a7 = call i64 @signed_twice(i32 1)
  %b7 = call i64 @ref_signed_twice(i32 1)
  %c7 = call i32 @check(i64 %a7, i64 %b7, ptr @n_signed_twice)
  %a8 = call i64 @signed_then_zero(i32 1)
  %b8 = call i64 @ref_signed_then_zero(i32 1)
  %c8 = call i32 @check(i64 %a8, i64 %b8, ptr @n_signed_then_zero)
  %a9 = call i64 @negated_bool(i32 1)
  %b9 = call i64 @ref_negated_bool(i32 1)
  %c9 = call i32 @check(i64 %a9, i64 %b9, ptr @n_negated_bool)
  %a10 = call i64 @looped(i32 4)
  %b10 = call i64 @ref_looped(i32 4)
  %c10 = call i32 @check(i64 %a10, i64 %b10, ptr @n_looped)
  %s1 = add i32 %c1, %c2
  %s2 = add i32 %s1, %c3
  %s3 = add i32 %s2, %c4
  %s4 = add i32 %s3, %c5
  %s5 = add i32 %s4, %c6
  %s6 = add i32 %s5, %c7
  %s7 = add i32 %s6, %c8
  %s8 = add i32 %s7, %c9
  %s9 = add i32 %s8, %c10
  ret i32 %s9
}
