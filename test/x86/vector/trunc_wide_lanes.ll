target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @trunc_i128_lanes(ptr %out, ptr %in) #0 {
  %wide = load <4 x i128>, ptr %in, align 8
  %narrow = trunc <4 x i128> %wide to <4 x i64>
  store <4 x i64> %narrow, ptr %out, align 8
  ret void
}
attributes #0 = { "target-features"="+avx2" }

define void @zext_i64_lanes(ptr %out, ptr %in) #0 {
  %narrow = load <4 x i64>, ptr %in, align 8
  %wide = zext <4 x i64> %narrow to <4 x i128>
  store <4 x i128> %wide, ptr %out, align 8
  ret void
}

define void @sext_i64_lanes(ptr %out, ptr %in) #0 {
  %narrow = load <4 x i64>, ptr %in, align 8
  %wide = sext <4 x i64> %narrow to <4 x i128>
  store <4 x i128> %wide, ptr %out, align 8
  ret void
}
