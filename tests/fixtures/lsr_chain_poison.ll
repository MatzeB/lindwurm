@one = global i32 0
@two = global i32 0
@ignored = global i32 0
define void @f(i32 %n) {
entry:
 br label %loop
loop:
 %i=phi i32 [2147483647,%entry],[%next_i,%loop]
 %j=phi i32 [-2,%entry],[%next_j,%loop]
 %k=phi i32 [0,%entry],[%next_k,%loop]
 %head=mul nsw i32 %i,2
 %frozen=freeze i32 %head
 %zero=and i32 %frozen,0
 store i32 %zero,ptr @ignored
 %b=add i32 %j,4
 %c=add i32 %j,8
 store i32 %b,ptr @one
 store i32 %c,ptr @two
 %next_i=add i32 %i,1
 %next_j=add i32 %j,2
 %next_k=add i32 %k,1
 %again=icmp ult i32 %next_k,%n
 br i1 %again,label %loop,label %exit
exit:
 ret void
}
define i32 @main() {
entry:
 call void @f(i32 1)
 %a=load i32,ptr @one
 %b=load i32,ptr @two
 %sum=add i32 %a,%b
 ret i32 %sum
}
