target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @square2(ptr %p, ptr %out) #0 {
  %v = load <2 x i64>, ptr %p, align 1
  %square = mul <2 x i64> %v, %v
  %narrow = trunc <2 x i64> %square to <2 x i32>
  store <2 x i32> %narrow, ptr %out, align 1
  ret void
}

define void @square4(ptr %p, ptr %out) #1 {
  %v = load <4 x i64>, ptr %p, align 1
  %square = mul <4 x i64> %v, %v
  %narrow = trunc <4 x i64> %square to <4 x i32>
  store <4 x i32> %narrow, ptr %out, align 1
  ret void
}

define void @square8(ptr %p, ptr %out) #2 {
  %v = load <8 x i64>, ptr %p, align 1
  %square = mul <8 x i64> %v, %v
  %narrow = trunc <8 x i64> %square to <8 x i32>
  store <8 x i32> %narrow, ptr %out, align 1
  ret void
}

; Both truncation users must retain their values, and narrow overflow flags
; cannot inherit a promise made about the qword product.
define void @square_users(ptr %p, ptr %a, ptr %b) #1 {
  %v = load <4 x i64>, ptr %p, align 1
  %square = mul nuw nsw <4 x i64> %v, %v
  %first = trunc <4 x i64> %square to <4 x i32>
  %second = trunc <4 x i64> %square to <4 x i32>
  store <4 x i32> %first, ptr %a, align 1
  store <4 x i32> %second, ptr %b, align 1
  ret void
}

; A non-truncating use prevents narrowing the shared square.
define void @square_full_use(ptr %p, ptr %a, ptr %b) #1 {
  %v = load <4 x i64>, ptr %p, align 1
  %square = mul <4 x i64> %v, %v
  %narrow = trunc <4 x i64> %square to <4 x i32>
  store <4 x i32> %narrow, ptr %a, align 1
  store <4 x i64> %square, ptr %b, align 1
  ret void
}

attributes #0 = { "target-features"="+sse2,-sse4.1,-avx,-avx2" }
attributes #1 = { "target-features"="+sse4.1,-avx,-avx2" }
attributes #2 = { "target-features"="+avx2" }
