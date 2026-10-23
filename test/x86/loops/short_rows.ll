; Short rows of a sparse matrix in compressed row storage, the shape of
; AMGmk's hypre_CSRMatrixMatvec and hypre_BoomerAMGSeqRelax after the loop
; vectorizer: a row's bounds are compared narrow and extended only once the
; row is entered, a remainder iteration comes before an unrolled loop, and
; the join after the remainder has one sum for the exit, poison where the
; remainder did not run, and one for the unrolled loop. The bounds load
; extended, and the two sums share a register.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @puts(ptr)

; y[i] += sum of vals[k] * x[cols[k]] over rows[i] <= k < rows[i + 1].
define void @matvec(ptr %rows, ptr %cols, ptr %vals, ptr %x, ptr %y, i64 %n) #0 {
entry:
  br label %row

row:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %py = getelementptr inbounds double, ptr %y, i64 %i
  %start = load double, ptr %py, align 8
  %plo = getelementptr inbounds i32, ptr %rows, i64 %i
  %lo = load i32, ptr %plo, align 4
  %phi.addr = getelementptr inbounds i8, ptr %plo, i64 4
  %hi = load i32, ptr %phi.addr, align 4
  %nonempty = icmp slt i32 %lo, %hi
  br i1 %nonempty, label %entered, label %latch

entered:
  %wlo = sext i32 %lo to i64
  %whi = sext i32 %hi to i64
  %len = sub nsw i64 %whi, %wlo
  %odd = and i64 %len, 1
  %even = icmp eq i64 %odd, 0
  br i1 %even, label %join, label %remainder

remainder:
  %v0 = getelementptr inbounds double, ptr %vals, i64 %wlo
  %a0 = load double, ptr %v0, align 8
  %c0 = getelementptr inbounds i32, ptr %cols, i64 %wlo
  %j0 = load i32, ptr %c0, align 4
  %wj0 = sext i32 %j0 to i64
  %x0 = getelementptr inbounds double, ptr %x, i64 %wj0
  %b0 = load double, ptr %x0, align 8
  %s0 = call double @llvm.fmuladd.f64(double %a0, double %b0, double %start)
  %k0 = add nsw i64 %wlo, 1
  br label %join

join:
  %exit.sum = phi double [ poison, %entered ], [ %s0, %remainder ]
  %k = phi i64 [ %wlo, %entered ], [ %k0, %remainder ]
  %unrolled.sum = phi double [ %start, %entered ], [ %s0, %remainder ]
  %back = sub nsw i64 %wlo, %whi
  %short = icmp ugt i64 %back, -2
  br i1 %short, label %latch, label %pairs

pairs:
  %kk = phi i64 [ %k, %join ], [ %kk.next, %pairs ]
  %sum = phi double [ %unrolled.sum, %join ], [ %s2, %pairs ]
  %v1 = getelementptr inbounds double, ptr %vals, i64 %kk
  %a1 = load double, ptr %v1, align 8
  %c1 = getelementptr inbounds i32, ptr %cols, i64 %kk
  %j1 = load i32, ptr %c1, align 4
  %wj1 = sext i32 %j1 to i64
  %x1 = getelementptr inbounds double, ptr %x, i64 %wj1
  %b1 = load double, ptr %x1, align 8
  %s1 = call double @llvm.fmuladd.f64(double %a1, double %b1, double %sum)
  %v2 = getelementptr inbounds i8, ptr %v1, i64 8
  %a2 = load double, ptr %v2, align 8
  %c2 = getelementptr inbounds i8, ptr %c1, i64 4
  %j2 = load i32, ptr %c2, align 4
  %wj2 = sext i32 %j2 to i64
  %x2 = getelementptr inbounds double, ptr %x, i64 %wj2
  %b2 = load double, ptr %x2, align 8
  %s2 = call double @llvm.fmuladd.f64(double %a2, double %b2, double %s1)
  %kk.next = add nsw i64 %kk, 2
  %done = icmp eq i64 %kk.next, %whi
  br i1 %done, label %latch, label %pairs

latch:
  %result = phi double [ %start, %row ], [ %exit.sum, %join ], [ %s2, %pairs ]
  store double %result, ptr %py, align 8
  %i.next = add nuw nsw i64 %i, 1
  %all = icmp eq i64 %i.next, %n
  br i1 %all, label %exit, label %row

exit:
  ret void
}

; y[i] = vals[rows[i]] times the sum of vals[k] over rows[i] < k <
; rows[i + 1]: the row without its first entry, as a relaxation skips the
; diagonal.
define void @off_diagonal(ptr %rows, ptr %vals, ptr %y, i64 %n) #0 {
entry:
  br label %row

