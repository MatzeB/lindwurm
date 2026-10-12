define i32 @_l1(ptr %base, i64 %offset) {
  %addr = getelementptr i8, ptr %base, i64 %offset
  %res = load i32, ptr %addr
  ret i32 %res
}

define i32 @_l2(ptr %base, i64 %x) {
  %xs = shl i64 %x, 3
  %addr = getelementptr i8, ptr %base, i64 %xs
  %res = load i32, ptr %addr
  ret i32 %res
}

define i32 @_l3(ptr %base, i64 %x) {
  %addr = getelementptr i64, ptr %base, i64 %x
  %res = load i32, ptr %addr
  ret i32 %res
}

@g = internal global i32 42
define i32 @_l4() {
  %res = load i32, ptr @g
  ret i32 %res
}

@arr = internal global [10 x i32] zeroinitializer
define i32 @_l10() {
  %addr = getelementptr i32, ptr @arr, i32 7
  %res = load i32, ptr %addr
  ret i32 %res
}
define i32 @_l11(i64 %i) {
  %addr = getelementptr i32, ptr @arr, i64 %i
  %res = load i32, ptr %addr
  ret i32 %res
}


define i32 @_l20() {
  %addr = inttoptr i64 12345 to ptr
  %res = load i32, ptr %addr
  ret i32 %res
}

define i32 @_l21(i64 %offset) {
  %add = add i64 %offset, 12345
  %addr = inttoptr i64 %add to ptr
  %res = load i32, ptr %addr
  ret i32 %res
}

define i32 @_l22(i64 %x) {
  %xs = shl i64 %x, 2
  %add = add i64 %xs, 12345
  %addr = inttoptr i64 %add to ptr
  %res = load i32, ptr %addr
  ret i32 %res
}

define i32 @_l23(i64 %b, i64 %x) {
  %xs = shl i64 %x, 2
  %addx = add i64 %xs, 12345
  %add = add i64 %b, %addx
  %addr = inttoptr i64 %add to ptr
  %res = load i32, ptr %addr
  ret i32 %res
}
