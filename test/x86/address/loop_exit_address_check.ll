target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
%Slot = type { ptr, i64 }
@a = private global i8 0
@b = private global i8 0
@c = private global i8 0
@table = global [4 x %Slot] [%Slot {ptr @a, i64 11}, %Slot {ptr @b, i64 22}, %Slot {ptr null, i64 33}, %Slot {ptr null, i64 44}], align 16
declare ptr @probe_slot(ptr, i64, i64, ptr)
declare ptr @probe_with_perturb(ptr, i64, i64, ptr)
declare i32 @puts(ptr)
@first = private constant [19 x i8] c"probe first failed\00"
@found = private constant [19 x i8] c"probe found failed\00"
@empty = private constant [19 x i8] c"probe empty failed\00"
@wrap = private constant [18 x i8] c"probe wrap failed\00"
@seeded_empty = private constant [26 x i8] c"probe seeded_empty failed\00"
define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}
define i32 @main() {
  %one = getelementptr [4 x %Slot], ptr @table, i64 0, i64 1
  %two = getelementptr [4 x %Slot], ptr @table, i64 0, i64 2
  %three = getelementptr [4 x %Slot], ptr @table, i64 0, i64 3
  %p0 = call ptr @probe_slot(ptr @table, i64 3, i64 0, ptr @a)
  %ok0 = icmp eq ptr %p0, @table
  %r0 = call i32 @check(i1 %ok0, ptr @first)
  %p1 = call ptr @probe_slot(ptr @table, i64 3, i64 0, ptr @b)
  %ok1 = icmp eq ptr %p1, %one
  %r1 = call i32 @check(i1 %ok1, ptr @found)
  %p2 = call ptr @probe_slot(ptr @table, i64 3, i64 0, ptr @c)
  %ok2 = icmp eq ptr %p2, %two
  %r2 = call i32 @check(i1 %ok2, ptr @empty)
  %p3 = call ptr @probe_slot(ptr @table, i64 3, i64 4, ptr @a)
  %ok3 = icmp eq ptr %p3, @table
  %r3 = call i32 @check(i1 %ok3, ptr @wrap)
  %p4 = call ptr @probe_slot(ptr @table, i64 3, i64 3, ptr @b)
  %ok4 = icmp eq ptr %p4, %three
  %r4 = call i32 @check(i1 %ok4, ptr @seeded_empty)
  %sum1 = add i32 %r0, %r1
  %sum2 = add i32 %sum1, %r2
  %sum3 = add i32 %sum2, %r3
  %sum4 = add i32 %sum3, %r4
  %p5 = call ptr @probe_with_perturb(ptr @table, i64 3, i64 0, ptr @a)
  %ok5 = icmp eq ptr %p5, @table
  %r5 = call i32 @check(i1 %ok5, ptr @first)
  %p6 = call ptr @probe_with_perturb(ptr @table, i64 3, i64 0, ptr @b)
  %ok6 = icmp eq ptr %p6, %one
  %r6 = call i32 @check(i1 %ok6, ptr @found)
  %p7 = call ptr @probe_with_perturb(ptr @table, i64 3, i64 0, ptr @c)
  %ok7 = icmp eq ptr %p7, %two
  %r7 = call i32 @check(i1 %ok7, ptr @empty)
  %sum5 = add i32 %sum4, %r5
  %sum6 = add i32 %sum5, %r6
  %sum7 = add i32 %sum6, %r7
  ret i32 %sum7
}
