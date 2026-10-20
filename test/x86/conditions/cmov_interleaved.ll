target triple = "x86_64-unknown-linux-gnu"
; Reduced from SPEC hmmer's P7WeeViterbi with llvm-reduce, restoring
; nonconstant inputs and a bounded loop. The load chain makes conversion
; profitable. %middle depends on one group member and feeds another:
; moving it behind the branch would leave %last's incoming value undefined.
define i64 @interleaved(ptr %p, ptr %out, i64 %n, i64 %initial) {
entry:
  br label %loop
loop:
  %i = phi i64 [ %initial, %entry ], [ %next, %loop ]
  %p1 = load ptr, ptr %p
  %p2 = load ptr, ptr %p1
  %p3 = load ptr, ptr %p2
  %p4 = load ptr, ptr %p3
  %key = load i64, ptr %p4
  %condition = icmp slt i64 %key, %n
  %first = select i1 %condition, i64 %n, i64 %i
  %other = icmp slt i64 %i, 5
  %middle = select i1 %other, i64 %first, i64 20
  %last = select i1 %condition, i64 %middle, i64 %i
  store i64 %first, ptr %out
  store i64 %last, ptr %out
  %next = add i64 %i, 1
  %more = icmp slt i64 %next, %n
  br i1 %more, label %loop, label %end
end:
  ret i64 %last
}
