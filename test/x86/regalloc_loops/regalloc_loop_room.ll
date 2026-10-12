; Reduced from compdecomp in CoyoteBench/huffbench. The outer loop reads its
; bit mask's reset value 128 on every round, in the cmov of %b684; the inner
; loop that searches the code table does not read it and leaves its register
; alone. The inner loop's header used to drop the constant, since nothing in
; the inner loop reads it, and %b684 rebuilt it each round with a `mov`. The
; loop's register pressure leaves room for it, so it stays in its register
; through the inner loop.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @decode(ptr %v0, i64 %v1, ptr %v11, ptr %v8, ptr %v9) {
b643:
  br label %b649

b649:
  %v650 = phi i64 [ %v654, %b649 ], [ 0, %b643 ]
  %v651 = getelementptr inbounds nuw [256 x i64], ptr %v8, i64 0, i64 %v650
  %v652 = load i64, ptr %v651, align 8
  %v653 = icmp eq i64 %v652, 0
  %v654 = add i64 %v650, 1
  br i1 %v653, label %b649, label %b655

b655:
  %v12 = icmp eq i64 %v1, 0
  br i1 %v12, label %b695, label %b656

b656:
  %v657 = phi i64 [ %v688, %b684 ], [ %v650, %b655 ]
  %v658 = phi ptr [ %v687, %b684 ], [ %v0, %b655 ]
  %v659 = phi ptr [ %v693, %b684 ], [ %v11, %b655 ]
  %v660 = phi i64 [ %v686, %b684 ], [ 0, %b655 ]
  %v661 = phi i64 [ %v691, %b684 ], [ 128, %b655 ]
  %v662 = phi i64 [ %v685, %b684 ], [ 0, %b655 ]
  %v663 = shl i64 %v662, 1
  %v664 = or disjoint i64 %v663, 1
  %v665 = load i8, ptr %v659, align 1
  %v666 = zext i8 %v665 to i64
  %v667 = and i64 %v661, %v666
  %v668 = icmp eq i64 %v667, 0
  %v669 = add i64 %v663, 2
  %v670 = select i1 %v668, i64 %v664, i64 %v669
  br label %b671

b671:
  %v672 = phi i64 [ %v657, %b656 ], [ %v676, %b671 ]
  %v673 = getelementptr inbounds nuw [256 x i64], ptr %v8, i64 0, i64 %v672
  %v674 = load i64, ptr %v673, align 8
  %v675 = icmp ult i64 %v674, %v670
  %v676 = add i64 %v672, 1
  br i1 %v675, label %b671, label %b677

b677:
  %v678 = icmp eq i64 %v670, %v674
  br i1 %v678, label %b679, label %b684

b679:
  %v680 = getelementptr inbounds nuw [256 x i8], ptr %v9, i64 0, i64 %v672
  %v681 = load i8, ptr %v680, align 1
  store i8 %v681, ptr %v658, align 1
  %v682 = getelementptr inbounds nuw i8, ptr %v658, i64 1
  %v683 = add nuw i64 %v660, 1
  br label %b684

b684:
  %v685 = phi i64 [ 0, %b679 ], [ %v670, %b677 ]
  %v686 = phi i64 [ %v683, %b679 ], [ %v660, %b677 ]
  %v687 = phi ptr [ %v682, %b679 ], [ %v658, %b677 ]
  %v688 = phi i64 [ %v650, %b679 ], [ %v672, %b677 ]
  %v689 = icmp ult i64 %v661, 2
  %v690 = lshr i64 %v661, 1
  %v691 = select i1 %v689, i64 128, i64 %v690
  %v692 = zext i1 %v689 to i64
  %v693 = getelementptr inbounds nuw i8, ptr %v659, i64 %v692
  %v694 = icmp ult i64 %v686, %v1
  br i1 %v694, label %b656, label %b695

b695:
  tail call void @free(ptr noundef %v11)
  ret void
}

declare void @free(ptr)
