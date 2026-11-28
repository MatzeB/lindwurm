; Zero-extended arguments whose upper bits are known zero already, from the
; range metadata of a load, the `nuw` flag of a truncation or a right shift,
; take no extension of their own (x86/isel `_zero_after_truncation()`,
; x86/extension_analysis.py); those whose bits are not known keep it.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @take_bool(i1 zeroext)
declare void @take_byte(i8 zeroext)

; A C `bool` field passed on, as clang emits it: `movzbl` alone, as in xz's
; `match()` calling `length()`.
define void @loaded_bool(ptr %p) {
  %byte = load i8, ptr %p, align 1, !range !0, !noundef !1
  %bool = trunc nuw i8 %byte to i1
  call void @take_bool(i1 zeroext %bool)
  ret void
}

; The range metadata alone says as much.
define void @ranged_byte(ptr %p) {
  %byte = load i8, ptr %p, align 1, !range !0, !noundef !1
  %bool = trunc i8 %byte to i1
  call void @take_bool(i1 zeroext %bool)
  ret void
}

; A range that does not fit in one bit keeps the mask.
define void @wider_range(ptr %p) {
  %byte = load i8, ptr %p, align 1, !range !2
  %bool = trunc i8 %byte to i1
  call void @take_bool(i1 zeroext %bool)
  ret void
}

; Nor does one that wraps around, whose upper bound is negative.
define void @wrapping_range(ptr %p) {
  %byte = load i8, ptr %p, align 1, !range !3
  %bool = trunc i8 %byte to i1
  call void @take_bool(i1 zeroext %bool)
  ret void
}

; `nuw` of a byte that arrived zero-extended: nothing to do.
define void @extended_parameter(i8 zeroext %byte) {
  %bool = trunc nuw i8 %byte to i1
  call void @take_bool(i1 zeroext %bool)
  ret void
}

; `nuw` says nothing about the bits above the byte of a plain parameter.
define void @plain_parameter(i8 %byte) {
  %bool = trunc nuw i8 %byte to i1
  call void @take_bool(i1 zeroext %bool)
  ret void
}

; The top bit of a byte, shifted down out of a `movzbl`, is zero above bit 0,
; as in OpenSSL's x25519 `table_select()` calling `cmov()`.
define void @top_bit(i8 %byte) {
  %bit = lshr i8 %byte, 7
  call void @take_byte(i8 zeroext %bit)
  ret void
}

!0 = !{i8 0, i8 2}
!1 = !{}
!2 = !{i8 0, i8 3}
!3 = !{i8 -1, i8 1}
