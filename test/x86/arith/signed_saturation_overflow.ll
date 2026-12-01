; Signed saturating arithmetic as the overflowing instruction and a cmovo:
; where it overflowed, the wrapped result's sign smeared and flipped by the
; minimum is the bound (GSM's GSM_ADD). signed_saturation_overflow_check.ll
; runs these against exact wide arithmetic.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @sadd8(i64 %x, i64 %y) {
  %a = trunc i64 %x to i8
  %b = trunc i64 %y to i8
  %r = call i8 @llvm.sadd.sat.i8(i8 %a, i8 %b)
  %w = sext i8 %r to i64
  ret i64 %w
}

define i64 @ssub8(i64 %x, i64 %y) {
  %a = trunc i64 %x to i8
  %b = trunc i64 %y to i8
  %r = call i8 @llvm.ssub.sat.i8(i8 %a, i8 %b)
  %w = sext i8 %r to i64
  ret i64 %w
}

define i64 @sadd16(i64 %x, i64 %y) {
  %a = trunc i64 %x to i16
  %b = trunc i64 %y to i16
  %r = call i16 @llvm.sadd.sat.i16(i16 %a, i16 %b)
  %w = sext i16 %r to i64
  ret i64 %w
}

define i64 @ssub16(i64 %x, i64 %y) {
  %a = trunc i64 %x to i16
  %b = trunc i64 %y to i16
  %r = call i16 @llvm.ssub.sat.i16(i16 %a, i16 %b)
  %w = sext i16 %r to i64
  ret i64 %w
}

define i64 @sadd32(i64 %x, i64 %y) {
  %a = trunc i64 %x to i32
  %b = trunc i64 %y to i32
  %r = call i32 @llvm.sadd.sat.i32(i32 %a, i32 %b)
  %w = sext i32 %r to i64
  ret i64 %w
}

define i64 @ssub32(i64 %x, i64 %y) {
  %a = trunc i64 %x to i32
  %b = trunc i64 %y to i32
  %r = call i32 @llvm.ssub.sat.i32(i32 %a, i32 %b)
  %w = sext i32 %r to i64
  ret i64 %w
}

define i64 @sadd64(i64 %a, i64 %b) {
  %r = call i64 @llvm.sadd.sat.i64(i64 %a, i64 %b)
  ret i64 %r
}

define i64 @ssub64(i64 %a, i64 %b) {
  %r = call i64 @llvm.ssub.sat.i64(i64 %a, i64 %b)
  ret i64 %r
}

declare i8 @llvm.sadd.sat.i8(i8, i8)
declare i8 @llvm.ssub.sat.i8(i8, i8)
declare i16 @llvm.sadd.sat.i16(i16, i16)
declare i16 @llvm.ssub.sat.i16(i16, i16)
declare i32 @llvm.sadd.sat.i32(i32, i32)
declare i32 @llvm.ssub.sat.i32(i32, i32)
declare i64 @llvm.sadd.sat.i64(i64, i64)
declare i64 @llvm.ssub.sat.i64(i64, i64)
