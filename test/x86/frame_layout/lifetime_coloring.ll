target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

declare void @llvm.lifetime.start.p0(i64 immarg, ptr nocapture)
declare void @llvm.lifetime.end.p0(i64 immarg, ptr nocapture)
declare void @llvm.lifetime.start(ptr nocapture)
declare void @llvm.lifetime.end(ptr nocapture)

; Partial stores would otherwise keep both arrays' incoming bytes live.
define i64 @disjoint(i64 %x, i64 %y) {
  %a = alloca [2 x i64], align 16
  %b = alloca [2 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 16, ptr %a)
  store volatile i64 %x, ptr %a, align 16
  %av = load volatile i64, ptr %a, align 16
  call void @llvm.lifetime.end.p0(i64 16, ptr %a)
  call void @llvm.lifetime.start(ptr %b)
  store volatile i64 %y, ptr %b, align 16
  %bv = load volatile i64, ptr %b, align 16
  call void @llvm.lifetime.end(ptr %b)
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; Both values must survive until the loads: no sharing.
define i64 @overlap(i64 %x, i64 %y) {
  %a = alloca [2 x i64], align 16
  %b = alloca [2 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 16, ptr %a)
  call void @llvm.lifetime.start.p0(i64 16, ptr %b)
  store volatile i64 %x, ptr %a, align 16
  store volatile i64 %y, ptr %b, align 16
  %av = load volatile i64, ptr %a, align 16
  %bv = load volatile i64, ptr %b, align 16
  call void @llvm.lifetime.end.p0(i64 16, ptr %a)
  call void @llvm.lifetime.end.p0(i64 16, ptr %b)
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; A partial extent cannot discard the unmarked half of an array.
define i64 @partial_extent(i64 %x, i64 %y) {
  %a = alloca [2 x i64], align 16
  %b = alloca [2 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 8, ptr %a)
  store volatile i64 %x, ptr %a, align 16
  %av = load volatile i64, ptr %a, align 16
  call void @llvm.lifetime.end.p0(i64 8, ptr %a)
  call void @llvm.lifetime.start.p0(i64 8, ptr %b)
  store volatile i64 %y, ptr %b, align 16
  %bv = load volatile i64, ptr %b, align 16
  call void @llvm.lifetime.end.p0(i64 8, ptr %b)
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; No storage or frame setup should survive markers alone.
define void @unused() {
  %a = alloca [128 x i8], align 16
  call void @llvm.lifetime.start.p0(i64 128, ptr %a)
  call void @llvm.lifetime.end.p0(i64 128, ptr %a)
  ret void
}

; Repeated regions across a loop backedge and a join.
define i64 @regions(i1 %choose, i32 %count) {
entry:
  %a = alloca [2 x i64], align 16
  %b = alloca [2 x i64], align 16
  br label %loop
loop:
  %n = phi i32 [0, %entry], [%next, %join]
  %total = phi i64 [0, %entry], [%sum, %join]
  br i1 %choose, label %left, label %right
left:
  call void @llvm.lifetime.start.p0(i64 16, ptr %a)
  store volatile i64 11, ptr %a, align 16
  %av = load volatile i64, ptr %a, align 16
  call void @llvm.lifetime.end.p0(i64 16, ptr %a)
  br label %join
right:
  call void @llvm.lifetime.start.p0(i64 -1, ptr %b)
  store volatile i64 13, ptr %b, align 16
  %bv = load volatile i64, ptr %b, align 16
  call void @llvm.lifetime.end.p0(i64 -1, ptr %b)
  br label %join
join:
  %v = phi i64 [%av, %left], [%bv, %right]
  %sum = add i64 %total, %v
  %next = add i32 %n, 1
  %again = icmp ult i32 %next, %count
  br i1 %again, label %loop, label %exit
exit:
  ret i64 %sum
}
