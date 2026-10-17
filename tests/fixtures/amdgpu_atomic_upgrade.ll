declare i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr, i32, i32 immarg, i32 immarg, i1 immarg)
declare i64 @llvm.amdgcn.atomic.dec.i64.p3(ptr addrspace(3), i64, i32 immarg, i32 immarg, i1 immarg)
define i32 @inc(ptr %p) {
entry:
  %first = call i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr %p, i32 42, i32 0, i32 0, i1 false)
  %other = call i32 @llvm.amdgcn.atomic.inc.i32.p0(ptr %p, i32 43, i32 2, i32 8, i1 true)
  %sum = add i32 %first, %other
  ret i32 %sum
}
define i64 @dec(ptr addrspace(3) %q, i32 %order, i1 %vol) {
entry:
  %second = call i64 @llvm.amdgcn.atomic.dec.i64.p3(ptr addrspace(3) %q, i64 100, i32 %order, i32 5, i1 %vol)
  %other = call i64 @llvm.amdgcn.atomic.dec.i64.p3(ptr addrspace(3) %q, i64 101, i32 4, i32 %order, i1 false)
  %sum = add i64 %second, %other
  ret i64 %sum
}
