define i64 @casts(ptr %p, ptr %q, i64 %n) {
entry:
  %address = ptrtoint ptr %p to i64
  %narrow = trunc i64 %address to i32
  %back = inttoptr i64 %n to ptr
  %space = addrspacecast ptr %back to ptr addrspace(1)
  %original = addrspacecast ptr addrspace(1) %space to ptr
  %again = ptrtoint ptr %original to i64
  ret i64 %again
}
