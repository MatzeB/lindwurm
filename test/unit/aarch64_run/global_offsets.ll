target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Addresses far into two large globals that global_offsets_check.ll
; defines: as values (ADRP and ADD of symbol+offset, or two ADDs off the
; global's address where two lie on one 4 KiB or beyond 2^20), and as
; the address of a lone access or of accesses on several pages.

@g = external dso_local global [400000 x i32], align 16
@h = external dso_local global [2000000 x i8], align 16

define ptr @far_value() {
  ret ptr getelementptr (i8, ptr @g, i64 300000)
}

define void @far_values(ptr %out) {
  store ptr getelementptr (i8, ptr @g, i64 300000), ptr %out, align 8
  %second = getelementptr inbounds i8, ptr %out, i64 8
  store ptr getelementptr (i8, ptr @g, i64 700004), ptr %second, align 8
  ret void
}

define void @near_values(ptr %out) {
  store ptr getelementptr (i8, ptr @g, i64 300000), ptr %out, align 8
  %second = getelementptr inbounds i8, ptr %out, i64 8
  store ptr getelementptr (i8, ptr @g, i64 300004), ptr %second, align 8
  ret void
}

define ptr @beyond(i1 %c) {
entry:
  br i1 %c, label %a, label %b
a:
  ret ptr getelementptr (i8, ptr @h, i64 1164640)
b:
  %p = load volatile i8, ptr getelementptr (i8, ptr @h, i64 1164640), align 1
  ret ptr getelementptr (i8, ptr @h, i64 1164648)
}

define i32 @one() {
  %x = load i32, ptr getelementptr (i8, ptr @g, i64 300000), align 4
  ret i32 %x
}

define void @two(i32 %v) {
  store i32 %v, ptr getelementptr (i8, ptr @g, i64 300004), align 4
  %w = add i32 %v, 1
  store i32 %w, ptr getelementptr (i8, ptr @g, i64 700008), align 4
  %z = add i32 %v, 2
  store i32 %z, ptr getelementptr (i8, ptr @g, i64 8), align 4
  ret void
}
