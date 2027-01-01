target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Switch trees whose blocks test the pivot for equality right after a
; branch on less than, with the flags of that compare; signed and unsigned
; and a 64-bit pivot. switch_trees_check.ll runs them against llc's copies.

define i32 @signed_tree(i32 %x) {
entry:
  switch i32 %x, label %d [
    i32 -40, label %a
    i32 3, label %b
    i32 17, label %c
    i32 61, label %e
    i32 90, label %f
    i32 200, label %g
    i32 7, label %h
  ]
a:
  ret i32 11
b:
  ret i32 12
c:
  ret i32 13
e:
  ret i32 14
f:
  ret i32 15
g:
  ret i32 16
h:
  ret i32 17
d:
  ret i32 0
}

define i32 @unsigned_tree(i32 %x) {
entry:
  %small = icmp ult i32 %x, 1000
  br i1 %small, label %s, label %d
s:
  switch i32 %x, label %d [
    i32 1, label %a
    i32 100, label %b
    i32 300, label %c
    i32 301, label %e
    i32 555, label %f
    i32 999, label %g
  ]
a:
  ret i32 21
b:
  ret i32 22
c:
  ret i32 23
e:
  ret i32 24
f:
  ret i32 25
g:
  ret i32 26
d:
  ret i32 0
}

define i64 @wide_tree(i64 %x) {
entry:
  switch i64 %x, label %d [
    i64 -5000000000, label %a
    i64 12, label %b
    i64 4096, label %c
    i64 70000, label %e
    i64 5000000000, label %f
  ]
a:
  ret i64 31
b:
  ret i64 32
c:
  ret i64 33
e:
  ret i64 34
f:
  ret i64 35
d:
  ret i64 0
}
