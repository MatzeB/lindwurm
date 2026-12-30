define { i32, i32 } @replace_field({ i32, i32 } %a) {
  %v = extractvalue { i32, i32 } %a, 1
  %r = insertvalue { i32, i32 } %a, i32 %v, 1
  ret { i32, i32 } %r
}

define i32 @read_back({ i32, i32 } %a, i32 %x, i32 %y) {
  %b = insertvalue { i32, i32 } %a, i32 %x, 0
  %c = insertvalue { i32, i32 } %b, i32 %y, 1
  %r = extractvalue { i32, i32 } %c, 0
  ret i32 %r
}
