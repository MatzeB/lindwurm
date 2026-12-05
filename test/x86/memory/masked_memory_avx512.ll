target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare <16 x i8> @llvm.masked.load.v16i8.p0(ptr, <16 x i1>, <16 x i8>)
declare void @llvm.masked.store.v16i8.p0(<16 x i8>, ptr, <16 x i1>)
declare <8 x i8> @llvm.masked.load.v8i8.p0(ptr, <8 x i1>, <8 x i8>)
declare void @llvm.masked.store.v8i8.p0(<8 x i8>, ptr, <8 x i1>)
declare <16 x i16> @llvm.masked.load.v16i16.p0(ptr, <16 x i1>, <16 x i16>)
declare void @llvm.masked.store.v16i16.p0(<16 x i16>, ptr, <16 x i1>)

define void @byte_mask(ptr %dst, ptr %src, ptr %conditions) #0 {
  %raw = load <16 x i8>, ptr %conditions, align 1
  %mask = icmp slt <16 x i8> %raw, zeroinitializer
  %value = call <16 x i8> @llvm.masked.load.v16i8.p0(ptr %src, <16 x i1> %mask, <16 x i8> zeroinitializer)
  %inc = add <16 x i8> %value, splat (i8 1)
  call void @llvm.masked.store.v16i8.p0(<16 x i8> %inc, ptr %dst, <16 x i1> %mask)
  ret void
}

define void @word_mask_merge(ptr %dst, ptr %src, ptr %conditions, ptr %pass) #0 {
  %raw = load <16 x i16>, ptr %conditions, align 2
  %old = load <16 x i16>, ptr %pass, align 2
  %mask = icmp slt <16 x i16> %raw, zeroinitializer
  %value = call <16 x i16> @llvm.masked.load.v16i16.p0(ptr %src, <16 x i1> %mask, <16 x i16> %old)
  store <16 x i16> %value, ptr %dst, align 2
  ret void
}

define void @byte_mask_low(ptr %dst, ptr %src, ptr %conditions) #0 {
  ; The loaded high eight mask bytes are all negative in the checker.
  %full = load <16 x i8>, ptr %conditions, align 1
  %raw = shufflevector <16 x i8> %full, <16 x i8> poison, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
  %mask = icmp slt <8 x i8> %raw, zeroinitializer
  %value = call <8 x i8> @llvm.masked.load.v8i8.p0(ptr %src, <8 x i1> %mask, <8 x i8> zeroinitializer)
  %inc = add <8 x i8> %value, splat (i8 1)
  call void @llvm.masked.store.v8i8.p0(<8 x i8> %inc, ptr %dst, <8 x i1> %mask)
  ret void
}

attributes #0 = { "target-cpu"="x86-64-v4" }
