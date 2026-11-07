target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-i128:128-n8:16:32:64-S128"
declare i64 @byte_offset(i8)
declare i32 @scaled32(i32)
declare i64 @shifted64(i64)
declare i64 @extended32(i32)
declare i64 @extended16(i16)
declare i32 @puts(ptr)
@name = private constant [18 x i8] c"scaled shift pair\00"

define i32 @check(i1 %ok) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr @name)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  br label %loop
loop:
  %i = phi i64 [ 0, %0 ], [ %next, %loop ]
  %x = phi i64 [ -1, %0 ], [ %random, %loop ]
  %errors = phi i32 [ 0, %0 ], [ %sum, %loop ]
  %byte = trunc i64 %i to i8
  %a = call i64 @byte_offset(i8 %byte)
  %expect_a = and i64 %i, 240
  %oka = icmp eq i64 %a, %expect_a
  %ea = call i32 @check(i1 %oka)
  %word = trunc i64 %x to i32
  %half = trunc i64 %x to i16
  %b = call i32 @scaled32(i32 %word)
  %expect_b = and i32 %word, -16
  %okb = icmp eq i32 %b, %expect_b
  %eb = call i32 @check(i1 %okb)
  %c = call i64 @shifted64(i64 %x)
  %expect_c = and i64 %x, -16
  %okc = icmp eq i64 %c, %expect_c
  %ec = call i32 @check(i1 %okc)
  %d = call i64 @extended32(i32 %word)
  %expect_d = and i64 %x, 4294967280
  %okd = icmp eq i64 %d, %expect_d
  %ed = call i32 @check(i1 %okd)
  %e = call i64 @extended16(i16 %half)
  %expect_e = and i64 %x, 65528
  %oke = icmp eq i64 %e, %expect_e
  %ee = call i32 @check(i1 %oke)
  %ab = add i32 %ea, %eb
  %cd = add i32 %ec, %ed
  %abcd = add i32 %ab, %cd
  %all = add i32 %abcd, %ee
  %sum = add i32 %errors, %all
  %next = add i64 %i, 1
  %product = mul i64 %x, 6364136223846793005
  %random = add i64 %product, 1442695040888963407
  %done = icmp eq i64 %next, 4096
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %sum
}
