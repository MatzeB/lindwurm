define i32 @tail(i32 noundef %n) {
entry:
 %enter=icmp sgt i32 %n,1
 br i1 %enter,label %loop,label %small
loop:
 %r=phi i32 [%n,%entry],[%next,%loop]
 %next=add nsw i32 %r,-2
 %more=icmp samesign ugt i32 %r,3
 br i1 %more,label %loop,label %exit
exit:
 ret i32 %next
small:
 ret i32 %n
}
