target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Neighbouring constant stores that merge, and stores and loads between
; them that may overlap them: constant_stores_check.ll calls each function
; and its llc copy on two buffers and compares the bytes. Each takes the
; buffer and a second pointer into it.

define void @bytes(ptr %p, ptr %q) {
  store i8 1, ptr %p
  %a = getelementptr i8, ptr %p, i64 1
  store i8 2, ptr %a
  %b = getelementptr i8, ptr %p, i64 2
  store i8 3, ptr %b
  %c = getelementptr i8, ptr %p, i64 3
  store i8 4, ptr %c
  ret void
}

; Overlapping constant stores: the later bytes win.
define void @overlap(ptr %p, ptr %q) {
  store i8 1, ptr %p
  %a = getelementptr i8, ptr %p, i64 1
  store i8 2, ptr %a
  store i16 30583, ptr %a
  %b = getelementptr i8, ptr %p, i64 2
  store i8 3, ptr %b
  %c = getelementptr i8, ptr %p, i64 3
  store i8 4, ptr %c
  store i32 -1, ptr %c, align 1
  %d = getelementptr i8, ptr %p, i64 5
  store i8 6, ptr %d
  ret void
}

; A store through %q, which may point into the run.
define void @store_between(ptr %p, ptr %q) {
  store i8 1, ptr %p
  %a = getelementptr i8, ptr %p, i64 1
  store i8 2, ptr %a
  store i8 9, ptr %q
  %b = getelementptr i8, ptr %p, i64 2
  store i8 3, ptr %b
  %c = getelementptr i8, ptr %p, i64 3
  store i8 4, ptr %c
  ret void
}

; A load through %q, stored further on.
define void @load_between(ptr %p, ptr %q) {
  store i16 258, ptr %p
  %a = getelementptr i8, ptr %p, i64 2
  store i16 772, ptr %a
  %x = load i16, ptr %q, align 1
  %b = getelementptr i8, ptr %p, i64 4
  store i16 1286, ptr %b
  %c = getelementptr i8, ptr %p, i64 6
  store i16 1800, ptr %c
  %d = getelementptr i8, ptr %p, i64 16
  store i16 %x, ptr %d
  ret void
}

; Volatile stores inside and beside the run.
define void @volatile_between(ptr %p, ptr %q) {
  store i8 1, ptr %p
  %a = getelementptr i8, ptr %p, i64 1
  store i8 2, ptr %a
  %b = getelementptr i8, ptr %p, i64 2
  store volatile i8 5, ptr %b
  store i8 3, ptr %b
  %v = getelementptr i8, ptr %p, i64 9
  store volatile i8 7, ptr %v
  %c = getelementptr i8, ptr %p, i64 3
  store i8 4, ptr %c
  ret void
}

; Zeros: STP XZR, XZR and a single word; a 16-bit run at an odd offset.
define void @zeros(ptr %p, ptr %q) {
  store i32 0, ptr %p
  %a = getelementptr i8, ptr %p, i64 4
  store i32 0, ptr %a
  %b = getelementptr i8, ptr %p, i64 8
  store i32 0, ptr %b
  %c = getelementptr i8, ptr %p, i64 12
  store i32 0, ptr %c
  %d = getelementptr i8, ptr %p, i64 16
  store i32 0, ptr %d
  %e = getelementptr i8, ptr %p, i64 21
  store i8 0, ptr %e
  %f = getelementptr i8, ptr %p, i64 22
  store i8 0, ptr %f
  ret void
}

; Eight bytes at an odd offset, and halves whose wide constant costs four
; moves.
define void @unaligned(ptr %p, ptr %q) {
  %o = getelementptr i8, ptr %p, i64 1
  store i8 17, ptr %o
  %a = getelementptr i8, ptr %p, i64 2
  store i8 34, ptr %a
  %b = getelementptr i8, ptr %p, i64 3
  store i16 13124, ptr %b, align 1
  %c = getelementptr i8, ptr %p, i64 5
  store i32 -2023406815, ptr %c, align 1
  %h = getelementptr i8, ptr %p, i64 24
  store i16 4660, ptr %h
  %i = getelementptr i8, ptr %p, i64 26
  store i16 22136, ptr %i
  %j = getelementptr i8, ptr %p, i64 28
  store i16 -25924, ptr %j
  %k = getelementptr i8, ptr %p, i64 30
  store i16 -8464, ptr %k
  ret void
}

; A word loaded through %q beside two constant words: the constants would
; give up their pair with it, so they stay apart.
define void @beside_variable(ptr %p, ptr %q) {
  %x = load i32, ptr %q, align 1
  %a = getelementptr i8, ptr %p, i64 4
  store i32 %x, ptr %a
  %b = getelementptr i8, ptr %p, i64 8
  store i32 0, ptr %b
  %c = getelementptr i8, ptr %p, i64 12
  store i32 1, ptr %c
  ret void
}

; A repeated float: words of 0.25 stay pairs of the shared constant; four
; of 1.0 from an 8-aligned start become one pair of the doubled constant.
define void @repeated_floats(ptr %p, ptr %q) {
  store float 2.500000e-01, ptr %p, align 4
  %a = getelementptr i8, ptr %p, i64 4
  store float 2.500000e-01, ptr %a, align 4
  %b = getelementptr i8, ptr %p, i64 8
  store float 2.500000e-01, ptr %b, align 4
  %c = getelementptr i8, ptr %p, i64 12
  store float 5.000000e-01, ptr %c, align 4
  %d = getelementptr i8, ptr %p, i64 32
  store float 1.000000e+00, ptr %d, align 16
  %e = getelementptr i8, ptr %p, i64 36
  store float 1.000000e+00, ptr %e, align 4
  %f = getelementptr i8, ptr %p, i64 40
  store float 1.000000e+00, ptr %f, align 8
  %g = getelementptr i8, ptr %p, i64 44
  store float 1.000000e+00, ptr %g, align 4
  ret void
}
