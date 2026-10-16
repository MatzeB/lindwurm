define i32 @f() {
entry:
  %result = callbr i32 asm "", "=r,!i"()
      to label %fallthrough [label %indirect]
fallthrough:
  br label %join
indirect:
  %incoming = phi i32 [ %result, %entry ]
  %plus = add i32 %incoming, 1
  br label %join
join:
  %merged = phi i32 [ %result, %fallthrough ], [ %plus, %indirect ]
  ret i32 %merged
}
