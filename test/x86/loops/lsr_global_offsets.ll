; Arrays at constant offsets into one global, as TSVC's global_data: the
; addresses share the global as their base, and the offsets are immediates.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

; a at 0, b at 8192, c at 16384, d at 24576, all 1024 doubles; aa at 32768
; and bb at 557056, both 256 rows of 256 doubles.
@data = dso_local global [1081344 x i8] zeroinitializer, align 64

; s4114: a[i] = b[i] + c[1023 - ip[i]] * d[i] from i = k - 1 on. The store
; takes the index of the loads, not a pointer of its own.
define void @gather(ptr %ip, i32 %k) {
entry:
  %k1 = add i32 %k, -1
  %start = sext i32 %k1 to i64
  br label %loop

loop:
  %i = phi i64 [ %start, %entry ], [ %i.next, %loop ]
  %ip.i = getelementptr inbounds nuw [4 x i8], ptr %ip, i64 %i
  %index = load i32, ptr %ip.i, align 4
  %reversed = sub nsw i32 1023, %index
  %reversed.64 = sext i32 %reversed to i64
  %c.index = getelementptr inbounds [8 x i8], ptr getelementptr inbounds nuw (i8, ptr @data, i64 16384), i64 %reversed.64
  %c = load double, ptr %c.index, align 8
  %b.i = getelementptr inbounds nuw [8 x i8], ptr getelementptr inbounds nuw (i8, ptr @data, i64 8192), i64 %i
  %b = load double, ptr %b.i, align 8
  %d.i = getelementptr inbounds nuw [8 x i8], ptr getelementptr inbounds nuw (i8, ptr @data, i64 24576), i64 %i
  %d = load double, ptr %d.i, align 8
  %product = fmul double %c, %d
  %sum = fadd double %b, %product
  %a.i = getelementptr inbounds nuw [8 x i8], ptr @data, i64 %i
  store double %sum, ptr %a.i, align 8
  %i.next = add nsw i64 %i, 1
  %more = icmp slt i64 %i, 1023
  br i1 %more, label %loop, label %exit

exit:
  ret void
}

; s172: a[i] += b[i] for i = n1 - 1 step n3. The exit test compares the
; counter itself, without adding its start back.
define void @strided(i32 %n1, i32 %n3) {
entry:
  %first = add i32 %n1, -1
  %below = icmp slt i32 %first, 1024
  br i1 %below, label %preheader, label %exit

preheader:
  %start = sext i32 %first to i64
  %step = sext i32 %n3 to i64
  br label %loop

loop:
  %i = phi i64 [ %start, %preheader ], [ %i.next, %loop ]
  %b.i = getelementptr inbounds nuw [8 x i8], ptr getelementptr inbounds nuw (i8, ptr @data, i64 8192), i64 %i
  %b = load double, ptr %b.i, align 8
  %a.i = getelementptr inbounds nuw [8 x i8], ptr @data, i64 %i
  %a = load double, ptr %a.i, align 8
  %sum = fadd double %a, %b
  store double %sum, ptr %a.i, align 8
  %i.next = add nsw i64 %i, %step
  %more = icmp slt i64 %i.next, 1024
  br i1 %more, label %loop, label %exit

exit:
  ret void
}

; s211: a[i] = b[i - 1] + c[i] * d[i]; b[i] = b[i + 1] - c[i] for i = 1 to
; 1022. One register indexes all four arrays and counts up to zero.
define void @countdown() {
entry:
  br label %loop

loop:
  %i = phi i64 [ 1, %entry ], [ %i.next, %loop ]
  %i.prev = add nsw i64 %i, -1
  %b.prev = getelementptr inbounds nuw [8 x i8], ptr getelementptr inbounds nuw (i8, ptr @data, i64 8192), i64 %i.prev
  %b0 = load double, ptr %b.prev, align 8
  %c.i = getelementptr inbounds nuw [8 x i8], ptr getelementptr inbounds nuw (i8, ptr @data, i64 16384), i64 %i
  %c = load double, ptr %c.i, align 8
  %d.i = getelementptr inbounds nuw [8 x i8], ptr getelementptr inbounds nuw (i8, ptr @data, i64 24576), i64 %i
  %d = load double, ptr %d.i, align 8
  %product = fmul double %c, %d
  %a.value = fadd double %b0, %product
  %a.i = getelementptr inbounds nuw [8 x i8], ptr @data, i64 %i
  store double %a.value, ptr %a.i, align 8
  %i.next = add nuw nsw i64 %i, 1
  %b.next = getelementptr inbounds nuw [8 x i8], ptr getelementptr inbounds nuw (i8, ptr @data, i64 8192), i64 %i.next
  %b2 = load double, ptr %b.next, align 8
  %b.value = fsub double %b2, %c
  %b.i = getelementptr inbounds nuw [8 x i8], ptr getelementptr inbounds nuw (i8, ptr @data, i64 8192), i64 %i
  store double %b.value, ptr %b.i, align 8
  %done = icmp eq i64 %i.next, 1023
  br i1 %done, label %exit, label %loop

exit:
  ret void
}

; s231: aa[j][i] = aa[j - 1][i] + bb[j][i], down the rows of each column.
; The rows of both arrays are offsets from one column pointer.
define void @rows() {
entry:
  br label %column

column:
  %i = phi i64 [ 0, %entry ], [ %i.next, %column.end ]
  br label %row

row:
  %j = phi i64 [ 1, %column ], [ %j.next, %row ]
  %j.prev = add nsw i64 %j, -1
  %above = getelementptr inbounds nuw [256 x double], ptr getelementptr inbounds nuw (i8, ptr @data, i64 32768), i64 %j.prev, i64 %i
  %x = load double, ptr %above, align 8
  %bb = getelementptr inbounds nuw [256 x double], ptr getelementptr inbounds nuw (i8, ptr @data, i64 557056), i64 %j, i64 %i
  %y = load double, ptr %bb, align 8
  %sum = fadd double %x, %y
  %here = getelementptr inbounds nuw [256 x double], ptr getelementptr inbounds nuw (i8, ptr @data, i64 32768), i64 %j, i64 %i
  store double %sum, ptr %here, align 8
  %j.next = add nuw nsw i64 %j, 1
  %rows.done = icmp eq i64 %j.next, 256
  br i1 %rows.done, label %column.end, label %row

column.end:
  %i.next = add nuw nsw i64 %i, 1
  %done = icmp eq i64 %i.next, 256
  br i1 %done, label %exit, label %column

exit:
  ret void
}
