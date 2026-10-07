; `tail call` is a hint: the call still follows the ABI, and its signext
; and zeroext arguments are extended to 32 bits like any other call's.

declare void @show(i8 signext, i8 zeroext)

define void @pass(ptr %p, i8 %y) {
  %x = load i8, ptr %p
  tail call void @show(i8 signext %x, i8 zeroext %y)
  ret void
}
