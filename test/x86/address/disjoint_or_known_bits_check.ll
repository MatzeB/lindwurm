target triple = "x86_64-unknown-linux-gnu"
@failure = private constant [27 x i8] c"disjoint OR result differs\00"
declare i32 @puts(ptr)
declare i64 @join(i64, i64)
declare i32 @join32(i32, i32)
declare i64 @overlap(i64, i64)
declare i64 @unknown(i64, i64)
declare i64 @shared_shift(i64, i64)
declare i1 @zero_test(i64, i64)
declare i64 @tagged(i64)
define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %good ]
  %x0 = mul i64 %i, -7046029254386353131
  %x = xor i64 %x0, -1
  %y = mul i64 %i, -4417276706812531889
  %a = and i64 %x, 7
  %b = shl i64 %y, 3
  %expected = or i64 %a, %b
  %got = call i64 @join(i64 %x, i64 %y)
  %ok0 = icmp eq i64 %got, %expected
  %x32 = trunc i64 %x to i32
  %y32 = trunc i64 %y to i32
  %a32 = and i32 %x32, 3
  %b32 = shl i32 %y32, 2
  %expected32 = or i32 %a32, %b32
  %got32 = call i32 @join32(i32 %x32, i32 %y32)
  %ok1 = icmp eq i32 %got32, %expected32
  %a15 = and i64 %x, 15
  %eo = or i64 %a15, %b
  %go = call i64 @overlap(i64 %x, i64 %y)
  %ok2 = icmp eq i64 %eo, %go
  %eu = or i64 %x, %y
  %gu = call i64 @unknown(i64 %x, i64 %y)
  %ok3 = icmp eq i64 %eu, %gu
  %es = xor i64 %expected, %y
  %gs = call i64 @shared_shift(i64 %x, i64 %y)
  %ok4 = icmp eq i64 %es, %gs
  %ez = icmp eq i64 %expected, 0
  %gz = call i1 @zero_test(i64 %x, i64 %y)
  %ok5 = icmp eq i1 %ez, %gz
  %at = and i64 %x, -8
  %et = or i64 %at, 3
  %gt = call i64 @tagged(i64 %x)
  %ok6 = icmp eq i64 %et, %gt
  %ok01 = and i1 %ok0, %ok1
  %ok23 = and i1 %ok2, %ok3
  %ok45 = and i1 %ok4, %ok5
  %ok03 = and i1 %ok01, %ok23
  %ok46 = and i1 %ok45, %ok6
  %ok = and i1 %ok03, %ok46
  br i1 %ok, label %good, label %bad
good:
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 1024
  br i1 %done, label %exit, label %loop
bad:
  %r = call i32 @puts(ptr @failure)
  ret i32 1
exit:
  ret i32 0
}
