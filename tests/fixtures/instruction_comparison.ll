declare i32 @callee(i32)
define i32 @f(i32 %x, i32 %y, ptr %p, i1 %c) {
entry:
 %a=add i32 %x,%y
 %b=add i32 %x,%y
 %commuted=add i32 %y,%x
 %flagged=add nsw i32 %x,%y
 %other=mul i32 %x,%y
 %t8=trunc i32 %x to i8
 %t16=trunc i32 %x to i16
 %zext=zext i32 %x to i64
 %sext=sext i32 %x to i64
 %p32=inttoptr i32 %x to ptr
 %p64=inttoptr i64 %zext to ptr
 %eq=icmp eq i32 %x,%y
 %ne=icmp ne i32 %x,%y
 %fp=uitofp i32 %x to float
 %dp=uitofp i32 %x to double
 %g32=getelementptr i32,ptr %p,i64 1
 %g64=getelementptr i64,ptr %p,i64 1
 %gb=getelementptr inbounds i32,ptr %p,i64 1
 %l0=load i32,ptr %p,align 4
 %l1=load atomic i32,ptr %p monotonic,align 4
 %lv=load volatile i32,ptr %p,align 4
 %a0=alloca i32,align 4
 %a1=alloca i32,align 4
 %a8=alloca i32,align 8
 %af=alloca float,align 4
 %cas0=cmpxchg ptr %p,i32 %x,i32 %y seq_cst monotonic,align 4
 %cas1=cmpxchg weak ptr %p,i32 %x,i32 %y seq_cst monotonic,align 4
 %old=extractvalue {i32,i1} %cas0,0
 %success=extractvalue {i32,i1} %cas0,1
 %e0=extractvalue {i32,i32} zeroinitializer,0
 %e1=extractvalue {i32,i32} zeroinitializer,1
 %v0=shufflevector <2 x i32> <i32 1,i32 2>,<2 x i32> poison,<2 x i32> <i32 0,i32 1>
 %v1=shufflevector <2 x i32> <i32 1,i32 2>,<2 x i32> poison,<2 x i32> <i32 1,i32 0>
 %s0=select i1 %c,i32 %x,i32 %y
 %s1=select i1 %c,i32 %y,i32 %x
 %c0=call i32 @callee(i32 %x) ["deopt"(i32 %y)]
 %c1=call i32 @callee(i32 %x) ["deopt"(i32 %y)]
 %c2=call i32 @callee(i32 %x) ["other"(i32 %y)]
 %c3=call i32 @callee(i32 %x) ["deopt"(i32 %x)]
 %c4=call noundef i32 @callee(i32 %x) ["deopt"(i32 %y)]
 %fr0=freeze i32 %x
 %fr1=freeze i32 %x
 store i32 %x,ptr %p,align 4
 store i32 %y,ptr %p,align 4
 br i1 %c,label %left,label %right
left:
 %cross=add i32 %x,%y
 br label %join
right:
 br label %join
join:
 %phi0=phi i32 [%x,%left],[%y,%right]
 %phi1=phi i32 [%y,%right],[%x,%left]
 %phi2=phi i32 [%x,%left],[%y,%right]
 ret i32 %a
}
