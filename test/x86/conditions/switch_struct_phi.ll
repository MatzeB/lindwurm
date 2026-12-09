target triple = "x86_64-unknown-linux-gnu"

; A jump table whose default and two cases enter one block with a struct
; phi (HHVM's ElemSlow): each of those edges passes the struct member by
; member.
define { i64, i64 } @pick(i8 %key, { i64, i64 } %value) {
entry:
  switch i8 %key, label %join [
    i8 98, label %join
    i8 100, label %join
    i8 52, label %pass
    i8 82, label %first
    i8 84, label %second
  ]

first:
  ret { i64, i64 } { i64 1, i64 0 }

second:
  ret { i64, i64 } { i64 2, i64 0 }

pass:
  br label %join

join:
  %result = phi { i64, i64 } [ { i64 7, i64 9 }, %entry ], [ { i64 7, i64 9 }, %entry ], [ %value, %pass ], [ { i64 7, i64 9 }, %entry ]
  ret { i64, i64 } %result
}
