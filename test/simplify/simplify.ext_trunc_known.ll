; An extension of a truncation is the truncated value when known bits show
; that the truncation lost nothing: the bits above the narrow width are
; zero for zext, copies of its sign bit for sext.

define i64 @zext_cleared(i64 %x) {
  %s = lshr i64 %x, 3
  %t = trunc i64 %s to i61
  %z = zext i61 %t to i64
  ret i64 %z
}

define i64 @zext_one_bit_left(i64 %x) {
  %s = lshr i64 %x, 2
  %t = trunc i64 %s to i61
  %z = zext i61 %t to i64
  ret i64 %z
}

define i64 @sext_copies(i64 %x) {
  %s = ashr i64 %x, 40
  %t = trunc i64 %s to i32
  %e = sext i32 %t to i64
  ret i64 %e
}

define i64 @sext_too_few(i64 %x) {
  %s = ashr i64 %x, 31
  %t = trunc i64 %s to i32
  %e = sext i32 %t to i64
  ret i64 %e
}

define <2 x i32> @zext_lanes(<2 x i32> %x) {
  %m = and <2 x i32> %x, <i32 255, i32 127>
  %t = trunc <2 x i32> %m to <2 x i8>
  %z = zext <2 x i8> %t to <2 x i32>
  ret <2 x i32> %z
}
