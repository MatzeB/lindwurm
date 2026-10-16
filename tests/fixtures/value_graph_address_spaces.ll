target datalayout = "e-P1-G2-A3"
@symbolic = addrspace("G") global ptr addrspace("P") @callee
declare void @callee()
define ptr addrspace(3) @caller() {
entry:
  %local = alloca i32, addrspace("A")
  call addrspace(1) void @callee()
  %sum = call i32 @llvm.umax.i32(i32 1, i32 2)
  ret ptr addrspace(3) %local
}
define void @zero() addrspace(0) {
entry:
  call addrspace(0) void @zero()
  ret void
}
declare void @typed(ptr byval(ptr addrspace("G")))
