define i32 @readback(ptr %address, i32 %value) {
entry:
  store volatile i32 %value, ptr %address, align 4
  %loaded = load volatile i32, ptr %address, align 4
  ret i32 %loaded
}
