declare i32 @bar(i64 %arg)

define i32 @miprint(ptr %base, i64 %i) {
  %addr = getelementptr i32, ptr %base, i64 %i
  %val = load i32, ptr %addr
  %sum = add i32 %val, 7
  %res = call i32 @bar(i64 42)
  %cmp = icmp slt i32 %sum, %res
  %sel = select i1 %cmp, i32 %sum, i32 %res
  ret i32 %sel
}
