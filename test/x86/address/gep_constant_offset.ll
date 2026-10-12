; A constant added to a GEP index goes into the address displacement, as
; LLVM's SeparateConstOffsetFromGEP puts it in the GEP's offset:
; `sext(x +nsw c)` is `sext(x) + c`, and an index of the full width may wrap
; as addresses do. From Prolangs-C++/life, which looks up the neighbours of
; grid[row][col] as grid[row - 1][col - 1] and so on.
; gep_constant_offset_check.ll runs them.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; grid[row - 1][col - 1] with [40 x ptr] rows: displacement -328, the loads
; of row and col folded into movslq.
define ptr @upper_left(ptr %cell, ptr %grid) {
  %row.p = getelementptr inbounds i8, ptr %cell, i64 8
  %col.p = getelementptr inbounds i8, ptr %cell, i64 12
  %row = load i32, ptr %row.p, align 4
  %row.up = add nsw i32 %row, -1
  %r = sext i32 %row.up to i64
  %col = load i32, ptr %col.p, align 4
  %col.left = add nsw i32 %col, -1
  %c = sext i32 %col.left to i64
  %p = getelementptr inbounds [40 x ptr], ptr %grid, i64 %r, i64 %c
  %v = load ptr, ptr %p, align 8
  ret ptr %v
}

; An i32 index the GEP extends itself, and a subtraction: displacement 12.
define i32 @narrow_index(ptr %a, i32 %i) {
  %j = sub nsw i32 %i, -3
  %p = getelementptr inbounds i32, ptr %a, i32 %j
  %v = load i32, ptr %p, align 4
  ret i32 %v
}

; A full-width index wraps like the address: no flags needed.
define i64 @wide_index(ptr %a, i64 %i) {
  %j = add i64 %i, 5
  %p = getelementptr i64, ptr %a, i64 %j
  %v = load i64, ptr %p, align 8
  ret i64 %v
}

; Without nsw, the narrow add may wrap before the extension: it stays.
define i32 @wrapping_index(ptr %a, i32 %i) {
  %j = add i32 %i, -1
  %k = sext i32 %j to i64
  %p = getelementptr i32, ptr %a, i64 %k
  %v = load i32, ptr %p, align 4
  ret i32 %v
}
