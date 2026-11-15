target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @signed_pair(ptr %in, ptr %out, ptr %whole) #0 {
  %v = load <2 x i32>, ptr %in, align 1
  %a = extractelement <2 x i32> %v, i32 0
  %x = sext i32 %a to i64
  %b = extractelement <2 x i32> %v, i32 1
  %y = sext i32 %b to i64
  store i64 %x, ptr %out, align 1
  %q = getelementptr i64, ptr %out, i64 1
  store i64 %y, ptr %q, align 1
  store <2 x i32> %v, ptr %whole, align 1
  ret void
}
define i64 @single_high(ptr %in) #0 {
  %v = load <2 x i32>, ptr %in, align 1
  %a = extractelement <2 x i32> %v, i32 1
  %x = sext i32 %a to i64
  ret i64 %x
}
define i64 @unsigned_pair(ptr %in) #0 {
  %v = load <2 x i32>, ptr %in, align 1
  %a = extractelement <2 x i32> %v, i32 0
  %b = extractelement <2 x i32> %v, i32 1
  %x = zext i32 %a to i64
  %y = zext i32 %b to i64
  %sum = add i64 %x, %y
  ret i64 %sum
}
define i64 @extra_lane_use(ptr %in, ptr %out) #0 {
  %v = load <2 x i32>, ptr %in, align 1
  %a = extractelement <2 x i32> %v, i32 0
  %b = extractelement <2 x i32> %v, i32 1
  %x = sext i32 %a to i64
  %y = sext i32 %b to i64
  store i32 %a, ptr %out, align 1
  %sum = add i64 %x, %y
  ret i64 %sum
}
attributes #0 = { "target-features"="+avx2" }

; A pair that is computed, not loaded: its lanes have no bytes in memory to
; load on their own (isel/extracted_lanes.py), and the two extensions share
; one transfer of the pair to a general register.
define void @signed_pair_sum(ptr %a, ptr %b, ptr %out) #0 {
  %va = load <2 x i32>, ptr %a, align 1
  %vb = load <2 x i32>, ptr %b, align 1
  %v = add <2 x i32> %va, %vb
  %lo = extractelement <2 x i32> %v, i32 0
  %x = sext i32 %lo to i64
  %hi = extractelement <2 x i32> %v, i32 1
  %y = sext i32 %hi to i64
  store i64 %x, ptr %out, align 1
  %q = getelementptr i64, ptr %out, i64 1
  store i64 %y, ptr %q, align 1
  ret void
}
