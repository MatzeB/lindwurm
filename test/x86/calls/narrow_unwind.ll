; Frames an exception unwinds through whose spilled values are narrow: more
; i32 (and i8, i16) values live across the call that throws than there are
; callee-saved registers, so the frame holds 4-byte slots next to the saved
; registers' 8-byte ones (x86/mutate.py). The unwinder restores the caller's
; registers from the rows of these frames; narrow_landing also reads its
; narrow values back in its landing pad and adds them up, and
; narrow_reads_landing the low halves of 64-bit values, which are narrow
; values to the allocator too (narrow_reads()). narrow_unwind_check.ll
; catches the exceptions and checks its own values and the sums.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
@_ZTIi = external constant ptr
@w32 = global [12 x i32] [i32 1, i32 -2, i32 3, i32 -4, i32 5, i32 -6, i32 7, i32 -8, i32 9, i32 -10, i32 11, i32 -12]
@w16 = global [4 x i16] [i16 -1, i16 2, i16 -3, i16 4]
@w8 = global [4 x i8] [i8 -5, i8 6, i8 -7, i8 8]
@w64 = global [3 x i64] [i64 -9, i64 10, i64 -11]
@sink32 = global i32 0
@sink16 = global i16 0
@sink8 = global i8 0
@sink64 = global i64 0
@narrow_sum = global i64 0
@w64r = global [12 x i64] [i64 4294967285, i64 8589934583, i64 12884901881, i64 17179869179, i64 21474836477, i64 25769803775, i64 30064771073, i64 34359738371, i64 38654705669, i64 42949672967, i64 47244640265, i64 51539607563]
@reads_sum = global i64 0

declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr)
declare i32 @__gxx_personality_v0(...)

; Throws the int 42.
define void @narrow_thrower(i64 %s) {
  %e = call ptr @__cxa_allocate_exception(i64 4)
  store i32 42, ptr %e
  call void @__cxa_throw(ptr %e, ptr @_ZTIi, ptr null)
  unreachable
}

define void @narrow_middle(i64 %s) {
  %vp0 = getelementptr i32, ptr @w32, i64 0
  %v0 = load volatile i32, ptr %vp0
  %vp1 = getelementptr i32, ptr @w32, i64 1
  %v1 = load volatile i32, ptr %vp1
  %vp2 = getelementptr i32, ptr @w32, i64 2
  %v2 = load volatile i32, ptr %vp2
  %vp3 = getelementptr i32, ptr @w32, i64 3
  %v3 = load volatile i32, ptr %vp3
  %vp4 = getelementptr i32, ptr @w32, i64 4
  %v4 = load volatile i32, ptr %vp4
  %vp5 = getelementptr i32, ptr @w32, i64 5
  %v5 = load volatile i32, ptr %vp5
  %vp6 = getelementptr i32, ptr @w32, i64 6
  %v6 = load volatile i32, ptr %vp6
  %vp7 = getelementptr i32, ptr @w32, i64 7
  %v7 = load volatile i32, ptr %vp7
  %vp8 = getelementptr i32, ptr @w32, i64 8
  %v8 = load volatile i32, ptr %vp8
  %vp9 = getelementptr i32, ptr @w32, i64 9
  %v9 = load volatile i32, ptr %vp9
  %vp10 = getelementptr i32, ptr @w32, i64 10
  %v10 = load volatile i32, ptr %vp10
  %vp11 = getelementptr i32, ptr @w32, i64 11
  %v11 = load volatile i32, ptr %vp11
  call void @narrow_thrower(i64 %s)
  store volatile i32 %v0, ptr @sink32
  store volatile i32 %v1, ptr @sink32
  store volatile i32 %v2, ptr @sink32
  store volatile i32 %v3, ptr @sink32
  store volatile i32 %v4, ptr @sink32
  store volatile i32 %v5, ptr @sink32
  store volatile i32 %v6, ptr @sink32
  store volatile i32 %v7, ptr @sink32
  store volatile i32 %v8, ptr @sink32
  store volatile i32 %v9, ptr @sink32
  store volatile i32 %v10, ptr @sink32
  store volatile i32 %v11, ptr @sink32
  ret void
}

