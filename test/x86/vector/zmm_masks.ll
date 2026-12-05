; Compares of 512-bit vectors on Zen 4: into a mask register, which `kortest`
; tests for any lane, `kmov` moves to a general register, and a blend takes
; as its write mask; the lanes of the mask from it where they are needed.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i64 @llvm.experimental.cttz.elts.i64.v8i1(<8 x i1>, i1 immarg)
declare void @clobber()

; TSVC s332: whether any lane is greater, and if so the first that is.
define i64 @first_greater(ptr %p, double %t) #0 {
entry:
  %i = insertelement <8 x double> poison, double %t, i64 0
  %s = shufflevector <8 x double> %i, <8 x double> poison, <8 x i32> zeroinitializer
  br label %loop

loop:
  %n = phi i64 [ 0, %entry ], [ %next, %latch ]
  %a = getelementptr inbounds double, ptr %p, i64 %n
  %v = load <8 x double>, ptr %a, align 8
  %c = fcmp ogt <8 x double> %v, %s
  %b = bitcast <8 x i1> %c to i8
  %none = icmp eq i8 %b, 0
  br i1 %none, label %latch, label %found

latch:
  %next = add i64 %n, 8
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop

found:
  %first = call i64 @llvm.experimental.cttz.elts.i64.v8i1(<8 x i1> %c, i1 false)
  %index = add i64 %n, %first
  ret i64 %index

exit:
  ret i64 -1
}

; The lanes of an unsigned compare of dwords as bits.
define i16 @below_bits(ptr %p, ptr %q) #0 {
  %a = load <16 x i32>, ptr %p, align 4
  %b = load <16 x i32>, ptr %q, align 4
  %c = icmp ult <16 x i32> %a, %b
  %m = bitcast <16 x i1> %c to i16
  ret i16 %m
}

; TSVC s331: the index of the last negative value, a select of dwords under
; the mask of doubles.
define void @last_negative(ptr %p, ptr %index, ptr %out) #0 {
  %v = load <8 x double>, ptr %p, align 8
  %i = load <8 x i32>, ptr %index, align 4
  %old = load <8 x i32>, ptr %out, align 4
  %c = fcmp olt <8 x double> %v, zeroinitializer
  %r = select <8 x i1> %c, <8 x i32> %i, <8 x i32> %old
  store <8 x i32> %r, ptr %out, align 4
  ret void
}

; A select of the compared doubles themselves.
define void @clamp_below(ptr %p, ptr %q, ptr %out) #0 {
  %a = load <8 x double>, ptr %p, align 8
  %b = load <8 x double>, ptr %q, align 8
  %c = fcmp ult <8 x double> %a, %b
  %r = select <8 x i1> %c, <8 x double> %b, <8 x double> %a
  store <8 x double> %r, ptr %out, align 8
  ret void
}

; Signed qwords compared for equality and order, and the mask lanes stored.
define void @mask_lanes(ptr %p, ptr %q, ptr %out) #0 {
  %a = load <8 x i64>, ptr %p, align 8
  %b = load <8 x i64>, ptr %q, align 8
  %c = icmp sge <8 x i64> %a, %b
  %e = icmp ne <8 x i64> %a, %b
  %both = and <8 x i1> %c, %e
  %lanes = sext <8 x i1> %both to <8 x i64>
  store <8 x i64> %lanes, ptr %out, align 8
  ret void
}

; Mask bits wanted after a call, which clobbers the mask registers.
define i8 @bits_after_call(ptr %p, ptr %q) #0 {
  %a = load <8 x double>, ptr %p, align 8
  %b = load <8 x double>, ptr %q, align 8
  %c = fcmp oeq <8 x double> %a, %b
  %m = bitcast <8 x i1> %c to i8
  call void @clobber()
  ret i8 %m
}

; TSVC s253: loads and stores under a mask, of floats and of doubles, and
; a load that keeps the lanes of a pass-through where it loads none.
define void @conditional_update(ptr %a, ptr %b, ptr %c, ptr %d) #0 {
  %va = load <16 x float>, ptr %a, align 4
  %vb = load <16 x float>, ptr %b, align 4
  %m = fcmp ogt <16 x float> %va, %vb
  %vd = call <16 x float> @llvm.masked.load.v16f32.p0(ptr align 4 %d, <16 x i1> %m, <16 x float> poison)
  %s = fsub <16 x float> %va, %vd
  call void @llvm.masked.store.v16f32.p0(<16 x float> %s, ptr align 4 %c, <16 x i1> %m)
  ret void
}

define void @conditional_copy(ptr %p, ptr %q, ptr %out) #0 {
  %a = load <8 x double>, ptr %p, align 8
  %m = fcmp une <8 x double> %a, zeroinitializer
  %v = call <8 x double> @llvm.masked.load.v8f64.p0(ptr align 8 %q, <8 x i1> %m, <8 x double> %a)
  store <8 x double> %v, ptr %out, align 8
  ret void
}

; A shuffle across the halves of one vector (`vpermpd`) before the
; compare: the graph stays in ZMM registers and its mask in a mask
; register.
define i8 @reversed_bits(ptr %p, ptr %q) #0 {
  %a = load <8 x double>, ptr %p, align 8
  %b = load <8 x double>, ptr %q, align 8
  %r = shufflevector <8 x double> %a, <8 x double> poison, <8 x i32> <i32 7, i32 6, i32 5, i32 4, i32 3, i32 2, i32 1, i32 0>
  %c = fcmp ogt <8 x double> %r, %b
  %m = bitcast <8 x i1> %c to i8
  ret i8 %m
}

declare <16 x float> @llvm.masked.load.v16f32.p0(ptr, <16 x i1>, <16 x float>)
declare void @llvm.masked.store.v16f32.p0(<16 x float>, ptr, <16 x i1>)
declare <8 x double> @llvm.masked.load.v8f64.p0(ptr, <8 x i1>, <8 x double>)

attributes #0 = { nounwind "target-cpu"="znver4" }
