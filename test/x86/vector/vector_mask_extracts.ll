; The lanes of a mask extracted in two blocks, neither of which dominates
; the other: the sign bits all extracts share go right after the mask, not
; in front of the first extract (7zip's PropIDUtils).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define void @two_arms(ptr %p, ptr %out, i1 %c, i1 %d) {
entry:
  %v = load <4 x i32>, ptr %p, align 4
  %a = and <4 x i32> %v, <i32 1, i32 2, i32 4, i32 8>
  %m = icmp eq <4 x i32> %a, zeroinitializer
  %s = select <4 x i1> %m, <4 x i32> <i32 7, i32 7, i32 7, i32 7>, <4 x i32> %v
  store <4 x i32> %s, ptr %out, align 4
  br i1 %c, label %first, label %join
first:
  %x = extractelement <4 x i1> %m, i64 0
  %y = zext i1 %x to i32
  store i32 %y, ptr %out, align 4
  br label %join
join:
  br i1 %d, label %second, label %done
second:
  %z = extractelement <4 x i1> %m, i64 1
  %w = zext i1 %z to i32
  store i32 %w, ptr %p, align 4
  br label %done
done:
  ret void
}
