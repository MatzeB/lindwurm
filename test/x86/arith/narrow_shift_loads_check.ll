; Exhaustive byte/word values against i32 reference shifts and mixed uses.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
@word = global i16 0, align 2
@byte = global i8 0, align 1
@word_error = private constant [16 x i8] c"word %d failed\0A\00"
@byte_error = private constant [16 x i8] c"byte %d failed\0A\00"
declare i32 @printf(ptr, ...)
declare i32 @ashr_word(ptr)
declare i32 @ashr_byte(ptr)
declare i32 @lshr_word(ptr)
declare i32 @lshr_byte(ptr)
declare i64 @mixed_word(ptr)
declare i32 @signed_majority(ptr)
declare i32 @shift_count(ptr, i16)
declare i32 @volatile_ashr_word(ptr)

define i32 @main() {
entry:
  br label %words
words:
  %i = phi i32 [ 0, %entry ], [ %next, %word_next ]
  %n = trunc i32 %i to i16
  store i16 %n, ptr @word, align 2
  %flip = xor i32 %i, 32768
  %signed = sub i32 %flip, 32768
  %sa = ashr i32 %signed, 2
  %ua = lshr i32 %i, 2
  %a = call i32 @ashr_word(ptr @word)
  %b = call i32 @lshr_word(ptr @word)
  %ca = icmp eq i32 %a, %sa
  %cb = icmp eq i32 %b, %ua
  %lo = zext i32 %sa to i64
  %ul3 = lshr i32 %i, 3
  %hi = zext i32 %ul3 to i64
  %hshift = shl i64 %hi, 32
  %packed = or i64 %lo, %hshift
  %mixed = call i64 @mixed_word(ptr @word)
  %cm = icmp eq i64 %mixed, %packed
  %s1 = ashr i32 %signed, 1
  %s3 = ashr i32 %signed, 3
  %s13 = xor i32 %s1, %s3
  %expected = xor i32 %s13, %ua
  %majority = call i32 @signed_majority(ptr @word)
  %cj = icmp eq i32 %majority, %expected
  %vol = call i32 @volatile_ashr_word(ptr @word)
  %cv = icmp eq i32 %vol, %sa
  %cab = and i1 %ca, %cb
  %cmj = and i1 %cm, %cj
  %cam = and i1 %cab, %cmj
  %ok = and i1 %cam, %cv
  br i1 %ok, label %word_next, label %word_fail
word_next:
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, 65536
  br i1 %done, label %count, label %words
word_fail:
  %pw = call i32 (ptr, ...) @printf(ptr @word_error, i32 %i)
  ret i32 1
count:
  store i16 7, ptr @word, align 2
  %counted = call i32 @shift_count(ptr @word, i16 -12345)
  %cc = icmp eq i32 %counted, 65439
  br i1 %cc, label %bytes, label %count_fail
count_fail:
  %pc = call i32 (ptr, ...) @printf(ptr @word_error, i32 -1)
  ret i32 1
bytes:
  %j = phi i32 [ 0, %count ], [ %jn, %byte_next ]
  %small = trunc i32 %j to i8
  store i8 %small, ptr @byte, align 1
  %bf = xor i32 %j, 128
  %bs = sub i32 %bf, 128
  %expected_signed = ashr i32 %bs, 3
  %expected_unsigned = lshr i32 %j, 3
  %signed_byte = call i32 @ashr_byte(ptr @byte)
  %unsigned_byte = call i32 @lshr_byte(ptr @byte)
  %csb = icmp eq i32 %signed_byte, %expected_signed
  %cub = icmp eq i32 %unsigned_byte, %expected_unsigned
  %bok = and i1 %csb, %cub
  br i1 %bok, label %byte_next, label %byte_fail
byte_next:
  %jn = add i32 %j, 1
  %bdone = icmp eq i32 %jn, 256
  br i1 %bdone, label %exit, label %bytes
byte_fail:
  %pb = call i32 (ptr, ...) @printf(ptr @byte_error, i32 %j)
  ret i32 1
exit:
  ret i32 0
}
