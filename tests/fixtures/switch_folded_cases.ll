@g = global [2 x i8] zeroinitializer

define void @f(i8 %tag) {
entry:
  switch i8 %tag, label %"default [block]" [
    i8 add (i8 0, i8 1), label %"case, one"
    i8 sub (i8 0, i8 1), label %exit
    i8 trunc (i129 258 to i8), label %exit
  ]
"case, one":
  ret void
"default [block]":
  ret void
exit:
  ret void
}

define void @header() {
entry:
  switch i64 ptrtoint (ptr getelementptr ([2 x i8], ptr @g, i64 0, i64 0) to i64), label %exit [ i64 0, label %exit ]
exit:
  ret void
}

define void @boolean(i1 %tag) {
entry:
  switch i1 %tag, label %exit [ i1 trunc (i8 3 to i1), label %exit i1 false, label %exit ]
exit:
  ret void
}
