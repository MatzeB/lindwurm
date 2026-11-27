; The late simplification before selection (late_simplify.mi): what
; lowering left simplifiable, constants in their legalized forms, and the
; forms built for selection it leaves alone.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@scale = private constant double 2.5
@table = global [4 x i32] zeroinitializer

; `x & 0` becomes the 32-bit carrier's constant 0.
define i8 @masked(i8 %x) {
  %r = and i8 %x, 0
  ret i8 %r
}

; The load from a constant folds to 2.5, which legalization loads from
; the constant pool again; that load is left alone.
define double @scaled(double %x) {
  %s = load double, ptr @scale
  %r = fmul double %x, %s
  ret double %r
}

; The other users of an extended load read it truncated, so that
; selection folds the load into the extension: the truncation stays.
define i64 @extended(ptr %p, ptr %q) {
  %v = load i32, ptr %p
  %w = sext i32 %v to i64
  store i32 %v, ptr %q
  ret i64 %w
}

; A constant offset from a global folds to a constant expression, which
; selection does not take after lowering: the addition stays.
define ptr @offset() {
  %r = getelementptr i8, ptr @table, i64 4
  ret ptr %r
}
