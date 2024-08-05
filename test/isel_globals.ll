define ptr @_get_self() {
  ret ptr @_get_self
}

@_g_var = global i32 42

define ptr @_get_ptr() {
  ret ptr @_g_var
}

@_g_array = external global [12 x i16]

define i64 @_get_a(i64 %a) {
  %addr = getelementptr i16, ptr @_g_array, i64 %a
  %val = load i64, ptr %addr
  ret i64 %val
}
