; Execution checker compiled by cg_test.py, independently of the tested module.
; A failed check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
declare i32 @puts(ptr)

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

define internal i64 @random(i64 %seed) {
entry:
  %a = shl i64 %seed, 13
  %b = xor i64 %seed, %a
  %c = lshr i64 %b, 7
  %d = xor i64 %b, %c
  %e = shl i64 %d, 17
  %next = xor i64 %d, %e
  ret i64 %next
}

@right = internal global i64 0
@edges = private constant [16 x i64] [i64 0, i64 1, i64 2, i64 127, i64 128, i64 255, i64 32767, i64 32768, i64 65535, i64 4294967295, i64 2147483647, i64 2147483648, i64 9223372036854775807, i64 -9223372036854775808, i64 -1, i64 -2]
define i64 @compare_rhs() {
entry:
  %r = load i64, ptr @right
  ret i64 %r
}
@width64 = private constant [23 x i8] c"spilled comparison i64\00"
declare i32 @compare64(i64)
define internal void @test64(i64 %a, i64 %b) {
entry:
  %actual = call i32 @compare64(i64 %a)
  %extra = and i32 %actual, -64
  %extra_ok = icmp eq i32 %extra, 0
  call void @check(i1 %extra_ok, ptr @width64)
  %c0 = icmp eq i64 %a, %b
  %bit0 = zext i1 %c0 to i32
  %shift0 = shl i32 %bit0, 0
  %actual_bit0 = and i32 %actual, 1
  %ok0 = icmp eq i32 %actual_bit0, %shift0
  call void @check(i1 %ok0, ptr @width64)
  %c1 = icmp ne i64 %a, %b
  %bit1 = zext i1 %c1 to i32
  %shift1 = shl i32 %bit1, 1
  %actual_bit1 = and i32 %actual, 2
  %ok1 = icmp eq i32 %actual_bit1, %shift1
  call void @check(i1 %ok1, ptr @width64)
  %c2 = icmp slt i64 %a, %b
  %bit2 = zext i1 %c2 to i32
  %shift2 = shl i32 %bit2, 2
  %actual_bit2 = and i32 %actual, 4
  %ok2 = icmp eq i32 %actual_bit2, %shift2
  call void @check(i1 %ok2, ptr @width64)
  %c3 = icmp sgt i64 %a, %b
  %bit3 = zext i1 %c3 to i32
  %shift3 = shl i32 %bit3, 3
  %actual_bit3 = and i32 %actual, 8
  %ok3 = icmp eq i32 %actual_bit3, %shift3
  call void @check(i1 %ok3, ptr @width64)
  %c4 = icmp ult i64 %a, %b
  %bit4 = zext i1 %c4 to i32
  %shift4 = shl i32 %bit4, 4
  %actual_bit4 = and i32 %actual, 16
  %ok4 = icmp eq i32 %actual_bit4, %shift4
  call void @check(i1 %ok4, ptr @width64)
  %c5 = icmp ugt i64 %a, %b
  %bit5 = zext i1 %c5 to i32
  %shift5 = shl i32 %bit5, 5
  %actual_bit5 = and i32 %actual, 32
  %ok5 = icmp eq i32 %actual_bit5, %shift5
  call void @check(i1 %ok5, ptr @width64)
  ret void
}
@width32 = private constant [23 x i8] c"spilled comparison i32\00"
declare i32 @compare32(i32)
define internal void @test32(i32 %a, i32 %b) {
entry:
  %actual = call i32 @compare32(i32 %a)
  %extra = and i32 %actual, -64
  %extra_ok = icmp eq i32 %extra, 0
  call void @check(i1 %extra_ok, ptr @width32)
  %c0 = icmp eq i32 %a, %b
  %bit0 = zext i1 %c0 to i32
  %shift0 = shl i32 %bit0, 0
  %actual_bit0 = and i32 %actual, 1
  %ok0 = icmp eq i32 %actual_bit0, %shift0
  call void @check(i1 %ok0, ptr @width32)
  %c1 = icmp ne i32 %a, %b
  %bit1 = zext i1 %c1 to i32
  %shift1 = shl i32 %bit1, 1
  %actual_bit1 = and i32 %actual, 2
  %ok1 = icmp eq i32 %actual_bit1, %shift1
  call void @check(i1 %ok1, ptr @width32)
  %c2 = icmp slt i32 %a, %b
  %bit2 = zext i1 %c2 to i32
  %shift2 = shl i32 %bit2, 2
  %actual_bit2 = and i32 %actual, 4
  %ok2 = icmp eq i32 %actual_bit2, %shift2
  call void @check(i1 %ok2, ptr @width32)
  %c3 = icmp sgt i32 %a, %b
  %bit3 = zext i1 %c3 to i32
  %shift3 = shl i32 %bit3, 3
  %actual_bit3 = and i32 %actual, 8
  %ok3 = icmp eq i32 %actual_bit3, %shift3
  call void @check(i1 %ok3, ptr @width32)
  %c4 = icmp ult i32 %a, %b
  %bit4 = zext i1 %c4 to i32
  %shift4 = shl i32 %bit4, 4
  %actual_bit4 = and i32 %actual, 16
  %ok4 = icmp eq i32 %actual_bit4, %shift4
  call void @check(i1 %ok4, ptr @width32)
  %c5 = icmp ugt i32 %a, %b
  %bit5 = zext i1 %c5 to i32
  %shift5 = shl i32 %bit5, 5
  %actual_bit5 = and i32 %actual, 32
  %ok5 = icmp eq i32 %actual_bit5, %shift5
  call void @check(i1 %ok5, ptr @width32)
  ret void
}
@width16 = private constant [23 x i8] c"spilled comparison i16\00"
declare i32 @compare16(i16)
define internal void @test16(i16 %a, i16 %b) {
entry:
  %actual = call i32 @compare16(i16 %a)
  %extra = and i32 %actual, -64
  %extra_ok = icmp eq i32 %extra, 0
  call void @check(i1 %extra_ok, ptr @width16)
  %c0 = icmp eq i16 %a, %b
  %bit0 = zext i1 %c0 to i32
  %shift0 = shl i32 %bit0, 0
  %actual_bit0 = and i32 %actual, 1
  %ok0 = icmp eq i32 %actual_bit0, %shift0
  call void @check(i1 %ok0, ptr @width16)
  %c1 = icmp ne i16 %a, %b
  %bit1 = zext i1 %c1 to i32
  %shift1 = shl i32 %bit1, 1
  %actual_bit1 = and i32 %actual, 2
  %ok1 = icmp eq i32 %actual_bit1, %shift1
  call void @check(i1 %ok1, ptr @width16)
  %c2 = icmp slt i16 %a, %b
  %bit2 = zext i1 %c2 to i32
  %shift2 = shl i32 %bit2, 2
  %actual_bit2 = and i32 %actual, 4
  %ok2 = icmp eq i32 %actual_bit2, %shift2
  call void @check(i1 %ok2, ptr @width16)
  %c3 = icmp sgt i16 %a, %b
  %bit3 = zext i1 %c3 to i32
  %shift3 = shl i32 %bit3, 3
  %actual_bit3 = and i32 %actual, 8
  %ok3 = icmp eq i32 %actual_bit3, %shift3
  call void @check(i1 %ok3, ptr @width16)
  %c4 = icmp ult i16 %a, %b
  %bit4 = zext i1 %c4 to i32
  %shift4 = shl i32 %bit4, 4
  %actual_bit4 = and i32 %actual, 16
  %ok4 = icmp eq i32 %actual_bit4, %shift4
  call void @check(i1 %ok4, ptr @width16)
  %c5 = icmp ugt i16 %a, %b
  %bit5 = zext i1 %c5 to i32
  %shift5 = shl i32 %bit5, 5
  %actual_bit5 = and i32 %actual, 32
  %ok5 = icmp eq i32 %actual_bit5, %shift5
  call void @check(i1 %ok5, ptr @width16)
  ret void
}
@width8 = private constant [22 x i8] c"spilled comparison i8\00"
declare i32 @compare8(i8)
define internal void @test8(i8 %a, i8 %b) {
entry:
  %actual = call i32 @compare8(i8 %a)
  %extra = and i32 %actual, -64
  %extra_ok = icmp eq i32 %extra, 0
  call void @check(i1 %extra_ok, ptr @width8)
  %c0 = icmp eq i8 %a, %b
  %bit0 = zext i1 %c0 to i32
  %shift0 = shl i32 %bit0, 0
  %actual_bit0 = and i32 %actual, 1
  %ok0 = icmp eq i32 %actual_bit0, %shift0
  call void @check(i1 %ok0, ptr @width8)
  %c1 = icmp ne i8 %a, %b
  %bit1 = zext i1 %c1 to i32
  %shift1 = shl i32 %bit1, 1
  %actual_bit1 = and i32 %actual, 2
  %ok1 = icmp eq i32 %actual_bit1, %shift1
  call void @check(i1 %ok1, ptr @width8)
  %c2 = icmp slt i8 %a, %b
  %bit2 = zext i1 %c2 to i32
  %shift2 = shl i32 %bit2, 2
  %actual_bit2 = and i32 %actual, 4
  %ok2 = icmp eq i32 %actual_bit2, %shift2
  call void @check(i1 %ok2, ptr @width8)
  %c3 = icmp sgt i8 %a, %b
  %bit3 = zext i1 %c3 to i32
  %shift3 = shl i32 %bit3, 3
  %actual_bit3 = and i32 %actual, 8
  %ok3 = icmp eq i32 %actual_bit3, %shift3
  call void @check(i1 %ok3, ptr @width8)
  %c4 = icmp ult i8 %a, %b
  %bit4 = zext i1 %c4 to i32
  %shift4 = shl i32 %bit4, 4
  %actual_bit4 = and i32 %actual, 16
  %ok4 = icmp eq i32 %actual_bit4, %shift4
  call void @check(i1 %ok4, ptr @width8)
  %c5 = icmp ugt i8 %a, %b
  %bit5 = zext i1 %c5 to i32
  %shift5 = shl i32 %bit5, 5
  %actual_bit5 = and i32 %actual, 32
  %ok5 = icmp eq i32 %actual_bit5, %shift5
  call void @check(i1 %ok5, ptr @width8)
  ret void
}
define internal void @test(i64 %a, i64 %b) {
entry:
  store i64 %b, ptr @right
  call void @test64(i64 %a, i64 %b)
  %a32 = trunc i64 %a to i32
  %b32 = trunc i64 %b to i32
  call void @test32(i32 %a32, i32 %b32)
  %a16 = trunc i64 %a to i16
  %b16 = trunc i64 %b to i16
  call void @test16(i16 %a16, i16 %b16)
  %a8 = trunc i64 %a to i8
  %b8 = trunc i64 %b to i8
  call void @test8(i8 %a8, i8 %b8)
  ret void
}
define i32 @main() {
entry:
  br label %edges
edges:
  %i = phi i64 [0, %entry], [%next, %edges]
  %ai = udiv i64 %i, 16
  %bi = urem i64 %i, 16
  %ap = getelementptr i64, ptr @edges, i64 %ai
  %bp = getelementptr i64, ptr @edges, i64 %bi
  %a = load i64, ptr %ap
  %b = load i64, ptr %bp
  call void @test(i64 %a, i64 %b)
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 256
  br i1 %done, label %random, label %edges
random:
  %n = phi i64 [0, %edges], [%nn, %random]
  %seed = phi i64 [-6551730241629945121, %edges], [%rb, %random]
  %ra = call i64 @random(i64 %seed)
  %rb = call i64 @random(i64 %ra)
  call void @test(i64 %ra, i64 %rb)
  %nn = add i64 %n, 1
  %end = icmp eq i64 %nn, 4096
  br i1 %end, label %exit, label %random
exit:
  %nfail = load i32, ptr @failures
  ret i32 %nfail
}
