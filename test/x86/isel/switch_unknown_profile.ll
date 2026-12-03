target triple = "x86_64-unknown-linux-gnu"

define i32 @unknown_profile(i32 %key) {
  switch i32 %key, label %missing [i32 1, label %one i32 2, label %two], !prof !0
one:
  ret i32 21
two:
  ret i32 42
missing:
  ret i32 5
}
!0 = !{!"unknown", !"sample-profile"}
