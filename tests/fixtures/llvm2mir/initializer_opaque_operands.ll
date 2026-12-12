; Loads from constant aggregates fold to the element they read, also where the
; aggregate holds operands that the load folding keeps as written
; (`blockaddress`, `dso_local_equivalent`, `no_cfi`, `ptrauth`): first, in
; the middle and last of a struct, in an array, nested, and inside a cast.
target triple = "x86_64-unknown-linux-gnu"

@first = internal constant { ptr, ptr, i64 } { ptr blockaddress(@f, %b), ptr @g, i64 7 }
@middle = internal constant { i64, ptr, ptr } { i64 3, ptr dso_local_equivalent @h, ptr @g }
@last = internal constant { ptr, i32, ptr } { ptr @g, i32 5, ptr no_cfi @h }
@array = internal constant [3 x ptr] [ptr @g, ptr blockaddress(@f, %b), ptr @h]
@nested = internal constant [2 x { ptr, ptr }] [{ ptr, ptr } { ptr blockaddress(@f, %b), ptr @g }, { ptr, ptr } { ptr ptrauth (ptr @h, i32 1), ptr @h }]
@cast = internal constant { i64, ptr } { i64 ptrtoint (ptr blockaddress(@f, %b) to i64), ptr @g }

@g = global i32 1

declare void @h()

define void @f(ptr %p) {
entry:
  indirectbr ptr %p, [label %b]
b:
  ret void
}

define ptr @first_opaque() {
  %v = load ptr, ptr @first
  ret ptr %v
}

define ptr @first_after() {
  %a = getelementptr inbounds i8, ptr @first, i64 8
  %v = load ptr, ptr %a
  ret ptr %v
}

define i64 @first_last() {
  %a = getelementptr inbounds i8, ptr @first, i64 16
  %v = load i64, ptr %a
  ret i64 %v
}

define i64 @middle_before() {
  %v = load i64, ptr @middle
  ret i64 %v
}

define ptr @middle_opaque() {
  %a = getelementptr inbounds i8, ptr @middle, i64 8
  %v = load ptr, ptr %a
  ret ptr %v
}

define ptr @middle_after() {
  %a = getelementptr inbounds i8, ptr @middle, i64 16
  %v = load ptr, ptr %a
  ret ptr %v
}

define i32 @last_before() {
  %a = getelementptr inbounds i8, ptr @last, i64 8
  %v = load i32, ptr %a
  ret i32 %v
}

define ptr @last_opaque() {
  %a = getelementptr inbounds i8, ptr @last, i64 16
  %v = load ptr, ptr %a
  ret ptr %v
}

define ptr @array_after() {
  %a = getelementptr inbounds i8, ptr @array, i64 16
  %v = load ptr, ptr %a
  ret ptr %v
}

define ptr @array_opaque() {
  %a = getelementptr inbounds i8, ptr @array, i64 8
  %v = load ptr, ptr %a
  ret ptr %v
}

define ptr @nested_after() {
  %a = getelementptr inbounds i8, ptr @nested, i64 8
  %v = load ptr, ptr %a
  ret ptr %v
}

define ptr @nested_second() {
  %a = getelementptr inbounds i8, ptr @nested, i64 24
  %v = load ptr, ptr %a
  ret ptr %v
}

define ptr @nested_ptrauth() {
  %a = getelementptr inbounds i8, ptr @nested, i64 16
  %v = load ptr, ptr %a
  ret ptr %v
}

define ptr @cast_after() {
  %a = getelementptr inbounds i8, ptr @cast, i64 8
  %v = load ptr, ptr %a
  ret ptr %v
}

define i64 @cast_opaque() {
  %v = load i64, ptr @cast
  ret i64 %v
}
