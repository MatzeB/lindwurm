target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @callee()

define <2 x i64> @symbol_and_bits() {
  ret <2 x i64> <i64 ptrtoint (ptr @callee to i64), i64 42>
}

define <2 x i64> @bits_and_symbol() {
  ret <2 x i64> <i64 -7, i64 ptrtoint (ptr @callee to i64)>
}
