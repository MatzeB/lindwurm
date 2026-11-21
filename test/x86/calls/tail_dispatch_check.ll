; Runs the tail calls of tail_dispatch.ll, millions of steps each, and
; compares their results with what the recurrences give, computed ahead.
; Six values live across the calls, where C's callee-saved registers keep
; them: a preserve_none callee changes those, so the C functions around it
; have to save them. A failed check puts its name, and the exit status
; counts the failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

%big = type { i64, i64, i64, i64 }

@name.interpret = private constant [10 x i8] c"interpret\00"
@name.rotate = private constant [7 x i8] c"rotate\00"
@name.rotate_c = private constant [9 x i8] c"rotate_c\00"
@name.rotate_mixed = private constant [13 x i8] c"rotate_mixed\00"
@name.rebuild = private constant [8 x i8] c"rebuild\00"
@name.swap = private constant [5 x i8] c"swap\00"
@name.thunk = private constant [6 x i8] c"thunk\00"
@name.thunk_after_call = private constant [17 x i8] c"thunk_after_call\00"
@name.kept = private constant [5 x i8] c"kept\00"

; mix, add 7, count down to the first instruction, halt.
@program = constant [8 x i64] [i64 3, i64 0, i64 0, i64 7, i64 1, i64 0, i64 2, i64 0]
@kept = global [6 x i64] [i64 11, i64 22, i64 33, i64 44, i64 55, i64 66]
@first = constant %big { i64 1, i64 2, i64 3, i64 4 }
@second = constant %big { i64 5, i64 6, i64 7, i64 8 }

declare i32 @puts(ptr)
declare i64 @interpret(ptr, i64, i64)
declare preserve_nonecc i64 @rotate(i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @rotate_c(i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @rotate_mixed(i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @rebuild(ptr byval(%big), i64)
declare i64 @swap(ptr byval(%big), ptr byval(%big), i64, i64)
declare i64 @variadic_thunk(i32, i32, ...)
declare i64 @variadic_thunk_after_call(i32, i32, ...)

; A step of a linear congruential generator.
define i64 @mix(i64 %x) {
  %m = mul i64 %x, 6364136223846793005
  %r = add i64 %m, 1442695040888963407
  ret i64 %r
}

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 @puts(ptr %name)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

define i32 @main() {
  %k0 = load volatile i64, ptr @kept
  %k1.slot = getelementptr i64, ptr @kept, i64 1
  %k1 = load volatile i64, ptr %k1.slot
  %k2.slot = getelementptr i64, ptr @kept, i64 2
  %k2 = load volatile i64, ptr %k2.slot
  %k3.slot = getelementptr i64, ptr @kept, i64 3
  %k3 = load volatile i64, ptr %k3.slot
  %k4.slot = getelementptr i64, ptr @kept, i64 4
  %k4 = load volatile i64, ptr %k4.slot
  %k5.slot = getelementptr i64, ptr @kept, i64 5
  %k5 = load volatile i64, ptr %k5.slot

  %r1 = call i64 @interpret(ptr @program, i64 4660, i64 5000000)
  %ok1 = icmp eq i64 %r1, -4131991962976126796
  %f1 = call i32 @check(ptr @name.interpret, i1 %ok1, i32 0)

  %r2 = call preserve_nonecc i64 @rotate(i64 3000000, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9, i64 10, i64 11, i64 12, i64 13)
  %ok2 = icmp eq i64 %r2, 2734903248985164085
  %f2 = call i32 @check(ptr @name.rotate, i1 %ok2, i32 %f1)

  %r3 = call i64 @rotate_c(i64 3000000, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7)
  %ok3 = icmp eq i64 %r3, -5876541276561863311
  %f3 = call i32 @check(ptr @name.rotate_c, i1 %ok3, i32 %f2)

  %r9 = call i64 @rotate_mixed(i64 3000000, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7)
  %ok9 = icmp eq i64 %r9, 5015943597175115789
  %f9 = call i32 @check(ptr @name.rotate_mixed, i1 %ok9, i32 %f3)

  %r4 = call i64 @rebuild(ptr byval(%big) @first, i64 1000000)
  %ok4 = icmp eq i64 %r4, 2500030
  %f4 = call i32 @check(ptr @name.rebuild, i1 %ok4, i32 %f9)

  %r5 = call i64 @swap(ptr byval(%big) @first, ptr byval(%big) @second, i64 1000001, i64 0)
  %ok5 = icmp eq i64 %r5, 6000059
  %f5 = call i32 @check(ptr @name.swap, i1 %ok5, i32 %f4)

  ; Four integers in registers and one on the stack, eight doubles in XMM0
  ; to XMM7 and one on the stack: 15 + int(40.5).
  %r6 = call i64 (i32, i32, ...) @variadic_thunk(i32 5, i32 9, i64 1, i64 2, i64 3, i64 4, i64 5, double 0.5, double 1.5, double 2.5, double 3.5, double 4.5, double 5.5, double 6.5, double 7.5, double 8.5)
  %ok6 = icmp eq i64 %r6, 55
  %f6 = call i32 @check(ptr @name.thunk, i1 %ok6, i32 %f5)

  %r7 = call i64 (i32, i32, ...) @variadic_thunk_after_call(i32 5, i32 9, i64 1, i64 2, i64 3, i64 4, i64 5, double 0.5, double 1.5, double 2.5, double 3.5, double 4.5, double 5.5, double 6.5, double 7.5, double 8.5)
  %ok7 = icmp eq i64 %r7, 55
  %f7 = call i32 @check(ptr @name.thunk_after_call, i1 %ok7, i32 %f6)

  %s1 = add i64 %k0, %k1
  %s2 = add i64 %s1, %k2
  %s3 = add i64 %s2, %k3
  %s4 = add i64 %s3, %k4
  %s5 = add i64 %s4, %k5
  %e0 = icmp eq i64 %k0, 11
  %e1 = icmp eq i64 %k3, 44
  %e2 = icmp eq i64 %s5, 231
  %e01 = and i1 %e0, %e1
  %ok8 = and i1 %e01, %e2
  %f8 = call i32 @check(ptr @name.kept, i1 %ok8, i32 %f7)
  ret i32 %f8
}
