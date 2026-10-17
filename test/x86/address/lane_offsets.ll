; Unrolled lanes of a vector index, as the gathers of Polybench's lu read a
; column: the lanes of <i, i+1, i+2, i+3> become one loop counter plus
; constants, and (i + k) * 16000 one multiplication plus displacements.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Two gathers of a column of a [2000 x double] matrix, four rows apart.
define void @column(ptr %a, ptr %out, i64 %col) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = phi <4 x i64> [ <i64 0, i64 1, i64 2, i64 3>, %entry ], [ %v.next, %loop ]
  %v4 = add <4 x i64> %v, splat (i64 4)
  %p0 = getelementptr inbounds [2000 x double], ptr %a, <4 x i64> %v, i64 %col
  %p1 = getelementptr inbounds [2000 x double], ptr %a, <4 x i64> %v4, i64 %col
  %g0 = call <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr> %p0, i32 8, <4 x i1> splat (i1 true), <4 x double> poison)
  %g1 = call <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr> %p1, i32 8, <4 x i1> splat (i1 true), <4 x double> poison)
  %s = fadd <4 x double> %g0, %g1
  %o = getelementptr double, ptr %out, i64 %i
  store <4 x double> %s, ptr %o, align 8
  %i.next = add i64 %i, 4
  %v.next = add <4 x i64> %v, splat (i64 8)
  %c = icmp eq i64 %i.next, 1024
  br i1 %c, label %exit, label %loop

exit:
  ret void
}

; Lanes that do not stay a constant apart keep their own counters: lane 3
; steps by 9 where the others step by 8, lane 2 starts at a variable.
define void @apart(ptr %a, ptr %out, i64 %start) {
entry:
  %init = insertelement <4 x i64> <i64 0, i64 1, i64 2, i64 3>, i64 %start, i64 2
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = phi <4 x i64> [ %init, %entry ], [ %v.next, %loop ]
  %p = getelementptr inbounds [2000 x double], ptr %a, <4 x i64> %v
  %g = call <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr> %p, i32 8, <4 x i1> splat (i1 true), <4 x double> poison)
  %o = getelementptr double, ptr %out, i64 %i
  store <4 x double> %g, ptr %o, align 8
  %i.next = add i64 %i, 4
  %v.next = add <4 x i64> %v, <i64 8, i64 8, i64 8, i64 9>
  %c = icmp eq i64 %i.next, 1024
  br i1 %c, label %exit, label %loop

exit:
  ret void
}

; (x + 3) * 5 is x * 5 + 15; (x + 3) * 2^40 keeps its add, since the
; product would not fit an immediate, and so does (y + 3) * 5, whose sum is
; also stored.
define void @distribute(i64 %x, i64 %y, ptr %out) {
  %x3 = add i64 %x, 3
  %x15 = mul i64 %x3, 5
  store i64 %x15, ptr %out, align 8
  %big = mul i64 %x3, 1099511627776
  %o1 = getelementptr i64, ptr %out, i64 1
  store i64 %big, ptr %o1, align 8
  %y3 = add i64 %y, 3
  %y15 = mul i64 %y3, 5
  %o2 = getelementptr i64, ptr %out, i64 2
  store i64 %y15, ptr %o2, align 8
  %o3 = getelementptr i64, ptr %out, i64 3
  store i64 %y3, ptr %o3, align 8
  ret void
}

; With AVX2 the vector induction variable stays a vector: its multiple
; v * 12345 becomes a loop argument of its own, starting at <0, 12345,
; 24690, 37035> and stepping by 49380, rather than a multiplication of
; qwords in every iteration.
define void @multiples(ptr %out) #0 {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = phi <4 x i64> [ <i64 0, i64 1, i64 2, i64 3>, %entry ], [ %v.next, %loop ]
  %m = mul <4 x i64> %v, splat (i64 12345)
  %o = getelementptr i64, ptr %out, i64 %i
  store <4 x i64> %m, ptr %o, align 8
  %i.next = add i64 %i, 4
  %v.next = add <4 x i64> %v, splat (i64 4)
  %c = icmp eq i64 %i.next, 1024
  br i1 %c, label %exit, label %loop

exit:
  ret void
}

declare <4 x double> @llvm.masked.gather.v4f64.v4p0(<4 x ptr>, i32, <4 x i1>, <4 x double>)

attributes #0 = { "target-cpu"="skylake" }
