; llvm.experimental.cttz.elts: the vectorizer's search for the first lane of
; a compare that holds (Stanford/Puzzle, TSVC's Searching).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
; The first of four ints that equals %key, 4 if none does.
define i64 @find(ptr %p, i32 %key) {
  %v = load <4 x i32>, ptr %p, align 4
  %head = insertelement <4 x i32> poison, i32 %key, i64 0
  %keys = shufflevector <4 x i32> %head, <4 x i32> poison, <4 x i32> zeroinitializer
  %m = icmp eq <4 x i32> %v, %keys
  %r = call i64 @llvm.experimental.cttz.elts.i64.v4i1(<4 x i1> %m, i1 true)
  ret i64 %r
}
declare i64 @llvm.experimental.cttz.elts.i64.v4i1(<4 x i1>, i1)
