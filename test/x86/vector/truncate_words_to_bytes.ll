target triple = "x86_64-unknown-linux-gnu"

define void @narrow_xmm(ptr %in, ptr %out) #0 {
  %source = load <8 x i16>, ptr %in, align 1
  %bytes = trunc <8 x i16> %source to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @narrow_ymm(ptr %in, ptr %out) #0 {
  %source = load <16 x i16>, ptr %in, align 1
  %bytes = trunc <16 x i16> %source to <16 x i8>
  store <16 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @narrow_bw(ptr %in, ptr %out) #1 {
  %source = load <16 x i16>, ptr %in, align 1
  %bytes = trunc <16 x i16> %source to <16 x i8>
  store <16 x i8> %bytes, ptr %out, align 1
  ret void
}

define void @narrow_unsigned(ptr %in, ptr %out) #0 {
  %source = load <8 x i16>, ptr %in, align 1
  %masked = lshr <8 x i16> %source, splat (i16 8)
  %bytes = trunc <8 x i16> %masked to <8 x i8>
  store <8 x i8> %bytes, ptr %out, align 1
  ret void
}

attributes #0 = { "target-cpu"="haswell" }
attributes #1 = { "target-cpu"="znver5" }
