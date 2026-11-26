; An `llvm.assume` takes no state, so its condition is its only operand:
; the comparison it implies in a block it dominates folds to true.
define i1 @dominated(i8 %x, i8 %y) {
entry:
  %c = icmp ult i8 %x, %y
  call void @llvm.assume(i1 %c)
  br label %next
next:
  %r = icmp ult i8 %x, %y
  ret i1 %r
}

declare void @llvm.assume(i1)
