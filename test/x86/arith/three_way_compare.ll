; llvm.scmp and llvm.ucmp: 1, 0 or -1 as the first operand is greater, equal
; or less, in a result type that may differ from the operands'.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i32 @scmp32(i32 %a, i32 %b) {
  %r = call i32 @llvm.scmp.i32.i32(i32 %a, i32 %b)
  ret i32 %r
}
define i32 @ucmp32(i32 %a, i32 %b) {
  %r = call i32 @llvm.ucmp.i32.i32(i32 %a, i32 %b)
  ret i32 %r
}
define i8 @scmp64(i64 %a, i64 %b) {
  %r = call i8 @llvm.scmp.i8.i64(i64 %a, i64 %b)
  ret i8 %r
}
define i8 @ucmp8(i8 %a) {
  %r = call i8 @llvm.ucmp.i8.i8(i8 %a, i8 10)
  ret i8 %r
}
define i1 @scmp_branch(i32 %a, i32 %b) {
  %r = call i32 @llvm.scmp.i32.i32(i32 %a, i32 %b)
  %c = icmp slt i32 %r, 0
  ret i1 %c
}
declare i32 @llvm.scmp.i32.i32(i32, i32)
declare i32 @llvm.ucmp.i32.i32(i32, i32)
declare i8 @llvm.scmp.i8.i64(i64, i64)
declare i8 @llvm.ucmp.i8.i8(i8, i8)
