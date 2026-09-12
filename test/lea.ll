define i32 @add_rr(i32 %a, i32 %b) {
  %r = add i32 %a, %b
  ret i32 %r
}

define i32 @add_imm(i32 %a) {
  %r = add i32 %a, 7
  ret i32 %r
}

define i32 @sub_imm(i32 %a) {
  %r = sub i32 %a, 7
  ret i32 %r
}

define i32 @add_self(i32 %a) {
  %r = add i32 %a, %a
  ret i32 %r
}

define i32 @add_keeps_input(i32 %a, i32 %b) {
  %r = add i32 %a, %b
  %s = lshr i32 %r, 1
  %t = sub i32 %s, %a
  ret i32 %t
}

define i32 @sub_flags_shared(i32 %a, i32 %b) {
  %r = sub i32 %a, 7
  %c = icmp eq i32 %a, 7
  br i1 %c, label %yes, label %no
yes:
  ret i32 %r
no:
  ret i32 %b
}
