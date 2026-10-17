@address = global ptr blockaddress(@f, %side)
define i32 @f(i1 %condition, i32 %x) {
entry:
  br i1 %condition, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %result = phi i32 [ %x, %left ], [ %x, %right ]
  ret i32 %result
side:
  ret i32 99
  uselistorder i32 %x, { 1, 0 }
}
