; `poison` and `undef` operands: any value is a correct one, and zero is what
; they get. Optimized code has them mostly as arguments nobody reads and as phi
; inputs of paths that do not use the value.
declare i32 @_callee(i32, i64, ptr)

define i32 @_poison_argument(i32 %a) {
  %res = call i32 @_callee(i32 %a, i64 poison, ptr undef)
  ret i32 %res
}

define i32 @_poison_phi(i32 %a) {
entry:
  %c = icmp sgt i32 %a, 0
  br i1 %c, label %then, label %join

then:
  %twice = add i32 %a, %a
  br label %join

join:
  %value = phi i32 [ %twice, %then ], [ poison, %entry ]
  %res = select i1 %c, i32 %value, i32 7
  ret i32 %res
}

define i64 @_poison_return() {
  ret i64 poison
}

define i32 @_undef_operand(i32 %a) {
  %sum = add i32 %a, undef
  %res = sub i32 %sum, %sum
  ret i32 %res
}

define void @_poison_store(ptr %p) {
  store i16 poison, ptr %p
  ret void
}

define i8 @_poison_narrow(i8 %a) {
  %res = mul i8 %a, poison
  ret i8 %res
}
