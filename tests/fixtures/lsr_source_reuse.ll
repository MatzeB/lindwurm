
define void @scaled_store(ptr %p, i64 %n) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %a = getelementptr i32, ptr %p, i64 %i
  store i32 0, ptr %a
  %i.next = add nuw nsw i64 %i, 1
  %stop = icmp eq i64 %i.next, %n
  br i1 %stop, label %exit, label %loop
exit:
  ret void
}

; Flagged values remain reusable at their own exact operand slots, even when
; they would be unsafe representatives for unrelated algebraic expressions.
define i8 @flagged_integer(i8 %seed, i8 %n) {
entry:
 br label %loop
loop:
 %i=phi i8 [%seed,%entry],[%next,%loop]
 %k=phi i8 [0,%entry],[%k.next,%loop]
 %next=add nsw i8 %i,1
 %frozen=freeze i8 %next
 %k.next=add i8 %k,1
 %again=icmp ult i8 %k.next,%n
 br i1 %again,label %loop,label %exit
exit:
 ret i8 %frozen
}
define ptr @flagged_pointer(ptr %seed, i8 %n) {
entry:
 br label %loop
loop:
 %i=phi ptr [%seed,%entry],[%next,%loop]
 %k=phi i8 [0,%entry],[%k.next,%loop]
 %next=getelementptr inbounds i8,ptr %i,i64 1
 %frozen=freeze ptr %next
 %k.next=add i8 %k,1
 %again=icmp ult i8 %k.next,%n
 br i1 %again,label %loop,label %exit
exit:
 ret ptr %frozen
}
