target triple = "x86_64-unknown-linux-gnu"

define i32 @atomic_loop_after_arithmetic(ptr %slot, i32 %x) {
  %mask = add i32 %x, 17
  %old = atomicrmw and ptr %slot, i32 %mask seq_cst
  %sum = add i32 %old, %mask
  ret i32 %sum
}
