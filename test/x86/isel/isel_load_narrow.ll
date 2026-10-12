; Loads of i8, i16 and i1: read with a zero-extending move, used as they are,
; extended, compared, stored back and indexed.

define i8 @_load8(ptr %p) {
  %v = load i8, ptr %p
  ret i8 %v
}

define i16 @_load16(ptr %p) {
  %v = load i16, ptr %p
  ret i16 %v
}

define i1 @_load1(ptr %p) {
  %v = load i1, ptr %p
  ret i1 %v
}

; Used twice, so the extensions cannot take the load over.
define i32 @_load8_both(ptr %p) {
  %v = load i8, ptr %p
  %s = sext i8 %v to i32
  %z = zext i8 %v to i32
  %res = sub i32 %z, %s
  ret i32 %res
}

define i32 @_load16_both(ptr %p) {
  %v = load i16, ptr %p
  %s = sext i16 %v to i32
  %z = zext i16 %v to i32
  %res = sub i32 %z, %s
  ret i32 %res
}

define i64 @_load8_sext64(ptr %p) {
  %v = load i8, ptr %p
  %res = sext i8 %v to i64
  ret i64 %res
}

define i32 @_load8_index(ptr %p, i64 %i) {
  %q = getelementptr i8, ptr %p, i64 %i
  %v = load i8, ptr %q
  %res = zext i8 %v to i32
  ret i32 %res
}

define i32 @_load16_index(ptr %p, i64 %i) {
  %q = getelementptr i16, ptr %p, i64 %i
  %v = load i16, ptr %q
  %res = sext i16 %v to i32
  ret i32 %res
}

define void @_copy8(ptr %dst, ptr %src) {
  %v = load i8, ptr %src
  store i8 %v, ptr %dst
  ret void
}

define void @_copy16(ptr %dst, ptr %src) {
  %v = load i16, ptr %src
  store i16 %v, ptr %dst
  ret void
}

define i32 @_load8_compare(ptr %p) {
  %v = load i8, ptr %p
  %negative = icmp slt i8 %v, 0
  %res = select i1 %negative, i32 1, i32 2
  ret i32 %res
}

define i32 @_load16_equal(ptr %p, i16 %x) {
  %v = load i16, ptr %p
  %same = icmp eq i16 %v, %x
  %res = select i1 %same, i32 1, i32 0
  ret i32 %res
}

define i32 @_load16_compare_imm(ptr %p) {
  %v = load i16, ptr %p
  %big = icmp ugt i16 %v, 40000
  %res = select i1 %big, i32 1, i32 0
  ret i32 %res
}

define i32 @_load8_compare_imm(ptr %p) {
  %v = load i8, ptr %p
  %match = icmp eq i8 %v, -3
  %res = select i1 %match, i32 1, i32 0
  ret i32 %res
}

define i8 @_load8_mul(ptr %p, i8 %x) {
  %v = load i8, ptr %p
  %res = mul i8 %v, %x
  ret i8 %res
}

define i32 @_strlen(ptr %s) {
entry:
  br label %loop

loop:
  %n = phi i32 [ 0, %entry ], [ %next, %loop ]
  %i = zext i32 %n to i64
  %q = getelementptr i8, ptr %s, i64 %i
  %c = load i8, ptr %q
  %next = add i32 %n, 1
  %end = icmp eq i8 %c, 0
  br i1 %end, label %done, label %loop

done:
  ret i32 %n
}
