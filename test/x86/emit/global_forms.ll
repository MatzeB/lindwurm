; Global forms beyond variables and aliases: an ifunc, a function in a
; comdat, a vector of addresses and a thread-local alias.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@numbers = global [3 x i32] [i32 1, i32 2, i32 3]
; The addresses of numbers[0] and numbers[2].
@lanes = global <2 x ptr> getelementptr (i32, <2 x ptr> <ptr @numbers, ptr @numbers>, <2 x i64> <i64 0, i64 2>)

@tls = thread_local global i32 7
@tls_alias = thread_local alias i32, ptr @tls

define i32 @answer() {
  ret i32 42
}

define internal ptr @resolve() {
  ret ptr @answer
}

; The dynamic loader calls the resolver for the address.
@indirect = ifunc i32 (), ptr @resolve

$shared = comdat any

; In a section group with its jump table: the linker keeps one copy, and the
; table of the copy it drops must go with it.
define linkonce_odr i32 @shared(i32 %x) comdat {
entry:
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
}

define i32 @shared_here(i32 %x) {
  %r = call i32 @shared(i32 %x)
  ret i32 %r
}
