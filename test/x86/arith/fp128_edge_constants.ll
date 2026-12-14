; fp128 constants that only the edges into a block read: they become vectors
; like those that an operation reads (isel/quad.py).

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define fp128 @chosen(i32 %c) nounwind {
entry:
  switch i32 %c, label %join [ i32 1, label %one
                               i32 2, label %two ]
one:
  br label %join
two:
  br label %join
join:
  %r = phi fp128 [ 0xL00000000000000003FFF000000000000, %entry ], [ 0xL00000000000000004000000000000000, %one ], [ 0xL00000000000000004001000000000000, %two ]
  ret fp128 %r
}
