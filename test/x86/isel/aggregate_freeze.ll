target triple = "x86_64-unknown-linux-gnu"

declare { i64, i64 } @make_pair(i64, i64)

define i64 @freeze_pair(i64 %first, i64 %second) {
  %pair = call { i64, i64 } @make_pair(i64 %first, i64 %second)
  %stable = freeze { i64, i64 } %pair
  %a = extractvalue { i64, i64 } %stable, 0
  %b = extractvalue { i64, i64 } %stable, 1
  %result = sub i64 %a, %b
  ret i64 %result
}
