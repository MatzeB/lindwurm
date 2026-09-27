; A store of an operation on a load from the same address becomes one
; instruction on memory where nothing else reads either value and nothing
; with an effect lies between; the last five functions keep them apart.

@g = global i32 0
@q = global i64 0

define void @inc_global() {
  %v = load i32, ptr @g
  %n = add i32 %v, 1
  store i32 %n, ptr @g
  ret void
}

define void @or_field(ptr %p) {
  %a = getelementptr inbounds i8, ptr %p, i64 24
  %v = load i32, ptr %a
  %n = or i32 %v, 4
  store i32 %n, ptr %a
  ret void
}

define void @sub_reg(ptr %p, i64 %x) {
  %v = load i64, ptr %p
  %n = sub i64 %v, %x
  store i64 %n, ptr %p
  ret void
}

define void @reversed_sub(ptr %p, i64 %x) {
  %v = load i64, ptr %p
  %n = sub i64 %x, %v
  store i64 %n, ptr %p
  ret void
}

define void @and_byte(ptr %p, i8 %m) {
  %v = load i8, ptr %p
  %n = and i8 %m, %v
  store i8 %n, ptr %p
  ret void
}

define void @xor_word(ptr %p) {
  %v = load i16, ptr %p
  %n = xor i16 %v, -1
  store i16 %n, ptr %p
  ret void
}

define i32 @value_used(ptr %p) {
  %v = load i32, ptr %p
  %n = add i32 %v, 5
  store i32 %n, ptr %p
  ret i32 %n
}

declare void @f()

define void @call_between(ptr %p) {
  %v = load i32, ptr %p
  call void @f()
  %n = add i32 %v, 5
  store i32 %n, ptr %p
  ret void
}

define void @other_address(ptr %p, ptr %q) {
  %v = load i32, ptr %p
  %n = add i32 %v, 5
  store i32 %n, ptr %q
  ret void
}

define void @volatile_store(ptr %p) {
  %v = load i32, ptr %p
  %n = add i32 %v, 5
  store volatile i32 %n, ptr %p
  ret void
}

@array = global [8 x i32] zeroinitializer

; Two copies of the same constant `getelementptr` are the same address.
define void @constant_address() {
  %v = load i32, ptr getelementptr inbounds (i8, ptr @array, i64 12)
  %n = add i32 %v, 1
  store i32 %n, ptr getelementptr inbounds (i8, ptr @array, i64 12)
  ret void
}
