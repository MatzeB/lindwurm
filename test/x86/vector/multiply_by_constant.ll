; Dword products by constants that are a shift and an add or subtract.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define <4 x i32> @by_3(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 3)
  ret <4 x i32> %y
}

define <4 x i32> @by_5(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 5)
  ret <4 x i32> %y
}

define <4 x i32> @by_7(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 7)
  ret <4 x i32> %y
}

define <4 x i32> @by_minus_3(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 -3)
  ret <4 x i32> %y
}

define <4 x i32> @by_minus_7(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 -7)
  ret <4 x i32> %y
}

define <4 x i32> @by_10(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 10)
  ret <4 x i32> %y
}

define <4 x i32> @by_12(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 12)
  ret <4 x i32> %y
}

define <4 x i32> @by_minus_12(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 -12)
  ret <4 x i32> %y
}

define <4 x i32> @by_minus_5(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 -5)
  ret <4 x i32> %y
}

define <4 x i32> @by_100(<4 x i32> %x) #0 {
  %y = mul <4 x i32> %x, splat (i32 100)
  ret <4 x i32> %y
}

; fbgemm's index computation: the other lanes of the register are undefined.
define <2 x i32> @short_by_3(<2 x i32> %x) #0 {
  %y = mul <2 x i32> %x, splat (i32 3)
  ret <2 x i32> %y
}

define <16 x i32> @wide_by_5(<16 x i32> %x) #0 {
  %y = mul <16 x i32> %x, splat (i32 5)
  ret <16 x i32> %y
}

; Two vector shifts per cycle pay for the third instruction.
define <4 x i32> @skylake_by_10(<4 x i32> %x) #1 {
  %y = mul <4 x i32> %x, splat (i32 10)
  ret <4 x i32> %y
}

define <4 x i32> @skylake_minus_12(<4 x i32> %x) #1 {
  %y = mul <4 x i32> %x, splat (i32 -12)
  ret <4 x i32> %y
}

define <4 x i32> @skylake_by_100(<4 x i32> %x) #1 {
  %y = mul <4 x i32> %x, splat (i32 100)
  ret <4 x i32> %y
}

; Without PMULLD.
define <4 x i32> @sse2_by_10(<4 x i32> %x) #2 {
  %y = mul <4 x i32> %x, splat (i32 10)
  ret <4 x i32> %y
}

attributes #0 = { nounwind "target-cpu"="znver5" }
attributes #1 = { nounwind "target-cpu"="skylake-avx512" }
attributes #2 = { nounwind "target-cpu"="x86-64" }
