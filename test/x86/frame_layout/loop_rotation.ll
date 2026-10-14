; Loops whose body skips a rarely executed arm, the shape of the hot loops
; in nsieve-bits, ks and sieve. Rotation cuts each loop in front of its latch,
; so that the skip is the back edge.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.node = type { ptr, i64, float }

; nsieve-bits: clear every bit at step `step` that is still set.
define void @clear_bits(ptr %bits, i32 %step, i32 %limit) {
entry:
  br label %body

body:
  %index = phi i32 [ %step, %entry ], [ %next, %latch ]
  %word = lshr i32 %index, 5
  %wordext = zext i32 %word to i64
  %address = getelementptr inbounds i32, ptr %bits, i64 %wordext
  %value = load i32, ptr %address, align 4
  %bit = and i32 %index, 31
  %mask = shl nuw i32 1, %bit
  %set = and i32 %value, %mask
  %clear = icmp eq i32 %set, 0
  br i1 %clear, label %latch, label %then

then:
  %cleared = xor i32 %value, %mask
  store i32 %cleared, ptr %address, align 4
  br label %latch

latch:
  %next = add i32 %index, %step
  %done = icmp ugt i32 %next, %limit
  br i1 %done, label %exit, label %body

exit:
  ret void
}

; ks: sum the weights of the list nodes that carry `key`.
define float @sum_matching(ptr %list, i64 %key) {
entry:
  %empty = icmp eq ptr %list, null
  br i1 %empty, label %exit, label %body

body:
  %node = phi ptr [ %list, %entry ], [ %next, %latch ]
  %sum = phi float [ 0.0, %entry ], [ %sum.next, %latch ]
  %keyaddress = getelementptr inbounds i8, ptr %node, i64 8
  %nodekey = load i64, ptr %keyaddress, align 8
  %match = icmp eq i64 %nodekey, %key
  br i1 %match, label %then, label %latch

then:
  %weightaddress = getelementptr inbounds i8, ptr %node, i64 16
  %weight = load float, ptr %weightaddress, align 4
  %added = fadd float %sum, %weight
  br label %latch

latch:
  %sum.next = phi float [ %added, %then ], [ %sum, %body ]
  %next = load ptr, ptr %node, align 8
  %end = icmp eq ptr %next, null
  br i1 %end, label %exit, label %body

exit:
  %result = phi float [ 0.0, %entry ], [ %sum.next, %latch ]
  ret float %result
}

; sieve: for every flag still set, clear its multiples and count it.
define i32 @sieve(ptr %flags, i64 %size) {
entry:
  br label %body

body:
  %i = phi i64 [ 2, %entry ], [ %i.next, %latch ]
  %count = phi i32 [ 0, %entry ], [ %count.next, %latch ]
  %flagaddress = getelementptr inbounds i8, ptr %flags, i64 %i
  %flag = load i8, ptr %flagaddress, align 1
  %prime = icmp ne i8 %flag, 0
  br i1 %prime, label %then, label %latch

then:
  %first = shl nuw nsw i64 %i, 1
  %inside = icmp ult i64 %first, %size
  br i1 %inside, label %clear, label %counted

clear:
  %k = phi i64 [ %first, %then ], [ %k.next, %clear ]
  %clearaddress = getelementptr inbounds i8, ptr %flags, i64 %k
  store i8 0, ptr %clearaddress, align 1
  %k.next = add nuw nsw i64 %k, %i
  %more = icmp ult i64 %k.next, %size
  br i1 %more, label %clear, label %counted

counted:
  %increment = add nsw i32 %count, 1
  br label %latch

latch:
  %count.next = phi i32 [ %increment, %counted ], [ %count, %body ]
  %i.next = add nuw nsw i64 %i, 1
  %end = icmp eq i64 %i.next, %size
  br i1 %end, label %exit, label %body

exit:
  ret i32 %count.next
}

; queens: a loop around a call of the function itself is entered once per
; call, so it keeps the cut that enters and leaves it by falling through.
define void @place(ptr %free, i32 %row, i32 %size) {
entry:
  %last = icmp eq i32 %row, %size
  br i1 %last, label %exit, label %body

body:
  %column = phi i32 [ 0, %entry ], [ %next, %latch ]
  %columnext = zext i32 %column to i64
  %address = getelementptr inbounds i8, ptr %free, i64 %columnext
  %flag = load i8, ptr %address, align 1
  %taken = icmp eq i8 %flag, 0
  br i1 %taken, label %latch, label %then

then:
  store i8 0, ptr %address, align 1
  %deeper = add i32 %row, 1
  call void @place(ptr %free, i32 %deeper, i32 %size)
  store i8 1, ptr %address, align 1
  br label %latch

latch:
  %next = add i32 %column, 1
  %done = icmp eq i32 %next, %size
  br i1 %done, label %exit, label %body

exit:
  ret void
}
