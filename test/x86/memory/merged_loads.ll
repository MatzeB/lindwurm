; Loads of a word whose readers need only its low bytes, behind block
; arguments, selects and freezes (isel/merged_loads.py).

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare void @touch(ptr)
declare void @llvm.assume(i1)

; A struct passed by value: its type byte, or a constant, through a phi.
define i8 @phi(ptr %p, ptr %q) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %low = and i64 %x, 255
  %uninit = icmp eq i64 %low, 32
  br i1 %uninit, label %join, label %other

other:
  call void @touch(ptr %q)
  br label %join

join:
  %word = phi i64 [ 34, %entry ], [ %x, %other ]
  %t = trunc i64 %word to i8
  ret i8 %t
}

; The same as a select, read in two blocks and in two widths.
define void @select(ptr %p, ptr %q, i1 %c) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %low = and i64 %x, 255
  %uninit = icmp eq i64 %low, 32
  %word = select i1 %uninit, i64 34, i64 %x
  br i1 %c, label %byte, label %bit

byte:
  %t = trunc i64 %word to i8
  store i8 %t, ptr %q
  ret void

bit:
  %b = trunc i64 %word to i1
  store i1 %b, ptr %q
  ret void
}

; The other input may be any value: nothing happens to it.
define i8 @select_value(ptr %p, i64 %y, i1 %c) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %word = select i1 %c, i64 %y, i64 %x
  %t = trunc i64 %word to i8
  ret i8 %t
}

; Both merged words are loads, and both become byte loads.
define i8 @two_loads(ptr %p, ptr %q, i1 %c) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %y = load i64, ptr %q, align 8
  %word = select i1 %c, i64 %y, i64 %x
  %t = trunc i64 %word to i8
  ret i8 %t
}

; Round a loop: the load enters and is replaced by the next one.
define i32 @loop(ptr %p, ptr %q) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  br label %body

body:
  %word = phi i64 [ %x, %entry ], [ %next, %body ]
  %i = phi i64 [ 0, %entry ], [ %j, %body ]
  %sum = phi i32 [ 0, %entry ], [ %more, %body ]
  %t = trunc i64 %word to i8
  %z = zext i8 %t to i32
  %more = add i32 %sum, %z
  %at = getelementptr inbounds i64, ptr %q, i64 %i
  %next = load i64, ptr %at, align 8
  %j = add i64 %i, 1
  %b = trunc i64 %next to i1
  br i1 %b, label %body, label %done

done:
  ret i32 %more
}

; Two phis that feed each other.
define i8 @swap(ptr %p, i64 %y, i32 %n) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  br label %body

body:
  %v = phi i64 [ %x, %entry ], [ %w, %body ]
  %w = phi i64 [ %y, %entry ], [ %v, %body ]
  %i = phi i32 [ %n, %entry ], [ %j, %body ]
  %j = add i32 %i, -1
  %e = icmp eq i32 %j, 0
  br i1 %e, label %done, label %body

done:
  %t = trunc i64 %v to i8
  ret i8 %t
}

; A frozen word.
define i8 @frozen(ptr %p) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %f = freeze i64 %x
  %low = and i64 %f, 255
  %uninit = icmp eq i64 %low, 32
  %t = trunc i64 %f to i8
  %r = select i1 %uninit, i8 34, i8 %t
  ret i8 %r
}

; An `and` with a zero-extended byte reads eight bits.
define i1 @mask(ptr %p, ptr %q, i8 %m) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %wide = zext i8 %m to i32
  %h = trunc i64 %x to i32
  %k = and i32 %h, %wide
  %t = trunc i64 %x to i8
  store i8 %t, ptr %q
  %r = icmp eq i32 %k, 0
  ret i1 %r
}

; An assumption about the whole word does not keep it loaded, and goes with
; it: the narrower word need not fulfil it.
define i8 @assumed(ptr %p) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %large = icmp ugt i64 %x, 4096
  call void @llvm.assume(i1 %large)
  %t = trunc i64 %x to i8
  ret i8 %t
}

; The promise of a signed truncation is dropped: 200 is negative in eight
; bits, and the zero-extended byte is not.
define i32 @signed_trunc(ptr %p, i1 %c) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %word = select i1 %c, i64 1, i64 %x
  %t = trunc nsw i64 %word to i8
  %r = sext i8 %t to i32
  ret i32 %r
}

; Sixteen bits of a word of 32.
define i16 @half(ptr %p, i1 %c) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i32, ptr %a, align 4
  %word = select i1 %c, i32 70000, i32 %x
  %t = trunc i32 %word to i16
  ret i16 %t
}

; Not narrowed: the caller reads the whole merged word.
define i64 @returned(ptr %p, i1 %c, ptr %q) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %word = select i1 %c, i64 34, i64 %x
  %t = trunc i64 %word to i8
  store i8 %t, ptr %q
  ret i64 %word
}

; Not narrowed: one reader behind the phi compares all bits.
define i1 @compared(ptr %p, ptr %q, i1 %c) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  br i1 %c, label %join, label %other

other:
  call void @touch(ptr %q)
  br label %join

join:
  %word = phi i64 [ 34, %entry ], [ %x, %other ]
  %t = trunc i64 %word to i8
  store i8 %t, ptr %q
  %r = icmp eq i64 %word, 34
  ret i1 %r
}

; Not narrowed: volatile and atomic loads keep their width.
define i8 @ordered(ptr %p, i1 %c) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load volatile i64, ptr %a, align 8
  %y = load atomic i64, ptr %p acquire, align 8
  %word = select i1 %c, i64 %y, i64 %x
  %t = trunc i64 %word to i8
  ret i8 %t
}

; Not narrowed: the `and` reads the word from memory.
define i1 @folded(ptr %p, i8 %m) {
entry:
  %a = getelementptr inbounds nuw i8, ptr %p, i64 8
  %x = load i64, ptr %a, align 8
  %wide = zext i8 %m to i64
  %k = and i64 %x, %wide
  %r = icmp eq i64 %k, 0
  ret i1 %r
}
