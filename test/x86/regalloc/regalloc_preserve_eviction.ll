target triple = "x86_64-unknown-linux-gnu"

declare void @consume(ptr)

define void @visit(ptr %p) {
entry:
  %null = icmp eq ptr %p, null
  br i1 %null, label %exit, label %body
body:
  %a = load ptr, ptr %p
  call void @consume(ptr %a)
  %p1 = getelementptr ptr, ptr %p, i64 1
  %b = load ptr, ptr %p1
  call void @consume(ptr %b)
  %p2 = getelementptr ptr, ptr %p, i64 2
  %c = load ptr, ptr %p2
  call void @consume(ptr %c)
  %p3 = getelementptr ptr, ptr %p, i64 3
  %d = load ptr, ptr %p3
  call void @consume(ptr %d)
  br label %exit
exit:
  ret void
}
