target triple = "x86_64-unknown-linux-gnu"

@failure = private constant [18 x i8] c"switch struct phi\00"

declare { i64, i64 } @pick(i8, { i64, i64 })
declare i32 @puts(ptr)

; The members of pick(key, {40, 41}) as first * 100 + second.
define i64 @code(i8 %key) {
  %pair = call { i64, i64 } @pick(i8 %key, { i64, i64 } { i64 40, i64 41 })
  %a = extractvalue { i64, i64 } %pair, 0
  %b = extractvalue { i64, i64 } %pair, 1
  %scaled = mul i64 %a, 100
  %sum = add i64 %scaled, %b
  ret i64 %sum
}

define i32 @main() {
  %c98 = call i64 @code(i8 98)
  %c100 = call i64 @code(i8 100)
  %c52 = call i64 @code(i8 52)
  %c82 = call i64 @code(i8 82)
  %c84 = call i64 @code(i8 84)
  %c0 = call i64 @code(i8 0)
  %c70 = call i64 @code(i8 70)
  ; 709 709 4041 100 200 709 709
  %ok98 = icmp eq i64 %c98, 709
  %ok100 = icmp eq i64 %c100, 709
  %ok52 = icmp eq i64 %c52, 4041
  %ok82 = icmp eq i64 %c82, 100
  %ok84 = icmp eq i64 %c84, 200
  %ok0 = icmp eq i64 %c0, 709
  %ok70 = icmp eq i64 %c70, 709
  %a = and i1 %ok98, %ok100
  %b = and i1 %a, %ok52
  %c = and i1 %b, %ok82
  %d = and i1 %c, %ok84
  %e = and i1 %d, %ok0
  %f = and i1 %e, %ok70
  br i1 %f, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr @failure)
  ret i32 1
}
