; Runs the searches of search_probes.ll on a sorted array and a small tree
; and returns the number of wrong answers, naming each.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

%node = type { i64, ptr, ptr, ptr, i32 }

@keys = private constant [9 x i32] [i32 -7, i32 2, i32 2, i32 5, i32 9,
  i32 14, i32 14, i32 14, i32 30]

; 50 at the root, 30 and 70 below, then 20, 40, 60 and 80.
@n20 = private global %node { i64 0, ptr null, ptr null, ptr null, i32 20 }
@n40 = private global %node { i64 0, ptr null, ptr null, ptr null, i32 40 }
@n60 = private global %node { i64 0, ptr null, ptr null, ptr null, i32 60 }
@n80 = private global %node { i64 0, ptr null, ptr null, ptr null, i32 80 }
@n30 = private global %node { i64 0, ptr null, ptr @n20, ptr @n40, i32 30 }
@n70 = private global %node { i64 0, ptr null, ptr @n60, ptr @n80, i32 70 }
@n50 = private global %node { i64 0, ptr null, ptr @n30, ptr @n70, i32 50 }
@end = private global %node zeroinitializer

@lb.below = private constant [9 x i8] c"lb.below\00"
@lb.first = private constant [9 x i8] c"lb.first\00"
@lb.dup = private constant [7 x i8] c"lb.dup\00"
@lb.gap = private constant [7 x i8] c"lb.gap\00"
@lb.run = private constant [7 x i8] c"lb.run\00"
@lb.last = private constant [8 x i8] c"lb.last\00"
@lb.above = private constant [9 x i8] c"lb.above\00"
@lb.empty = private constant [9 x i8] c"lb.empty\00"
@find.root = private constant [10 x i8] c"find.root\00"
@find.leaf = private constant [10 x i8] c"find.leaf\00"
@find.inner = private constant [11 x i8] c"find.inner\00"
@find.miss = private constant [10 x i8] c"find.miss\00"
@find.high = private constant [10 x i8] c"find.high\00"
@find.low = private constant [9 x i8] c"find.low\00"
@find.none = private constant [10 x i8] c"find.none\00"
@twice.less = private constant [11 x i8] c"twice.less\00"
@twice.not = private constant [10 x i8] c"twice.not\00"
@pair.gt = private constant [8 x i8] c"pair.gt\00"
@pair.le = private constant [8 x i8] c"pair.le\00"
@half = private constant double 0.5

declare i32 @puts(ptr)
declare ptr @lower_bound(ptr, i64, i32)
declare ptr @tree_find(ptr, ptr, i32)
declare i64 @twice(ptr, i32, i64, i64, i64)
declare i64 @pair_fp(ptr, double, i64, i64, i64, i64)

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

; Whether lower_bound of %key over all nine keys is element %index.
define i32 @bound(i32 %key, i64 %index, ptr %name) {
  %r = call ptr @lower_bound(ptr @keys, i64 9, i32 %key)
  %expected = getelementptr inbounds i32, ptr @keys, i64 %index
  %ok = icmp eq ptr %r, %expected
  %f = call i32 @check(i1 %ok, ptr %name)
  ret i32 %f
}

define i32 @find(i32 %key, ptr %expected, ptr %name) {
  %r = call ptr @tree_find(ptr @n50, ptr @end, i32 %key)
  %ok = icmp eq ptr %r, %expected
  %f = call i32 @check(i1 %ok, ptr %name)
  ret i32 %f
}

define i32 @main() {
  %f0 = call i32 @bound(i32 -100, i64 0, ptr @lb.below)
  %f1 = call i32 @bound(i32 -7, i64 0, ptr @lb.first)
  %f2 = call i32 @bound(i32 2, i64 1, ptr @lb.dup)
  %f3 = call i32 @bound(i32 6, i64 4, ptr @lb.gap)
  %f4 = call i32 @bound(i32 14, i64 5, ptr @lb.run)
  %f5 = call i32 @bound(i32 30, i64 8, ptr @lb.last)
  %f6 = call i32 @bound(i32 31, i64 9, ptr @lb.above)
  %e = call ptr @lower_bound(ptr @keys, i64 0, i32 5)
  %e.ok = icmp eq ptr %e, @keys
  %f7 = call i32 @check(i1 %e.ok, ptr @lb.empty)
  %f8 = call i32 @find(i32 50, ptr @n50, ptr @find.root)
  %f9 = call i32 @find(i32 60, ptr @n60, ptr @find.leaf)
  %f10 = call i32 @find(i32 30, ptr @n30, ptr @find.inner)
  %f11 = call i32 @find(i32 45, ptr @end, ptr @find.miss)
  %f12 = call i32 @find(i32 90, ptr @end, ptr @find.high)
  %f13 = call i32 @find(i32 10, ptr @end, ptr @find.low)
  %none = call ptr @tree_find(ptr null, ptr @end, i32 50)
  %none.ok = icmp eq ptr %none, @end
  %f14 = call i32 @check(i1 %none.ok, ptr @find.none)
  ; Key 9 at @keys + 16: less than 10, so (3 * 5) + 15 = 30.
  %pk = getelementptr inbounds i32, ptr @keys, i64 4
  %t0 = call i64 @twice(ptr %pk, i32 10, i64 3, i64 4, i64 5)
  %t0.ok = icmp eq i64 %t0, 30
  %f15 = call i32 @check(i1 %t0.ok, ptr @twice.less)
  ; Not less than 9: 5 + (4 * 5) = 25.
  %t1 = call i64 @twice(ptr %pk, i32 9, i64 3, i64 4, i64 5)
  %t1.ok = icmp eq i64 %t1, 25
  %f16 = call i32 @check(i1 %t1.ok, ptr @twice.not)
  ; 0.75 > 0.5: 2 * 5; 0.5 is not greater: 3 * 7.
  %u0 = call i64 @pair_fp(ptr @half, double 0.75, i64 2, i64 3, i64 5, i64 7)
  %u0.ok = icmp eq i64 %u0, 10
  %f17 = call i32 @check(i1 %u0.ok, ptr @pair.gt)
  %u1 = call i64 @pair_fp(ptr @half, double 0.5, i64 2, i64 3, i64 5, i64 7)
  %u1.ok = icmp eq i64 %u1, 21
  %f18 = call i32 @check(i1 %u1.ok, ptr @pair.le)
  %s1 = add i32 %f0, %f1
  %s2 = add i32 %s1, %f2
  %s3 = add i32 %s2, %f3
  %s4 = add i32 %s3, %f4
  %s5 = add i32 %s4, %f5
  %s6 = add i32 %s5, %f6
  %s7 = add i32 %s6, %f7
  %s8 = add i32 %s7, %f8
  %s9 = add i32 %s8, %f9
  %s10 = add i32 %s9, %f10
  %s11 = add i32 %s10, %f11
  %s12 = add i32 %s11, %f12
  %s13 = add i32 %s12, %f13
  %s14 = add i32 %s13, %f14
  %s15 = add i32 %s14, %f15
  %s16 = add i32 %s15, %f16
  %s17 = add i32 %s16, %f17
  %s18 = add i32 %s17, %f18
  ret i32 %s18
}
