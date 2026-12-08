target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

declare void @llvm.lifetime.start.p0(i64 immarg, ptr nocapture)
declare void @llvm.lifetime.end.p0(i64 immarg, ptr nocapture)
declare i64 @touch(ptr nocapture, i64)
declare i64 @touch_site(ptr, i64)
declare i64 @observe(ptr, i64)
declare i64 @note_address(ptr)

; Declaration and call-site noncapture promises both count. The scheduler may
; compute b's address before a's end: only its ordered memory uses matter.
define i64 @helper_regions(i64 %x, i64 %y) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  %av = call i64 @touch(ptr %a, i64 %x)
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %bv = call i64 @touch_site(ptr captures(none) %b, i64 %y)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; The lifetime markers allow sharing even when the helper captures the address.
define i64 @captured_regions(i64 %x, i64 %y) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  %av = call i64 @observe(ptr %a, i64 %x)
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %bv = call i64 @observe(ptr %b, i64 %y)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; An unclosed returning path cannot claim a complete lifetime region.
define i64 @unclosed_region(i64 %x, i64 %y) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  %av = call i64 @touch(ptr %a, i64 %x)
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %bv = call i64 @touch(ptr %b, i64 %y)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; A non-memory observation of the address rejects the proof.
define i1 @observed_addresses(i64 %x, i64 %y) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  call i64 @touch(ptr %a, i64 %x)
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  call i64 @touch(ptr %b, i64 %y)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  %equal = icmp eq ptr %a, %b
  ret i1 %equal
}

; Both arrays are live at the second call and must stay distinct.
define i64 @overlapping_helpers(i64 %x, i64 %y) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  %av = call i64 @touch(ptr %a, i64 %x)
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %bv = call i64 @touch(ptr %b, i64 %y)
  %a0 = load volatile i64, ptr %a, align 16
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  %sum = add i64 %a0, %bv
  ret i64 %sum
}

; Loop-carried state and a join, with repeated regions on both arms.
define i64 @helper_loop(i1 %choose, i32 %count) {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  br label %loop
loop:
  %n = phi i32 [0, %entry], [%next, %join]
  %total = phi i64 [0, %entry], [%sum, %join]
  br i1 %choose, label %left, label %right
left:
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  %av = call i64 @touch(ptr %a, i64 11)
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  br label %join
right:
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %bv = call i64 @touch(ptr %b, i64 13)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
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

; Constant offsets preserve provenance; every derived use is checked.
define i64 @derived_regions(i64 %x, i64 %y) {
  %a = alloca [9 x i64], align 16
  %b = alloca [9 x i64], align 16
  %ap = getelementptr i64, ptr %a, i64 1
  %bp = getelementptr i64, ptr %b, i64 1
  call void @llvm.lifetime.start.p0(i64 72, ptr %a)
  %av = call i64 @touch(ptr %ap, i64 %x)
  call void @llvm.lifetime.end.p0(i64 72, ptr %a)
  call void @llvm.lifetime.start.p0(i64 72, ptr %b)
  %bv = call i64 @touch(ptr %bp, i64 %y)
  call void @llvm.lifetime.end.p0(i64 72, ptr %b)
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; Only one predecessor ends a's region. A syntactic pair is insufficient.
define i64 @incomplete_path(i1 %close) {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  %av = call i64 @touch(ptr %a, i64 11)
  br i1 %close, label %end, label %join
end:
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  br label %join
join:
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %bv = call i64 @touch(ptr %b, i64 13)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; The call before a's first start keeps a separate from the marked b.
define i64 @before_start(i64 %x, i64 %y) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  %early = call i64 @note_address(ptr %a)
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  %av = call i64 @observe(ptr %a, i64 %x)
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %bv = call i64 @observe(ptr %b, i64 %y)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  %sum = add i64 %av, %bv
  %total = add i64 %sum, %early
  ret i64 %total
}

; Without full markers, b retains its own storage.
define i64 @unmarked_helper(i64 %x, i64 %y) {
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  %av = call i64 @observe(ptr %a, i64 %x)
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  %bv = call i64 @observe(ptr %b, i64 %y)
  %sum = add i64 %av, %bv
  ret i64 %sum
}

; The phi forwards the local on one path. The comparison and indirect
; access execute while a is live on both paths.
define i64 @forwarded_regions(i1 %choose, ptr %external, i64 %x, i64 %y) {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  br i1 %choose, label %join, label %other
other:
  br label %join
join:
  %arg = phi ptr [ %a, %entry ], [ %external, %other ]
  %same = icmp eq ptr %arg, %a
  %av = call i64 @observe(ptr %arg, i64 %x)
  br label %next
next:
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %bv = call i64 @observe(ptr %b, i64 %y)
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  %sum = add i64 %av, %bv
  %bit = zext i1 %same to i64
  %total = add i64 %sum, %bit
  ret i64 %total
}

; Both arms start b, and its contents overlap a's through the merge.
define i64 @interleaved_helpers(i1 %choose, i64 %x, i64 %y) {
entry:
  %a = alloca [8 x i64], align 16
  %b = alloca [8 x i64], align 16
  call void @llvm.lifetime.start.p0(i64 64, ptr %a)
  call i64 @observe(ptr %a, i64 %x)
  br i1 %choose, label %left, label %right
left:
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %l = call i64 @observe(ptr %b, i64 %y)
  br label %join
right:
  call void @llvm.lifetime.start.p0(i64 64, ptr %b)
  %r = call i64 @observe(ptr %b, i64 %x)
  br label %join
join:
  %bv = phi i64 [ %l, %left ], [ %r, %right ]
  call void @llvm.lifetime.end.p0(i64 64, ptr %b)
  br label %next
next:
  %av = load volatile i64, ptr %a, align 16
  call void @llvm.lifetime.end.p0(i64 64, ptr %a)
  %sum = add i64 %av, %bv
  ret i64 %sum
}
