target triple = "x86_64-unknown-linux-gnu"

define void @xmm_lshr(ptr %in, ptr %out) #0 {
  %source = load <4 x i16>, ptr %in, align 1
  %shifted = lshr <4 x i16> %source, <i16 12, i16 8, i16 4, i16 0>
  store <4 x i16> %shifted, ptr %out, align 1
  ret void
}

define void @xmm_shl(ptr %in, ptr %out) #0 {
  %source = load <4 x i16>, ptr %in, align 1
  %shifted = shl <4 x i16> %source, <i16 12, i16 8, i16 4, i16 0>
  store <4 x i16> %shifted, ptr %out, align 1
  ret void
}

define void @ymm_lshr(ptr %in, ptr %out) #0 {
  %source = load <16 x i16>, ptr %in, align 1
  %shifted = lshr <16 x i16> %source, <i16 1, i16 2, i16 3, i16 4, i16 5, i16 6, i16 7, i16 8, i16 0, i16 9, i16 10, i16 11, i16 12, i16 13, i16 14, i16 15>
  store <16 x i16> %shifted, ptr %out, align 1
  ret void
}

define void @ymm_shl(ptr %in, ptr %out) #0 {
  %source = load <16 x i16>, ptr %in, align 1
  %shifted = shl <16 x i16> %source, <i16 1, i16 2, i16 3, i16 4, i16 5, i16 6, i16 7, i16 8, i16 0, i16 9, i16 10, i16 11, i16 12, i16 13, i16 14, i16 15>
  store <16 x i16> %shifted, ptr %out, align 1
  ret void
}

define void @bw_lshr(ptr %in, ptr %out) #1 {
  %source = load <8 x i16>, ptr %in, align 1
  %shifted = lshr <8 x i16> %source, <i16 12, i16 8, i16 4, i16 0, i16 2, i16 6, i16 15, i16 1>
  store <8 x i16> %shifted, ptr %out, align 1
  ret void
}

define void @bw_shl(ptr %in, ptr %out) #1 {
  %source = load <8 x i16>, ptr %in, align 1
  %shifted = shl <8 x i16> %source, <i16 12, i16 8, i16 4, i16 0, i16 2, i16 6, i16 15, i16 1>
  store <8 x i16> %shifted, ptr %out, align 1
  ret void
}

attributes #0 = { "target-cpu"="haswell" }
attributes #1 = { "target-cpu"="znver4" }
