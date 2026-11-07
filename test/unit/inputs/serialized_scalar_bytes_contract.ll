target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"
define <2 x i8> @serialize16_increasing(i16 %x) #0 {
entry:
  %insert = insertelement <2 x i16> poison, i16 %x, i64 0
  %splat = shufflevector <2 x i16> %insert, <2 x i16> poison, <2 x i32> <i32 0, i32 0>
  %shift = lshr <2 x i16> %splat, <i16 0, i16 8>
  %bytes = trunc <2 x i16> %shift to <2 x i8>
  ret <2 x i8> %bytes
}

define <2 x i8> @serialize16_decreasing(i16 %x) #0 {
entry:
  %insert = insertelement <2 x i16> poison, i16 %x, i64 0
  %splat = shufflevector <2 x i16> %insert, <2 x i16> poison, <2 x i32> <i32 0, i32 0>
  %shift = lshr <2 x i16> %splat, <i16 8, i16 0>
  %bytes = trunc <2 x i16> %shift to <2 x i8>
  ret <2 x i8> %bytes
}

define <4 x i8> @serialize32_increasing(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @serialize32_decreasing(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 24, i32 16, i32 8, i32 0>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <8 x i8> @serialize64_increasing(i64 %x) #0 {
entry:
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> <i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <8 x i64> %splat, <i64 0, i64 8, i64 16, i64 24, i64 32, i64 40, i64 48, i64 56>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  ret <8 x i8> %bytes
}

define <8 x i8> @serialize64_decreasing(i64 %x) #0 {
entry:
  %insert = insertelement <8 x i64> poison, i64 %x, i64 0
  %splat = shufflevector <8 x i64> %insert, <8 x i64> poison, <8 x i32> <i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <8 x i64> %splat, <i64 56, i64 48, i64 40, i64 32, i64 24, i64 16, i64 8, i64 0>
  %bytes = trunc <8 x i64> %shift to <8 x i8>
  ret <8 x i8> %bytes
}

define <2 x i8> @source_promises(i16 %x) #0 {
entry:
  %insert = insertelement <2 x i16> poison, i16 %x, i64 0
  %splat = shufflevector <2 x i16> %insert, <2 x i16> poison, <2 x i32> <i32 0, i32 0>
  %shift = lshr exact <2 x i16> %splat, <i16 0, i16 8>
  %bytes = trunc nuw nsw <2 x i16> %shift to <2 x i8>
  ret <2 x i8> %bytes
}

define <4 x i8> @existing_freeze(i32 %x, ptr %chosen) #0 {
entry:
  %f = freeze i32 %x
  br label %body
body:
  %insert = insertelement <4 x i32> poison, i32 %f, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  store i32 %f, ptr %chosen, align 1
  ret <4 x i8> %bytes
}

define <4 x i8> @retained_readers(i32 %x, ptr %full, ptr %splat_out, ptr %bytes_out) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  store <4 x i32> %shift, ptr %full, align 1
  store <4 x i32> %splat, ptr %splat_out, align 1
  store <4 x i8> %bytes, ptr %bytes_out, align 1
  ret <4 x i8> %bytes
}

define <4 x i8> @nonzero_insert(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 2
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 2, i32 2, i32 2, i32 2>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @second_source(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 1
  %splat = shufflevector <4 x i32> poison, <4 x i32> %insert, <4 x i32> <i32 5, i32 5, i32 5, i32 5>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @undef_scalar(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 undef, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @poison_scalar(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 poison, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @repeated(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 16>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @permuted(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 16, i32 8, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <3 x i8> @incomplete(i32 %x) #0 {
entry:
  %insert = insertelement <3 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <3 x i32> %insert, <3 x i32> poison, <3 x i32> <i32 0, i32 0, i32 0>
  %shift = lshr <3 x i32> %splat, <i32 0, i32 8, i32 16>
  %bytes = trunc <3 x i32> %shift to <3 x i8>
  ret <3 x i8> %bytes
}

define <4 x i8> @undefined_count(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 undef, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @poison_count(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 poison, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @out_of_range(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 32>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @arithmetic_shift(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 0, i32 0>
  %shift = ashr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @undefined_lane(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 undef, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @poison_lane(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 poison, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @missing_scalar_lane(i32 %x) #0 {
entry:
  %insert = insertelement <4 x i32> poison, i32 %x, i64 0
  %splat = shufflevector <4 x i32> %insert, <4 x i32> poison, <4 x i32> <i32 0, i32 0, i32 1, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define <4 x i8> @different_scalars(i32 %x, i32 %y) #0 {
  %i = insertelement <4 x i32> poison, i32 %x, i64 0
  %j = insertelement <4 x i32> poison, i32 %y, i64 0
  %splat = shufflevector <4 x i32> %i, <4 x i32> %j, <4 x i32> <i32 0, i32 0, i32 4, i32 0>
  %shift = lshr <4 x i32> %splat, <i32 0, i32 8, i32 16, i32 24>
  %bytes = trunc <4 x i32> %shift to <4 x i8>
  ret <4 x i8> %bytes
}

define void @partial_store(i32 %x, ptr %out) #0 {
  %i = insertelement <3 x i32> poison, i32 %x, i64 0
  %v = shufflevector <3 x i32> %i, <3 x i32> poison, <3 x i32> zeroinitializer
  %s = lshr <3 x i32> %v, <i32 0, i32 8, i32 16>
  %r = trunc <3 x i32> %s to <3 x i8>
  store <3 x i8> %r, ptr %out, align 1
  ret void
}

define <vscale x 4 x i8> @scalable(i32 %x) #0 {
  %i = insertelement <vscale x 4 x i32> poison, i32 %x, i64 0
  %v = shufflevector <vscale x 4 x i32> %i, <vscale x 4 x i32> poison, <vscale x 4 x i32> zeroinitializer
  %s = lshr <vscale x 4 x i32> %v, zeroinitializer
  %r = trunc <vscale x 4 x i32> %s to <vscale x 4 x i8>
  ret <vscale x 4 x i8> %r
}

define <4 x i8> @incomplete_word(i64 %x) #0 {
  %i = insertelement <4 x i64> poison, i64 %x, i64 0
  %v = shufflevector <4 x i64> %i, <4 x i64> poison, <4 x i32> zeroinitializer
  %s = lshr <4 x i64> %v, <i64 0, i64 8, i64 16, i64 24>
  %r = trunc <4 x i64> %s to <4 x i8>
  ret <4 x i8> %r
}

attributes #0 = { "target-features"="+sse2,-avx,-avx2,-avx512f" }
