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

attributes #0 = { "target-features"="+ssse3,+sse4.1" }
attributes #1 = { "target-cpu"="x86-64" "target-features"="-ssse3" }
