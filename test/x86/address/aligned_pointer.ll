; Values and pointers rounded down by subtracting their own low bits:
; `x - (x & m)` is `x & ~m` (R_MASKED_SUBTRACTION), also as `x + (0 - (x & m))`
; and through inttoptr; a loaded pointer `p + (0 - (ptrtoint p & m))`, as
; jemalloc finds the page of an address, is `inttoptr (ptrtoint p & ~m)`
; (R_ALIGNED_POINTER). @local's pointer into an alloca keeps the GEP, which
; tells the memory queries its object. aligned_pointer_check.ll runs them.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define i64 @int_sub(i64 %x) #0 {
  %m = and i64 %x, 4095
  %r = sub i64 %x, %m
  ret i64 %r
}

define i64 @int_add_neg(i64 %x, i64 %y) #0 {
  %m = and i64 %x, 4095
  %n = sub nsw i64 0, %m
  %b = add i64 %x, %n
  %r = add i64 %b, %y
  ret i64 %r
}

define ptr @int_ptr(ptr %p) #0 {
  %i = ptrtoint ptr %p to i64
  %m = and i64 %i, 63
  %s = sub i64 %i, %m
  %r = inttoptr i64 %s to ptr
  ret ptr %r
}

define i64 @loaded(ptr %q, i64 %size) #0 {
  %p = load ptr, ptr %q
  %i = ptrtoint ptr %p to i64
  %m = and i64 %i, 4095
  %n = sub nsw i64 0, %m
  %base = getelementptr inbounds i8, ptr %p, i64 %n
  %s = and i64 %size, -4096
  %end = getelementptr inbounds nuw i8, ptr %base, i64 %s
  %e = getelementptr inbounds nuw i8, ptr %end, i64 8
  %v = load i64, ptr %e
  ret i64 %v
}

define i64 @local(i64 %k) #0 {
  %buf = alloca [8192 x i8], align 16
  %p = getelementptr inbounds i8, ptr %buf, i64 %k
  %i = ptrtoint ptr %p to i64
  %m = and i64 %i, 4095
  %n = sub nsw i64 0, %m
  %base = getelementptr inbounds i8, ptr %p, i64 %n
  store i64 1, ptr %base
  %v = load i64, ptr %buf
  ret i64 %v
}

attributes #0 = { "target-cpu"="znver5" }
