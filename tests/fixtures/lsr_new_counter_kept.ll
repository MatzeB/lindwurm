@table = internal global [53 x i16] zeroinitializer, align 16

declare i32 @free_p(i32)

define i32 @f(i32 %n, i32 %base, ptr %p) {
entry:
  %min = call i32 @llvm.smin.i32(i32 %n, i32 1)
  %c = icmp sgt i32 %n, 1
  br i1 %c, label %ph, label %exit

ph:
  %w = zext nneg i32 %n to i64
  br label %head

latch:
  %next = add nsw i64 %iv, -1
  %more = icmp sgt i64 %iv, 2
  %narrow = trunc nsw i64 %next to i32
  br i1 %more, label %head, label %exit

head:
  %k = phi i32 [ %n, %ph ], [ %narrow, %latch ]
  %iv = phi i64 [ %w, %ph ], [ %next, %latch ]
  %r = add i32 %base, %k
  %bits = load i64, ptr %p, align 8
  %sh = zext nneg i32 %r to i64
  %bit = shl nuw i64 1, %sh
  %and = and i64 %bits, %bit
  %z = icmp eq i64 %and, 0
  br i1 %z, label %out, label %body

body:
  %idx = sext i32 %r to i64
  %a = getelementptr inbounds [2 x i8], ptr @table, i64 %idx
  %v = load i16, ptr %a, align 2
  %neg = icmp sgt i16 %v, -1
  br i1 %neg, label %call, label %out

call:
  %t = call i32 @free_p(i32 %r)
  %tz = icmp eq i32 %t, 0
  br i1 %tz, label %exit, label %latch

exit:
  %res = phi i32 [ %min, %entry ], [ %min, %latch ], [ %k, %call ]
  ret i32 %res

out:
  ret i32 -1
}

declare i32 @llvm.smin.i32(i32, i32)
