; Vector constants with addresses in their lanes, as expressions on whole
; vectors, as expressions in a lane and under bitcasts that regroup lanes.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
@table = external global [8 x i32]
@other = external global i32
define void @cast_whole(ptr %p) #0 {
  store <2 x i64> ptrtoint (<2 x ptr> <ptr @table, ptr @other> to <2 x i64>), ptr %p
  ret void
}
define void @add_whole(ptr %p) #0 {
  store <2 x i64> add (<2 x i64> ptrtoint (<2 x ptr> <ptr @table, ptr @other> to <2 x i64>), <2 x i64> <i64 1, i64 -2>), ptr %p
  ret void
}
define void @narrow_whole(ptr %p) #0 {
  store <2 x i32> ptrtoint (<2 x ptr> <ptr @table, ptr @other> to <2 x i32>), ptr %p
  ret void
}
define void @numbers(ptr %p) #0 {
  store <2 x ptr> inttoptr (<2 x i64> add (<2 x i64> <i64 1, i64 2>, <2 x i64> splat (i64 4)) to <2 x ptr>), ptr %p
  ret void
}
define void @difference(ptr %p) #0 {
  store <2 x i64> <i64 sub (i64 ptrtoint (ptr @table to i64), i64 ptrtoint (ptr @other to i64)), i64 5>, ptr %p
  ret void
}
define void @difference_narrow(ptr %p) #0 {
  store <4 x i32> <i32 1, i32 trunc (i64 sub (i64 ptrtoint (ptr @table to i64), i64 ptrtoint (ptr @other to i64)) to i32), i32 2, i32 3>, ptr %p
  ret void
}
define void @regroup(ptr %p) #0 {
  store <4 x i32> bitcast (<2 x i64> <i64 ptrtoint (ptr @table to i64), i64 7> to <4 x i32>), ptr %p
  ret void
}
define void @regroup_wide(ptr %p) #0 {
  store <8 x i32> bitcast (<4 x i64> <i64 ptrtoint (ptr @table to i64), i64 7, i64 0, i64 ptrtoint (ptr @other to i64)> to <8 x i32>), ptr %p
  ret void
}
define void @regroup_below(ptr %p) #0 {
  store <4 x i32> add (<4 x i32> bitcast (<2 x i64> <i64 ptrtoint (ptr @table to i64), i64 7> to <4 x i32>), <4 x i32> <i32 0, i32 1, i32 0, i32 0>), ptr %p
  ret void
}
define void @regroup_numbers(ptr %p) #0 {
  store <4 x i32> bitcast (<2 x i64> <i64 4294967298, i64 -1> to <4 x i32>), ptr %p
  ret void
}
define void @regroup_lane(ptr %p) #0 {
  store <2 x i64> <i64 bitcast (<2 x i32> ptrtoint (<2 x ptr> <ptr @table, ptr @other> to <2 x i32>) to i64), i64 9>, ptr %p
  ret void
}
define void @member(ptr %p) #0 {
  store { i64, <2 x i64> } { i64 3, <2 x i64> bitcast (<4 x i32> bitcast (<2 x i64> <i64 ptrtoint (ptr @table to i64), i64 7> to <4 x i32>) to <2 x i64>) }, ptr %p
  ret void
}
define void @splat_narrow(ptr %p) #0 {
  store <8 x i32> splat (i32 add (i32 ptrtoint (ptr @table to i32), i32 -3)), ptr %p
  ret void
}
define void @splat_pointer(ptr %p) #0 {
  store <4 x ptr> splat (ptr getelementptr inbounds nuw (i8, ptr @table, i64 16)), ptr %p
  ret void
}
; Built once, in front of the loop.
define void @in_loop(ptr %p, i64 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %q = getelementptr <4 x i32>, ptr %p, i64 %i
  %v = load <4 x i32>, ptr %q
  %a = add <4 x i32> %v, bitcast (<2 x i64> <i64 ptrtoint (ptr @table to i64), i64 7> to <4 x i32>)
  store <4 x i32> %a, ptr %q
  %next = add i64 %i, 1
  %c = icmp eq i64 %next, %n
  br i1 %c, label %done, label %loop
done:
  ret void
}
attributes #0 = { "target-cpu"="haswell" }
