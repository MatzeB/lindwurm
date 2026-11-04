; Narrowing must not turn a defined zero into an out-of-range shift.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

define i64 @zero_mask_boundary(i64 %x) {
  %s = lshr i64 %x, 32
  %r = and i64 %s, 0
  ret i64 %r
}

define i64 @zero_mask_reversed(i64 %x) {
  %s = lshr i64 %x, 32
  %r = and i64 0, %s
  ret i64 %r
}

define i64 @zero_mask_below(i64 %x) {
  %s = lshr i64 %x, 31
  %r = and i64 %s, 0
  ret i64 %r
}

define i64 @zero_mask_above(i64 %x) {
  %s = lshr i64 %x, 33
  %r = and i64 %s, 0
  ret i64 %r
}

define i64 @zero_mask_last(i64 %x) {
  %s = lshr i64 %x, 63
  %r = and i64 %s, 0
  ret i64 %r
}

define i64 @zero_mask_no_shift(i64 %x) {
  %s = lshr i64 %x, 0
  %r = and i64 %s, 0
  ret i64 %r
}

define i64 @last_narrow_bit(i64 %x) {
  %s = lshr i64 %x, 31
  %r = and i64 %s, 1
  ret i64 %r
}

define i64 @last_narrow_field(i64 %x) {
  %s = lshr i64 %x, 30
  %r = and i64 %s, 3
  ret i64 %r
}

define i64 @wide_boundary_bit(i64 %x) {
  %s = lshr i64 %x, 32
  %r = and i64 %s, 1
  ret i64 %r
}

define i64 @wide_above_bit(i64 %x) {
  %s = lshr i64 %x, 33
  %r = and i64 %s, 1
  ret i64 %r
}

define i64 @last_wide_bit(i64 %x) {
  %s = lshr i64 %x, 63
  %r = and i64 %s, 1
  ret i64 %r
}

define i64 @ordinary_narrow_field(i64 %x) {
  %s = lshr i64 %x, 26
  %r = and i64 %s, 63
  ret i64 %r
}

define i64 @invalid_wide_count(i64 %x) {
  %s = lshr i64 %x, 64
  %r = and i64 %s, 1
  ret i64 %r
}

define i64 @invalid_zero_count(i64 %x) {
  %s = lshr i64 %x, 64
  %r = and i64 %s, 0
  ret i64 %r
}

define i64 @invalid_above_count(i64 %x) {
  %s = lshr i64 %x, 65
  %r = and i64 %s, 3
  ret i64 %r
}
