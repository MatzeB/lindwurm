target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
@buf = global [16 x i32] [i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8, i32 9, i32 10, i32 11, i32 12, i32 13, i32 14, i32 15]
@sink = global i64 0
define i32 @wide_source(i32 %z, ptr %p) noinline {
  %w = sext i32 %z to i64
  store volatile i64 %w, ptr @sink
  %t = trunc i64 %w to i16
  %a = add nsw i16 %t, 3
  %x = sext i16 %a to i64
  %g = getelementptr i32, ptr %p, i64 %x
  %v = load i32, ptr %g
  ret i32 %v
}
define i32 @main() {
  %r = call i32 @wide_source(i32 65538, ptr @buf)
  ret i32 %r
}

define i32 @byte_index(i32 %z, ptr %p) noinline {
  %w = sext i32 %z to i64
  store volatile i64 %w, ptr @sink
  %t = trunc i64 %w to i8
  %a = add nsw i8 %t, 3
  %x = sext i8 %a to i64
  %g = getelementptr i32, ptr %p, i64 %x
  %v = load i32, ptr %g
  ret i32 %v
}

define i32 @sum_index(i32 %z, i32 %other, ptr %p) noinline {
  %w = sext i32 %z to i64
  store volatile i64 %w, ptr @sink
  %t = trunc i64 %w to i16
  %w2 = sext i32 %other to i64
  store volatile i64 %w2, ptr @sink
  %t2 = trunc i64 %w2 to i16
  %a = add nsw i16 %t, %t2
  %x = sext i16 %a to i64
  %g = getelementptr i32, ptr %p, i64 %x
  %v = load i32, ptr %g
  ret i32 %v
}

define i32 @unsigned_index(i32 %z, ptr %p) noinline {
  %w = zext i32 %z to i64
  store volatile i64 %w, ptr @sink
  %t = trunc i64 %w to i16
  %a = add nuw i16 %t, 3
  %x = zext i16 %a to i64
  %g = getelementptr i32, ptr %p, i64 %x
  %v = load i32, ptr %g
  ret i32 %v
}

define i32 @narrow_source(i8 %z, ptr %p) noinline {
  %w = sext i8 %z to i64
  store volatile i64 %w, ptr @sink
  %t = trunc i64 %w to i16
  %a = add nsw i16 %t, 3
  %x = sext i16 %a to i64
  %g = getelementptr i32, ptr %p, i64 %x
  %v = load i32, ptr %g
  ret i32 %v
}
