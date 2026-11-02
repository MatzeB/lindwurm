define i32 @add_am(i32 %x, ptr %p, i64 %idx) {
  %addr = ptrtoint ptr %p to i64
  %shl = shl i64 %idx, 2
  %add = add i64 %addr, %shl
  %addr_p = inttoptr i64 %add to ptr
  %v = load i32, ptr %addr_p, align 4
  %res = add i32 %x, %v
  ret i32 %res
}
