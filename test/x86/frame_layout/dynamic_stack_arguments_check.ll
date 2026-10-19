; Execution checker for dynamic_stack_arguments.ll, compiled by cg_test.py
; independently of it. @many returns the sum of its integer arguments, the
; array's first element and ten times its double, and doubles that element.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)
declare i64 @vla_args(i64)
declare i64 @loop_args(i64)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define i64 @many(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f, i64 %g, ptr %p, double %h) {
  %ab = add i64 %a, %b
  %cd = add i64 %c, %d
  %ef = add i64 %e, %f
  %abcd = add i64 %ab, %cd
  %efg = add i64 %ef, %g
  %all = add i64 %abcd, %efg
  %element = load i64, ptr %p
  %twice = shl i64 %element, 1
  store i64 %twice, ptr %p
  %scaled = fmul double %h, 1.0e1
  %tenths = fptosi double %scaled to i64
  %with = add i64 %all, %element
  %result = add i64 %with, %tenths
  ret i64 %result
}

@vla_name = private constant [9 x i8] c"vla_args\00"
@loop_name = private constant [10 x i8] c"loop_args\00"
@loop_long = private constant [15 x i8] c"loop_args long\00"

define i32 @main() {
  ; 28 + 100 + 5, then the doubled element.
  %v = call i64 @vla_args(i64 3)
  %v_ok = icmp eq i64 %v, 333
  call void @check(i1 %v_ok, ptr @vla_name)
  ; 34 before the loop; iteration i adds 2i + 32 and 2i.
  %l = call i64 @loop_args(i64 3)
  %l_ok = icmp eq i64 %l, 142
  call void @check(i1 %l_ok, ptr @loop_name)
  ; Without restoring, 100000 arrays would take 40 GB of stack.
  %long = call i64 @loop_args(i64 100000)
  %long_ok = icmp eq i64 %long, 20003000034
  call void @check(i1 %long_ok, ptr @loop_long)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
