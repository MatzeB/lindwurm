; An inline function in a comdat, with an exception table and a jump table:
; both go into its section group, as they refer to labels in its code.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

$inline = comdat any

declare void @may_throw(i32)
declare void @cleanup()
declare i32 @__gxx_personality_v0(...)

define linkonce_odr i32 @inline(i32 %x) comdat personality ptr @__gxx_personality_v0 {
entry:
  invoke void @may_throw(i32 %x)
          to label %dispatch unwind label %pad

dispatch:
  switch i32 %x, label %other [
    i32 0, label %a
    i32 1, label %b
    i32 2, label %c
    i32 3, label %d
    i32 4, label %e
    i32 5, label %f
    i32 6, label %g
    i32 7, label %h
  ]
a:
  %ra = mul i32 %x, 3
  ret i32 %ra
b:
  %rb = add i32 %x, 100
  ret i32 %rb
c:
  %rc = xor i32 %x, 5
  ret i32 %rc
d:
  %rd = mul i32 %x, %x
  ret i32 %rd
e:
  %re = shl i32 %x, 4
  ret i32 %re
f:
  %rf = sub i32 50, %x
  ret i32 %rf
g:
  %rg = or i32 %x, 64
  ret i32 %rg
h:
  %rh = lshr i32 %x, 1
  ret i32 %rh
other:
  ret i32 -1

pad:
  %lp = landingpad { ptr, i32 }
          cleanup
  call void @cleanup()
  resume { ptr, i32 } %lp
}
