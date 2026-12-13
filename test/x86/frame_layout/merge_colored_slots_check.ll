target triple = "x86_64-unknown-linux-gnu"

@local_bad = private constant [22 x i8] c"wrong local spill arm\00"
@incoming_bad = private constant [20 x i8] c"wrong incoming slot\00"
@ok = private constant [17 x i8] c"colored slots ok\00"

declare i64 @colored(i32, i64)
declare i64 @incoming(i32, i64, i64)
declare i32 @puts(ptr)

define internal i32 @check(i1 %correct, ptr %message) {
  br i1 %correct, label %good, label %bad
good:
  ret i32 0
bad:
  call i32 @puts(ptr %message)
  ret i32 1
}

define i32 @main() {
  %a = call i64 @colored(i32 0, i64 1234567)
  %b = call i64 @colored(i32 1, i64 -7654321)
  %a_ok = icmp eq i64 %a, 1234567
  %b_ok = icmp eq i64 %b, -7654321
  %local = and i1 %a_ok, %b_ok
  %local_error = call i32 @check(i1 %local, ptr @local_bad)
  %c = call i64 @incoming(i32 0, i64 1234567, i64 -7654321)
  %d = call i64 @incoming(i32 1, i64 1234567, i64 -7654321)
  %c_ok = icmp eq i64 %c, 1234567
  %d_ok = icmp eq i64 %d, -7654321
  %incoming = and i1 %c_ok, %d_ok
  %incoming_error = call i32 @check(i1 %incoming, ptr @incoming_bad)
  %errors = add i32 %local_error, %incoming_error
  %correct = icmp eq i32 %errors, 0
  br i1 %correct, label %print, label %exit
print:
  call i32 @puts(ptr @ok)
  br label %exit
exit:
  ret i32 %errors
}
