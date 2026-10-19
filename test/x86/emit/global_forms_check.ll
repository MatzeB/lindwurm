; Execution checker for global_forms.ll, compiled by cg_test.py
; independently of it, with a copy of its comdat function. A failed check
; prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@numbers = external global [3 x i32]
@lanes = external global <2 x ptr>
@tls_alias = external thread_local global i32
declare i32 @puts(ptr)
declare i32 @indirect()
declare i32 @shared_here(i32)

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

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

@indirect_name = private constant [9 x i8] c"indirect\00"
@shared_name = private constant [7 x i8] c"shared\00"
@lane0_name = private constant [6 x i8] c"lane0\00"
@lane1_name = private constant [6 x i8] c"lane1\00"
@tls_name = private constant [10 x i8] c"tls_alias\00"

define i32 @main() {
  %answer = call i32 @indirect()
  %answer_ok = icmp eq i32 %answer, 42
  call void @check(i1 %answer_ok, ptr @indirect_name)
  %mine = call i32 @shared(i32 3)
  %theirs = call i32 @shared_here(i32 4)
  %sum = add i32 %mine, %theirs
  %sum_ok = icmp eq i32 %sum, 73
  call void @check(i1 %sum_ok, ptr @shared_name)
  %lanes = load <2 x ptr>, ptr @lanes
  %lane0 = extractelement <2 x ptr> %lanes, i64 0
  %lane0_ok = icmp eq ptr %lane0, @numbers
  call void @check(i1 %lane0_ok, ptr @lane0_name)
  %lane1 = extractelement <2 x ptr> %lanes, i64 1
  %third = getelementptr i32, ptr @numbers, i64 2
  %lane1_ok = icmp eq ptr %lane1, %third
  call void @check(i1 %lane1_ok, ptr @lane1_name)
  %tls = load i32, ptr @tls_alias
  %tls_ok = icmp eq i32 %tls, 7
  call void @check(i1 %tls_ok, ptr @tls_name)
  %failed = load i32, ptr @failures
  ret i32 %failed
}
