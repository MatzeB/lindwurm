; Elements of no size: a load inside an array of empty structs, whose
; element stride is zero, and a pointer difference divided by a zero-size
; element for a GEP of it.
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@empty = constant [2 x {}] [{} {}, {} {}]

define i32 @load_in_empty() {
  %p = getelementptr i8, ptr @empty, i64 4
  %v = load i32, ptr %p
  ret i32 %v
}

define ptr @difference_of_empty(ptr %base, ptr %target) {
  %t = ptrtoint ptr %target to i64
  %b = ptrtoint ptr %base to i64
  %d = sub i64 %t, %b
  %i = sdiv i64 %d, 0
  %g = getelementptr [0 x i32], ptr %base, i64 %i
  ret ptr %g
}
