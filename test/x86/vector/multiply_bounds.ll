; Qword products whose factors known bits bound to dwords: masks, sums of
; sign extensions, shifts and constants, as LLVM's combineMulToPMULDQ finds
; them. The feature string is replaced by cg.multiply_bounds.t.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; Both masked to unsigned dwords: one pmuludq (zstd HUF_compress_internal).
define void @masks(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i64>, ptr %a, align 1
  %y = load <4 x i64>, ptr %b, align 1
  %xm = and <4 x i64> %x, splat (i64 255)
  %ym = and <4 x i64> %y, splat (i64 4294967295)
  %r = mul <4 x i64> %xm, %ym
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

; A mask of 33 bits leaves the high dword: the full product.
define void @wide_mask(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i64>, ptr %a, align 1
  %y = load <4 x i64>, ptr %b, align 1
  %xm = and <4 x i64> %x, splat (i64 8589934591)
  %ym = and <4 x i64> %y, splat (i64 255)
  %r = mul <4 x i64> %xm, %ym
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

; A sum of word extensions times a negative constant: pmuldq with SSE4.1
; (gsm Gsm_RPE_Encoding).
define void @sum_constant(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i64>, ptr %a, align 1
  %y = load <4 x i64>, ptr %b, align 1
  %xw = trunc <4 x i64> %x to <4 x i16>
  %yw = trunc <4 x i64> %y to <4 x i16>
  %xs = sext <4 x i16> %xw to <4 x i64>
  %ys = sext <4 x i16> %yw to <4 x i64>
  %s = add <4 x i64> %xs, %ys
  %r = mul <4 x i64> %s, splat (i64 -374)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

; A sign extension in place, (x << 40) >> 40, and a logical shift by 33:
; both have more than 32 sign bits.
define void @shifts(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i64>, ptr %a, align 1
  %y = load <4 x i64>, ptr %b, align 1
  %xl = shl <4 x i64> %x, splat (i64 40)
  %xs = ashr <4 x i64> %xl, splat (i64 40)
  %ys = lshr <4 x i64> %y, splat (i64 33)
  %r = mul <4 x i64> %xs, %ys
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

; A masked word times a constant that fits an unsigned dword.
define void @mask_constant(ptr %a, ptr %b, ptr %out) #0 {
  %x = load <4 x i64>, ptr %a, align 1
  %xm = and <4 x i64> %x, splat (i64 65535)
  %r = mul <4 x i64> %xm, splat (i64 70000)
  store <4 x i64> %r, ptr %out, align 1
  ret void
}

attributes #0 = { nounwind "target-features"="+avx2" }
