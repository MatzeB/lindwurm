declare void @record(i64, i64, i64, i64, i64, i64)
declare i64 @integer_sink(i64)
declare i8 @byte_sink(i8)
declare ptr @pointer_sink(ptr)
declare i64 @variadic_sink(i64, ...)
declare void @touch()
declare void @byval_sink(ptr byval(i64))

define void @tail_void(i64 %a) {
  call void @record(i64 %a, i64 %a, i64 %a, i64 %a, i64 %a, i64 %a)
  %dead = add i64 %a, 1
  ret void
}

define i64 @tail_integer(i64 %a) {
  %r = call i64 @integer_sink(i64 %a)
  ret i64 %r
}

define i8 @tail_byte(i8 %a) {
  %r = call i8 @byte_sink(i8 %a)
  ret i8 %r
}

define ptr @tail_pointer(ptr %a) {
  %r = call ptr @pointer_sink(ptr %a)
  ret ptr %r
}

define void @tail_swap(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f) {
  call void @record(i64 %f, i64 %e, i64 %d, i64 %c, i64 %b, i64 %a)
  ret void
}

define i64 @tail_variadic(i64 %a, i64 %b) {
  %r = call i64 (i64, ...) @variadic_sink(i64 %b, i64 %a)
  ret i64 %r
}

define i64 @tail_after_call(i64 %a, i64 %b, i64 %c, i64 %d, i64 %e, i64 %f) {
  call void @touch()
  %ab = add i64 %a, %b
  %cd = add i64 %c, %d
  %ef = add i64 %e, %f
  %abcd = add i64 %ab, %cd
  %sum = add i64 %abcd, %ef
  %r = call i64 (i64, ...) @variadic_sink(i64 %sum, i64 %a)
  ret i64 %r
}

define i64 @ordinary_modified(i64 %a) {
  %r = call i64 @integer_sink(i64 %a)
  %s = add i64 %r, 1
  ret i64 %s
}

define i64 @ordinary_different(i64 %a) {
  %r = call i64 @integer_sink(i64 %a)
  ret i64 42
}

define i64 @ordinary_store(i64 %a, ptr %p) {
  %r = call i64 @integer_sink(i64 %a)
  store i64 %r, ptr %p
  ret i64 %r
}

define i64 @ordinary_load(i64 %a, ptr %p) {
  %r = call i64 @integer_sink(i64 %a)
  %unused = load volatile i64, ptr %p
  ret i64 %r
}

define void @ordinary_alloca() {
  %slot = alloca i64
  store volatile i64 0, ptr %slot
  call void @touch()
  ret void
}

define void @ordinary_byval(ptr %p) {
  call void @byval_sink(ptr byval(i64) %p)
  ret void
}

define dso_local i64 @tail_count(i64 %n, i64 %acc) {
entry:
  %done = icmp eq i64 %n, 0
  br i1 %done, label %base, label %recurse
base:
  ret i64 %acc
recurse:
  %next = sub i64 %n, 1
  %sum = add i64 %acc, %n
  %r = call i64 @tail_count(i64 %next, i64 %sum)
  ret i64 %r
}
