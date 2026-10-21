; Truncations and extensions of vectors of odd lane counts. A <5 x i32>
; splits into four lanes and one, while its truncation to <5 x i16> widens
; to one <8 x i16> piece: the chunk of lanes 4 to 7 reaches past the short
; last piece into lanes no piece holds, beyond the vector's end, which the
; chunk leaves undefined (`_subvector()` in isel/vector_legalize.py). An
; extension of a loaded <3 x i8> loads its chunks on their own only where
; they end within the vector; a pmovzx that reads its lanes from memory
; takes as many bytes as the register's lanes need, so a load of fewer
; stays a load (`_extend_load()` in x86/isel/_isel_vectors.py).
; odd_casts_lanes.ll has many more for the runtime check.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @trunc_5xi32_i16(ptr %p, ptr %o) #0 {
  %x = load <5 x i32>, ptr %p, align 1
  %r = trunc <5 x i32> %x to <5 x i16>
  store <5 x i16> %r, ptr %o, align 1
  ret void
}

define void @trunc_9xi16_i8(ptr %p, ptr %o) #0 {
  %x = load <9 x i16>, ptr %p, align 1
  %r = trunc <9 x i16> %x to <9 x i8>
  store <9 x i8> %r, ptr %o, align 1
  ret void
}

define void @trunc_7xi64_i32(ptr %p, ptr %o) #1 {
  %x = load <7 x i64>, ptr %p, align 1
  %r = trunc <7 x i64> %x to <7 x i32>
  store <7 x i32> %r, ptr %o, align 1
  ret void
}

define void @sext_3xi8_i32(ptr %p, ptr %o) #0 {
  %x = load <3 x i8>, ptr %p, align 1
  %r = sext <3 x i8> %x to <3 x i32>
  store <3 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_6xi16_i32(ptr %p, ptr %o) #1 {
  %x = load <6 x i16>, ptr %p, align 1
  %r = zext <6 x i16> %x to <6 x i32>
  store <6 x i32> %r, ptr %o, align 1
  ret void
}

define void @zext_2xi16_i32(ptr %p, ptr %o) #1 {
  %x = load <2 x i16>, ptr %p, align 1
  %r = zext <2 x i16> %x to <2 x i32>
  store <2 x i32> %r, ptr %o, align 1
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64" }
attributes #1 = { nounwind "target-cpu"="x86-64-v3" }
