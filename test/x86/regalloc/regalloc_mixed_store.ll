; Reduced from Lua's luaD_precall. %table arrives on the stack and is
; read only in %read, after the loop, where placement sinks %slot. The call
; in %grow evicts it, and on the way into %loop the header displaces it,
; since the loop has no use for it. Its slot is first needed at those two
; places, neither of which dominates the other, so it takes a store at each,
; in front of the call and on the edge into the loop, rather than one at the
; entry, which every call to @mixed would execute. The `or` with 0 is left
; from the reduction: its zero takes a register through the loop, and
; without it the case does not arise.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @grow()

define i64 @mixed(ptr %state, i32 %n, i64 %step, i64 %end, i1 %c, ptr %base, i64 %offset, ptr %table) {
entry:
  br i1 %c, label %grown, label %grow

grow:
  call void @grow()
  br label %grown

grown:
  %top = getelementptr i8, ptr %base, i64 %offset
  br i1 %c, label %done, label %find

find:
  %bits = ptrtoint ptr %top to i64
  %masked = or i64 0, %bits
  %index = lshr i64 %masked, 4
  %slot = getelementptr { ptr, i32 }, ptr %table, i64 %index
  br i1 %c, label %record, label %loop

loop:
  %i = phi i64 [ %step, %loop ], [ 0, %find ]
  %at_end = icmp eq i64 %i, %end
  br i1 %at_end, label %exit, label %loop

exit:
  br i1 %c, label %record, label %read

read:
  %r = load i64, ptr %slot, align 8
  ret i64 %r

done:
  ret i64 0

record:
  store ptr %state, ptr null, align 8
  store i32 %n, ptr null, align 8
  ret i64 0
}
