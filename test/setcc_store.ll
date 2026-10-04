define ptr @toggle(ptr %p) {
  %old = load i8, ptr %p
  %zero = icmp eq i8 %old, 0
  %byte = zext i1 %zero to i8
  store i8 %byte, ptr %p
  ret ptr %p
}

define void @two_stores(i32 %x, ptr %p, ptr %q) {
  %test = icmp slt i32 %x, 0
  %wide = zext i1 %test to i64
  %byte = trunc i64 %wide to i8
  store i8 %byte, ptr %p
  store i8 %byte, ptr %q
  ret void
}

define i64 @wide_use(i32 %x, ptr %p) {
  %test = icmp eq i32 %x, 0
  %wide = zext i1 %test to i64
  %byte = trunc i64 %wide to i8
  store i8 %byte, ptr %p
  ret i64 %wide
}

define void @indexed(i32 %x, ptr %p, i64 %index) {
  %test = icmp sgt i32 %x, 0
  %byte = zext i1 %test to i8
  %element = getelementptr i32, ptr %p, i64 %index
  %field = getelementptr i8, ptr %element, i64 3
  store i8 %byte, ptr %field
  ret void
}
