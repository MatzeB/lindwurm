; Masks of vector compares as integers (bitcast <N x i1>): one movmsk per
; 128-bit chunk, or with AVX2 per 256-bit vector that stays whole
; (`join_movmsk_pairs()`). mask_bits_check.ll runs them (cg.mask_bits.t).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
define i8 @eq_8i32(ptr %p, ptr %q) #0 {
  %a = load <8 x i32>, ptr %p, align 1
  %b = load <8 x i32>, ptr %q, align 1
  %c = icmp eq <8 x i32> %a, %b
  %m = bitcast <8 x i1> %c to i8
  ret i8 %m
}

define i8 @sgt_8i32_sse2(ptr %p, ptr %q) #1 {
  %a = load <8 x i32>, ptr %p, align 1
  %b = load <8 x i32>, ptr %q, align 1
  %c = icmp sgt <8 x i32> %a, %b
  %m = bitcast <8 x i1> %c to i8
  ret i8 %m
}

define i32 @eq_32i8(ptr %p, ptr %q) #0 {
  %a = load <32 x i8>, ptr %p, align 1
  %b = load <32 x i8>, ptr %q, align 1
  %c = icmp eq <32 x i8> %a, %b
  %m = bitcast <32 x i1> %c to i32
  ret i32 %m
}

define i16 @ult_16i16(ptr %p, ptr %q) #0 {
  %a = load <16 x i16>, ptr %p, align 1
  %b = load <16 x i16>, ptr %q, align 1
  %c = icmp ult <16 x i16> %a, %b
  %m = bitcast <16 x i1> %c to i16
  ret i16 %m
}

define i4 @olt_4f64(ptr %p, ptr %q) #0 {
  %a = load <4 x double>, ptr %p, align 1
  %b = load <4 x double>, ptr %q, align 1
  %c = fcmp olt <4 x double> %a, %b
  %m = bitcast <4 x i1> %c to i4
  ret i4 %m
}

define i8 @ogt_8f32(ptr %p, ptr %q) #0 {
  %a = load <8 x float>, ptr %p, align 1
  %b = load <8 x float>, ptr %q, align 1
  %c = fcmp ogt <8 x float> %a, %b
  %m = bitcast <8 x i1> %c to i8
  ret i8 %m
}

define i16 @sgt_16i32(ptr %p, ptr %q) #0 {
  %a = load <16 x i32>, ptr %p, align 1
  %b = load <16 x i32>, ptr %q, align 1
  %c = icmp sgt <16 x i32> %a, %b
  %m = bitcast <16 x i1> %c to i16
  ret i16 %m
}

define i64 @eq_64i8(ptr %p, ptr %q) #0 {
  %a = load <64 x i8>, ptr %p, align 1
  %b = load <64 x i8>, ptr %q, align 1
  %c = icmp eq <64 x i8> %a, %b
  %m = bitcast <64 x i1> %c to i64
  ret i64 %m
}

define i8 @slt_8i64(ptr %p, ptr %q) #0 {
  %a = load <8 x i64>, ptr %p, align 1
  %b = load <8 x i64>, ptr %q, align 1
  %c = icmp slt <8 x i64> %a, %b
  %m = bitcast <8 x i1> %c to i8
  ret i8 %m
}

define i24 @ne_24i32(ptr %p, ptr %q) #0 {
  %a = load <24 x i32>, ptr %p, align 1
  %b = load <24 x i32>, ptr %q, align 1
  %c = icmp ne <24 x i32> %a, %b
  %m = bitcast <24 x i1> %c to i24
  ret i24 %m
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
attributes #1 = { nounwind }
