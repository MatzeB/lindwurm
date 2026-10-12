declare void @change16(ptr)
define i32 @decrement_word_zero(ptr %p, i16 %x) {
  %v = load i16, ptr %p, align 1
  %n = add i16 %v, -1
  store i16 %n, ptr %p, align 1
  %c = icmp eq i16 %n, 0
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @subtract_byte_negative(ptr %p, i8 %x) {
  %v = load i8, ptr %p, align 1
  %n = sub i8 %v, %x
  store i8 %n, ptr %p, align 1
  %c = icmp slt i8 %n, 0
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @mask_word_nonzero(ptr %p, i16 %x) {
  %v = load i16, ptr %p, align 1
  %n = and i16 %v, -32768
  store i16 %n, ptr %p, align 1
  %c = icmp ugt i16 %n, 0
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @xor_byte_sign(ptr %p, i8 %x) {
  %v = load i8, ptr %p, align 1
  %n = xor i8 %v, %x
  store i8 %n, ptr %p, align 1
  %c = icmp sge i8 %n, 0
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @decrement_word_call(ptr %p, i16 %x) {
  %v = load i16, ptr %p, align 1
  %n = add i16 %v, -1
  store i16 %n, ptr %p, align 1
  %c = icmp eq i16 %n, 0
  call void @change16(ptr %p)
  br i1 %c, label %yes, label %no
yes:
  ret i32 1
no:
  ret i32 0
}

define i32 @increment_byte_positive(ptr %p, i8 %x) {
  %v = load i8, ptr %p, align 1
  %n = add i8 %v, 1
  store i8 %n, ptr %p, align 1
  %c = icmp sgt i8 %n, 0
  %r = zext i1 %c to i32
  ret i32 %r
}
