define i32 @integer_ops(i32 %a, i32 %b) {
entry:
  %sum = add nuw nsw i32 %a, %b
  %shift = shl nuw i32 %sum, 1
  %unsigned = udiv exact i32 %shift, %b
  %signed = sdiv exact i32 %unsigned, %b
  %right = lshr exact i32 %signed, 2
  %arithmetic = ashr exact i32 %right, 1
  %remainder = urem i32 %arithmetic, %b
  %negative = srem i32 %remainder, %b
  %combined = or disjoint i32 %negative, %a
  %masked = and i32 %combined, %b
  %result = xor i32 %masked, %a
  ret i32 %result
}
define <2 x i32> @vector_integer(<2 x i32> %a, <2 x i32> %b) {
entry:
  %sum = add <2 x i32> %a, %b
  %shifted = shl <2 x i32> %sum, <i32 1, i32 2>
  %masked = and <2 x i32> %shifted, %a
  ret <2 x i32> %masked
}
