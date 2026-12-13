; Stores of single vector lanes (x86/isel/_isel_vectors.py,
; select_lane_store()): with SSE4.1 a lane other than the first goes to
; memory straight from its 128-bit half, as `extractps $k` for a float and
; `pextrb`/`pextrw`/`pextrd $k` for an integer, where it was shifted down
; first and stored with `movss`/`movd` (TSVC s128). A qword's second lane
; is `movhps`; the first lane of a half is stored by `movlps` or `movd`, not
; through a general register; a lane of the upper YMM half comes after
; `vextracti128`. Without SSE4.1 the shift stays.
; lane_stores_asm.mi holds the assembly; cg.lane_stores.t runs
; lane_stores_check.ll.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

define void @f32_lanes(<4 x float> %v, ptr %p) #0 {
  %e0 = extractelement <4 x float> %v, i64 0
  %e1 = extractelement <4 x float> %v, i64 1
  %e2 = extractelement <4 x float> %v, i64 2
  %e3 = extractelement <4 x float> %v, i64 3
  %p1 = getelementptr float, ptr %p, i64 3
  %p2 = getelementptr float, ptr %p, i64 1
  %p3 = getelementptr float, ptr %p, i64 2
  store float %e0, ptr %p
  store float %e1, ptr %p1
  store float %e2, ptr %p2
  store float %e3, ptr %p3
  ret void
}

; Lanes 5 and 6 of a YMM register are lanes 1 and 2 of its upper half.
define void @f32_upper(<8 x float> %v, ptr %p) #0 {
  %e5 = extractelement <8 x float> %v, i64 5
  %e6 = extractelement <8 x float> %v, i64 6
  %p1 = getelementptr float, ptr %p, i64 1
  store float %e5, ptr %p
  store float %e6, ptr %p1
  ret void
}

define void @i32_lane(<4 x i32> %v, ptr %p) #0 {
  %e = extractelement <4 x i32> %v, i64 3
  store i32 %e, ptr %p
  ret void
}

define void @i16_lane(<8 x i16> %v, ptr %p) #0 {
  %e = extractelement <8 x i16> %v, i64 5
  store i16 %e, ptr %p
  ret void
}

define void @i8_lane(<16 x i8> %v, ptr %p) #0 {
  %e = extractelement <16 x i8> %v, i64 9
  store i8 %e, ptr %p
  ret void
}

define void @i64_upper(<4 x i64> %v, ptr %p) #0 {
  %e = extractelement <4 x i64> %v, i64 3
  store i64 %e, ptr %p
  ret void
}

; The lane is read by the addition too, so it is extracted into a register
; once and stored from there.
define float @f32_shared(<4 x float> %v, ptr %p) #0 {
  %e = extractelement <4 x float> %v, i64 2
  store float %e, ptr %p
  %r = fadd float %e, 1.0
  ret float %r
}

; Without SSE4.1 there is no extractps: shift and movss.
define void @f32_sse2(<4 x float> %v, ptr %p) #1 {
  %e1 = extractelement <4 x float> %v, i64 1
  %e3 = extractelement <4 x float> %v, i64 3
  %p1 = getelementptr float, ptr %p, i64 1
  store float %e1, ptr %p
  store float %e3, ptr %p1
  ret void
}

; The first lane of each half: stored with no general register.
define void @first_lanes(<4 x i64> %q, <4 x i32> %d, ptr %p) #0 {
  %q2 = extractelement <4 x i64> %q, i64 2
  %d0 = extractelement <4 x i32> %d, i64 0
  %p8 = getelementptr i8, ptr %p, i64 8
  store i64 %q2, ptr %p
  store i32 %d0, ptr %p8
  ret void
}

define void @first_lanes_sse2(<2 x i64> %q, <4 x i32> %d, ptr %p) #1 {
  %q0 = extractelement <2 x i64> %q, i64 0
  %d0 = extractelement <4 x i32> %d, i64 0
  %p8 = getelementptr i8, ptr %p, i64 8
  store i64 %q0, ptr %p
  store i32 %d0, ptr %p8
  ret void
}

attributes #0 = { "target-cpu"="x86-64-v3" }
attributes #1 = { "target-cpu"="x86-64" }
