; Allocas outside the entry block or of a run-time size subtract from RSP,
; threaded as an SSA value, with the frame pointer addressing the frame and
; restoring RSP at the return.

declare void @use(ptr)
declare void @use2(ptr, ptr)

define void @vla(i32 %n) {
  %z = zext i32 %n to i64
  %a = alloca double, i64 %z, align 16
  call void @use(ptr %a)
  ret void
}

define void @branches(i1 %c, i64 %n) {
entry:
  br i1 %c, label %big, label %small
big:
  %a = alloca [2000 x double], align 16
  br label %join
small:
  %b = alloca double, i64 %n, align 16
  br label %join
join:
  %p = phi ptr [ %a, %big ], [ %b, %small ]
  call void @use(ptr %p)
  ret void
}

define void @two(i64 %n) {
  %a = alloca i32, i64 %n, align 4
  %b = alloca i32, i64 %n, align 4
  call void @use2(ptr %a, ptr %b)
  ret void
}
