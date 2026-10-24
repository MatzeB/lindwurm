; Compare masks narrowed to the lanes of the data they select, as TSVC s331
; selects dword indices under qword compares: the mask lanes are all copies
; of the sign bit, so a signed saturating pack narrows them exactly, without
; first moving the low dwords together or shifting the retained bits up and
; back (LLVM's truncateVectorWithPACKSS). Dwords pack as they are when their
; values fit in words, as after an arithmetic shift right by 16; by 15 they
; are shifted first. Two such truncations put together are one pack of
; both sources, and a select of dword or qword lanes blends with `blendvps`
; or `blendvpd`, as LLVM selects them.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Qword masks for dword data: vextracti128, vpackssdw.
define void @lt_pd_dwords(ptr %a, ptr %x, ptr %y, ptr %o) #0 {
  %va = load <4 x double>, ptr %a, align 32
  %vx = load <4 x i32>, ptr %x, align 16
  %vy = load <4 x i32>, ptr %y, align 16
  %c = fcmp olt <4 x double> %va, zeroinitializer
  %s = select <4 x i1> %c, <4 x i32> %vx, <4 x i32> %vy
  store <4 x i32> %s, ptr %o, align 16
  ret void
}

; Qword masks for word data: a second vpackssdw, no shifts.
define void @lt_pd_words(ptr %a, ptr %x, ptr %y, ptr %o) #0 {
  %va = load <4 x double>, ptr %a, align 32
  %vx = load <4 x i16>, ptr %x, align 8
  %vy = load <4 x i16>, ptr %y, align 8
  %c = fcmp olt <4 x double> %va, zeroinitializer
  %s = select <4 x i1> %c, <4 x i16> %vx, <4 x i16> %vy
  store <4 x i16> %s, ptr %o, align 8
  ret void
}

; Dword masks for word data in YMM: no vpslld/vpsrad before the pack.
define void @lt_ps_words(ptr %a, ptr %x, ptr %y, ptr %o) #0 {
  %va = load <8 x float>, ptr %a, align 32
  %vx = load <8 x i16>, ptr %x, align 16
  %vy = load <8 x i16>, ptr %y, align 16
  %c = fcmp olt <8 x float> %va, zeroinitializer
  %s = select <8 x i1> %c, <8 x i16> %vx, <8 x i16> %vy
  store <8 x i16> %s, ptr %o, align 16
  ret void
}

; The same in XMM without AVX: packssdw alone.
define void @lt_ps_words_sse(ptr %a, ptr %x, ptr %y, ptr %o) #1 {
  %va = load <4 x float>, ptr %a, align 16
  %vx = load <4 x i16>, ptr %x, align 8
  %vy = load <4 x i16>, ptr %y, align 8
  %c = fcmp olt <4 x float> %va, zeroinitializer
  %s = select <4 x i1> %c, <4 x i16> %vx, <4 x i16> %vy
  store <4 x i16> %s, ptr %o, align 8
  ret void
}

; Qword masks for qword data: vblendvpd.
define void @lt_pd_qwords(ptr %a, ptr %x, ptr %y, ptr %o) #0 {
  %va = load <4 x double>, ptr %a, align 32
  %vx = load <4 x i64>, ptr %x, align 32
  %vy = load <4 x i64>, ptr %y, align 32
  %c = fcmp olt <4 x double> %va, zeroinitializer
  %s = select <4 x i1> %c, <4 x i64> %vx, <4 x i64> %vy
  store <4 x i64> %s, ptr %o, align 32
  ret void
}

; Dword masks for words in two XMM pieces without AVX: one packssdw of both
; pieces' masks, then pblendvb.
define void @lt_ps_words_pieces(ptr %a, ptr %x, ptr %y, ptr %o) #2 {
  %va = load <8 x float>, ptr %a, align 32
  %vx = load <8 x i16>, ptr %x, align 16
  %vy = load <8 x i16>, ptr %y, align 16
  %c = fcmp olt <8 x float> %va, zeroinitializer
  %s = select <8 x i1> %c, <8 x i16> %vx, <8 x i16> %vy
  store <8 x i16> %s, ptr %o, align 16
  ret void
}

; 17 sign bits: each dword's value fits in a word, vpackssdw is exact.
define void @high_words(ptr %a, ptr %o) #0 {
  %v = load <8 x i32>, ptr %a, align 32
  %h = ashr <8 x i32> %v, splat (i32 16)
  %t = trunc <8 x i32> %h to <8 x i16>
  store <8 x i16> %t, ptr %o, align 16
  ret void
}

; 16 sign bits: a pack would saturate 65535, so the low words are shifted
; up and back first.
define void @high_bits17(ptr %a, ptr %o) #0 {
  %v = load <8 x i32>, ptr %a, align 32
  %h = ashr <8 x i32> %v, splat (i32 15)
  %t = trunc <8 x i32> %h to <8 x i16>
  store <8 x i16> %t, ptr %o, align 16
  ret void
}

attributes #0 = { nounwind "target-cpu"="haswell" }
attributes #1 = { nounwind "target-cpu"="x86-64" }
attributes #2 = { nounwind "target-cpu"="x86-64-v2" }
