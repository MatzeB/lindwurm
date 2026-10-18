; Legacy forms may share one canonical declaration after native upgrading.
@llparse.upgrade.0 = global i8 0
declare i8 @llvm.ctlz.i8(i8)
declare i42 @llvm.cttz.i42(i42)
declare <4 x i8> @llvm.ctlz.v4i8(<4 x i8>)
declare <vscale x 2 x i16> @llvm.cttz.nxv2i16(<vscale x 2 x i16>)
declare i64 @llvm.objectsize.i64(ptr, i1)
declare i64 @llvm.objectsize.i64.p0i8(i8*, i1, i1)
declare i64 @llvm.objectsize.i64.old(ptr, i1, i1, i1)
declare i64 @llvm.objectsize.i64.p0(ptr, i1, i1, i1)
declare i32 @llvm.objectsize.i32.p3i8(i8 addrspace(3)*, i1)
declare i1 @llvm.coro.end(ptr, i1)

define void @f(i8 %x, i42 %y, <4 x i8> %v, <vscale x 2 x i16> %sv, ptr %p, ptr addrspace(3) %q) {
entry:
 %a = call i8 @llvm.ctlz.i8(i8 %x)
 %b = call i42 @llvm.cttz.i42(i42 %y)
 %c = call <4 x i8> @llvm.ctlz.v4i8(<4 x i8> %v)
 %d = call <vscale x 2 x i16> @llvm.cttz.nxv2i16(<vscale x 2 x i16> %sv)
 %e = call i64 @llvm.objectsize.i64(ptr %p, i1 false)
 %f = call i64 @llvm.objectsize.i64.p0i8(i8* %p, i1 false, i1 true)
 %g = call i64 @llvm.objectsize.i64.old(ptr %p, i1 false, i1 true, i1 true)
 %h = call i64 @llvm.objectsize.i64.p0(ptr %p, i1 false, i1 false, i1 false)
 %i = call i32 @llvm.objectsize.i32.p3i8(i8 addrspace(3)* %q, i1 true)
 %j = call i1 @llvm.coro.end(ptr %p, i1 false)
 ret void
}

!named = !{!0}
!0 = !{ptr @llvm.ctlz.i8, ptr @llvm.objectsize.i64.p0i8}
