; Reduced from std::__make_heap in Adobe-C++/functionobjects.cpp. The block of
; an edge from the loop header decrements a value it receives as a block
; argument, into that value's own register. Hoisting the decrement in front of
; the branch has to drop the argument, and with it the operand the edge
; passed, which would otherwise stay live next to the result in the same
; register.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @make_heap(ptr noundef %0) #0 {
  %2 = lshr i64 0, 1
  %3 = getelementptr i8, ptr %0, i64 8
  %4 = lshr exact i64 0, 1
  %5 = or disjoint i64 0, 1
  %6 = getelementptr inbounds double, ptr %0, i64 %5
  %7 = getelementptr inbounds nuw double, ptr %0, i64 %4
  br label %8

8:                                                ; preds = %15, %1
  %9 = phi i64 [ %18, %15 ], [ 0, %1 ]
  br i1 false, label %10, label %15

10:                                               ; preds = %10, %8
  %11 = getelementptr double, ptr %3, i64 0
  %12 = load double, ptr %11, align 8
  %13 = tail call noundef zeroext i1 null(double noundef 0.000000e+00, double noundef %12)
  %14 = icmp slt i64 0, %2
  br i1 %14, label %10, label %15

15:                                               ; preds = %10, %8
  %16 = load double, ptr %6, align 8
  store double %16, ptr %7, align 8
  %17 = getelementptr inbounds double, ptr %0, i64 %5
  store double 0.000000e+00, ptr %17, align 8
  %18 = add nsw i64 %9, -1
  br i1 false, label %19, label %8

19:                                               ; preds = %15
  ret void
}

attributes #0 = { mustprogress uwtable "frame-pointer"="all" "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="x86-64" "target-features"="+cmov,+cx8,+fxsr,+mmx,+sse,+sse2,+x87" "tune-cpu"="generic" }