; Slots of four sizes in one frame.
define void @narrow_mixed(i64 %s) {
  %ap0 = getelementptr i32, ptr @w32, i64 0
  %a0 = load volatile i32, ptr %ap0
  %ap1 = getelementptr i32, ptr @w32, i64 1
  %a1 = load volatile i32, ptr %ap1
  %ap2 = getelementptr i32, ptr @w32, i64 2
  %a2 = load volatile i32, ptr %ap2
  %ap3 = getelementptr i32, ptr @w32, i64 3
  %a3 = load volatile i32, ptr %ap3
  %ap4 = getelementptr i32, ptr @w32, i64 4
  %a4 = load volatile i32, ptr %ap4
  %ap5 = getelementptr i32, ptr @w32, i64 5
  %a5 = load volatile i32, ptr %ap5
  %bp0 = getelementptr i16, ptr @w16, i64 0
  %b0 = load volatile i16, ptr %bp0
  %bp1 = getelementptr i16, ptr @w16, i64 1
  %b1 = load volatile i16, ptr %bp1
  %bp2 = getelementptr i16, ptr @w16, i64 2
  %b2 = load volatile i16, ptr %bp2
  %bp3 = getelementptr i16, ptr @w16, i64 3
  %b3 = load volatile i16, ptr %bp3
  %cp0 = getelementptr i8, ptr @w8, i64 0
  %c0 = load volatile i8, ptr %cp0
  %cp1 = getelementptr i8, ptr @w8, i64 1
  %c1 = load volatile i8, ptr %cp1
  %cp2 = getelementptr i8, ptr @w8, i64 2
  %c2 = load volatile i8, ptr %cp2
  %cp3 = getelementptr i8, ptr @w8, i64 3
  %c3 = load volatile i8, ptr %cp3
  %dp0 = getelementptr i64, ptr @w64, i64 0
  %d0 = load volatile i64, ptr %dp0
  %dp1 = getelementptr i64, ptr @w64, i64 1
  %d1 = load volatile i64, ptr %dp1
  %dp2 = getelementptr i64, ptr @w64, i64 2
  %d2 = load volatile i64, ptr %dp2
  call void @narrow_thrower(i64 %s)
  store volatile i32 %a0, ptr @sink32
  store volatile i32 %a1, ptr @sink32
  store volatile i32 %a2, ptr @sink32
  store volatile i32 %a3, ptr @sink32
  store volatile i32 %a4, ptr @sink32
  store volatile i32 %a5, ptr @sink32
  store volatile i16 %b0, ptr @sink16
  store volatile i16 %b1, ptr @sink16
  store volatile i16 %b2, ptr @sink16
  store volatile i16 %b3, ptr @sink16
  store volatile i8 %c0, ptr @sink8
  store volatile i8 %c1, ptr @sink8
  store volatile i8 %c2, ptr @sink8
  store volatile i8 %c3, ptr @sink8
  store volatile i64 %d0, ptr @sink64
  store volatile i64 %d1, ptr @sink64
  store volatile i64 %d2, ptr @sink64
  ret void
}

; Reads its narrow values in the landing pad, then resumes unwinding.
define void @narrow_landing(i64 %s) personality ptr @__gxx_personality_v0 {
entry:
  %vp0 = getelementptr i32, ptr @w32, i64 0
  %v0 = load volatile i32, ptr %vp0
  %vp1 = getelementptr i32, ptr @w32, i64 1
  %v1 = load volatile i32, ptr %vp1
  %vp2 = getelementptr i32, ptr @w32, i64 2
  %v2 = load volatile i32, ptr %vp2
  %vp3 = getelementptr i32, ptr @w32, i64 3
  %v3 = load volatile i32, ptr %vp3
  %vp4 = getelementptr i32, ptr @w32, i64 4
  %v4 = load volatile i32, ptr %vp4
  %vp5 = getelementptr i32, ptr @w32, i64 5
  %v5 = load volatile i32, ptr %vp5
  %vp6 = getelementptr i32, ptr @w32, i64 6
  %v6 = load volatile i32, ptr %vp6
  %vp7 = getelementptr i32, ptr @w32, i64 7
  %v7 = load volatile i32, ptr %vp7
  %vp8 = getelementptr i32, ptr @w32, i64 8
  %v8 = load volatile i32, ptr %vp8
  %vp9 = getelementptr i32, ptr @w32, i64 9
  %v9 = load volatile i32, ptr %vp9
  %vp10 = getelementptr i32, ptr @w32, i64 10
  %v10 = load volatile i32, ptr %vp10
  %vp11 = getelementptr i32, ptr @w32, i64 11
  %v11 = load volatile i32, ptr %vp11
  invoke void @narrow_thrower(i64 %s)
          to label %done unwind label %cleanup
done:
  ret void
cleanup:
  %pad = landingpad { ptr, i32 }
          cleanup
  %z0 = sext i32 %v0 to i64
  %m0 = mul i64 %z0, 1
  %s0 = add i64 0, %m0
  %z1 = sext i32 %v1 to i64
  %m1 = mul i64 %z1, 2
  %s1 = add i64 %s0, %m1
  %z2 = sext i32 %v2 to i64
  %m2 = mul i64 %z2, 3
  %s2 = add i64 %s1, %m2
  %z3 = sext i32 %v3 to i64
  %m3 = mul i64 %z3, 4
  %s3 = add i64 %s2, %m3
  %z4 = sext i32 %v4 to i64
  %m4 = mul i64 %z4, 5
  %s4 = add i64 %s3, %m4
  %z5 = sext i32 %v5 to i64
  %m5 = mul i64 %z5, 6
  %s5 = add i64 %s4, %m5
  %z6 = sext i32 %v6 to i64
  %m6 = mul i64 %z6, 7
  %s6 = add i64 %s5, %m6
  %z7 = sext i32 %v7 to i64
  %m7 = mul i64 %z7, 8
  %s7 = add i64 %s6, %m7
  %z8 = sext i32 %v8 to i64
  %m8 = mul i64 %z8, 9
  %s8 = add i64 %s7, %m8
  %z9 = sext i32 %v9 to i64
  %m9 = mul i64 %z9, 10
  %s9 = add i64 %s8, %m9
  %z10 = sext i32 %v10 to i64
  %m10 = mul i64 %z10, 11
  %s10 = add i64 %s9, %m10
  %z11 = sext i32 %v11 to i64
  %m11 = mul i64 %z11, 12
  %s11 = add i64 %s10, %m11
  store volatile i64 %s11, ptr @narrow_sum
  resume { ptr, i32 } %pad
}

