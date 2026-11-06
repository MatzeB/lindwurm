target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; Runtime oracle for carried_homes.ll: a thousand rounds from the same start,
; positions k * 1.5 + 0.25 and velocities 0.5 - k * 0.125, end in the bits
; llc's code computes, whatever registers carry them.
@move_p = private constant [8 x i64] [i64 4622198617139204931, i64 4622338831485935700, i64 4622470659732041802, i64 4622504242029629667, i64 4621807415630430545, i64 4615520568916594351, i64 -4603639938005807458, i64 -4613904214928845788]
@move_v = private constant [8 x i64] [i64 4608873793319822427, i64 4608305339338049345, i64 4607663668282001486, i64 4605497454465464706, i64 -4624445474856978907, i64 -4609371021437888764, i64 -4608750006837757444, i64 4612989663859703652]
@pull_p = private constant [10 x i64] [i64 4629860983169047726, i64 -4588620417053815698, i64 4638491349994425624, i64 -4585858001667301568, i64 4631288172556225885, i64 4641936714907305679, i64 -4598050111087261329, i64 4635770217557534610, i64 -4585967067239760085, i64 -4590682738514501863]
@pull_v = private constant [10 x i64] [i64 4617726291571335993, i64 -4592608452661621267, i64 4626241914558359896, i64 -4590503109193968308, i64 4623875059119103730, i64 4637754854275729822, i64 -4592882084081032952, i64 4612247019325962340, i64 -4592173427990951182, i64 -4595143183933813814]
@move_p_name = private constant [22 x i8] c"move_bodies positions\00"
@move_v_name = private constant [23 x i8] c"move_bodies velocities\00"
@pull_p_name = private constant [22 x i8] c"pull_bodies positions\00"
@pull_v_name = private constant [23 x i8] c"pull_bodies velocities\00"

declare i32 @puts(ptr)
declare void @move_bodies(ptr, ptr, i32)
declare void @pull_bodies(ptr, ptr, i32)
declare double @llvm.fmuladd.f64(double, double, double)

define void @fill(ptr %p, ptr %v, i64 %n) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %loop ]
  %kf = sitofp i64 %k to double
  %pk = call double @llvm.fmuladd.f64(double %kf, double 1.5, double 0.25)
  %vk = call double @llvm.fmuladd.f64(double %kf, double -0.125, double 0.5)
  %pp = getelementptr inbounds double, ptr %p, i64 %k
  %vp = getelementptr inbounds double, ptr %v, i64 %k
  store double %pk, ptr %pp, align 8
  store double %vk, ptr %vp, align 8
  %k.next = add i64 %k, 1
  %done = icmp eq i64 %k.next, %n
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

; 0 if the first `n` words at `got` and `want` agree, else 1 after naming
; the array.
define i32 @check(ptr %got, ptr %want, i64 %n, ptr %name) {
entry:
  br label %loop
loop:
  %k = phi i64 [ 0, %entry ], [ %k.next, %next ]
  %gp = getelementptr inbounds i64, ptr %got, i64 %k
  %wp = getelementptr inbounds i64, ptr %want, i64 %k
  %g = load i64, ptr %gp, align 8
  %w = load i64, ptr %wp, align 8
  %ok = icmp eq i64 %g, %w
  br i1 %ok, label %next, label %fail
next:
  %k.next = add i64 %k, 1
  %done = icmp eq i64 %k.next, %n
  br i1 %done, label %pass, label %loop
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %p = alloca [10 x double], align 16
  %v = alloca [10 x double], align 16
  call void @fill(ptr %p, ptr %v, i64 8)
  call void @move_bodies(ptr %p, ptr %v, i32 1000)
  %c0 = call i32 @check(ptr %p, ptr @move_p, i64 8, ptr @move_p_name)
  %c1 = call i32 @check(ptr %v, ptr @move_v, i64 8, ptr @move_v_name)
  call void @fill(ptr %p, ptr %v, i64 10)
  call void @pull_bodies(ptr %p, ptr %v, i32 1000)
  %c2 = call i32 @check(ptr %p, ptr @pull_p, i64 10, ptr @pull_p_name)
  %c3 = call i32 @check(ptr %v, ptr @pull_v, i64 10, ptr @pull_v_name)
  %a0 = add i32 %c0, %c1
  %a1 = add i32 %a0, %c2
  %a2 = add i32 %a1, %c3
  ret i32 %a2
}
