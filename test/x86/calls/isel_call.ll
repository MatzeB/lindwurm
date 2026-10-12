declare i32 @bar(i64 %arg)

define i32 @foo() {
  %res = call i32 @bar(i64 42)
  ret i32 %res
}
