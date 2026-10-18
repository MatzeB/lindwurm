; Address-only constant-offset descendants need no intermediate LEA.
; dot_pairs reduces the two packed reads of PAQ8p's unrolled dot loop.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @offset_reads(ptr %base, i64 %index) {
  %p = getelementptr i64, ptr %base, i64 %index
  %q = getelementptr i8, ptr %p, i64 8
  %r = getelementptr i8, ptr %q, i64 16
  %a = load i64, ptr %p, align 1
  %b = load i64, ptr %q, align 1
  %c = load i64, ptr %r, align 1
  %x = add i64 %a, %b
  %y = add i64 %x, %c
  ret i64 %y
}

define void @offset_stores(ptr %base, i64 %index, i64 %value) {
  %p = getelementptr i64, ptr %base, i64 %index
  %q = getelementptr i8, ptr %p, i64 -8
  %r = getelementptr i8, ptr %q, i64 24
  store i64 %value, ptr %p, align 1
  store i64 %value, ptr %q, align 1
  store i64 %value, ptr %r, align 1
  ret void
}

; A descendant used as data must keep the shared calculation available.
define ptr @offset_escape(ptr %base, i64 %index, ptr %out) {
  %p = getelementptr i64, ptr %base, i64 %index
  %q = getelementptr i8, ptr %p, i64 8
  %a = load i64, ptr %p, align 1
  store i64 %a, ptr %out, align 1
  ret ptr %q
}

; A third address register still needs a separate calculation.
define i64 @variable_offset(ptr %base, i64 %index, i64 %offset) {
  %p = getelementptr i64, ptr %base, i64 %index
  %q = getelementptr i8, ptr %p, i64 %offset
  %a = load i64, ptr %p, align 1
  %b = load i64, ptr %q, align 1
  %r = add i64 %a, %b
  ret i64 %r
}

define void @dot_pairs(ptr %a, ptr %b, ptr %out, i64 %offset) #0 {
  %a0 = getelementptr i8, ptr %a, i64 %offset
  %a1 = getelementptr i8, ptr %a0, i64 32
  %b0 = getelementptr i8, ptr %b, i64 %offset
  %b1 = getelementptr i8, ptr %b0, i64 32
  %x0 = load <16 x i16>, ptr %a0, align 1
  %y0 = load <16 x i16>, ptr %b0, align 1
  %r0 = call <8 x i32> @llvm.x86.avx2.pmadd.wd(<16 x i16> %x0, <16 x i16> %y0)
  %x1 = load <16 x i16>, ptr %a1, align 1
  %y1 = load <16 x i16>, ptr %b1, align 1
  %r1 = call <8 x i32> @llvm.x86.avx2.pmadd.wd(<16 x i16> %x1, <16 x i16> %y1)
  %o1 = getelementptr i8, ptr %out, i64 32
  store <8 x i32> %r0, ptr %out, align 1
  store <8 x i32> %r1, ptr %o1, align 1
  ret void
}

declare <8 x i32> @llvm.x86.avx2.pmadd.wd(<16 x i16>, <16 x i16>)
attributes #0 = { "target-cpu"="haswell" }
