target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-p1:64:64-i64:64-n8:16:32:64-S128-ni:1"

define i1 @pointer_and_zero(ptr %a, ptr %b, i64 %n) {
  %eq = icmp eq ptr %a, %b
  %zero = icmp eq i64 %n, 0
  %both = and i1 %eq, %zero
  ret i1 %both
}

define i1 @conditional_pointer(ptr %a, ptr %b, i64 %n) {
  %zero = icmp eq i64 %n, 0
  %eq = icmp eq ptr %a, %b
  %both = select i1 %zero, i1 %eq, i1 false
  ret i1 %both
}

define i1 @conditional_zero(i32 %a, i32 %b, i32 %n) {
  %eq = icmp eq i32 %a, %b
  %zero = icmp eq i32 %n, 0
  %both = select i1 %eq, i1 %zero, i1 false
  ret i1 %both
}


define i1 @keep_different_width(i64 %a, i64 %b, i32 %n) {
  %eq = icmp eq i64 %a, %b
  %zero = icmp eq i32 %n, 0
  %both = and i1 %eq, %zero
  ret i1 %both
}
