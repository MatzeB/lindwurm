
define void @g(i64 %x) { ret void }
define i64 @f(i1 %again, i1 %c) {
entry:
  br label %loop
loop:
  %iv = phi i64 [ 0, %entry ], [ %next, %loop ]
  %next = add i64 %iv, 1
  br i1 %again, label %loop, label %exit
exit:
  br i1 %c, label %join, label %other
other:
  br label %join
dead:
  %late = add i64 %iv, 3
  call void @g(i64 %late)
  br label %join
join:
  %r = phi i64 [ %iv, %exit ], [ %iv, %dead ], [ 5, %other ]
  ret i64 %r
}

define void @pg(ptr %a,ptr %b) { ret void }
define ptr @pointer_cycle(ptr %base, i32 %n, i1 %c) {
entry:
 br label %loop
loop:
 %p=phi ptr [%base,%entry],[%next,%loop]
 %i=phi i32 [0,%entry],[%i.next,%loop]
 %next=getelementptr i8,ptr %p,i64 1
 %i.next=add i32 %i,1
 %more=icmp ult i32 %i.next,%n
 br i1 %more,label %loop,label %exit
exit:
 br label %join
dead:
 %q=phi ptr [%p,%dead]
 call void @pg(ptr %p,ptr %p)
 br i1 %c,label %dead,label %join
join:
 %r=phi ptr [%p,%exit],[%p,%dead]
 ret ptr %r
}
define void @only_dead(i1 %again) {
entry:
 br label %loop
loop:
 %i=phi i64 [0,%entry],[%next,%loop]
 %next=add i64 %i,1
 br i1 %again,label %loop,label %exit
dead:
 call void @g(i64 %i)
 br label %exit
exit:
 ret void
}
