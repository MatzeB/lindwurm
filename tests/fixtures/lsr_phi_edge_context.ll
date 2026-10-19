define i64 @scan(i32 noundef %base, i32 noundef %limit) {
entry:
 br label %loop
loop:
 %iv = phi i64 [1, %entry], [%next, %latch]
 %phase0 = add nuw nsw i64 %iv, 0
 %small0 = trunc nuw nsw i64 %phase0 to i32
 %index0 = add i32 %base, %small0
 %keep0 = icmp ult i32 %index0, %limit
 br i1 %keep0, label %lane1, label %exit
lane1:
 %phase1 = add nuw nsw i64 %iv, 1
 %small1 = trunc nuw nsw i64 %phase1 to i32
 %index1 = add i32 %base, %small1
 %keep1 = icmp ult i32 %index1, %limit
 br i1 %keep1, label %lane2, label %exit
lane2:
 %phase2 = add nuw nsw i64 %iv, 2
 %small2 = trunc nuw nsw i64 %phase2 to i32
 %index2 = add i32 %base, %small2
 %keep2 = icmp ult i32 %index2, %limit
 br i1 %keep2, label %lane3, label %exit
lane3:
 %phase3 = add nuw nsw i64 %iv, 3
 %small3 = trunc nuw nsw i64 %phase3 to i32
 %index3 = add i32 %base, %small3
 %keep3 = icmp ult i32 %index3, %limit
 br i1 %keep3, label %lane4, label %exit
lane4:
 %phase4 = add nuw nsw i64 %iv, 4
 %small4 = trunc nuw nsw i64 %phase4 to i32
 %index4 = add i32 %base, %small4
 %keep4 = icmp ult i32 %index4, %limit
 br i1 %keep4, label %lane5, label %exit
lane5:
 %phase5 = add nuw nsw i64 %iv, 5
 %small5 = trunc nuw nsw i64 %phase5 to i32
 %index5 = add i32 %base, %small5
 %keep5 = icmp ult i32 %index5, %limit
 br i1 %keep5, label %lane6, label %exit
lane6:
 %phase6 = add nuw nsw i64 %iv, 6
 %small6 = trunc nuw nsw i64 %phase6 to i32
 %index6 = add i32 %base, %small6
 %keep6 = icmp ult i32 %index6, %limit
 br i1 %keep6, label %lane7, label %exit
lane7:
 %phase7 = add nuw nsw i64 %iv, 7
 %small7 = trunc nuw nsw i64 %phase7 to i32
 %index7 = add i32 %base, %small7
 %keep7 = icmp ult i32 %index7, %limit
 br i1 %keep7, label %lane8, label %exit
lane8:
 %phase8 = add nuw nsw i64 %iv, 8
 %small8 = trunc nuw nsw i64 %phase8 to i32
 %index8 = add i32 %base, %small8
 %keep8 = icmp ult i32 %index8, %limit
 br i1 %keep8, label %latch, label %exit
latch:
 %next = add nuw nsw i64 %iv, 9
 %next32 = trunc nuw nsw i64 %next to i32
 %done = icmp eq i64 %next, 127
 br i1 %done, label %exit, label %loop
exit:
 %which = phi i64 [%phase0, %loop], [%phase1, %lane1], [%phase2, %lane2], [%phase3, %lane3], [%phase4, %lane4], [%phase5, %lane5], [%phase6, %lane6], [%phase7, %lane7], [%phase8, %lane8], [%next, %latch]
 %narrow = phi i32 [%small0, %loop], [%small1, %lane1], [%small2, %lane2], [%small3, %lane3], [%small4, %lane4], [%small5, %lane5], [%small6, %lane6], [%small7, %lane7], [%small8, %lane8], [%next32, %latch]
 %wide = zext i32 %narrow to i64
 %result = add i64 %which, %wide
 ret i64 %result
}
