; Lanes of 256-bit vectors: an insert into lane 0 blends the scalar's
; register, read as the YMM register around it, over the vector
; (`vblendpd $1`).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; TSVC s116: the scalar carried over from the last iteration goes into lane
; 0 of the vector of the next four doubles shifted up by one.
define void @carried_lane(ptr %p, i64 %n) #0 {
entry:
  %first = load double, ptr %p, align 8
  br label %loop
loop:
  %carried = phi double [ %first, %entry ], [ %last, %loop ]
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %base = getelementptr inbounds double, ptr %p, i64 %i
  %vp = getelementptr inbounds i8, ptr %base, i64 8
  %vector = load <4 x double>, ptr %vp, align 8
  %up = shufflevector <4 x double> %vector, <4 x double> poison, <4 x i32> <i32 poison, i32 0, i32 1, i32 2>
  %lanes = insertelement <4 x double> %up, double %carried, i64 0
  %product = fmul <4 x double> %vector, %lanes
  store <4 x double> %product, ptr %base, align 8
  %next = add nuw nsw i64 %i, 4
  %lp = getelementptr inbounds double, ptr %p, i64 %next
  %last = load double, ptr %lp, align 8
  %done = icmp uge i64 %next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; Lane 0 of eight floats (`vblendps $1`).
define void @float_lane(ptr %out, ptr %in, float %s) #0 {
entry:
  %v = load <8 x float>, ptr %in, align 32
  %r = insertelement <8 x float> %v, float %s, i64 0
  store <8 x float> %r, ptr %out, align 32
  ret void
}

; A scalar loaded for lane 0 stays a load of its own eight bytes: the
; blend's memory form would read 32.
define void @loaded_lane(ptr %out, ptr %in, ptr %s) #0 {
entry:
  %v = load <4 x double>, ptr %in, align 32
  %x = load double, ptr %s, align 8
  %r = insertelement <4 x double> %v, double %x, i64 0
  store <4 x double> %r, ptr %out, align 32
  ret void
}

; Lanes 0 and 3: the lower half by the blend, the upper one as before.
define void @two_lanes(ptr %out, ptr %in, double %a, double %b) #0 {
entry:
  %v = load <4 x double>, ptr %in, align 32
  %x = insertelement <4 x double> %v, double %a, i64 0
  %y = insertelement <4 x double> %x, double %b, i64 3
  store <4 x double> %y, ptr %out, align 32
  ret void
}

; Bytes reversed within each half: one vpshufb.
define void @bytes_in_lane(ptr %out, ptr %in) #0 {
entry:
  %v = load <32 x i8>, ptr %in, align 32
  %r = shufflevector <32 x i8> %v, <32 x i8> poison, <32 x i32> <i32 15, i32 14, i32 13, i32 12, i32 11, i32 10, i32 9, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0, i32 31, i32 30, i32 29, i32 28, i32 27, i32 26, i32 25, i32 24, i32 23, i32 22, i32 21, i32 20, i32 19, i32 18, i32 17, i32 16>
  store <32 x i8> %r, ptr %out, align 32
  ret void
}

; The words of each dword swapped: one vpshufb.
define void @words_in_lane(ptr %out, ptr %in) #0 {
entry:
  %v = load <16 x i16>, ptr %in, align 32
  %r = shufflevector <16 x i16> %v, <16 x i16> poison, <16 x i32> <i32 1, i32 0, i32 3, i32 2, i32 5, i32 4, i32 7, i32 6, i32 9, i32 8, i32 11, i32 10, i32 13, i32 12, i32 15, i32 14>
  store <16 x i16> %r, ptr %out, align 32
  ret void
}

; Even bytes of two vectors, each half from its own half: vpshufb of each
; and vpor.
define void @bytes_of_two(ptr %out, ptr %in) #0 {
entry:
  %v = load <32 x i8>, ptr %in, align 32
  %p = getelementptr inbounds i8, ptr %in, i64 32
  %w = load <32 x i8>, ptr %p, align 32
  %r = shufflevector <32 x i8> %v, <32 x i8> %w, <32 x i32> <i32 0, i32 2, i32 4, i32 6, i32 8, i32 10, i32 12, i32 14, i32 32, i32 34, i32 36, i32 38, i32 40, i32 42, i32 44, i32 46, i32 16, i32 18, i32 20, i32 22, i32 24, i32 26, i32 28, i32 30, i32 48, i32 50, i32 52, i32 54, i32 56, i32 58, i32 60, i32 62>
  store <32 x i8> %r, ptr %out, align 32
  ret void
}

; The bytes of the halves reversed as a whole: the halves swapped by
; vperm2i128 (vpermq), then one vpshufb.
define void @bytes_reversed(ptr %out, ptr %in) #0 {
entry:
  %v = load <32 x i8>, ptr %in, align 32
  %r = shufflevector <32 x i8> %v, <32 x i8> poison, <32 x i32> <i32 31, i32 30, i32 29, i32 28, i32 27, i32 26, i32 25, i32 24, i32 23, i32 22, i32 21, i32 20, i32 19, i32 18, i32 17, i32 16, i32 15, i32 14, i32 13, i32 12, i32 11, i32 10, i32 9, i32 8, i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  store <32 x i8> %r, ptr %out, align 32
  ret void
}

attributes #0 = { nounwind "target-cpu"="x86-64-v3" }
