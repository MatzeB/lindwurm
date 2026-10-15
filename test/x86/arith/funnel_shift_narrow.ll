; Funnel shifts of bytes and words: rotates, and funnels of two values,
; by a constant and a variable count.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define i8 @rotl8(i8 %a) {
  %r = call i8 @llvm.fshl.i8(i8 %a, i8 %a, i8 3)
  ret i8 %r
}
define i8 @rotl8v(i8 %a, i8 %c) {
  %r = call i8 @llvm.fshl.i8(i8 %a, i8 %a, i8 %c)
  ret i8 %r
}
define i8 @rotr8v(i8 %a, i8 %c) {
  %r = call i8 @llvm.fshr.i8(i8 %a, i8 %a, i8 %c)
  ret i8 %r
}
define i16 @rotl16(i16 %a) {
  %r = call i16 @llvm.fshl.i16(i16 %a, i16 %a, i16 8)
  ret i16 %r
}
define i16 @rotl16v(i16 %a, i16 %c) {
  %r = call i16 @llvm.fshl.i16(i16 %a, i16 %a, i16 %c)
  ret i16 %r
}
define i16 @fshl16(i16 %a, i16 %b) {
  %r = call i16 @llvm.fshl.i16(i16 %a, i16 %b, i16 5)
  ret i16 %r
}
define i16 @fshl16v(i16 %a, i16 %b, i16 %c) {
  %r = call i16 @llvm.fshl.i16(i16 %a, i16 %b, i16 %c)
  ret i16 %r
}
define i16 @fshr16v(i16 %a, i16 %b, i16 %c) {
  %r = call i16 @llvm.fshr.i16(i16 %a, i16 %b, i16 %c)
  ret i16 %r
}
define i8 @fshl8(i8 %a, i8 %b) {
  %r = call i8 @llvm.fshl.i8(i8 %a, i8 %b, i8 3)
  ret i8 %r
}
define i8 @fshl8v(i8 %a, i8 %b, i8 %c) {
  %r = call i8 @llvm.fshl.i8(i8 %a, i8 %b, i8 %c)
  ret i8 %r
}
define i8 @fshr8v(i8 %a, i8 %b, i8 %c) {
  %r = call i8 @llvm.fshr.i8(i8 %a, i8 %b, i8 %c)
  ret i8 %r
}
declare i8 @llvm.fshl.i8(i8, i8, i8)
declare i8 @llvm.fshr.i8(i8, i8, i8)
declare i16 @llvm.fshl.i16(i16, i16, i16)
declare i16 @llvm.fshr.i16(i16, i16, i16)
