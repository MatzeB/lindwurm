target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define zeroext i1 @t_f80_0(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 0)
  ret i1 %r
}

define zeroext i1 @t_f80_1(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 1)
  ret i1 %r
}

define zeroext i1 @t_f80_2(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 2)
  ret i1 %r
}

define zeroext i1 @t_f80_4(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 4)
  ret i1 %r
}

define zeroext i1 @t_f80_8(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 8)
  ret i1 %r
}

define zeroext i1 @t_f80_16(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 16)
  ret i1 %r
}

define zeroext i1 @t_f80_32(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 32)
  ret i1 %r
}

define zeroext i1 @t_f80_64(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 64)
  ret i1 %r
}

define zeroext i1 @t_f80_128(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 128)
  ret i1 %r
}

define zeroext i1 @t_f80_256(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 256)
  ret i1 %r
}

define zeroext i1 @t_f80_512(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 512)
  ret i1 %r
}

define zeroext i1 @t_f80_3(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 3)
  ret i1 %r
}

define zeroext i1 @t_f80_516(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 516)
  ret i1 %r
}

define zeroext i1 @t_f80_264(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 264)
  ret i1 %r
}

define zeroext i1 @t_f80_144(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 144)
  ret i1 %r
}

define zeroext i1 @t_f80_96(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 96)
  ret i1 %r
}

define zeroext i1 @t_f80_504(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 504)
  ret i1 %r
}

define zeroext i1 @t_f80_60(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 60)
  ret i1 %r
}

define zeroext i1 @t_f80_960(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 960)
  ret i1 %r
}

define zeroext i1 @t_f80_1023(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 1023)
  ret i1 %r
}

define zeroext i1 @t_f80_1020(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 1020)
  ret i1 %r
}

define zeroext i1 @t_f80_515(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 515)
  ret i1 %r
}

define zeroext i1 @t_f80_771(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 771)
  ret i1 %r
}

define zeroext i1 @t_f80_240(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 240)
  ret i1 %r
}

define zeroext i1 @t_f80_336(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 336)
  ret i1 %r
}

define zeroext i1 @t_f80_911(x86_fp80 %x) {
  %r = call i1 @llvm.is.fpclass.f80(x86_fp80 %x, i32 911)
  ret i1 %r
}

declare i1 @llvm.is.fpclass.f80(x86_fp80, i32 immarg)
