; Reduced from the PGO-optimized Stanford Puzzle Trial loop. Splitting the
; `or` of two conditions at its end makes a block in the middle of the function
; whose edge comes last in the incoming edges of the block it leads to.
; Selection entered the blocks in the order of those edges, so that a dump read
; back, which has them in the order of the blocks, gave other registers
; (test_mir_roundtrip.py; mir/definition_order.py, sort_incoming_edges()).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@piecemax = external hidden unnamed_addr global [13 x i32], align 32
@p = external hidden unnamed_addr global [13 x [512 x i32]], align 64
@puzzl = external hidden unnamed_addr global [512 x i32], align 64
@piececount = external hidden unnamed_addr global [4 x i32], align 16
@class = external hidden unnamed_addr global [13 x i32], align 32
@kount = external hidden unnamed_addr global i32, align 4

define hidden fastcc range(i32 0, 2) i32 @Trial(i32 noundef %arg) unnamed_addr #0 !prof !0 {
bb:
  %i = load i32, ptr @kount, align 4
  %i1 = add nsw i32 %i, 1
  store i32 %i1, ptr @kount, align 4
  %i2 = sext i32 %arg to i64
  %i3 = getelementptr [4 x i8], ptr @puzzl, i64 %i2
  br label %bb4

bb4:
  %i5 = phi i64 [ 0, %bb ], [ %i160, %.loopexit9 ]
  %i6 = getelementptr inbounds nuw [4 x i8], ptr @class, i64 %i5
  %i7 = load i32, ptr %i6, align 4
  %i8 = sext i32 %i7 to i64
  %i9 = getelementptr inbounds [4 x i8], ptr @piececount, i64 %i8
  %i10 = load i32, ptr %i9, align 4
  %i11 = icmp eq i32 %i10, 0
  br i1 %i11, label %.loopexit9, label %bb12, !prof !1

bb12:
  %i13 = getelementptr inbounds nuw [4 x i8], ptr @piecemax, i64 %i5
  %i14 = load i32, ptr %i13, align 4
  %i15 = icmp slt i32 %i14, 0
  br i1 %i15, label %.loopexit8, label %bb16, !prof !2

bb16:
  %i17 = getelementptr inbounds nuw [2048 x i8], ptr @p, i64 %i5
  %i18 = add nuw i32 %i14, 1
  %i19 = zext i32 %i18 to i64
  br label %bb20

bb20:
  %i21 = phi i64 [ 0, %bb16 ], [ %i30, %bb29 ]
  %i22 = getelementptr inbounds nuw [4 x i8], ptr %i17, i64 %i21
  %i23 = load i32, ptr %i22, align 4
  %i24 = icmp eq i32 %i23, 0
  br i1 %i24, label %bb29, label %bb25, !prof !3

bb25:
  %i26 = getelementptr [4 x i8], ptr %i3, i64 %i21
  %i27 = load i32, ptr %i26, align 4
  %i28 = icmp eq i32 %i27, 0
  br i1 %i28, label %bb29, label %.loopexit9, !prof !4

bb29:
  %i30 = add nuw nsw i64 %i21, 1
  %i31 = icmp eq i64 %i30, %i19
  br i1 %i31, label %.loopexit8, label %bb20, !prof !5

.loopexit8:
  store i32 %i14, ptr %i3, align 4
  %i87 = icmp slt i32 %arg, 512
  %i88 = add nsw i32 %i10, -1
  store i32 %i88, ptr %i9, align 4
  br i1 %i87, label %.preheader, label %.loopexit6, !prof !6

.preheader:
  %i89 = phi i64 [ %i94, %bb93 ], [ %i2, %.loopexit8 ]
  %i90 = getelementptr inbounds [4 x i8], ptr @puzzl, i64 %i89
  %i91 = load i32, ptr %i90, align 4
  %i92 = icmp eq i32 %i91, 0
  br i1 %i92, label %bb97, label %bb93, !prof !7

bb93:
  %i94 = add nsw i64 %i89, 1
  %i95 = and i64 %i94, 4294967295
  %i96 = icmp eq i64 %i95, 512
  br i1 %i96, label %.loopexit6, label %.preheader, !prof !8

bb97:
  %i98 = trunc nsw i64 %i89 to i32
  br label %.loopexit6

.loopexit6:
  %i99 = phi i32 [ 0, %.loopexit8 ], [ %i98, %bb97 ], [ 0, %bb93 ]
  %i100 = tail call fastcc i32 @Trial(i32 noundef %i99)
  %i101 = icmp ne i32 %i100, 0
  %i102 = icmp eq i32 %i99, 0
  %i103 = or i1 %i102, %i101
  br i1 %i103, label %bb162, label %bb104, !prof !9

bb104:
  store i32 %i14, ptr %i3, align 4
  br label %.loopexit

.loopexit:
  %i158 = load i32, ptr %i9, align 4
  %i159 = add nsw i32 %i158, 1
  store i32 %i159, ptr %i9, align 4
  br label %.loopexit9

.loopexit9:
  %i160 = add nuw nsw i64 %i5, 1
  %i161 = icmp eq i64 %i160, 13
  br i1 %i161, label %bb162, label %bb4, !prof !10

bb162:
  %i163 = phi i32 [ 1, %.loopexit6 ], [ 0, %.loopexit9 ]
  ret i32 %i163
}

attributes #0 = { nofree nosync nounwind memory(readwrite, argmem: none, inaccessiblemem: none, target_mem: none) uwtable "min-legal-vector-width"="0" "no-trapping-math"="true" "stack-protector-buffer-size"="8" "target-cpu"="znver5" }

!0 = !{!"function_entry_count", i64 200500}
!1 = !{!"branch_weights", i32 1057900, i32 1533800}
!2 = !{!"branch_weights", i32 1, i32 200399}
!3 = !{!"branch_weights", i32 48666700, i32 5222300}
!4 = !{!"branch_weights", i32 3888900, i32 1333400}
!5 = !{!"branch_weights", i32 200399, i32 53688601}
!6 = !{!"branch_weights", i32 199, i32 1}
!7 = !{!"branch_weights", i32 200400, i32 2101800}
!8 = !{!"branch_weights", i32 199, i32 4604201}
!9 = !{!"branch_weights", i32 1700, i32 198700}
!10 = !{!"branch_weights", i32 198800, i32 2392900}
