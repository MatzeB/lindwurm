; Lanes taken out of ZMM registers one at a time: the low 128 bits are read
; in place, others from the quarter that vextracti32x4 takes out, and a lane
; that is stored goes to memory from there (vmovhps, vpextrd, vextractps).
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @store_qwords(ptr %in, ptr %out) #0 {
  %a = load <8 x i64>, ptr %in, align 1
  %v = add <8 x i64> %a, %a
  %e0 = extractelement <8 x i64> %v, i64 0
  %e1 = extractelement <8 x i64> %v, i64 1
  %e5 = extractelement <8 x i64> %v, i64 5
  %p1 = getelementptr i8, ptr %out, i64 24
  %p5 = getelementptr i8, ptr %out, i64 48
  store i64 %e0, ptr %out, align 8
  store i64 %e1, ptr %p1, align 8
  store i64 %e5, ptr %p5, align 8
  ret void
}

define void @store_dwords(ptr %in, ptr %out) #0 {
  %a = load <16 x i32>, ptr %in, align 1
  %v = add <16 x i32> %a, %a
  %e2 = extractelement <16 x i32> %v, i64 2
  %e15 = extractelement <16 x i32> %v, i64 15
  %p = getelementptr i8, ptr %out, i64 16
  store i32 %e2, ptr %out, align 4
  store i32 %e15, ptr %p, align 4
  ret void
}

define void @store_floats(ptr %in, ptr %out) #0 {
  %a = load <16 x float>, ptr %in, align 1
  %v = fadd <16 x float> %a, %a
  %e3 = extractelement <16 x float> %v, i64 3
  %e9 = extractelement <16 x float> %v, i64 9
  %p = getelementptr i8, ptr %out, i64 16
  store float %e3, ptr %out, align 4
  store float %e9, ptr %p, align 4
  ret void
}

define i64 @sum_low(ptr %in) #0 {
  %a = load <8 x i64>, ptr %in, align 1
  %v = add <8 x i64> %a, %a
  %e0 = extractelement <8 x i64> %v, i64 0
  %e1 = extractelement <8 x i64> %v, i64 1
  %s = add i64 %e0, %e1
  ret i64 %s
}

; The even qwords, each tested and stored in blocks of its own: every lane
; takes its chunk out again.
define void @predicated(ptr %in, ptr %out, i64 %bit) #0 {
entry:
  %w = load <16 x i64>, ptr %in, align 1
  %v = shufflevector <16 x i64> %w, <16 x i64> poison, <8 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14>
  %e0 = extractelement <8 x i64> %v, i64 0
  %t0 = and i64 %e0, %bit
  %c0 = icmp eq i64 %t0, 0
  br i1 %c0, label %store0, label %next1
store0:
  %s0 = extractelement <8 x i64> %v, i64 0
  store i64 %s0, ptr %out, align 8
  br label %next1
next1:
  %e3 = extractelement <8 x i64> %v, i64 3
  %t3 = and i64 %e3, %bit
  %c3 = icmp eq i64 %t3, 0
  br i1 %c3, label %store3, label %next2
store3:
  %s3 = extractelement <8 x i64> %v, i64 3
  %p3 = getelementptr i8, ptr %out, i64 24
  store i64 %s3, ptr %p3, align 8
  br label %next2
next2:
  %e5 = extractelement <8 x i64> %v, i64 5
  %t5 = and i64 %e5, %bit
  %c5 = icmp eq i64 %t5, 0
  br i1 %c5, label %store5, label %next3
store5:
  %s5 = extractelement <8 x i64> %v, i64 5
  %p5 = getelementptr i8, ptr %out, i64 40
  store i64 %s5, ptr %p5, align 8
  br label %next3
next3:
  %e6 = extractelement <8 x i64> %v, i64 6
  %t6 = and i64 %e6, %bit
  %c6 = icmp eq i64 %t6, 0
  br i1 %c6, label %store6, label %done
store6:
  %s6 = extractelement <8 x i64> %v, i64 6
  %p6 = getelementptr i8, ptr %out, i64 48
  store i64 %s6, ptr %p6, align 8
  br label %done
done:
  ret void
}

; The value lives in zmm16 to zmm31 across the assembly, and its low lanes
; are read there (vmovq %xmm16).
define i64 @extended(ptr %in, ptr %out) #0 {
  %a = load <8 x i64>, ptr %in, align 1
  %v = mul <8 x i64> %a, %a
  call void asm sideeffect "", "~{xmm0},~{xmm1},~{xmm2},~{xmm3},~{xmm4},~{xmm5},~{xmm6},~{xmm7},~{xmm8},~{xmm9},~{xmm10},~{xmm11},~{xmm12},~{xmm13},~{xmm14},~{xmm15}"()
  %e0 = extractelement <8 x i64> %v, i64 0
  %e1 = extractelement <8 x i64> %v, i64 1
  %e6 = extractelement <8 x i64> %v, i64 6
  store i64 %e1, ptr %out, align 8
  %s = add i64 %e0, %e6
  ret i64 %s
}

; The low 128 bits below others in a YMM register: vinserti128 reads the YMM
; register inside the ZMM one.
define void @join_zero(ptr %in, ptr %out) #0 {
  %a = load <8 x i64>, ptr %in, align 1
  %v = add <8 x i64> %a, %a
  %q = shufflevector <8 x i64> %v, <8 x i64> poison, <2 x i32> <i32 0, i32 1>
  %y = shufflevector <2 x i64> %q, <2 x i64> zeroinitializer, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  store <8 x i64> %v, ptr %out, align 1
  %p = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %y, ptr %p, align 1
  ret void
}

define void @join_other(ptr %in, ptr %out, <2 x i64> %m) #0 {
  %a = load <8 x i64>, ptr %in, align 1
  %v = add <8 x i64> %a, %a
  %q = shufflevector <8 x i64> %v, <8 x i64> poison, <2 x i32> <i32 0, i32 1>
  %y = shufflevector <2 x i64> %q, <2 x i64> %m, <4 x i32> <i32 0, i32 1, i32 2, i32 3>
  store <8 x i64> %v, ptr %out, align 1
  %p = getelementptr i8, ptr %out, i64 64
  store <4 x i64> %y, ptr %p, align 1
  ret void
}

; Lane 0 blended into a YMM value: vblendpd reads the YMM register as well.
define void @blend_low(ptr %in, ptr %out, <4 x double> %m) #0 {
  %a = load <8 x double>, ptr %in, align 1
  %v = fadd <8 x double> %a, %a
  %e = extractelement <8 x double> %v, i64 0
  %y = insertelement <4 x double> %m, double %e, i64 0
  store <8 x double> %v, ptr %out, align 1
  %p = getelementptr i8, ptr %out, i64 64
  store <4 x double> %y, ptr %p, align 1
  ret void
}

attributes #0 = { nounwind "min-legal-vector-width"="512" "target-cpu"="x86-64-v4" }
