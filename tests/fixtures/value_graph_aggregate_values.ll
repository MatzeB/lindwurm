%pair = type { i32, [2 x i8] }
define i8 @aggregate(%pair %agg, %pair %other, i32 %x, i8 %byte) {
entry:
  %first = extractvalue %pair %agg, 0
  %second = extractvalue %pair %agg, 1, 1
  %modified = insertvalue %pair %agg, i8 %byte, 1, 0
  %changed = insertvalue %pair %modified, i32 %x, 0
  %again = extractvalue %pair %changed, 1, 1
  ret i8 %again
}
