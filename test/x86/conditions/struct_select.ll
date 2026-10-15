; A select of whole structs (Olden/mst).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare { ptr, i32 } @best(ptr, i32)

; The better of two { ptr, i32 } results, by their distance.
define { ptr, i32 } @better(ptr %a, ptr %b, i32 %n) {
  %x = call { ptr, i32 } @best(ptr %a, i32 %n)
  %y = call { ptr, i32 } @best(ptr %b, i32 %n)
  %dx = extractvalue { ptr, i32 } %x, 1
  %dy = extractvalue { ptr, i32 } %y, 1
  %closer = icmp slt i32 %dx, %dy
  %r = select i1 %closer, { ptr, i32 } %x, { ptr, i32 } %y
  ret { ptr, i32 } %r
}
