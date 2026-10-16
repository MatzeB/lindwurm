define i32 @choose(i32 %x) {
entry:
  switch i32 %x, label %default [
    i32 0, label %zero
    i32 1, label %one
  ]
zero:
  ret i32 10
one:
  ret i32 20
default:
  ret i32 -1
}
define i32 @repeated_edge(i32 %x) {
entry:
  switch i32 %x, label %join [
    i32 0, label %join
  ]
join:
  %value = phi i32 [ 1, %entry ], [ 1, %entry ]
  ret i32 %value
}
