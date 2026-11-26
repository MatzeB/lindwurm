; MOVBE stores share a pointer that must also be returned in a register.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
declare i16 @llvm.bswap.i16(i16)
declare i32 @llvm.bswap.i32(i32)
declare i64 @llvm.bswap.i64(i64)
define ptr @store16(ptr %base, i16 %value) #0 {
  %field = getelementptr i8, ptr %base, i64 248
  %swap = call i16 @llvm.bswap.i16(i16 %value)
  store i16 %swap, ptr %field, align 1
  ret ptr %field
}
define ptr @store32(ptr %base, i32 %value) #0 {
  %field = getelementptr i8, ptr %base, i64 248
  %swap = call i32 @llvm.bswap.i32(i32 %value)
  store i32 %swap, ptr %field, align 1
  ret ptr %field
}
define ptr @store64(ptr %base, i64 %value) #0 {
  %field = getelementptr i8, ptr %base, i64 248
  %swap = call i64 @llvm.bswap.i64(i64 %value)
  store i64 %swap, ptr %field, align 1
  ret ptr %field
}
define void @unprotected(ptr %base, i32 %value) #0 {
  %field = getelementptr i8, ptr %base, i64 248
  %swap = call i32 @llvm.bswap.i32(i32 %value)
  store i32 %swap, ptr %field, align 1
  ret void
}

attributes #0 = { "target-features"="+movbe" }
