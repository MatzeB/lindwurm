define i64 @_indirect_argument(ptr %function, i64 %value) {
  %result = call i64 %function(i64 %value)
  ret i64 %result
}

define i64 @_virtual_call(ptr %object, i64 %value) {
  %vtable = load ptr, ptr %object
  %function = load ptr, ptr %vtable
  %result = call i64 %function(ptr %object, i64 %value)
  ret i64 %result
}

define i64 @_virtual_offset_call(ptr %object, i64 %value) {
  %vtable = load ptr, ptr %object
  %slot = getelementptr ptr, ptr %vtable, i64 1
  %function = load ptr, ptr %slot
  %result = call i64 %function(ptr %object, i64 %value)
  ret i64 %result
}
