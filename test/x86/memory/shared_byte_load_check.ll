target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@buffer = internal global [4 x i8] zeroinitializer
@name = private constant [24 x i8] c"shared signed byte load\00"
declare i64 @signed_byte_hash(ptr)
declare i64 @both_views(ptr)
declare {i64, i64} @frozen_views(ptr, i1)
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
define i32 @main() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %fails = phi i32 [0, %entry], [%sum, %loop]
  %byte = trunc i64 %i to i8
  %signed32 = sext i8 %byte to i32
  %signed = sext i32 %signed32 to i64
  store i8 %byte, ptr @buffer
  %views = call i64 @both_views(ptr @buffer)
  %wantviews = add i64 %i, %signed
  %viewsok = icmp eq i64 %views, %wantviews
  %choice = trunc i64 %i to i1
  %pair = call {i64, i64} @frozen_views(ptr @buffer, i1 %choice)
  %u = extractvalue {i64, i64} %pair, 0
  %s = extractvalue {i64, i64} %pair, 1
  %raw = trunc i64 %u to i8
  %sign = sext i8 %raw to i64
  %frozenok = icmp eq i64 %sign, %s
  %p1 = getelementptr i8, ptr @buffer, i64 1
  %p2 = getelementptr i8, ptr @buffer, i64 2
  %p3 = getelementptr i8, ptr @buffer, i64 3
  store i8 -128, ptr %p1
  store i8 127, ptr %p2
  store i8 0, ptr %p3
  %actual = call i64 @signed_byte_hash(ptr @buffer)
  %step1 = mul i64 %signed, 5
  %step2 = add i64 %step1, -128
  %step3 = mul i64 %step2, 5
  %nonempty = add i64 %step3, 127
  %empty = icmp eq i64 %i, 0
  %expected = select i1 %empty, i64 0, i64 %nonempty
  %hashok = icmp eq i64 %actual, %expected
  %zero = load i8, ptr @buffer
  %cleared = icmp eq i8 %zero, 0
  %good0 = and i1 %hashok, %viewsok
  %good = and i1 %good0, %frozenok
  %allgood = and i1 %good, %cleared
  %f = call i32 @check(i1 %allgood, ptr @name)
  %sum = add i32 %fails, %f
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 256
  br i1 %more, label %loop, label %done
done:
  ret i32 %sum
}
