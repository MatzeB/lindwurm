; Coefficients from constant tables indexed by a variable, read before
; calls that may write errno, as in almabench's planetpv. Nothing writes
; the tables, so the loads need no order against the calls: they are read
; where their products need them, folded into the multiplications after
; each call, instead of being loaded first and spilled across the calls.
; A table read by the indirect jump of a computed goto stays in the state
; chain behind the call before it, so that it remains the jump's memory
; operand (dispatch_after_call, as Misc/evalloop's interpreter).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@ca = internal unnamed_addr constant [4 x [2 x double]] [[2 x double] [double 1.0, double 2.0], [2 x double] [double 3.0, double 4.0], [2 x double] [double 5.0, double 6.0], [2 x double] [double 7.0, double 8.0]]
@sa = internal unnamed_addr constant [4 x [2 x double]] [[2 x double] [double -1.0, double -2.0], [2 x double] [double -3.0, double -4.0], [2 x double] [double -5.0, double -6.0], [2 x double] [double -7.0, double -8.0]]

declare double @sin(double) #0
declare double @cos(double) #0

define double @series(i64 %planet, double %t) {
  %ca0.addr = getelementptr inbounds [2 x double], ptr @ca, i64 %planet
  %sa0.addr = getelementptr inbounds [2 x double], ptr @sa, i64 %planet
  %ca1.addr = getelementptr inbounds i8, ptr %ca0.addr, i64 8
  %sa1.addr = getelementptr inbounds i8, ptr %sa0.addr, i64 8
  %ca0 = load double, ptr %ca0.addr, align 8
  %c0 = tail call double @cos(double %t)
  %sa0 = load double, ptr %sa0.addr, align 8
  %s0 = tail call double @sin(double %t)
  %t2 = fmul double %t, 2.0
  %ca1 = load double, ptr %ca1.addr, align 8
  %c1 = tail call double @cos(double %t2)
  %sa1 = load double, ptr %sa1.addr, align 8
  %s1 = tail call double @sin(double %t2)
  %p0 = fmul double %ca0, %c0
  %q0 = fmul double %sa0, %s0
  %p1 = fmul double %ca1, %c1
  %q1 = fmul double %sa1, %s1
  %r0 = fadd double %p0, %q0
  %r1 = fadd double %p1, %q1
  %r = fadd double %r0, %r1
  ret double %r
}

@targets = internal unnamed_addr constant [2 x ptr] [ptr blockaddress(@dispatch_after_call, %one), ptr blockaddress(@dispatch_after_call, %two)]

declare void @execute(i32)

define void @dispatch_after_call(ptr %code) {
entry:
  br label %one

one:
  %pc = phi ptr [ %code, %entry ], [ %next, %one ], [ %next2, %two ]
  call void @execute(i32 1)
  %next = getelementptr inbounds i8, ptr %pc, i64 4
  %op = load i32, ptr %pc, align 4
  %index = sext i32 %op to i64
  %slot = getelementptr inbounds [2 x ptr], ptr @targets, i64 0, i64 %index
  %target = load ptr, ptr %slot, align 8
  indirectbr ptr %target, [label %one, label %two]

two:
  call void @execute(i32 2)
  %next2 = getelementptr inbounds i8, ptr %next, i64 4
  %op2 = load i32, ptr %next, align 4
  %index2 = sext i32 %op2 to i64
  %slot2 = getelementptr inbounds [2 x ptr], ptr @targets, i64 0, i64 %index2
  %target2 = load ptr, ptr %slot2, align 8
  indirectbr ptr %target2, [label %one, label %two]
}

attributes #0 = { mustprogress nocallback nofree nosync nounwind willreturn memory(errnomem: write) }
