; A vectorized loop's epilogue resumes at the index its main loop stopped
; at, a phi strength reduction cannot see through, inside a loop over
; columns (Linpack's daxpy in dgefa). LLVM keeps that index as the
; epilogue's counter: CollectSubexprs does not split the start of the
; columns' recurrence past depth 3, so `{(4 + @a),+,804}<%outer>`, which a
; phi of the outer loop already holds after the main loop, is one register
; and the epilogue needs no setup. Splitting it, as we did, rebased both
; pointers and the trip count on every entry.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@a = global [20100 x float] zeroinitializer, align 32
@x = global [100 x float] zeroinitializer, align 32

declare i32 @puts(ptr)

; For each k < 99, adds x[i] to column k from its second element on, over
; its first 99 - k elements rounded down to four: by eights, then by fours
; times %t.
define void @columns(ptr %colk, float %t) #0 {
entry:
  br label %outer

outer:
  %k = phi i64 [ 0, %entry ], [ %k.next, %latch ]
  %rem = sub nsw i64 99, %k
  %k.next = add nuw nsw i64 %k, 1
  %off = mul nuw nsw i64 %k, 804
  %colb = getelementptr inbounds nuw i8, ptr @a, i64 %off
  %colj = getelementptr inbounds nuw i8, ptr %colb, i64 4
  %tiny = icmp ult i64 %rem, 4
  br i1 %tiny, label %latch, label %check

check:
  %small = icmp ult i64 %rem, 8
  br i1 %small, label %xmm.ph, label %ymm.ph

ymm.ph:
  %n8 = and i64 %rem, -8
  br label %ymm

ymm:
  %i = phi i64 [ 0, %ymm.ph ], [ %i.next, %ymm ]
  %py = getelementptr inbounds nuw float, ptr %colj, i64 %i
  %vy = load <8 x float>, ptr %py, align 4
  %px = getelementptr inbounds nuw float, ptr %colk, i64 %i
  %vx = load <8 x float>, ptr %px, align 4
  %r = fadd <8 x float> %vy, %vx
  store <8 x float> %r, ptr %py, align 4
  %i.next = add nuw i64 %i, 8
  %e = icmp eq i64 %i.next, %n8
  br i1 %e, label %ymm.done, label %ymm

ymm.done:
  %tail = and i64 %rem, 4
  %none = icmp eq i64 %tail, 0
  br i1 %none, label %latch, label %xmm.ph

xmm.ph:
  %s = phi i64 [ 0, %check ], [ %n8, %ymm.done ]
  %n4 = and i64 %rem, -4
  %h = insertelement <4 x float> poison, float %t, i64 0
  %sp = shufflevector <4 x float> %h, <4 x float> poison, <4 x i32> zeroinitializer
  br label %xmm

xmm:
  %j = phi i64 [ %s, %xmm.ph ], [ %j.next, %xmm ]
  %qy = getelementptr inbounds nuw float, ptr %colj, i64 %j
  %wy = load <4 x float>, ptr %qy, align 4
  %qx = getelementptr inbounds nuw float, ptr %colk, i64 %j
  %wx = load <4 x float>, ptr %qx, align 4
  %mm = fmul <4 x float> %sp, %wx
  %rr = fadd <4 x float> %wy, %mm
  store <4 x float> %rr, ptr %qy, align 4
  %j.next = add nuw i64 %j, 4
  %f = icmp eq i64 %j.next, %n4
  br i1 %f, label %latch, label %xmm

latch:
  %done = icmp eq i64 %k.next, 99
  br i1 %done, label %exit, label %outer

exit:
  ret void
}

@name = private constant [8 x i8] c"columns\00"

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

; Reads element %i of column %k after the run, which is 1 for the first
; 8 * floor((99 - k) / 8) elements past the column's first, 2 for those up
; to 4 * floor((99 - k) / 4), 0 elsewhere.
define i32 @element(i64 %k, i64 %i, float %expected) {
  %off = mul i64 %k, 201
  %index = add i64 %off, %i
  %p = getelementptr inbounds float, ptr @a, i64 %index
  %v = load float, ptr %p, align 4
  %ok = fcmp oeq float %v, %expected
  %r = call i32 @check(i1 %ok, ptr @name)
  ret i32 %r
}

define i32 @main() {
entry:
  br label %fill

fill:
  %n = phi i64 [ 0, %entry ], [ %n.next, %fill ]
  %slot = getelementptr inbounds float, ptr @x, i64 %n
  store float 1.000000e+00, ptr %slot, align 4
  %n.next = add i64 %n, 1
  %filled = icmp eq i64 %n.next, 100
  br i1 %filled, label %run, label %fill

run:
  call void @columns(ptr @x, float 2.000000e+00)
  ; k = 0: 99 elements, 96 by eights, none by fours.
  %f0 = call i32 @element(i64 0, i64 0, float 0.000000e+00)
  %f1 = call i32 @element(i64 0, i64 1, float 1.000000e+00)
  %f2 = call i32 @element(i64 0, i64 96, float 1.000000e+00)
  %f3 = call i32 @element(i64 0, i64 97, float 0.000000e+00)
  ; k = 30: 69 elements, 64 by eights, 4 more by fours.
  %f4 = call i32 @element(i64 30, i64 64, float 1.000000e+00)
  %f5 = call i32 @element(i64 30, i64 65, float 2.000000e+00)
  %f6 = call i32 @element(i64 30, i64 68, float 2.000000e+00)
  %f7 = call i32 @element(i64 30, i64 69, float 0.000000e+00)
  ; k = 93: 6 elements, 4 by fours.
  %f8 = call i32 @element(i64 93, i64 1, float 2.000000e+00)
  %f9 = call i32 @element(i64 93, i64 4, float 2.000000e+00)
  %f10 = call i32 @element(i64 93, i64 5, float 0.000000e+00)
  ; k = 97: two elements, none touched.
  %f11 = call i32 @element(i64 97, i64 1, float 0.000000e+00)
  %s1 = add i32 %f0, %f1
  %s2 = add i32 %s1, %f2
  %s3 = add i32 %s2, %f3
  %s4 = add i32 %s3, %f4
  %s5 = add i32 %s4, %f5
  %s6 = add i32 %s5, %f6
  %s7 = add i32 %s6, %f7
  %s8 = add i32 %s7, %f8
  %s9 = add i32 %s8, %f9
  %s10 = add i32 %s9, %f10
  %s11 = add i32 %s10, %f11
  ret i32 %s11
}

attributes #0 = { "target-cpu"="haswell" }
