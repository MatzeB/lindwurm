; A value computed in memory only, `subq $1, (p)`, can also be compared with
; zero: the comparison takes the flags of the instruction on memory. Where a
; call between them clobbers the flags, the scheduler turns the instruction
; back into load, operation and store and repeats the operation's flags.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @clobber()

; `--*p == 0`.
define i32 @decrement_is_zero(ptr %p) {
  %v = load i64, ptr %p
  %n = add i64 %v, -1
  store i64 %n, ptr %p
  %z = icmp eq i64 %n, 0
  br i1 %z, label %zero, label %other
zero:
  ret i32 1
other:
  ret i32 0
}

; `(*p -= x) < 0`, a sign test.
define i32 @subtract_is_negative(ptr %p, i32 %x) {
  %v = load i32, ptr %p
  %n = sub i32 %v, %x
  store i32 %n, ptr %p
  %s = icmp slt i32 %n, 0
  %r = zext i1 %s to i32
  ret i32 %r
}

; After `and`, the flags are those of `test`: unsigned greater than zero too.
define i32 @mask_is_nonzero(ptr %p) {
  %v = load i32, ptr %p
  %n = and i32 %v, 12
  store i32 %n, ptr %p
  %c = icmp ugt i32 %n, 0
  %r = select i1 %c, i32 7, i32 9
  ret i32 %r
}

; Signed greater than zero reads OF after `add`: a register and `test`.
define i32 @increment_is_positive(ptr %p) {
  %v = load i32, ptr %p
  %n = add i32 %v, 1
  store i32 %n, ptr %p
  %c = icmp sgt i32 %n, 0
  %r = zext i1 %c to i32
  ret i32 %r
}

; The call clobbers the flags between the update and the branch.
define i32 @decrement_then_call(ptr %p) {
  %v = load i64, ptr %p
  %n = add i64 %v, -1
  store i64 %n, ptr %p
  %z = icmp eq i64 %n, 0
  call void @clobber()
  br i1 %z, label %zero, label %other
zero:
  ret i32 1
other:
  ret i32 0
}

; A comparison in another block: a register and `test`.
define i32 @compared_later(ptr %p, i1 %c) {
entry:
  %v = load i64, ptr %p
  %n = add i64 %v, -1
  store i64 %n, ptr %p
  br i1 %c, label %test, label %other
test:
  %z = icmp eq i64 %n, 0
  %r = zext i1 %z to i32
  ret i32 %r
other:
  ret i32 2
}
