target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-f80:128-n8:16:32:64-S128"

define i64 @direct_locals(i64 %x, i64 %y) {
  %a = alloca i64, align 8
  %b = alloca i64, align 8
  store volatile i64 %x, ptr %a, align 8
  %av = load volatile i64, ptr %a, align 8
  store volatile i64 %y, ptr %b, align 8
  %bv = load volatile i64, ptr %b, align 8
  %sum = add i64 %av, %bv
  ret i64 %sum
}

define i64 @overlapping_locals(i64 %x, i64 %y) {
  %a = alloca i64, align 8
  %b = alloca i64, align 8
  store volatile i64 %x, ptr %a, align 8
  store volatile i64 %y, ptr %b, align 8
  %av = load volatile i64, ptr %a, align 8
  %bv = load volatile i64, ptr %b, align 8
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; Address materialization prevents contents-SSA promotion even though these
; lifetime markers prove that the two arrays need not coexist.
define void @marked_locals() {
  %a = alloca [64 x i8], align 8
  %b = alloca [64 x i8], align 8
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  call void @use(ptr %a)
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  call void @use(ptr %b)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  ret void
}

declare void @use(ptr)
declare void @llvm.lifetime.start.p0(i64 immarg, ptr nocapture)
declare void @llvm.lifetime.end.p0(i64 immarg, ptr nocapture)
