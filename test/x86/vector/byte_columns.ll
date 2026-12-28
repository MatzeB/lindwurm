; Assemble words from byte columns of one vector before type legalization.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define <4 x i32> @reverse_words(<16 x i8> %x, <16 x i8> %y, ptr %p) #0 {
  %s0 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 3, i32 7, i32 11, i32 15>
  %z0 = zext <4 x i8> %s0 to <4 x i32>
  %s1 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 2, i32 6, i32 10, i32 14>
  %z1 = zext <4 x i8> %s1 to <4 x i32>
  %h1 = shl <4 x i32> %z1, splat (i32 8)
  %r1 = or <4 x i32> %z0, %h1
  %s2 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %z2 = zext <4 x i8> %s2 to <4 x i32>
  %h2 = shl <4 x i32> %z2, splat (i32 16)
  %r2 = or <4 x i32> %r1, %h2
  %s3 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 0, i32 4, i32 8, i32 12>
  %z3 = zext <4 x i8> %s3 to <4 x i32>
  %h3 = shl <4 x i32> %z3, splat (i32 24)
  %r3 = or <4 x i32> %r2, %h3
  ret <4 x i32> %r3
}

define <4 x i32> @zero_bytes(<16 x i8> %x, <16 x i8> %y, ptr %p) #0 {
  %s0 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 0, i32 4, i32 8, i32 12>
  %z0 = zext <4 x i8> %s0 to <4 x i32>
  %s2 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 3, i32 7, i32 11, i32 15>
  %z2 = zext <4 x i8> %s2 to <4 x i32>
  %h2 = shl <4 x i32> %z2, splat (i32 16)
  %r2 = or <4 x i32> %z0, %h2
  ret <4 x i32> %r2
}

define <4 x i32> @duplicate(<16 x i8> %x, <16 x i8> %y, ptr %p) #0 {
  %s0 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %z0 = zext <4 x i8> %s0 to <4 x i32>
  %s1 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %z1 = zext <4 x i8> %s1 to <4 x i32>
  %h1 = shl <4 x i32> %z1, splat (i32 8)
  %r1 = or <4 x i32> %z0, %h1
  ret <4 x i32> %r1
}

define <4 x i32> @shared(<16 x i8> %x, <16 x i8> %y, ptr %p) #0 {
  %s0 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 0, i32 4, i32 8, i32 12>
  %z0 = zext <4 x i8> %s0 to <4 x i32>
  %s1 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %z1 = zext <4 x i8> %s1 to <4 x i32>
  %h1 = shl <4 x i32> %z1, splat (i32 8)
  store <4 x i32> %h1, ptr %p, align 1
  %r1 = or <4 x i32> %z0, %h1
  ret <4 x i32> %r1
}

define <4 x i32> @two_sources(<16 x i8> %x, <16 x i8> %y, ptr %p) #0 {
  %s0 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 0, i32 4, i32 8, i32 12>
  %z0 = zext <4 x i8> %s0 to <4 x i32>
  %s1 = shufflevector <16 x i8> %y, <16 x i8> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %z1 = zext <4 x i8> %s1 to <4 x i32>
  %h1 = shl <4 x i32> %z1, splat (i32 8)
  %r1 = or <4 x i32> %z0, %h1
  ret <4 x i32> %r1
}

define <4 x i32> @without_ssse3(<16 x i8> %x, <16 x i8> %y, ptr %p) #1 {
  %s0 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 1, i32 5, i32 9, i32 13>
  %z0 = zext <4 x i8> %s0 to <4 x i32>
  %s1 = shufflevector <16 x i8> %x, <16 x i8> poison, <4 x i32> <i32 2, i32 6, i32 10, i32 14>
  %z1 = zext <4 x i8> %s1 to <4 x i32>
  %h1 = shl <4 x i32> %z1, splat (i32 8)
  %r1 = or <4 x i32> %z0, %h1
  ret <4 x i32> %r1
}

