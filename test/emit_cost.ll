declare i64 @get()
declare void @touch()

define i64 @leaf() {
  ret i64 42
}

define i64 @framed() {
  %v = call i64 @get()
  %r = add i64 %v, 1
  ret i64 %r
}

define i64 @split_return() {
  %v = call i64 @get()
  %cond = icmp eq i64 %v, 0
  br i1 %cond, label %zero, label %nonzero
zero:
  ret i64 0
nonzero:
  ret i64 1
}

define void @framed_tail() {
  call void @touch()
  call void @touch()
  ret void
}
