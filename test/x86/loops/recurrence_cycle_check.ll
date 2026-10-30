; Named checks of recurrence_cycle.ll: lookup sees the indices 0, 1, 2, ...
; in turn and ends the loop at 5, with the context passed through.
target triple = "x86_64-unknown-linux-gnu"

declare i32 @puts(ptr)
declare ptr @recurrence_cycle(ptr)

@calls = global i64 0
@out_of_order = global i32 0
@context = global i32 0

@result_name = private constant [7 x i8] c"result\00"
@calls_name = private constant [6 x i8] c"calls\00"
@order_name = private constant [6 x i8] c"order\00"

define ptr @lookup(ptr %context, i64 %index) {
  %calls = load i64, ptr @calls, align 8
  %in_order = icmp eq i64 %index, %calls
  %right_context = icmp eq ptr %context, @context
  %ok = and i1 %in_order, %right_context
  br i1 %ok, label %count, label %wrong
wrong:
  store i32 1, ptr @out_of_order, align 4
  br label %count
count:
  %next = add i64 %calls, 1
  store i64 %next, ptr @calls, align 8
  %last = icmp eq i64 %index, 4
  %item = select i1 %last, ptr null, ptr %context
  ret ptr %item
}

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %unused = call i32 @puts(ptr %name)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}

define i32 @main() {
  %result = call ptr @recurrence_cycle(ptr @context)
  %c0 = icmp eq ptr %result, null
  %f0 = call i32 @check(ptr @result_name, i1 %c0, i32 0)
  %calls = load i64, ptr @calls, align 8
  %c1 = icmp eq i64 %calls, 5
  %f1 = call i32 @check(ptr @calls_name, i1 %c1, i32 %f0)
  %wrong = load i32, ptr @out_of_order, align 4
  %c2 = icmp eq i32 %wrong, 0
  %f2 = call i32 @check(ptr @order_name, i1 %c2, i32 %f1)
  ret i32 %f2
}