; The shift drops every byte of %b. It may be an argument, a pure
; operation, or a call whose effect on memory must remain.
declare <16 x i8> @record(ptr, <16 x i8>)
define <8 x i16> @arg(<16 x i8> %a, <16 x i8> %b) #0 {
  %a0 = shufflevector <16 x i8> %a, <16 x i8> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %b0 = shufflevector <16 x i8> %b, <16 x i8> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %a1 = shufflevector <16 x i8> %a, <16 x i8> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %za = zext <8 x i8> %a0 to <8 x i16>
  %zb = zext <8 x i8> %b0 to <8 x i16>
  %z1 = zext <8 x i8> %a1 to <8 x i16>
  %hb = shl <8 x i16> %zb, splat (i16 8)
  %ab = or <8 x i16> %za, %hb
  %up = shl <8 x i16> %ab, splat (i16 8)
  %r = or <8 x i16> %up, %z1
  ret <8 x i16> %r
}

define <8 x i16> @op(<16 x i8> %a, <16 x i8> %c, <16 x i8> %d) #0 {
  %b = mul <16 x i8> %c, %d
  %a0 = shufflevector <16 x i8> %a, <16 x i8> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %b0 = shufflevector <16 x i8> %b, <16 x i8> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %a1 = shufflevector <16 x i8> %a, <16 x i8> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %za = zext <8 x i8> %a0 to <8 x i16>
  %zb = zext <8 x i8> %b0 to <8 x i16>
  %z1 = zext <8 x i8> %a1 to <8 x i16>
  %hb = shl <8 x i16> %zb, splat (i16 8)
  %ab = or <8 x i16> %za, %hb
  %up = shl <8 x i16> %ab, splat (i16 8)
  %r = or <8 x i16> %up, %z1
  ret <8 x i16> %r
}

define <8 x i16> @drop_call(<16 x i8> %a, <16 x i8> %c, ptr %out) #0 {
  %b = call <16 x i8> @record(ptr %out, <16 x i8> %c)
  %a0 = shufflevector <16 x i8> %a, <16 x i8> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %b0 = shufflevector <16 x i8> %b, <16 x i8> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %a1 = shufflevector <16 x i8> %a, <16 x i8> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %za = zext <8 x i8> %a0 to <8 x i16>
  %zb = zext <8 x i8> %b0 to <8 x i16>
  %z1 = zext <8 x i8> %a1 to <8 x i16>
  %hb = shl <8 x i16> %zb, splat (i16 8)
  %ab = or <8 x i16> %za, %hb
  %up = shl <8 x i16> %ab, splat (i16 8)
  %r = or <8 x i16> %up, %z1
  ret <8 x i16> %r
}

; Discard the same bytes by truncation. The extra use of the input
; must survive and must not prevent the shuffle.
define <8 x i16> @drop_shared(<16 x i8> %a, <16 x i8> %c, ptr %out) #0 {
  %b = xor <16 x i8> %a, %c
  store <16 x i8> %b, ptr %out, align 1
  %a0 = shufflevector <16 x i8> %a, <16 x i8> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %b0 = shufflevector <16 x i8> %b, <16 x i8> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %a1 = shufflevector <16 x i8> %a, <16 x i8> poison, <8 x i32> <i32 1, i32 3, i32 5, i32 7, i32 9, i32 11, i32 13, i32 15>
  %za = zext <8 x i8> %a0 to <8 x i16>
  %zb = zext <8 x i8> %b0 to <8 x i16>
  %z1 = zext <8 x i8> %a1 to <8 x i16>
  %hb = shl <8 x i16> %zb, splat (i16 8)
  %ab = or <8 x i16> %za, %hb
  %lo = trunc <8 x i16> %ab to <8 x i8>
  %wide = zext <8 x i8> %lo to <8 x i16>
  %up = shl <8 x i16> %wide, splat (i16 8)
  %r = or <8 x i16> %up, %z1
  ret <8 x i16> %r
}

attributes #0 = { "target-features"="+ssse3,+sse4.1" }
attributes #1 = { "target-cpu"="x86-64" "target-features"="-ssse3" }
