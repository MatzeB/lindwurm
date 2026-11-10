; Calls the functions of stack_argument_homes.ll with known arguments and
; defines the @clobber they call, which overwrites the registers a value may
; be kept in across it. A failed check puts its name, and the exit status
; counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@name.once = private constant [5 x i8] c"once\00"
@name.across = private constant [7 x i8] c"across\00"
@name.rare_hot = private constant [9 x i8] c"rare_hot\00"
@name.rare_cold = private constant [10 x i8] c"rare_cold\00"
@name.narrow = private constant [7 x i8] c"narrow\00"
@name.floating = private constant [9 x i8] c"floating\00"
@name.rounds = private constant [7 x i8] c"rounds\00"

@sink = global [8 x i64] zeroinitializer

declare i32 @puts(ptr)
declare i64 @once(i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @across(i64, i64, i64, i64, i64, i64, i64, i64)
declare i64 @rare(i64, i64, i64, i64, i64, i64, i64, i64)
declare i32 @narrow(i32, i32, i32, i32, i32, i32, i32, i32)
declare double @floating(double, double, double, double, double, double, double, double, double, double)
declare i64 @rounds(i64, i64, i64, i64, i64, i64, i64, i64)

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 @puts(ptr %name)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

; Passes eight values through a call of its own, so that the registers of
; the first six and two more slots above its caller's frame are written.
define internal i64 @scatter(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, i64 %h) noinline {
  store volatile i64 %a, ptr @sink
  %p1 = getelementptr inbounds i64, ptr @sink, i64 1
  store volatile i64 %b, ptr %p1
  %p6 = getelementptr inbounds i64, ptr @sink, i64 6
  store volatile i64 %g, ptr %p6
  %p7 = getelementptr inbounds i64, ptr @sink, i64 7
  store volatile i64 %h, ptr %p7
  %s = add i64 %c, %d
  %t = add i64 %e, %f
  %u = add i64 %s, %t
  ret i64 %u
}

define void @clobber() noinline {
  %r = call i64 @scatter(i64 -1, i64 -2, i64 -3, i64 -4, i64 -5, i64 -6, i64 -7, i64 -8)
  store volatile i64 %r, ptr @sink
  ret void
}

define i32 @main() {
  %r1 = call i64 @once(i64 100, i64 2, i64 3, i64 4, i64 5, i64 6, i64 70, i64 8)
  %ok1 = icmp eq i64 %r1, 162
  %f1 = call i32 @check(ptr @name.once, i1 %ok1, i32 0)
  %r2 = call i64 @across(i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 11)
  %ok2 = icmp eq i64 %r2, 137
  %f2 = call i32 @check(ptr @name.across, i1 %ok2, i32 %f1)
  %r3 = call i64 @rare(i64 1, i64 22, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8)
  %ok3 = icmp eq i64 %r3, 22
  %f3 = call i32 @check(ptr @name.rare_hot, i1 %ok3, i32 %f2)
  %r4 = call i64 @rare(i64 0, i64 22, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8)
  %ok4 = icmp eq i64 %r4, 56
  %f4 = call i32 @check(ptr @name.rare_cold, i1 %ok4, i32 %f3)
  %r5 = call i32 @narrow(i32 1000, i32 2, i32 3, i32 4, i32 5, i32 6, i32 -7, i32 255)
  %ok5 = icmp eq i32 %r5, 798
  %f5 = call i32 @check(ptr @name.narrow, i1 %ok5, i32 %f4)
  %r6 = call double @floating(double 0.0, double 1.0, double 2.0, double 3.0, double 4.0, double 5.0, double 6.0, double 7.0, double 1.5, double 2.5)
  %ok6 = fcmp oeq double %r6, 6.0
  %f6 = call i32 @check(ptr @name.floating, i1 %ok6, i32 %f5)
  %r7 = call i64 @rounds(i64 5, i64 2, i64 3, i64 4, i64 5, i64 6, i64 3, i64 10)
  %ok7 = icmp eq i64 %r7, 80
  %f7 = call i32 @check(ptr @name.rounds, i1 %ok7, i32 %f6)
  ret i32 %f7
}
