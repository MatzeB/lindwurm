; `unreachable` ends a block without successors, here after a call that does
; not return and as a whole function body.
declare void @abort()

define i32 @checked(i32 %a) {
entry:
  %bad = icmp slt i32 %a, 0
  br i1 %bad, label %dead, label %live

dead:
  call void @abort()
  unreachable

live:
  ret i32 %a
}

define void @never() {
  unreachable
}

; Values live across the call keep the allocator busy on the path that
; returns, while the trapping path needs none of them.
declare i32 @next(i32)

define i32 @pressure(i32 %a, i32 %b, i32 %c) {
entry:
  %x = call i32 @next(i32 %a)
  %bad = icmp eq i32 %x, 0
  br i1 %bad, label %dead, label %loop

dead:
  call void @abort()
  unreachable

loop:
  %i = phi i32 [ %x, %entry ], [ %n, %loop ]
  %n = call i32 @next(i32 %i)
  %sum = add i32 %n, %b
  %done = icmp eq i32 %sum, %c
  br i1 %done, label %exit, label %loop

exit:
  ret i32 %sum
}
