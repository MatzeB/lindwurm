; Extensions that take their loads and fold into each other, and switch
; selectors extended as their tests need.

; The 32-bit load also feeds an add: it loads sign-extended, and the add
; reads its low half.
define i32 @load_and_index(ptr %p, ptr %b, i32 %k) {
  %v = load i32, ptr %p
  %i = sext i32 %v to i64
  %a = getelementptr i8, ptr %b, i64 %i
  store i8 0, ptr %a
  %r = add i32 %v, %k
  ret i32 %r
}

; One extension where two follow each other.
define i64 @extension_chain(ptr %p) {
  %x = load i8, ptr %p
  %a = sext i8 %x to i32
  %b = sext i32 %a to i64
  ret i64 %b
}

define i32 @truncated_extension(i8 %x) {
  %a = sext i8 %x to i64
  %b = trunc i64 %a to i32
  ret i32 %b
}

declare void @a()
declare void @b()
declare void @c()

; Two clusters are compared one after another, as equalities and a range
; check: the selector zero-extends, as the load does by itself.
define void @tag(ptr %p) {
  %t = load i16, ptr %p
  switch i16 %t, label %d [
    i16 3, label %x
    i16 4, label %x
    i16 1, label %y
  ]
x:
  call void @a()
  ret void
y:
  call void @b()
  ret void
d:
  call void @c()
  ret void
}

; A run from negative to non-negative values needs the sign extension.
define void @around_zero(ptr %p) {
  %t = load i8, ptr %p
  switch i8 %t, label %d [
    i8 -1, label %x
    i8 0, label %x
    i8 9, label %y
  ]
x:
  call void @a()
  ret void
y:
  call void @b()
  ret void
d:
  call void @c()
  ret void
}
