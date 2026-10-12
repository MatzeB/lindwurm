; Unnamed values are numbered in the order they appear: arguments, blocks and
; every instruction with a result, whether or not the number is written out.
; Named values take no number.
declare i32 @callee(i32)

define i32 @named_arguments(i32 %a, ptr %p) {
  %1 = add i32 %a, 1
  %2 = load i32, ptr %p
  %3 = mul i32 %1, %2
  ret i32 %3
}

define i32 @unnamed_arguments(i32, i32) {
  %3 = add i32 %0, %1
  br label %4

4:
  %5 = phi i32 [ %3, %2 ], [ %6, %4 ]
  %6 = add i32 %5, 1
  %done = icmp eq i32 %6, 10
  br i1 %done, label %7, label %4

7:
  ret i32 %6
}

; The call result and the dead load take %1 and %2 without saying so.
define i32 @implicit(ptr %p) {
  call i32 @callee(i32 1)
  load i32, ptr %p
  %3 = add i32 %1, %2
  ret i32 %3
}

; Numbers may skip ahead; printing closes the gaps.
define i32 @gaps(i32 %a) {
  %5 = add i32 %a, 1
  br label %9

9:
  %20 = mul i32 %5, %5
  ret i32 %20
}

define void @mixed(i32 %x, i32) {
entry:
  %y = add i32 %x, %0
  %1 = sub i32 %y, %0
  store i32 %1, ptr null
  ret void
}
