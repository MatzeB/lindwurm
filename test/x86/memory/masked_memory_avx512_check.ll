; Active lanes end at an inaccessible page, and an inactive lane inside the
; page must keep its stored value. The word load merges its pass-through.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@byte_conditions = private constant <16 x i8> <i8 -1, i8 1, i8 -1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0>
@byte_low_conditions = private constant <16 x i8> <i8 -1, i8 1, i8 -1, i8 0, i8 0, i8 0, i8 0, i8 0, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1, i8 -1>
@word_mask = private constant <16 x i16> <i16 -1, i16 1, i16 -1, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0, i16 0>
@old = private constant <16 x i16> splat (i16 7), align 16
@out = private global <16 x i16> zeroinitializer, align 16
@byte_message = private constant [10 x i8] c"byte mask\00"
@word_message = private constant [10 x i8] c"word mask\00"

declare void @byte_mask(ptr, ptr, ptr)
declare void @byte_mask_low(ptr, ptr, ptr)
declare void @word_mask_merge(ptr, ptr, ptr, ptr)
declare ptr @mmap(ptr, i64, i32, i32, i32, i64)
declare i32 @mprotect(ptr, i64, i32)
declare i32 @puts(ptr)

define i32 @main() {
  %pages = call ptr @mmap(ptr null, i64 8192, i32 3, i32 34, i32 -1, i64 0)
  %guard = getelementptr i8, ptr %pages, i64 4096
  %protected = call i32 @mprotect(ptr %guard, i64 4096, i32 0)
  %bytes = getelementptr i8, ptr %guard, i64 -3
  %b1 = getelementptr i8, ptr %bytes, i64 1
  %b2 = getelementptr i8, ptr %bytes, i64 2
  store i8 10, ptr %bytes
  store i8 20, ptr %b1
  store i8 30, ptr %b2
  call void @byte_mask(ptr %bytes, ptr %bytes, ptr @byte_conditions)
  call void @byte_mask_low(ptr %bytes, ptr %bytes, ptr @byte_low_conditions)
  %a = load i8, ptr %bytes
  %b = load i8, ptr %b1
  %c = load i8, ptr %b2
  %x = icmp eq i8 %a, 12
  %y = icmp eq i8 %b, 20
  %z = icmp eq i8 %c, 32
  %xy = and i1 %x, %y
  %byte_ok = and i1 %xy, %z
  %byte_errors = call i32 @check(i1 %byte_ok, ptr @byte_message)

  %words = getelementptr i8, ptr %guard, i64 -6
  %w2 = getelementptr i16, ptr %words, i64 2
  store i16 1234, ptr %words
  store i16 5678, ptr %w2
  call void @word_mask_merge(ptr @out, ptr %words, ptr @word_mask, ptr @old)
  %values = load <16 x i16>, ptr @out, align 16
  %eq = icmp eq <16 x i16> %values, <i16 1234, i16 7, i16 5678, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7, i16 7>
  %bits = bitcast <16 x i1> %eq to i16
  %word_ok = icmp eq i16 %bits, -1
  %word_errors = call i32 @check(i1 %word_ok, ptr @word_message)
  %errors = add i32 %byte_errors, %word_errors
  ret i32 %errors
}

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  %ignored = call i32 @puts(ptr %message)
  ret i32 1
}
