target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@values = constant [8 x i64] [i64 0, i64 1, i64 -1, i64 9223372036854775807, i64 -9223372036854775808, i64 53668, i64 -52774, i64 4294967295]
@name = private constant [27 x i8] c"implicit multiply constant\00"
declare i64 @quotient53668(i64)
declare i64 @quotient52774(i64)
declare i32 @puts(ptr)
define i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %name)
  ret i32 1
pass:
  ret i32 0
}
; Independent restoring division: no multiply or native division oracle.
define internal i64 @reference(i64 %x, i64 %d) {
entry:
  %negative = icmp slt i64 %x, 0
  %negated = sub i64 0, %x
  %mag = select i1 %negative, i64 %negated, i64 %x
  br label %loop
loop:
  %shift = phi i64 [63, %entry], [%prev, %loop]
  %q = phi i64 [0, %entry], [%qnext, %loop]
  %r = phi i64 [0, %entry], [%rnext, %loop]
  %word = lshr i64 %mag, %shift
  %bit = and i64 %word, 1
  %twice = shl i64 %r, 1
  %incoming = or i64 %twice, %bit
  %take = icmp uge i64 %incoming, %d
  %difference = sub i64 %incoming, %d
  %rnext = select i1 %take, i64 %difference, i64 %incoming
  %qshift = shl i64 %q, 1
  %qbit = zext i1 %take to i64
  %qnext = or i64 %qshift, %qbit
  %prev = sub i64 %shift, 1
  %done = icmp eq i64 %shift, 0
  br i1 %done, label %exit, label %loop
exit:
  %minus = sub i64 0, %qnext
  %result = select i1 %negative, i64 %minus, i64 %qnext
  ret i64 %result
}
define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %seed = phi i64 [8258226458514952110, %entry], [%newseed, %loop]
  %fails = phi i32 [0, %entry], [%sum, %loop]
  %a = shl i64 %seed, 13
  %b = xor i64 %seed, %a
  %c = lshr i64 %b, 7
  %d = xor i64 %b, %c
  %e = shl i64 %d, 17
  %newseed = xor i64 %d, %e
  %index = and i64 %i, 7
  %p = getelementptr [8 x i64], ptr @values, i64 0, i64 %index
  %boundary = load i64, ptr %p
  %early = icmp ult i64 %i, 8
  %v = select i1 %early, i64 %boundary, i64 %newseed
  %a0 = call i64 @quotient53668(i64 %v)
  %e0 = call i64 @reference(i64 %v, i64 53668)
  %a1 = call i64 @quotient52774(i64 %v)
  %e1 = call i64 @reference(i64 %v, i64 52774)
  %ok0 = icmp eq i64 %a0, %e0
  %ok1 = icmp eq i64 %a1, %e1
  %both = and i1 %ok0, %ok1
  %f = call i32 @check(i1 %both, ptr @name)
  %sum = add i32 %fails, %f
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 1024
  br i1 %more, label %loop, label %done
done:
  ret i32 %sum
}
