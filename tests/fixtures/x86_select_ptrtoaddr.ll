define i64 @address(ptr %p) {
  %a = ptrtoaddr ptr %p to i64
  ret i64 %a
}

define i64 @offset(ptr %p, ptr %q) {
  %a = ptrtoaddr ptr %p to i64
  %b = ptrtoaddr ptr %q to i64
  %d = sub i64 %a, %b
  ret i64 %d
}

define i32 @narrow(ptr %p) {
  %a = ptrtoaddr ptr %p to i32
  %b = add i32 %a, 7
  ret i32 %b
}
