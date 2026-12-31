; Each access's last active lane ends at an inaccessible page: the lanes
; that widening adds must not fault, and a store must leave the inactive
; lanes alone.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@word_data = private constant [13 x i16] [i16 1, i16 2, i16 3, i16 4, i16 5, i16 6, i16 7, i16 8, i16 9, i16 10, i16 11, i16 12, i16 13]
@word_new = private constant [13 x i16] [i16 201, i16 202, i16 203, i16 204, i16 205, i16 206, i16 207, i16 208, i16 209, i16 210, i16 211, i16 212, i16 213]
@words_expected = private constant [4 x i16] [i16 1, i16 5, i16 13, i16 9]
@whole_expected = private constant [13 x i16] [i16 1, i16 -1, i16 -1, i16 -1, i16 5, i16 -1, i16 -1, i16 -1, i16 9, i16 -1, i16 -1, i16 -1, i16 13]
@store_expected = private constant [13 x i16] [i16 201, i16 2, i16 3, i16 4, i16 205, i16 6, i16 7, i16 8, i16 209, i16 10, i16 11, i16 12, i16 213]
@word_mask = private constant [13 x i8] [i8 1, i8 0, i8 0, i8 1, i8 0, i8 0, i8 1, i8 0, i8 0, i8 1, i8 0, i8 0, i8 1]
@variable_expected = private constant [13 x i16] [i16 1, i16 0, i16 0, i16 4, i16 0, i16 0, i16 7, i16 0, i16 0, i16 10, i16 0, i16 0, i16 13]
@bits_expected = private constant [13 x i16] [i16 1, i16 0, i16 3, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 13]
@bits_store_expected = private constant [13 x i16] [i16 201, i16 2, i16 203, i16 4, i16 5, i16 6, i16 7, i16 8, i16 9, i16 10, i16 11, i16 12, i16 213]
@float_data = private constant [5 x float] [float 1.0, float 2.0, float 3.0, float 4.0, float 5.0]
@float_expected = private constant [5 x float] [float 1.0, float 0.5, float 3.0, float 0.5, float 5.0]
@byte_data = private constant [7 x i8] [i8 1, i8 2, i8 3, i8 4, i8 5, i8 6, i8 7]
@byte_expected = private constant [7 x i8] [i8 1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 7]
@qword_data = private constant [3 x i64] [i64 11, i64 22, i64 33]
@qword_new = private constant [3 x i64] [i64 44, i64 55, i64 66]
@qword_expected = private constant [3 x i64] [i64 44, i64 22, i64 66]
@dword_data = private constant [3 x i32] [i32 7, i32 8, i32 9]
@dword_mask = private constant [3 x i32] [i32 1, i32 0, i32 1]
@dword_expected = private constant [3 x i32] [i32 7, i32 0, i32 9]

@failures = private global i32 0
@out = private global [32 x i8] zeroinitializer, align 16

@m_words = private constant [6 x i8] c"words\00"
@m_whole = private constant [12 x i8] c"words_whole\00"
@m_store = private constant [12 x i8] c"words_store\00"
@m_variable = private constant [15 x i8] c"words_variable\00"
@m_bits = private constant [11 x i8] c"words_bits\00"
@m_bits_store = private constant [17 x i8] c"words_bits_store\00"
@m_floats = private constant [7 x i8] c"floats\00"
@m_bytes = private constant [6 x i8] c"bytes\00"
@m_qwords = private constant [13 x i8] c"qwords_store\00"
@m_dvar = private constant [24 x i8] c"dwords_variable_haswell\00"
@m_dconst = private constant [24 x i8] c"dwords_constant_haswell\00"

