define i32 @foo(i32 %a0, i32 %a1) {
entry:
  %sub = sub i32 %a0, %a1
  %cmp = icmp slt i32 %a0, %a1
  br i1 %cmp, label %foo, label %ret
foo:
  br label %ret
ret:
  %ll = phi i32 [%sub, %entry], [42, %foo]
  ret i32 %ll
}
