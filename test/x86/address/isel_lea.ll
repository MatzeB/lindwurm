define i64 @add64_rr(i64 %a, i64 %b) {
  %r = add i64 %a, %b
  ret i64 %r
}

define i64 @add64_imm(i64 %a) {
  %r = add i64 %a, 7
  ret i64 %r
}

define i64 @sub64_imm(i64 %a) {
  %r = sub i64 %a, 7
  ret i64 %r
}

define i32 @add32_unsigned_imm(i32 %a) {
  %r = add i32 %a, 4294967295
  ret i32 %r
}

define i64 @add64_signed_imm(i64 %a) {
  %r = add i64 %a, -1
  ret i64 %r
}

define i32 @add32_min(i32 %a) {
  %r = add i32 %a, -2147483648
  ret i32 %r
}

define i64 @add64_min(i64 %a) {
  %r = add i64 %a, -2147483648
  ret i64 %r
}

define i64 @add64_large(i64 %a) {
  %r = add i64 %a, 2147483648
  ret i64 %r
}

define i32 @sub32_min(i32 %a) {
  %r = sub i32 %a, -2147483648
  ret i32 %r
}

define i64 @sub64_min(i64 %a) {
  %r = sub i64 %a, -2147483648
  ret i64 %r
}

define i32 @add32_load(i32 %a, ptr %p) {
  %b = load i32, ptr %p
  %r = add i32 %a, %b
  ret i32 %r
}

define i64 @add64_load(i64 %a, ptr %p) {
  %b = load i64, ptr %p
  %r = add i64 %a, %b
  ret i64 %r
}

define i32 @sub32_load(i32 %a, ptr %p) {
  %b = load i32, ptr %p
  %r = sub i32 %a, %b
  ret i32 %r
}

define i64 @sub64_load(i64 %a, ptr %p) {
  %b = load i64, ptr %p
  %r = sub i64 %a, %b
  ret i64 %r
}

define i32 @add_with_comparison(i32 %a, i32 %b) {
  %r = add i32 %a, 7
  %c = icmp eq i32 %a, 7
  br i1 %c, label %yes, label %no
yes:
  ret i32 %r
no:
  ret i32 %b
}

define i32 @sub_with_unrelated_comparison(i32 %a, i32 %b) {
  %r = sub i32 %a, 7
  %c = icmp eq i32 %a, 8
  br i1 %c, label %yes, label %no
yes:
  ret i32 %r
no:
  ret i32 %b
}

define i32 @sub_with_distant_comparison(i32 %a, i32 %b) {
entry:
  %r = sub i32 %a, 7
  br label %compare
compare:
  %c = icmp eq i32 %a, 7
  br i1 %c, label %yes, label %no
yes:
  ret i32 %r
no:
  ret i32 %b
}

define i32 @sub_compare_first(i32 %a, i32 %b) {
  %c = icmp ult i32 %a, 7
  %r = sub i32 %a, 7
  br i1 %c, label %yes, label %no
yes:
  ret i32 %r
no:
  ret i32 %b
}

define i64 @sub64_flags_shared(i64 %a, i64 %b) {
  %r = sub i64 %a, 7
  %c = icmp slt i64 %a, 7
  br i1 %c, label %yes, label %no
yes:
  ret i64 %r
no:
  ret i64 %b
}