row:
  %i = phi i64 [ 0, %entry ], [ %i.next, %latch ]
  %plo = getelementptr inbounds i32, ptr %rows, i64 %i
  %lo = load i32, ptr %plo, align 4
  %wlo = sext i32 %lo to i64
  %diagonal = getelementptr inbounds double, ptr %vals, i64 %wlo
  %d = load double, ptr %diagonal, align 8
  %phi.addr = getelementptr inbounds i8, ptr %plo, i64 4
  %hi = load i32, ptr %phi.addr, align 4
  %first = add nsw i32 %lo, 1
  %nonempty = icmp slt i32 %first, %hi
  br i1 %nonempty, label %entered, label %latch

entered:
  %k0 = sext i32 %first to i64
  %whi = sext i32 %hi to i64
  br label %entries

entries:
  %k = phi i64 [ %k0, %entered ], [ %k.next, %entries ]
  %sum = phi double [ 0.000000e+00, %entered ], [ %s, %entries ]
  %pv = getelementptr inbounds double, ptr %vals, i64 %k
  %v = load double, ptr %pv, align 8
  %s = fadd double %sum, %v
  %k.next = add nsw i64 %k, 1
  %done = icmp eq i64 %k.next, %whi
  br i1 %done, label %latch, label %entries

latch:
  %total = phi double [ 0.000000e+00, %row ], [ %s, %entries ]
  %scaled = fmul double %total, %d
  %py = getelementptr inbounds double, ptr %y, i64 %i
  store double %scaled, ptr %py, align 8
  %i.next = add nuw nsw i64 %i, 1
  %all = icmp eq i64 %i.next, %n
  br i1 %all, label %exit, label %row

exit:
  ret void
}

declare double @llvm.fmuladd.f64(double, double, double)

; Six rows of lengths 0, 1, 2, 3, 4 and 5; entry k holds k + 1, in column
; k mod 4, and x[j] = j + 1.
@rows = private constant [7 x i32] [i32 0, i32 0, i32 1, i32 3, i32 6, i32 10, i32 15]
@cols = private constant [15 x i32] [i32 0, i32 1, i32 2, i32 3, i32 0, i32 1, i32 2, i32 3, i32 0, i32 1, i32 2, i32 3, i32 0, i32 1, i32 2]
@vals = private constant [15 x double] [double 1.0, double 2.0, double 3.0, double 4.0, double 5.0, double 6.0, double 7.0, double 8.0, double 9.0, double 10.0, double 11.0, double 12.0, double 13.0, double 14.0, double 15.0]
@x = private constant [4 x double] [double 1.0, double 2.0, double 3.0, double 4.0]
; matvec adds to 0.5: 0.5, 1.5, 2*2+3*3, 4*4+5*1+6*2, 7*3+8*4+9*1+10*2,
; 11*3+12*4+13*1+14*2+15*3.
@matvec.expected = private constant [6 x double] [double 0.5, double 1.5, double 13.5, double 33.5, double 82.5, double 167.5]
; off_diagonal: 0, 0, 3*2, (5+6)*4, (8+9+10)*7, (12+13+14+15)*11.
@off.expected = private constant [6 x double] [double 0.0, double 0.0, double 6.0, double 44.0, double 189.0, double 594.0]

@name.matvec = private constant [7 x i8] c"matvec\00"
@name.off = private constant [13 x i8] c"off_diagonal\00"

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
entry:
  %y = alloca [6 x double], align 8
  %z = alloca [6 x double], align 8
  br label %fill

fill:
  %f = phi i64 [ 0, %entry ], [ %f.next, %fill ]
  %slot = getelementptr inbounds double, ptr %y, i64 %f
  store double 5.000000e-01, ptr %slot, align 8
  %f.next = add i64 %f, 1
  %filled = icmp eq i64 %f.next, 6
  br i1 %filled, label %run, label %fill

run:
  call void @matvec(ptr @rows, ptr @cols, ptr @vals, ptr @x, ptr %y, i64 6)
  call void @off_diagonal(ptr @rows, ptr @vals, ptr %z, i64 6)
  br label %compare

compare:
  %r = phi i64 [ 0, %run ], [ %r.next, %compare ]
  %failures = phi i32 [ 0, %run ], [ %failures.next, %compare ]
  %gy = getelementptr inbounds double, ptr %y, i64 %r
  %vy = load double, ptr %gy, align 8
  %ey = getelementptr inbounds double, ptr @matvec.expected, i64 %r
  %wy = load double, ptr %ey, align 8
  %oky = fcmp oeq double %vy, %wy
  %f0 = call i32 @check(i1 %oky, ptr @name.matvec)
  %gz = getelementptr inbounds double, ptr %z, i64 %r
  %vz = load double, ptr %gz, align 8
  %ez = getelementptr inbounds double, ptr @off.expected, i64 %r
  %wz = load double, ptr %ez, align 8
  %okz = fcmp oeq double %vz, %wz
  %f1 = call i32 @check(i1 %okz, ptr @name.off)
  %f01 = add i32 %f0, %f1
  %failures.next = add i32 %failures, %f01
  %r.next = add i64 %r, 1
  %compared = icmp eq i64 %r.next, 6
  br i1 %compared, label %exit, label %compare

exit:
  ret i32 %failures.next
}

attributes #0 = { "target-cpu"="haswell" }
