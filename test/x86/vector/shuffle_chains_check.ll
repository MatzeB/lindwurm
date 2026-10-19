; Runs the functions of shuffle_chains.ll (cg.shuffle_chains.t) on fixed
; inputs and compares each result with the one written out here. A failed
; check prints its number; the exit status counts the failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare i32 @memcmp(ptr, ptr, i64)
declare i32 @printf(ptr, ...)

declare void @interleave_24(ptr, i32)
declare void @interleave_12(ptr, i32)
declare void @interleave_12_sse2(ptr, i32)
declare void @float_chain(ptr, float)
declare void @constant_chain(ptr)
declare void @blend_dwords(ptr, ptr, ptr)
declare void @blend_words_sse41(ptr, ptr, ptr)
declare void @blend_bytes_sse2(ptr, ptr, ptr)

@format = private constant [11 x i8] c"failed %d\0A\00"
@out = internal global [24 x i32] zeroinitializer, align 32

@interleave.expected = private constant [24 x i32] [i32 0, i32 7, i32 1, i32 0, i32 7, i32 1, i32 0, i32 7, i32 1, i32 0, i32 7, i32 1, i32 0, i32 7, i32 1, i32 0, i32 7, i32 1, i32 0, i32 7, i32 1, i32 0, i32 7, i32 1]
@float_chain.expected = private constant [4 x float] [float 5.0, float 2.0, float 9.5, float 4.0]
@constant_chain.expected = private constant [8 x i32] [i32 8, i32 1, i32 6, i32 3, i32 0, i32 3, i32 6, i32 1]
@dwords.a = private constant [4 x i32] [i32 1, i32 2, i32 3, i32 4]
@dwords.b = private constant [4 x i32] [i32 5, i32 6, i32 7, i32 8]
@blend_dwords.expected = private constant [4 x i32] [i32 1, i32 6, i32 7, i32 4]
@words.a = private constant [8 x i16] [i16 1, i16 2, i16 3, i16 4, i16 5, i16 6, i16 7, i16 8]
@words.b = private constant [8 x i16] [i16 11, i16 12, i16 13, i16 14, i16 15, i16 16, i16 17, i16 18]
; Lane 6 is poison and not compared.
@blend_words.expected = private constant [8 x i16] [i16 11, i16 2, i16 3, i16 14, i16 15, i16 6, i16 0, i16 18]
@bytes.a = private constant [16 x i8] [i8 0, i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7, i8 8, i8 9, i8 10, i8 11, i8 12, i8 13, i8 14, i8 15]
@bytes.b = private constant [16 x i8] [i8 100, i8 101, i8 102, i8 103, i8 104, i8 105, i8 106, i8 107, i8 108, i8 109, i8 110, i8 111, i8 112, i8 113, i8 114, i8 115]
@blend_bytes.expected = private constant [16 x i8] [i8 100, i8 1, i8 102, i8 3, i8 4, i8 5, i8 106, i8 107, i8 8, i8 9, i8 10, i8 111, i8 12, i8 113, i8 14, i8 15]

define internal i32 @check(i32 %number, ptr %actual, ptr %expected, i64 %size) {
  %c = call i32 @memcmp(ptr %actual, ptr %expected, i64 %size)
  %same = icmp eq i32 %c, 0
  br i1 %same, label %ok, label %failed
ok:
  ret i32 0
failed:
  call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  ret i32 1
}

define i32 @main() {
  call void @interleave_24(ptr @out, i32 7)
  %r0 = call i32 @check(i32 0, ptr @out, ptr @interleave.expected, i64 96)
  call void @interleave_12(ptr @out, i32 7)
  %r1 = call i32 @check(i32 1, ptr @out, ptr @interleave.expected, i64 48)
  call void @interleave_12_sse2(ptr @out, i32 7)
  %r2 = call i32 @check(i32 2, ptr @out, ptr @interleave.expected, i64 48)
  call void @float_chain(ptr @out, float 9.5)
  %r3 = call i32 @check(i32 3, ptr @out, ptr @float_chain.expected, i64 16)
  call void @constant_chain(ptr @out)
  %r4 = call i32 @check(i32 4, ptr @out, ptr @constant_chain.expected, i64 32)
  call void @blend_dwords(ptr @out, ptr @dwords.a, ptr @dwords.b)
  %r5 = call i32 @check(i32 5, ptr @out, ptr @blend_dwords.expected, i64 16)
  call void @blend_words_sse41(ptr @out, ptr @words.a, ptr @words.b)
  %r6 = call i32 @check(i32 6, ptr @out, ptr @blend_words.expected, i64 12)
  %last = getelementptr inbounds i8, ptr @out, i64 14
  %r7 = call i32 @check(i32 7, ptr %last, ptr getelementptr inbounds (i8, ptr @blend_words.expected, i64 14), i64 2)
  call void @blend_bytes_sse2(ptr @out, ptr @bytes.a, ptr @bytes.b)
  %r8 = call i32 @check(i32 8, ptr @out, ptr @blend_bytes.expected, i64 16)
  %s1 = add i32 %r0, %r1
  %s2 = add i32 %s1, %r2
  %s3 = add i32 %s2, %r3
  %s4 = add i32 %s3, %r4
  %s5 = add i32 %s4, %r5
  %s6 = add i32 %s5, %r6
  %s7 = add i32 %s6, %r7
  %s8 = add i32 %s7, %r8
  ret i32 %s8
}
