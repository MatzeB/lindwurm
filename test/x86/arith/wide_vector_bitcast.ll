target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"

define i64 @wide_shift_no_avx(ptr %p) "target-features"="-avx,-avx2" {
  %vector = load <4 x i64>, ptr %p, align 8
  %bits = bitcast <4 x i64> %vector to i256
  %shifted = lshr i256 %bits, 32
  %result = trunc i256 %shifted to i64
  ret i64 %result
}

define i64 @wide_shift_avx(ptr %p) "target-cpu"="haswell" {
  %vector = load <8 x i32>, ptr %p, align 8
  %bits = bitcast <8 x i32> %vector to i256
  %shifted = lshr i256 %bits, 32
  %result = trunc i256 %shifted to i64
  ret i64 %result
}

define void @wide_to_vector(ptr %p, i64 %x) {
  %low = zext i64 %x to i256
  %upper = shl i256 %low, 192
  %vector = bitcast i256 %upper to <4 x i64>
  store <4 x i64> %vector, ptr %p, align 8
  ret void
}

define i64 @upper_lane_i512(ptr %p) {
  %vector = load <8 x i64>, ptr %p, align 8
  %bits = bitcast <8 x i64> %vector to i512
  %shifted = lshr i512 %bits, 448
  %result = trunc i512 %shifted to i64
  ret i64 %result
}
