; Linpack's daxpy in dgefa: for each column j right of column k, adds t
; times column k to it from row k + 1 on, in a vector loop of two
; <8 x float> halves and a <4 x float> epilogue. An idamax-like search over
; column k leaves the outer loop a phi `{@a,+,808}<%outer>` that the main
; loop's x addresses can use at offsets 4 and 36. Column j's recurrence
; `{{(808 + @a),+,808}<%outer>,+,804}<%col>` advances by 808 in the outer
; loop too; LLVM's CollectSubexprs keeps that inner part in the start of
; the columns' recurrence, so the y use never offers `{@a,+,808}` and the
; solver's register reuse rule does not make y share it. Splitting it out,
; as we did, made the main loop give x a base of its own past the halves'
; offset, one more register in all three loops.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@a = global [20100 x float] zeroinitializer, align 32
@b = global [20100 x float] zeroinitializer, align 32
@m = global float 0.000000e+00

declare i32 @puts(ptr)
declare float @llvm.maxnum.f32(float, float)

define void @dgefa(float %t) #0 {
entry:
  br label %outer

outer:
  %k = phi i64 [ 0, %entry ], [ %k.next, %outer.latch ]
  %rem = sub nsw i64 99, %k
  %k.next = add nuw nsw i64 %k, 1
  %offk = mul nuw nsw i64 %k, 808
  %colk.b = getelementptr inbounds nuw i8, ptr @a, i64 %offk
  %colk = getelementptr inbounds nuw i8, ptr %colk.b, i64 4
  %rowk = shl nuw nsw i64 %k, 2
  %rowk.b = getelementptr inbounds nuw i8, ptr @a, i64 %rowk
  %n16 = and i64 %rem, -16
  %n4 = and i64 %rem, -4
  %h = insertelement <8 x float> poison, float %t, i64 0
  %sp = shufflevector <8 x float> %h, <8 x float> poison, <8 x i32> zeroinitializer
  %h4 = insertelement <4 x float> poison, float %t, i64 0
  %sp4 = shufflevector <4 x float> %h4, <4 x float> poison, <4 x i32> zeroinitializer
  br label %search

search:
  %q = phi i64 [ 0, %outer ], [ %q.next, %search ]
  %best = phi float [ 0.000000e+00, %outer ], [ %max, %search ]
  %pq = getelementptr inbounds nuw float, ptr %colk.b, i64 %q
  %vq = load float, ptr %pq, align 4
  %max = call float @llvm.maxnum.f32(float %best, float %vq)
  %q.next = add nuw nsw i64 %q, 1
  %sdone = icmp eq i64 %q.next, %rem
  br i1 %sdone, label %searched, label %search

searched:
  store float %max, ptr @m, align 4
  br label %col

col:
  %j = phi i64 [ %k.next, %searched ], [ %j.next, %col.latch ]
  %offj = mul nuw nsw i64 %j, 804
  %colj.b = getelementptr inbounds nuw i8, ptr %rowk.b, i64 %offj
  %colj = getelementptr inbounds nuw i8, ptr %colj.b, i64 4
  %tiny = icmp ult i64 %rem, 4
  br i1 %tiny, label %col.latch, label %check

check:
  %small = icmp ult i64 %rem, 16
  br i1 %small, label %xmm.ph, label %ymm

ymm:
  %i = phi i64 [ 0, %check ], [ %i.next, %ymm ]
  %py = getelementptr inbounds nuw float, ptr %colj, i64 %i
  %py2 = getelementptr inbounds nuw i8, ptr %py, i64 32
  %vy = load <8 x float>, ptr %py, align 4
  %vy2 = load <8 x float>, ptr %py2, align 4
  %px = getelementptr inbounds nuw float, ptr %colk, i64 %i
  %px2 = getelementptr inbounds nuw i8, ptr %px, i64 32
  %vx = load <8 x float>, ptr %px, align 4
  %vx2 = load <8 x float>, ptr %px2, align 4
  %mx = fmul <8 x float> %sp, %vx
  %mx2 = fmul <8 x float> %sp, %vx2
  %r = fadd <8 x float> %vy, %mx
  %r2 = fadd <8 x float> %vy2, %mx2
  store <8 x float> %r, ptr %py, align 4
  store <8 x float> %r2, ptr %py2, align 4
  %i.next = add nuw i64 %i, 16
  %e = icmp eq i64 %i.next, %n16
  br i1 %e, label %ymm.done, label %ymm

ymm.done:
  %tail = and i64 %rem, 12
  %none = icmp eq i64 %tail, 0
  br i1 %none, label %col.latch, label %xmm.ph

xmm.ph:
  %s = phi i64 [ 0, %check ], [ %n16, %ymm.done ]
  br label %xmm

