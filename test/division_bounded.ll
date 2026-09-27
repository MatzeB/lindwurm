; An unsigned division by a constant whose dividend is known to be small
; multiplies by a shorter magic number (llvm_analysis/bounds.py,
; isel/magic_division.py): one `imul` by an immediate and a shift, where a
; dividend of the full width needs the high half of a 128-bit product.

; Shootout/random: the dividend is below 139968 * 3877 + 29573.
define i64 @random_step(i64 %last) {
  %r = urem i64 %last, 139968
  %m = mul nuw nsw i64 %r, 3877
  %a = add nuw nsw i64 %m, 29573
  %next = urem i64 %a, 139968
  ret i64 %next
}

; A mask bounds the dividend.
define i64 @masked(i64 %x) {
  %low = and i64 %x, 1023
  %q = udiv i64 %low, 10
  ret i64 %q
}

; A shift does, at 32 bits.
define i32 @shifted(i32 %x) {
  %high = lshr i32 %x, 20
  %q = udiv i32 %high, 7
  ret i32 %q
}

; Unbounded: the full sequence.
define i64 @unbounded(i64 %x) {
  %q = udiv i64 %x, 10
  ret i64 %q
}
