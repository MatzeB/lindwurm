target datalayout = "e-p:64:64-p3:128:128:128:32-n32:8:16-n64:32-ni:3:5-ni:5:7"
@slot = addrspace(3) global i8 0
define i64 @pointer_bits(ptr addrspace(3) %p) {
entry:
  %bits = ptrtoint ptr addrspace(3) %p to i64
  ret i64 %bits
}
define ptr addrspace(3) @pointer_from_bits(i64 %bits) {
entry:
  %p = inttoptr i64 %bits to ptr addrspace(3)
  ret ptr addrspace(3) %p
}
