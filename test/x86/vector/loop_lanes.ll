target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; The vector a loop leaves with is taken apart in its exit, where a frem
; goes lane by lane. Converted on the exit edge, the lanes would be taken
; out at the end of every round: the exit's argument keeps the vector
; (`_block_weight()`), as LLVM keeps a vector phi.
define double @exit_vector(ptr %p, <2 x double> %step, i32 %n) #0 {
entry:
  %start = load <2 x double>, ptr %p, align 16
  br label %loop
loop:
  %i = phi i32 [ 0, %entry ], [ %i.next, %loop ]
  %acc = phi <2 x double> [ %start, %entry ], [ %next, %loop ]
  %next = call <2 x double> @llvm.fmuladd.v2f64(<2 x double> %acc, <2 x double> splat (double 5.000000e-01), <2 x double> %step)
  %i.next = add i32 %i, 1
  %done = icmp eq i32 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  %last = phi <2 x double> [ %next, %loop ]
  %rem = frem <2 x double> %last, splat (double 3.000000e+00)
  %r0 = extractelement <2 x double> %rem, i64 0
  %r1 = extractelement <2 x double> %rem, i64 1
  %l0 = extractelement <2 x double> %last, i64 0
  %l1 = extractelement <2 x double> %last, i64 1
  %s0 = fadd double %r0, %r1
  %s1 = fadd double %l0, %l1
  %s = fadd double %s0, %s1
  ret double %s
}

; A sum of quotients the division makes lane by lane: kept as lanes in the
; loop, the sum needs no inserts on any round, only the reduction after it.
define i64 @carried_sum(ptr %a, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %acc = phi <4 x i64> [ zeroinitializer, %entry ], [ %sum, %loop ]
  %ap = getelementptr inbounds i64, ptr %a, i64 %i
  %x = load <4 x i64>, ptr %ap, align 8
  %q = udiv <4 x i64> %x, splat (i64 5)
  %sum = add <4 x i64> %acc, %q
  %i.next = add i64 %i, 4
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  %r = call i64 @llvm.vector.reduce.add.v4i64(<4 x i64> %sum)
  ret i64 %r
}

; Four such sums are sixteen lanes, more than the registers that would
; carry them (`carried_lanes()`): Adobe-C++/simple_types_constant_folding
; spilled them on every round. The loop keeps its vectors.
define i64 @carried_sums(ptr %a, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %acc0 = phi <4 x i64> [ zeroinitializer, %entry ], [ %sum0, %loop ]
  %acc1 = phi <4 x i64> [ zeroinitializer, %entry ], [ %sum1, %loop ]
  %acc2 = phi <4 x i64> [ zeroinitializer, %entry ], [ %sum2, %loop ]
  %acc3 = phi <4 x i64> [ zeroinitializer, %entry ], [ %sum3, %loop ]
  %ap0 = getelementptr inbounds i64, ptr %a, i64 %i
  %ap1 = getelementptr inbounds i8, ptr %ap0, i64 32
  %ap2 = getelementptr inbounds i8, ptr %ap0, i64 64
  %ap3 = getelementptr inbounds i8, ptr %ap0, i64 96
  %x0 = load <4 x i64>, ptr %ap0, align 8
  %x1 = load <4 x i64>, ptr %ap1, align 8
  %x2 = load <4 x i64>, ptr %ap2, align 8
  %x3 = load <4 x i64>, ptr %ap3, align 8
  %q0 = udiv <4 x i64> %x0, splat (i64 5)
  %q1 = udiv <4 x i64> %x1, splat (i64 5)
  %q2 = udiv <4 x i64> %x2, splat (i64 5)
  %q3 = udiv <4 x i64> %x3, splat (i64 5)
  %sum0 = add <4 x i64> %acc0, %q0
  %sum1 = add <4 x i64> %acc1, %q1
  %sum2 = add <4 x i64> %acc2, %q2
  %sum3 = add <4 x i64> %acc3, %q3
  %i.next = add i64 %i, 16
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  %s01 = add <4 x i64> %sum0, %sum1
  %s23 = add <4 x i64> %sum2, %sum3
  %s = add <4 x i64> %s01, %s23
  %r = call i64 @llvm.vector.reduce.add.v4i64(<4 x i64> %s)
  ret i64 %r
}

; A counter whose lanes address the stores of a scatter, as a loop that
; clears one field of an array of records is vectorized for AVX-512. Eight
; lanes are more than a loop may carry apart, but each is the one before
; plus one: a counter stays out of that count (`_counts_by_constant()`).
; Kept whole, all its lanes would be taken out of the vector on every
; round for the addresses.
define void @counters(ptr %a, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %index = phi <8 x i64> [ <i64 0, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7>, %entry ], [ %index.next, %loop ]
  %record = getelementptr [16 x i8], ptr %a, <8 x i64> %index
  %field = getelementptr i8, <8 x ptr> %record, i64 4
  call void @llvm.masked.scatter.v8i32.v8p0(<8 x i32> zeroinitializer, <8 x ptr> align 4 %field, <8 x i1> splat (i1 true))
  %index.next = add <8 x i64> %index, splat (i64 8)
  %i.next = add i64 %i, 8
  %done = icmp eq i64 %i.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

declare void @llvm.masked.scatter.v8i32.v8p0(<8 x i32>, <8 x ptr>, <8 x i1>)
declare <2 x double> @llvm.fmuladd.v2f64(<2 x double>, <2 x double>, <2 x double>)
declare i64 @llvm.vector.reduce.add.v4i64(<4 x i64>)

attributes #0 = { nounwind "target-cpu"="haswell" }