; 64-bit values whose low halves are all its landing pad reads, but for the
; first, which it adds whole: they live across the call that throws, in
; 4-byte slots but for that one (narrow_reads() in x86/mutate.py).
define void @narrow_reads_landing(i64 %s) personality ptr @__gxx_personality_v0 {
entry:
  %vp0 = getelementptr i64, ptr @w64r, i64 0
  %v0 = load volatile i64, ptr %vp0
  %vp1 = getelementptr i64, ptr @w64r, i64 1
  %v1 = load volatile i64, ptr %vp1
  %vp2 = getelementptr i64, ptr @w64r, i64 2
  %v2 = load volatile i64, ptr %vp2
  %vp3 = getelementptr i64, ptr @w64r, i64 3
  %v3 = load volatile i64, ptr %vp3
  %vp4 = getelementptr i64, ptr @w64r, i64 4
  %v4 = load volatile i64, ptr %vp4
  %vp5 = getelementptr i64, ptr @w64r, i64 5
  %v5 = load volatile i64, ptr %vp5
  %vp6 = getelementptr i64, ptr @w64r, i64 6
  %v6 = load volatile i64, ptr %vp6
  %vp7 = getelementptr i64, ptr @w64r, i64 7
  %v7 = load volatile i64, ptr %vp7
  %vp8 = getelementptr i64, ptr @w64r, i64 8
  %v8 = load volatile i64, ptr %vp8
  %vp9 = getelementptr i64, ptr @w64r, i64 9
  %v9 = load volatile i64, ptr %vp9
  %vp10 = getelementptr i64, ptr @w64r, i64 10
  %v10 = load volatile i64, ptr %vp10
  %vp11 = getelementptr i64, ptr @w64r, i64 11
  %v11 = load volatile i64, ptr %vp11
  invoke void @narrow_thrower(i64 %s)
          to label %done unwind label %cleanup
done:
  ret void
cleanup:
  %pad = landingpad { ptr, i32 }
          cleanup
  %t0 = trunc i64 %v0 to i32
  %m0 = mul i32 %t0, 1
  %s0 = add i32 0, %m0
  %t1 = trunc i64 %v1 to i32
  %m1 = mul i32 %t1, 2
  %s1 = add i32 %s0, %m1
  %t2 = trunc i64 %v2 to i32
  %m2 = mul i32 %t2, 3
  %s2 = add i32 %s1, %m2
  %t3 = trunc i64 %v3 to i32
  %m3 = mul i32 %t3, 4
  %s3 = add i32 %s2, %m3
  %t4 = trunc i64 %v4 to i32
  %m4 = mul i32 %t4, 5
  %s4 = add i32 %s3, %m4
  %t5 = trunc i64 %v5 to i32
  %m5 = mul i32 %t5, 6
  %s5 = add i32 %s4, %m5
  %t6 = trunc i64 %v6 to i32
  %m6 = mul i32 %t6, 7
  %s6 = add i32 %s5, %m6
  %t7 = trunc i64 %v7 to i32
  %m7 = mul i32 %t7, 8
  %s7 = add i32 %s6, %m7
  %t8 = trunc i64 %v8 to i32
  %m8 = mul i32 %t8, 9
  %s8 = add i32 %s7, %m8
  %t9 = trunc i64 %v9 to i32
  %m9 = mul i32 %t9, 10
  %s9 = add i32 %s8, %m9
  %t10 = trunc i64 %v10 to i32
  %m10 = mul i32 %t10, 11
  %s10 = add i32 %s9, %m10
  %t11 = trunc i64 %v11 to i32
  %m11 = mul i32 %t11, 12
  %s11 = add i32 %s10, %m11
  %e = sext i32 %s11 to i64
  %sum = add i64 %e, %v0
  store volatile i64 %sum, ptr @reads_sum
  resume { ptr, i32 } %pad
}
