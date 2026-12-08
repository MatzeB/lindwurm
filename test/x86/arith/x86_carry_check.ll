target triple = "x86_64-unknown-linux-gnu"

@word = internal global i64 0
@dword = internal global i32 0
@errors = internal global i32 0
@add = private constant [12 x i8] c"carry chain\00"
@subtract = private constant [14 x i8] c"borrow chain!\00"
@call = private constant [17 x i8] c"carry through CF\00"
@pair = private constant [12 x i8] c"borrow pair\00"

declare i32 @puts(ptr)
declare i64 @add_chain(i64, i64, i64, i64, ptr)
declare i32 @add_chain32(i32, i32, i32, i32, ptr)
declare i32 @sub_chain(i8, i32, i32, i32, i32, ptr)
declare i64 @add_across_call(i64, i64, i64)
declare i64 @long_chain_call(i64, i64, i64, i64)
declare {i8, i64} @borrow64(i8, i64, i64)

define i64 @uses_low(i64 %low) {
  %r = xor i64 %low, 3
  ret i64 %r
}

define internal void @check(i1 %ok, ptr %label) {
  br i1 %ok, label %done, label %bad
bad:
  %unused = call i32 @puts(ptr %label)
  %old = load i32, ptr @errors
  %next = add i32 %old, 1
  store i32 %next, ptr @errors
  br label %done
done:
  ret void
}

define i32 @main() {
  %a = call i64 @add_chain(i64 -1, i64 1, i64 7, i64 8, ptr @word)
  %a_low = load i64, ptr @word
  %a_ok = icmp eq i64 %a, 16
  %a_low_ok = icmp eq i64 %a_low, 0
  %a_both = and i1 %a_ok, %a_low_ok
  call void @check(i1 %a_both, ptr @add)
  %b = call i32 @add_chain32(i32 -1, i32 1, i32 7, i32 8, ptr @dword)
  %b_low = load i32, ptr @dword
  %b_ok = icmp eq i32 %b, 16
  %b_low_ok = icmp eq i32 %b_low, 0
  %b_both = and i1 %b_ok, %b_low_ok
  call void @check(i1 %b_both, ptr @add)
  %c = call i32 @sub_chain(i8 -128, i32 0, i32 0, i32 42, i32 1, ptr @dword)
  %c_low = load i32, ptr @dword
  %c_ok = icmp eq i32 %c, 40
  %c_low_ok = icmp eq i32 %c_low, -1
  %c_both = and i1 %c_ok, %c_low_ok
  call void @check(i1 %c_both, ptr @subtract)
  %d = call i64 @add_across_call(i64 -1, i64 1, i64 6)
  %d_ok = icmp eq i64 %d, 10
  call void @check(i1 %d_ok, ptr @call)
  %e = call i64 @long_chain_call(i64 -1, i64 1, i64 -1, i64 0)
  %e_ok = icmp eq i64 %e, 5
  call void @check(i1 %e_ok, ptr @call)
  %f = call {i8, i64} @borrow64(i8 2, i64 0, i64 0)
  %flag = extractvalue {i8, i64} %f, 0
  %result = extractvalue {i8, i64} %f, 1
  %flag_ok = icmp eq i8 %flag, 1
  %result_ok = icmp eq i64 %result, -1
  %f_ok = and i1 %flag_ok, %result_ok
  call void @check(i1 %f_ok, ptr @pair)
  %status = load i32, ptr @errors
  ret i32 %status
}
