; The rotate feeds a dying tied XOR operand. Its destination must learn
; the header argument register before the rotate is assigned, otherwise
; the loop ends with two copies even though the right register was free.
target triple = "x86_64-unknown-linux-gnu"
declare i32 @llvm.fshl.i32(i32, i32, i32)
define i32 @tied_edge_hint(i32 %a0, i32 %b0, i32 %c, ptr %p, i32 %n) #0 {
entry:
  br label %loop
loop:
  %a = phi i32 [%a0, %entry], [%a1, %loop]
  %b = phi i32 [%b0, %entry], [%b1, %loop]
  %i = phi i32 [%n, %entry], [%i1, %loop]
  store volatile i32 %a, ptr %p
  %r = call i32 @llvm.fshl.i32(i32 %b, i32 %b, i32 7)
  %a1 = xor i32 %r, %c
  %b1 = add i32 %a1, 5
  %i1 = add i32 %i, -1
  %done = icmp eq i32 %i1, 0
  br i1 %done, label %exit, label %loop
exit:
  ret i32 %b1
}
attributes #0 = { "target-features"="+bmi2" }
