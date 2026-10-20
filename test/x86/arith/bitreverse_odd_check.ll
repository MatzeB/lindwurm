; Independent bit-at-a-time oracle, compiled by cg_test.py.
target triple = "x86_64-unknown-linux-gnu"
@failures = internal global i32 0
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %failed
failed:
  call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

define internal i64 @reference(i64 %x, i64 %width) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %v = phi i64 [%x, %entry], [%shifted, %loop]
  %r = phi i64 [0, %entry], [%combined, %loop]
  %twice = shl i64 %r, 1
  %bit = and i64 %v, 1
  %combined = or i64 %twice, %bit
  %shifted = lshr i64 %v, 1
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %width
  br i1 %done, label %exit, label %loop
exit:
  ret i64 %combined
}

; All 13-bit inputs with high bits set, followed by pseudorandom i64s.
define internal void @test(ptr %fn, i64 %width, ptr %name) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %seed = phi i64 [123456789, %entry], [%random, %loop]
  %a = shl i64 %seed, 13
  %b = xor i64 %seed, %a
  %c = lshr i64 %b, 7
  %d = xor i64 %b, %c
  %e = shl i64 %d, 17
  %random = xor i64 %d, %e
  %early = icmp ult i64 %i, 8192
  %sequential = or i64 %i, -8192
  %input = select i1 %early, i64 %sequential, i64 %random
  %expected = call i64 @reference(i64 %input, i64 %width)
  %actual = call i64 %fn(i64 %input)
  %ok = icmp eq i64 %actual, %expected
  call void @check(i1 %ok, ptr %name)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 16384
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

@name1 = private constant [14 x i8] c"bitreverse i1\00"
declare i64 @reverse1(i64)
@name3 = private constant [14 x i8] c"bitreverse i3\00"
declare i64 @reverse3(i64)
@name7 = private constant [14 x i8] c"bitreverse i7\00"
declare i64 @reverse7(i64)
@name9 = private constant [14 x i8] c"bitreverse i9\00"
declare i64 @reverse9(i64)
@name13 = private constant [15 x i8] c"bitreverse i13\00"
declare i64 @reverse13(i64)
@name17 = private constant [15 x i8] c"bitreverse i17\00"
declare i64 @reverse17(i64)
@name31 = private constant [15 x i8] c"bitreverse i31\00"
declare i64 @reverse31(i64)
@name33 = private constant [15 x i8] c"bitreverse i33\00"
declare i64 @reverse33(i64)
@name63 = private constant [15 x i8] c"bitreverse i63\00"
declare i64 @reverse63(i64)

define i32 @main() {
  call void @test(ptr @reverse1, i64 1, ptr @name1)
  call void @test(ptr @reverse3, i64 3, ptr @name3)
  call void @test(ptr @reverse7, i64 7, ptr @name7)
  call void @test(ptr @reverse9, i64 9, ptr @name9)
  call void @test(ptr @reverse13, i64 13, ptr @name13)
  call void @test(ptr @reverse17, i64 17, ptr @name17)
  call void @test(ptr @reverse31, i64 31, ptr @name31)
  call void @test(ptr @reverse33, i64 33, ptr @name33)
  call void @test(ptr @reverse63, i64 63, ptr @name63)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
