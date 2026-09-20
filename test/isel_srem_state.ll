; A dead srem remains stateful because IDIV can fault.  Its state must reach
; the following store even though its integer result has no use.

define void @srem_then_store(i32 %a, i32 %b, ptr %p) {
  %remainder = srem i32 %a, %b
  store i32 42, ptr %p
  ret void
}
