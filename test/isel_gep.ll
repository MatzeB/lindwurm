define ptr @_gep_7(ptr %p) {
  %res = getelementptr inbounds i32, ptr %p, i64 7
  ret ptr %res
}

define ptr @_gep_a(ptr %p, i64 %a) {
  %res = getelementptr inbounds i32, ptr %p, i64 %a
  ret ptr %res
}
