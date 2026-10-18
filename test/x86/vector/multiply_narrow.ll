define void @qmul_signed2(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <2 x i32>, ptr %a, align 1
  %y = load <2 x i32>, ptr %b, align 1
  %aw = sext <2 x i32> %x to <2 x i64>
  %bw = sext <2 x i32> %y to <2 x i64>
  %r = mul <2 x i64> %aw, %bw
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @qmul_signed4(ptr %a, ptr %b, ptr %out) #2 {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %aw = sext <4 x i32> %x to <4 x i64>
  %bw = sext <4 x i32> %y to <4 x i64>
  %r = mul <4 x i64> %aw, %bw
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @qmul_unsigned2(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <2 x i32>, ptr %a, align 1
  %y = load <2 x i32>, ptr %b, align 1
  %aw = zext <2 x i32> %x to <2 x i64>
  %bw = zext <2 x i32> %y to <2 x i64>
  %r = mul <2 x i64> %aw, %bw
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @qmul_unsigned4(ptr %a, ptr %b, ptr %out) #2 {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %aw = zext <4 x i32> %x to <4 x i64>
  %bw = zext <4 x i32> %y to <4 x i64>
  %r = mul <4 x i64> %aw, %bw
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

define void @qmul_signed_sse2(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <2 x i32>, ptr %a, align 1
  %y = load <2 x i32>, ptr %b, align 1
  %aw = sext <2 x i32> %x to <2 x i64>
  %bw = sext <2 x i32> %y to <2 x i64>
  %r = mul <2 x i64> %aw, %bw
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @qmul_mixed(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <2 x i32>, ptr %a, align 1
  %y = load <2 x i32>, ptr %b, align 1
  %aw = sext <2 x i32> %x to <2 x i64>
  %bw = zext <2 x i32> %y to <2 x i64>
  %r = mul <2 x i64> %aw, %bw
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @qmul_full(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %r = mul <2 x i64> %x, %y
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @qmul_shift48(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %xs = ashr <2 x i64> %x, <i64 48, i64 48>
  %ys = ashr <2 x i64> %y, <i64 48, i64 48>
  %r = mul <2 x i64> %xs, %ys
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @qmul_shift31(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <2 x i64>, ptr %a, align 1
  %y = load <2 x i64>, ptr %b, align 1
  %xs = ashr <2 x i64> %x, <i64 31, i64 31>
  %ys = ashr <2 x i64> %y, <i64 31, i64 31>
  %r = mul <2 x i64> %xs, %ys
  store <2 x i64> %r, ptr %out, align 1
  ret void
}

define void @dmul_aligned(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <4 x i32>, ptr %a, align 16
  %y = load <4 x i32>, ptr %b, align 16
  %r = mul <4 x i32> %x, %y
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @dmul_unaligned(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = mul <4 x i32> %x, %y
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

define void @dmul_avx2(ptr %a, ptr %b, ptr %out) #2 {
  %x = load <8 x i32>, ptr %a, align 1
  %y = load <8 x i32>, ptr %b, align 1
  %r = mul <8 x i32> %x, %y
  store <8 x i32> %r, ptr %out, align 1
  ret void
}

define void @dmul_short(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <2 x i32>, ptr %a, align 16
  %y = load <2 x i32>, ptr %b, align 16
  %r = mul <2 x i32> %x, %y
  store <2 x i32> %r, ptr %out, align 1
  ret void
}

define void @dmul_volatile(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <4 x i32>, ptr %a, align 16
  %y = load volatile <4 x i32>, ptr %b, align 16
  %r = mul <4 x i32> %x, %y
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

attributes #0 = { "target-features"="+sse2,-sse4.1,-avx,-avx2" }

attributes #1 = { "target-features"="+sse4.1,-avx,-avx2" }

attributes #2 = { "target-features"="+avx2" }

define void @dmul_avx128(ptr %a, ptr %b, ptr %out) #2 {
  %x = load <4 x i32>, ptr %a, align 1
  %y = load <4 x i32>, ptr %b, align 1
  %r = mul <4 x i32> %x, %y
  store <4 x i32> %r, ptr %out, align 1
  ret void
}