declare void @words(ptr, ptr)
declare void @words_whole(ptr, ptr)
declare void @words_store(ptr, ptr)
declare void @words_variable(ptr, ptr, ptr)
declare void @words_bits(ptr, i64, ptr)
declare void @words_bits_store(ptr, ptr, i64)
declare void @floats(ptr, ptr)
declare void @bytes(ptr, ptr)
declare void @qwords_store(ptr, ptr)
declare void @dwords_variable_haswell(ptr, ptr, ptr)
declare void @dwords_constant_haswell(ptr, ptr)
declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare i32 @memcmp(ptr, ptr, i64)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare i32 @puts(ptr)

define private void @check(ptr %got, ptr %expected, i64 %size, ptr %message) {
  %c = call i32 @memcmp(ptr %got, ptr %expected, i64 %size)
  %bad = icmp ne i32 %c, 0
  br i1 %bad, label %fail, label %done
fail:
  %n = load i32, ptr @failures
  %n1 = add i32 %n, 1
  store i32 %n1, ptr @failures
  %ignored = call i32 @puts(ptr %message)
  br label %done
done:
  ret void
}

; `size` bytes of `data` placed to end at the guard page.
define private ptr @place(ptr %guard, ptr %data, i64 %size) {
  %neg = sub i64 0, %size
  %p = getelementptr i8, ptr %guard, i64 %neg
  call void @llvm.memcpy.p0.p0.i64(ptr %p, ptr %data, i64 %size, i1 false)
  ret ptr %p
}

define i32 @main() {
  %pages = call ptr @mmap(ptr null, i64 8192, i32 3, i32 34, i32 -1, i64 0)
  %guard = getelementptr i8, ptr %pages, i64 4096
  %protected = call i32 @mprotect(ptr %guard, i64 4096, i32 0)
  %p1 = call ptr @place(ptr %guard, ptr @word_data, i64 26)
  call void @words(ptr %p1, ptr @out)
  call void @check(ptr @out, ptr @words_expected, i64 8, ptr @m_words)
  call void @words_whole(ptr %p1, ptr @out)
  call void @check(ptr @out, ptr @whole_expected, i64 26, ptr @m_whole)
  call void @words_variable(ptr %p1, ptr @word_mask, ptr @out)
  call void @check(ptr @out, ptr @variable_expected, i64 26, ptr @m_variable)
  ; Lanes 0, 2 and 12; bits above the 13th are ignored.
  call void @words_bits(ptr %p1, i64 -4091, ptr @out)
  call void @check(ptr @out, ptr @bits_expected, i64 26, ptr @m_bits)
  call void @words_store(ptr @word_new, ptr %p1)
  call void @check(ptr %p1, ptr @store_expected, i64 26, ptr @m_store)
  %p1b = call ptr @place(ptr %guard, ptr @word_data, i64 26)
  call void @words_bits_store(ptr @word_new, ptr %p1b, i64 -4091)
  call void @check(ptr %p1b, ptr @bits_store_expected, i64 26, ptr @m_bits_store)
  %p2 = call ptr @place(ptr %guard, ptr @float_data, i64 20)
  call void @floats(ptr %p2, ptr @out)
  call void @check(ptr @out, ptr @float_expected, i64 20, ptr @m_floats)
  %p3 = call ptr @place(ptr %guard, ptr @byte_data, i64 7)
  call void @bytes(ptr %p3, ptr @out)
  call void @check(ptr @out, ptr @byte_expected, i64 7, ptr @m_bytes)
  %p4 = call ptr @place(ptr %guard, ptr @qword_data, i64 24)
  call void @qwords_store(ptr @qword_new, ptr %p4)
  call void @check(ptr %p4, ptr @qword_expected, i64 24, ptr @m_qwords)
  %p5 = call ptr @place(ptr %guard, ptr @dword_data, i64 12)
  call void @dwords_variable_haswell(ptr %p5, ptr @dword_mask, ptr @out)
  call void @check(ptr @out, ptr @dword_expected, i64 12, ptr @m_dvar)
  call void @dwords_constant_haswell(ptr %p5, ptr @out)
  call void @check(ptr @out, ptr @dword_expected, i64 12, ptr @m_dconst)
  %n = load i32, ptr @failures
  ret i32 %n
}
