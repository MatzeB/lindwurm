define void @dot_sse2(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %x0 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %x0w = sext <4 x i16> %x0 to <4 x i32>
  %x1 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %x1w = sext <4 x i16> %x1 to <4 x i32>
  %y0 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %y0w = sext <4 x i16> %y0 to <4 x i32>
  %y1 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %y1w = sext <4 x i16> %y1 to <4 x i32>
  %even = mul <4 x i32> %x0w, %y0w
  %odd = mul <4 x i32> %x1w, %y1w
  %sum = add <4 x i32> %even, %odd
  store <4 x i32> %sum, ptr %out, align 1
  ret void
}

define void @dot_avx2(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %x0 = shufflevector <16 x i16> %x, <16 x i16> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %x0w = sext <8 x i16> %x0 to <8 x i32>
  %x1 = shufflevector <16 x i16> %x, <16 x i16> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %x1w = sext <8 x i16> %x1 to <8 x i32>
  %y0 = shufflevector <16 x i16> %y, <16 x i16> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %y0w = sext <8 x i16> %y0 to <8 x i32>
  %y1 = shufflevector <16 x i16> %y, <16 x i16> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %y1w = sext <8 x i16> %y1 to <8 x i32>
  %even = mul <8 x i32> %x0w, %y0w
  %odd = mul <8 x i32> %x1w, %y1w
  %sum = add <8 x i32> %even, %odd
  store <8 x i32> %sum, ptr %out, align 1
  ret void
}

define void @dot_commuted(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %x0 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %x0w = sext <4 x i16> %x0 to <4 x i32>
  %x1 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %x1w = sext <4 x i16> %x1 to <4 x i32>
  %y0 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %y0w = sext <4 x i16> %y0 to <4 x i32>
  %y1 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %y1w = sext <4 x i16> %y1 to <4 x i32>
  %even = mul <4 x i32> %x0w, %y0w
  %odd = mul <4 x i32> %y1w, %x1w
  %sum = add <4 x i32> %odd, %even
  store <4 x i32> %sum, ptr %out, align 1
  ret void
}

define void @dot_unsigned(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %x0 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %x0w = zext <4 x i16> %x0 to <4 x i32>
  %x1 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %x1w = zext <4 x i16> %x1 to <4 x i32>
  %y0 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %y0w = zext <4 x i16> %y0 to <4 x i32>
  %y1 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %y1w = zext <4 x i16> %y1 to <4 x i32>
  %even = mul <4 x i32> %x0w, %y0w
  %odd = mul <4 x i32> %x1w, %y1w
  %sum = add <4 x i32> %even, %odd
  store <4 x i32> %sum, ptr %out, align 1
  ret void
}

define void @dot_bad_lanes(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %x0 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %x0w = sext <4 x i16> %x0 to <4 x i32>
  %x1 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %x1w = sext <4 x i16> %x1 to <4 x i32>
  %y0 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %y0w = sext <4 x i16> %y0 to <4 x i32>
  %y1 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 6>
  %y1w = sext <4 x i16> %y1 to <4 x i32>
  %even = mul <4 x i32> %x0w, %y0w
  %odd = mul <4 x i32> %x1w, %y1w
  %sum = add <4 x i32> %even, %odd
  store <4 x i32> %sum, ptr %out, align 1
  ret void
}

define void @dot_split(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <16 x i16>, ptr %a, align 1
  %y = load <16 x i16>, ptr %b, align 1
  %x0 = shufflevector <16 x i16> %x, <16 x i16> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %x0w = sext <8 x i16> %x0 to <8 x i32>
  %x1 = shufflevector <16 x i16> %x, <16 x i16> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %x1w = sext <8 x i16> %x1 to <8 x i32>
  %y0 = shufflevector <16 x i16> %y, <16 x i16> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %y0w = sext <8 x i16> %y0 to <8 x i32>
  %y1 = shufflevector <16 x i16> %y, <16 x i16> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %y1w = sext <8 x i16> %y1 to <8 x i32>
  %even = mul <8 x i32> %x0w, %y0w
  %odd = mul <8 x i32> %x1w, %y1w
  %sum = add <8 x i32> %even, %odd
  store <8 x i32> %sum, ptr %out, align 1
  ret void
}

define void @dot_escaping(ptr %a, ptr %b, ptr %out, ptr %extra) #0 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %x0 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %x0w = sext <4 x i16> %x0 to <4 x i32>
  %x1 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %x1w = sext <4 x i16> %x1 to <4 x i32>
  %y0 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %y0w = sext <4 x i16> %y0 to <4 x i32>
  %y1 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %y1w = sext <4 x i16> %y1 to <4 x i32>
  %even = mul <4 x i32> %x0w, %y0w
  %odd = mul <4 x i32> %x1w, %y1w
  %sum = add <4 x i32> %even, %odd
  store <4 x i32> %sum, ptr %out, align 1
  store <4 x i32> %even, ptr %extra, align 1
  ret void
}

attributes #0 = { "target-features"="+sse2,-sse4.1,-avx,-avx2" }

attributes #1 = { "target-features"="+avx2" }

define void @dot_sse2_aligned(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <8 x i16>, ptr %a, align 16
  %y = load <8 x i16>, ptr %b, align 16
  %x0 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %x0w = sext <4 x i16> %x0 to <4 x i32>
  %x1 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %x1w = sext <4 x i16> %x1 to <4 x i32>
  %y0 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %y0w = sext <4 x i16> %y0 to <4 x i32>
  %y1 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %y1w = sext <4 x i16> %y1 to <4 x i32>
  %even = mul <4 x i32> %x0w, %y0w
  %odd = mul <4 x i32> %x1w, %y1w
  %sum = add <4 x i32> %even, %odd
  store <4 x i32> %sum, ptr %out, align 16
  ret void
}


define void @dot_avx128(ptr %a, ptr %b, ptr %out) #1 {
  %x = load <8 x i16>, ptr %a, align 1
  %y = load <8 x i16>, ptr %b, align 1
  %x0 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %x0w = sext <4 x i16> %x0 to <4 x i32>
  %x1 = shufflevector <8 x i16> %x, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %x1w = sext <4 x i16> %x1 to <4 x i32>
  %y0 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 0, i32 2, i32 4, i32 6>
  %y0w = sext <4 x i16> %y0 to <4 x i32>
  %y1 = shufflevector <8 x i16> %y, <8 x i16> poison, <4 x i32> <i32 1, i32 3, i32 5, i32 7>
  %y1w = sext <4 x i16> %y1 to <4 x i32>
  %even = mul <4 x i32> %x0w, %y0w
  %odd = mul <4 x i32> %x1w, %y1w
  %sum = add <4 x i32> %even, %odd
  store <4 x i32> %sum, ptr %out, align 1
  ret void
}

