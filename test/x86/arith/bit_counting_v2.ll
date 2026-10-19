; The bit counting intrinsics for x86-64-v2, which has POPCNT but neither
; LZCNT nor TZCNT: ctpop is popcnt, ctlz and cttz still BSR and BSF.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define i8 @ctlz8_v2(i8 %x) #0 {
  %r = call i8 @llvm.ctlz.i8(i8 %x, i1 false)
  ret i8 %r
}
define i8 @ctlz8_poison_v2(i8 %x) #0 {
  %r = call i8 @llvm.ctlz.i8(i8 %x, i1 true)
  ret i8 %r
}
define i16 @ctlz16_v2(i16 %x) #0 {
  %r = call i16 @llvm.ctlz.i16(i16 %x, i1 false)
  ret i16 %r
}
define i16 @ctlz16_poison_v2(i16 %x) #0 {
  %r = call i16 @llvm.ctlz.i16(i16 %x, i1 true)
  ret i16 %r
}
define i32 @ctlz32_v2(i32 %x) #0 {
  %r = call i32 @llvm.ctlz.i32(i32 %x, i1 false)
  ret i32 %r
}
define i64 @ctlz64_v2(i64 %x) #0 {
  %r = call i64 @llvm.ctlz.i64(i64 %x, i1 false)
  ret i64 %r
}
define i8 @cttz8_v2(i8 %x) #0 {
  %r = call i8 @llvm.cttz.i8(i8 %x, i1 false)
  ret i8 %r
}
define i8 @cttz8_poison_v2(i8 %x) #0 {
  %r = call i8 @llvm.cttz.i8(i8 %x, i1 true)
  ret i8 %r
}
define i16 @cttz16_v2(i16 %x) #0 {
  %r = call i16 @llvm.cttz.i16(i16 %x, i1 false)
  ret i16 %r
}
define i16 @cttz16_poison_v2(i16 %x) #0 {
  %r = call i16 @llvm.cttz.i16(i16 %x, i1 true)
  ret i16 %r
}
define i32 @cttz32_v2(i32 %x) #0 {
  %r = call i32 @llvm.cttz.i32(i32 %x, i1 false)
  ret i32 %r
}
define i64 @cttz64_v2(i64 %x) #0 {
  %r = call i64 @llvm.cttz.i64(i64 %x, i1 false)
  ret i64 %r
}
define i8 @ctpop8_v2(i8 %x) #0 {
  %r = call i8 @llvm.ctpop.i8(i8 %x)
  ret i8 %r
}
define i16 @ctpop16_v2(i16 %x) #0 {
  %r = call i16 @llvm.ctpop.i16(i16 %x)
  ret i16 %r
}
define i32 @ctpop32_v2(i32 %x) #0 {
  %r = call i32 @llvm.ctpop.i32(i32 %x)
  ret i32 %r
}
define i64 @ctpop64_v2(i64 %x) #0 {
  %r = call i64 @llvm.ctpop.i64(i64 %x)
  ret i64 %r
}
declare i8 @llvm.ctlz.i8(i8, i1) #2
declare i16 @llvm.ctlz.i16(i16, i1) #2
declare i32 @llvm.ctlz.i32(i32, i1) #2
declare i64 @llvm.ctlz.i64(i64, i1) #2
declare i8 @llvm.cttz.i8(i8, i1) #2
declare i16 @llvm.cttz.i16(i16, i1) #2
declare i32 @llvm.cttz.i32(i32, i1) #2
declare i64 @llvm.cttz.i64(i64, i1) #2
declare i8 @llvm.ctpop.i8(i8) #2
declare i16 @llvm.ctpop.i16(i16) #2
declare i32 @llvm.ctpop.i32(i32) #2
declare i64 @llvm.ctpop.i64(i64) #2
attributes #0 = { nounwind "target-cpu"="x86-64-v2" }
attributes #2 = { nocallback nofree nosync nounwind speculatable willreturn memory(none) }