xmm:
  %l = phi i64 [ %s, %xmm.ph ], [ %l.next, %xmm ]
  %qy = getelementptr inbounds nuw float, ptr %colj, i64 %l
  %wy = load <4 x float>, ptr %qy, align 4
  %qx = getelementptr inbounds nuw float, ptr %colk, i64 %l
  %wx = load <4 x float>, ptr %qx, align 4
  %mm = fmul <4 x float> %sp4, %wx
  %rr = fadd <4 x float> %wy, %mm
  store <4 x float> %rr, ptr %qy, align 4
  %l.next = add nuw i64 %l, 4
  %f = icmp eq i64 %l.next, %n4
  br i1 %f, label %col.latch, label %xmm

col.latch:
  %j.next = add nuw nsw i64 %j, 1
  %cdone = icmp eq i64 %j.next, 100
  br i1 %cdone, label %outer.latch, label %col

outer.latch:
  %done = icmp eq i64 %k.next, 99
  br i1 %done, label %exit, label %outer

exit:
  ret void
}

; The same on @b, one element at a time: row k + 1 + i of column j
; (element 201 * j + k + 1 + i) for i below (99 - k) rounded down to four.
define void @reference(float %t) {
entry:
  br label %outer

outer:
  %k = phi i64 [ 0, %entry ], [ %k.next, %outer.latch ]
  %k.next = add nuw nsw i64 %k, 1
  %rem = sub nsw i64 99, %k
  %n4 = and i64 %rem, -4
  %colk = mul nuw nsw i64 %k, 202
  br label %col

col:
  %j = phi i64 [ %k.next, %outer ], [ %j.next, %col.latch ]
  %colj.c = mul nuw nsw i64 %j, 201
  %colj = add nuw nsw i64 %colj.c, %k
  %any = icmp eq i64 %n4, 0
  br i1 %any, label %col.latch, label %row

row:
  %i = phi i64 [ 0, %col ], [ %i.next, %row ]
  %i1 = add nuw nsw i64 %i, 1
  %xi = add nuw nsw i64 %colk, %i1
  %yi = add nuw nsw i64 %colj, %i1
  %px = getelementptr inbounds float, ptr @b, i64 %xi
  %py = getelementptr inbounds float, ptr @b, i64 %yi
  %x = load float, ptr %px, align 4
  %y = load float, ptr %py, align 4
  %mx = fmul float %t, %x
  %r = fadd float %y, %mx
  store float %r, ptr %py, align 4
  %i.next = add nuw nsw i64 %i, 1
  %rdone = icmp eq i64 %i.next, %n4
  br i1 %rdone, label %col.latch, label %row

col.latch:
  %j.next = add nuw nsw i64 %j, 1
  %cdone = icmp eq i64 %j.next, 100
  br i1 %cdone, label %outer.latch, label %col

outer.latch:
  %done = icmp eq i64 %k.next, 99
  br i1 %done, label %exit, label %outer

exit:
  ret void
}

@name = private constant [14 x i8] c"shared_column\00"

; Fills both arrays alike, runs both versions and compares every element
; bit for bit.
define i32 @main() {
entry:
  br label %fill

fill:
  %n = phi i64 [ 0, %entry ], [ %n.next, %fill ]
  %n32 = trunc i64 %n to i32
  %v7 = urem i32 %n32, 7
  %v = uitofp i32 %v7 to float
  %pa = getelementptr inbounds float, ptr @a, i64 %n
  %pb = getelementptr inbounds float, ptr @b, i64 %n
  store float %v, ptr %pa, align 4
  store float %v, ptr %pb, align 4
  %n.next = add nuw nsw i64 %n, 1
  %filled = icmp eq i64 %n.next, 20100
  br i1 %filled, label %run, label %fill

run:
  call void @dgefa(float 5.000000e-01)
  call void @reference(float 5.000000e-01)
  br label %compare

compare:
  %c = phi i64 [ 0, %run ], [ %c.next, %compare ]
  %bad = phi i32 [ 0, %run ], [ %bad.next, %compare ]
  %qa = getelementptr inbounds i32, ptr @a, i64 %c
  %qb = getelementptr inbounds i32, ptr @b, i64 %c
  %ba = load i32, ptr %qa, align 4
  %bb = load i32, ptr %qb, align 4
  %ne = icmp ne i32 %ba, %bb
  %ne32 = zext i1 %ne to i32
  %bad.next = add nuw nsw i32 %bad, %ne32
  %c.next = add nuw nsw i64 %c, 1
  %compared = icmp eq i64 %c.next, 20100
  br i1 %compared, label %result, label %compare

result:
  %ok = icmp eq i32 %bad.next, 0
  br i1 %ok, label %pass, label %fail

fail:
  call i32 @puts(ptr @name)
  ret i32 1

pass:
  ret i32 0
}

attributes #0 = { "target-cpu"="haswell" }
