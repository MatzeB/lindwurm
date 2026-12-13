; Loops around a reduced loop whose entry cannot take code as it is. The
; expander puts what does not vary in such a loop in front of it, so strength
; reduction gives it a preheader first (llvm_transform/loop_simplify.py,
; enter_loop()).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare ptr @get()
declare void @a()
declare void @b()
declare i32 @__gxx_personality_v0(...)

; The invoke that enters the outer loop defines %p: %p + 2 * %n was computed
; in front of it.
define void @invoke_result(i64 %n, i64 %m) personality ptr @__gxx_personality_v0 {
entry:
  %p = invoke ptr @get()
          to label %outer unwind label %lpad

outer:
  %j = phi i64 [ 0, %entry ], [ %j.next, %outer.latch ]
  br label %inner

inner:
  %i = phi i64 [ 0, %outer ], [ %i.next, %inner ]
  %k = add i64 %i, %n
  %q = getelementptr i16, ptr %p, i64 %k
  store volatile i16 0, ptr %q
  %i.next = add i64 %i, 1
  %c = icmp ult i64 %i.next, %m
  br i1 %c, label %inner, label %outer.latch

outer.latch:
  %j.next = add i64 %j, 1
  %d = icmp ult i64 %j.next, %m
  br i1 %d, label %outer, label %exit

exit:
  ret void

lpad:
  %l = landingpad { ptr, i32 }
          cleanup
  ret void
}

; The start of a recurrence of the outer loop reads the invoke's result.
define void @invoke_start(i64 %n, i64 %m) personality ptr @__gxx_personality_v0 {
entry:
  %p = invoke ptr @get()
          to label %outer unwind label %lpad

outer:
  %j = phi i64 [ 0, %entry ], [ %j.next, %outer.latch ]
  %row = mul i64 %j, 48
  br label %inner

inner:
  %i = phi i64 [ 0, %outer ], [ %i.next, %inner ]
  %in = add i64 %i, %n
  %k = add i64 %in, %row
  %q = getelementptr i16, ptr %p, i64 %k
  store volatile i16 0, ptr %q
  %i.next = add i64 %i, 1
  %c = icmp ult i64 %i.next, %m
  br i1 %c, label %inner, label %outer.latch

outer.latch:
  %j.next = add i64 %j, 1
  %d = icmp ult i64 %j.next, %m
  br i1 %d, label %outer, label %exit

exit:
  ret void

lpad:
  %l = landingpad { ptr, i32 }
          cleanup
  ret void
}

; Two blocks enter the outer loop, which raised an exception.
define void @two_entries(i64 %n, i64 %m, ptr %p, i1 %w) {
entry:
  br i1 %w, label %x, label %y

x:
  call void @a()
  br label %outer

y:
  call void @b()
  br label %outer

outer:
  %j = phi i64 [ 0, %x ], [ 1, %y ], [ %j.next, %outer.latch ]
  br label %inner

inner:
  %i = phi i64 [ 0, %outer ], [ %i.next, %inner ]
  %k = add i64 %i, %n
  %q = getelementptr i16, ptr %p, i64 %k
  store volatile i16 0, ptr %q
  %i.next = add i64 %i, 1
  %c = icmp ult i64 %i.next, %m
  br i1 %c, label %inner, label %outer.latch

outer.latch:
  %j.next = add i64 %j, 1
  %d = icmp ult i64 %j.next, %m
  br i1 %d, label %outer, label %exit

exit:
  ret void
}

; The edges of a callbr cannot be moved: the loops stay as they are.
define void @asm_goto(i64 %n, i64 %m) {
entry:
  %p = callbr ptr asm "lea 8(%rsp), $0", "=r,!i,~{dirflag},~{fpsr},~{flags}"()
          to label %outer [label %exit]

outer:
  %j = phi i64 [ 0, %entry ], [ %j.next, %outer.latch ]
  br label %inner

inner:
  %i = phi i64 [ 0, %outer ], [ %i.next, %inner ]
  %k = add i64 %i, %n
  %q = getelementptr i16, ptr %p, i64 %k
  store volatile i16 0, ptr %q
  %i.next = add i64 %i, 1
  %c = icmp ult i64 %i.next, %m
  br i1 %c, label %inner, label %outer.latch

outer.latch:
  %j.next = add i64 %j, 1
  %d = icmp ult i64 %j.next, %m
  br i1 %d, label %outer, label %exit

exit:
  ret void
}
