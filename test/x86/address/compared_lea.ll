; Adding a negative displacement exposes the same difference as CMP, without
; starting as a generic SUB that the address matcher already protects.
define i32 @compared_lea32(i32 %x) {
  %difference = add i32 %x, -24
  %below = icmp ult i32 %x, 24
  %result = select i1 %below, i32 0, i32 %difference
  ret i32 %result
}

define i64 @compared_lea64(i64 %x) {
  %difference = add i64 %x, -24
  %below = icmp ult i64 %x, 24
  %result = select i1 %below, i64 0, i64 %difference
  ret i64 %result
}

