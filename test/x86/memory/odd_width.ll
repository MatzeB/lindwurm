; Loads and stores of integers of 3, 5 and 7 bytes (paq8p, spirit), and of
; 28 and 36 bits, accessed as their 4 and 5 bytes of store size.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define void @store24(ptr %p, i32 %x) {
  %t = trunc i32 %x to i24
  store i24 %t, ptr %p, align 1
  ret void
}
define i32 @load24(ptr %p) {
  %v = load i24, ptr %p, align 1
  %w = zext i24 %v to i32
  ret i32 %w
}
define void @store40(ptr %p, i64 %x) {
  %t = trunc i64 %x to i40
  store i40 %t, ptr %p, align 8
  ret void
}
define i64 @load56(ptr %p) {
  %v = load i56, ptr %p, align 8
  %w = sext i56 %v to i64
  ret i64 %w
}
define void @store28(ptr %p, i32 %x) {
  %t = trunc i32 %x to i28
  store i28 %t, ptr %p, align 4
  ret void
}
define i32 @load28(ptr %p) {
  %v = load i28, ptr %p, align 4
  %w = sext i28 %v to i32
  ret i32 %w
}
define void @store36(ptr %p, i64 %x) {
  %t = trunc i64 %x to i36
  store i36 %t, ptr %p, align 1
  ret void
}
define i64 @load36(ptr %p) {
  %v = load i36, ptr %p, align 1
  %w = zext i36 %v to i64
  ret i64 %w
}
