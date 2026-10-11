; Branches and selects on a boolean truncated from a wider integer: `trunc`
; to i1 is free and leaves the bits above bit 0 as they were, so the
; condition tests bit 0 alone. McCat/imp and sgefa branched on a mask lane
; taken from movmsk bits this way.

define i32 @branch(i8 %x) {
  %t = trunc i8 %x to i1
  br i1 %t, label %a, label %b
a:
  ret i32 1
b:
  ret i32 2
}

define i32 @select(i32 %x, i32 %a, i32 %b) {
  %t = trunc i32 %x to i1
  %r = select i1 %t, i32 %a, i32 %b
  ret i32 %r
}

define i32 @compare(i32 %x, i32 %y) {
  %c = icmp slt i32 %x, %y
  br i1 %c, label %a, label %b
a:
  ret i32 1
b:
  ret i32 2
}
