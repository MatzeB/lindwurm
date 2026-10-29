; The flags of a comparison stay live into the block whose only predecessor
; branched on them, and a load that comparison alone reads folds into it,
; as in bzip2's mainGtU. Where something in between writes flags, they are
; recomputed. A frame set up away from the entry stays there.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

; The first difference of two byte strings within three bytes: 1 if the
; first string's byte is greater, 0 otherwise or if they agree.
define i32 @first_greater(ptr %p, i32 %i, i32 %j) {
entry:
  %ii = zext i32 %i to i64
  %jj = zext i32 %j to i64
  %pa = getelementptr inbounds i8, ptr %p, i64 %ii
  %pb = getelementptr inbounds i8, ptr %p, i64 %jj
  %a0 = load i8, ptr %pa, align 1
  %b0 = load i8, ptr %pb, align 1
  %e0 = icmp eq i8 %a0, %b0
  br i1 %e0, label %next1, label %differ0

differ0:
  %g0 = icmp ugt i8 %a0, %b0
  %r0 = zext i1 %g0 to i32
  ret i32 %r0

next1:
  %pa1 = getelementptr inbounds i8, ptr %pa, i64 1
  %pb1 = getelementptr inbounds i8, ptr %pb, i64 1
  %a1 = load i8, ptr %pa1, align 1
  %b1 = load i8, ptr %pb1, align 1
  %e1 = icmp eq i8 %a1, %b1
  br i1 %e1, label %next2, label %differ1

differ1:
  %g1 = icmp ugt i8 %a1, %b1
  %r1 = zext i1 %g1 to i32
  ret i32 %r1

next2:
  %pa2 = getelementptr inbounds i8, ptr %pa, i64 2
  %pb2 = getelementptr inbounds i8, ptr %pb, i64 2
  %a2 = load i8, ptr %pa2, align 1
  %b2 = load i8, ptr %pb2, align 1
  %g2 = icmp ugt i8 %a2, %b2
  %r2 = zext i1 %g2 to i32
  ret i32 %r2
}

; Signed words: `lt` on the exit edge reads the flags of the `eq` branch.
define i32 @first_less(ptr %p, ptr %q) {
entry:
  %a0 = load i32, ptr %p, align 4
  %b0 = load i32, ptr %q, align 4
  %e0 = icmp eq i32 %a0, %b0
  br i1 %e0, label %next, label %differ

differ:
  %l0 = icmp slt i32 %a0, %b0
  %r0 = select i1 %l0, i32 -1, i32 1
  ret i32 %r0

next:
  %p1 = getelementptr inbounds i32, ptr %p, i64 1
  %q1 = getelementptr inbounds i32, ptr %q, i64 1
  %a1 = load i32, ptr %p1, align 4
  %b1 = load i32, ptr %q1, align 4
  %l1 = icmp slt i32 %a1, %b1
  %r1 = zext i1 %l1 to i32
  ret i32 %r1
}

; The load has another reader, the store: it stays a load of its own.
define i32 @stored_too(ptr %p, ptr %q, ptr %out) {
entry:
  %a = load i32, ptr %p, align 4
  %b = load i32, ptr %q, align 4
  store i32 %a, ptr %out, align 4
  %e = icmp eq i32 %a, %b
  br i1 %e, label %same, label %differ

differ:
  %g = icmp ugt i32 %a, %b
  %r = zext i1 %g to i32
  ret i32 %r

same:
  ret i32 2
}

; The subtraction in the exit block writes flags before the comparison's
; result is selected: the comparison is repeated after it.
define i32 @sub_in_between(i32 %a, i32 %b, i32 %c) {
entry:
  %e = icmp eq i32 %a, %b
  br i1 %e, label %same, label %differ

differ:
  %difference = sub i32 %c, %a
  %u = icmp ult i32 %a, %b
  %r = select i1 %u, i32 %difference, i32 %c
  ret i32 %r

same:
  ret i32 0
}

; Only the path that calls sets the frame up; the flags live into the
; other exit.
define i32 @call_or_compare(i32 %a, i32 %b) {
entry:
  %e = icmp eq i32 %a, %b
  br i1 %e, label %call, label %differ

differ:
  %g = icmp sgt i32 %a, %b
  %r = zext i1 %g to i32
  ret i32 %r

call:
  %c = call i32 @consume(i32 %a)
  %s = add i32 %c, 2
  ret i32 %s
}

; The block that needs the frame reads the flags first: the frame is set
; up in the entry, where the SUB writes flags before the comparison.
define i32 @compare_then_call(i32 %a, i32 %b) {
entry:
  %e = icmp eq i32 %a, %b
  br i1 %e, label %same, label %differ

differ:
  %g = icmp sgt i32 %a, %b
  %z = zext i1 %g to i32
  %c = call i32 @consume(i32 %z)
  %d = add i32 %c, 1
  ret i32 %d

same:
  ret i32 7
}

define i32 @consume(i32 %x) {
  %y = mul i32 %x, 3
  ret i32 %y
}
