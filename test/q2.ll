; ModuleID = 'test/queens.ll'
source_filename = "test/queens.ll"

@.str = private unnamed_addr constant [7 x i8] c"queens\00", align 1
@.str.1 = private unnamed_addr constant [41 x i8] c"The %d-queens problem has %d solutions.\0A\00", align 1
@.str.2 = private unnamed_addr constant [11 x i8] c"usage: %s\0A\00", align 1

declare noalias noundef ptr @malloc(i64 noundef) local_unnamed_addr

declare void @free(ptr allocptr nocapture noundef) local_unnamed_addr

define i32 @main(i32 noundef %arg, ptr nocapture noundef readonly %arg1) local_unnamed_addr {
bb:
  %is1 = icmp eq i32 %arg, 1
  br i1 %is1, label %bb7, label %bbs2

bbs2:
  %is2 = icmp eq i32 %arg, 2
  br i1 %is2, label %bb2, label %bb5

bb2:                                              ; preds = %bb
  %i = getelementptr inbounds ptr, ptr %arg1, i64 1
  %i3 = load ptr, ptr %i, align 8
  %i4 = tail call i32 @atoi(ptr nocapture noundef %i3)
  br label %bb7

bb5:                                              ; preds = %bb
  %i6 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull dereferenceable(1) @.str.2, ptr noundef nonnull @.str)
  br label %bb57

bb7:                                              ; preds = %bb2, %bb
  %i8 = phi i32 [ %i4, %bb2 ], [ 8, %bb ]
  %i9 = sext i32 %i8 to i64
  %i10 = shl nsw i64 %i9, 2
  %i11 = tail call ptr @malloc(i64 noundef %i10)
  store i32 -1, ptr %i11, align 4
  %i12 = add nsw i32 %i8, -1
  br label %bb13

bb13:                                             ; preds = %bb51, %bb7
  %i14 = phi i32 [ 0, %bb7 ], [ %i53, %bb51 ]
  %i15 = phi i32 [ 0, %bb7 ], [ %i52, %bb51 ]
  %i16 = zext i32 %i14 to i64
  %i17 = getelementptr inbounds i32, ptr %i11, i64 %i16
  %i18 = load i32, ptr %i17, align 4
  %i19 = add nsw i32 %i18, 1
  %i20 = icmp slt i32 %i19, %i8
  br i1 %i20, label %bb21, label %bb48

bb21:                                             ; preds = %bb37, %bb13
  %i22 = phi i32 [ %i38, %bb37 ], [ %i19, %bb13 ]
  br label %bb23

bb23:                                             ; preds = %bb31, %bb21
  %i24 = phi i64 [ %i36, %bb31 ], [ 0, %bb21 ]
  %i25 = trunc i64 %i24 to i32
  %i26 = icmp eq i64 %i24, %i16
  br i1 %i26, label %bb40, label %bb27

bb27:                                             ; preds = %bb23
  %i28 = getelementptr inbounds i32, ptr %i11, i64 %i24
  %i29 = load i32, ptr %i28, align 4
  %i30 = icmp eq i32 %i22, %i29
  br i1 %i30, label %bb37, label %bb31

bb31:                                             ; preds = %bb27
  %i32 = sub nsw i32 %i22, %i29
  %i33 = tail call i32 @llvm.abs.i32(i32 %i32, i1 true)
  %i34 = sub nsw i32 %i14, %i25
  %i35 = icmp eq i32 %i33, %i34
  %i36 = add nuw nsw i64 %i24, 1
  br i1 %i35, label %bb37, label %bb23

bb37:                                             ; preds = %bb31, %bb27
  %i38 = add i32 %i22, 1
  %i39 = icmp eq i32 %i38, %i8
  br i1 %i39, label %bb48, label %bb21

bb40:                                             ; preds = %bb23
  store i32 %i22, ptr %i17, align 4
  %i41 = icmp eq i32 %i14, %i12
  br i1 %i41, label %bb42, label %bb44

bb42:                                             ; preds = %bb40
  %i43 = add nsw i32 %i15, 1
  br label %bb51

bb44:                                             ; preds = %bb40
  %i45 = add nsw i32 %i14, 1
  %i46 = sext i32 %i45 to i64
  %i47 = getelementptr inbounds i32, ptr %i11, i64 %i46
  store i32 -1, ptr %i47, align 4
  br label %bb51

bb48:                                             ; preds = %bb37, %bb13
  %i49 = phi i32 [ %i19, %bb13 ], [ %i8, %bb37 ]
  store i32 %i49, ptr %i17, align 4
  %i50 = add nsw i32 %i14, -1
  br label %bb51

bb51:                                             ; preds = %bb48, %bb44, %bb42
  %i52 = phi i32 [ %i15, %bb48 ], [ %i43, %bb42 ], [ %i15, %bb44 ]
  %i53 = phi i32 [ %i50, %bb48 ], [ %i12, %bb42 ], [ %i45, %bb44 ]
  %i54 = icmp sgt i32 %i53, -1
  br i1 %i54, label %bb13, label %bb55

bb55:                                             ; preds = %bb51
  tail call void @free(ptr noundef nonnull %i11)
  %i56 = tail call i32 (ptr, ...) @printf(ptr noundef nonnull dereferenceable(1) @.str.1, i32 noundef %i8, i32 noundef %i52)
  br label %bb57

bb57:                                             ; preds = %bb55, %bb5
  ret i32 0
}

declare i32 @atoi(ptr nocapture noundef)

declare noundef i32 @printf(ptr nocapture noundef readonly, ...)

declare i32 @llvm.abs.i32(i32, i1 immarg)
