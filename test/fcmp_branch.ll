; A branch, select or byte of an fcmp tests the flags of ucomisd directly.
; oeq and une also need the parity flag: two jumps, two cmovs, or two setcc
; combined (doc/x86_flags.md).

define i32 @br_oeq(double %a, double %b) {
entry:
  %c = fcmp oeq double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_ogt(double %a, double %b) {
entry:
  %c = fcmp ogt double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_oge(double %a, double %b) {
entry:
  %c = fcmp oge double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_olt(double %a, double %b) {
entry:
  %c = fcmp olt double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_ole(double %a, double %b) {
entry:
  %c = fcmp ole double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_one(double %a, double %b) {
entry:
  %c = fcmp one double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_ord(double %a, double %b) {
entry:
  %c = fcmp ord double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_ueq(double %a, double %b) {
entry:
  %c = fcmp ueq double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_ugt(double %a, double %b) {
entry:
  %c = fcmp ugt double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_uge(double %a, double %b) {
entry:
  %c = fcmp uge double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_ult(double %a, double %b) {
entry:
  %c = fcmp ult double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_ule(double %a, double %b) {
entry:
  %c = fcmp ule double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_une(double %a, double %b) {
entry:
  %c = fcmp une double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i32 @br_uno(double %a, double %b) {
entry:
  %c = fcmp uno double %a, %b
  br i1 %c, label %yes, label %no

yes:
  ret i32 1

no:
  ret i32 2
}

define i64 @select_olt(float %a, float %b, i64 %x, i64 %y) {
  %c = fcmp olt float %a, %b
  %r = select i1 %c, i64 %x, i64 %y
  ret i64 %r
}

define i64 @select_oeq(double %a, double %b, i64 %x, i64 %y) {
  %c = fcmp oeq double %a, %b
  %r = select i1 %c, i64 %x, i64 %y
  ret i64 %r
}

define i64 @select_une(double %a, double %b, i64 %x, i64 %y) {
  %c = fcmp une double %a, %b
  %r = select i1 %c, i64 %x, i64 %y
  ret i64 %r
}

define i32 @value_oeq(double %a, double %b) {
  %c = fcmp oeq double %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}

define i32 @value_une(double %a, double %b) {
  %c = fcmp une double %a, %b
  %r = zext i1 %c to i32
  ret i32 %r
}
