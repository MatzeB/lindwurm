; poison and undef in registers: any bits will do, so no instruction and no
; register beyond the use itself.

declare void @sink(i64, i32, double)
declare i32 @use(i32)

define void @unread_arguments(i64 %a) {
  call void @sink(i64 %a, i32 poison, double poison)
  ret void
}

define i32 @undef_on_an_edge(i1 %c, i32 %x) {
entry:
  br i1 %c, label %then, label %join
then:
  %y = call i32 @use(i32 %x)
  br label %join
join:
  %v = phi i32 [ %y, %then ], [ undef, %entry ]
  ret i32 %v
}

define i32 @frozen() {
  %f = freeze i32 poison
  %r = call i32 @use(i32 %f)
  ret i32 %r
}
