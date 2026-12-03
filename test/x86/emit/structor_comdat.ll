; Constructors and destructors with comdat keys, as Clang keys the dynamic
; initializer of an inline variable or a template's static member to the
; variable. llc 23 writes the same sections in the same order.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

$_ZN1SIiE1xE = comdat any
$keyed_function = comdat any

@_ZN1SIiE1xE = linkonce_odr global i32 0, comdat, align 4
@available = available_externally global i32 0, align 4
@elsewhere = external global i32

; In order: the keyed default-priority entry in the key's group, then the
; plain ones and one keyed to a function; the entries keyed to what another
; object defines are left out, and the null function ends the list. They are
; written by priority.
@llvm.global_ctors = appending global [8 x { i32, ptr, ptr }] [
  { i32, ptr, ptr } { i32 65535, ptr @init_x, ptr @_ZN1SIiE1xE },
  { i32, ptr, ptr } { i32 101, ptr @init_plain, ptr null },
  { i32, ptr, ptr } { i32 101, ptr @init_x, ptr @_ZN1SIiE1xE },
  { i32, ptr, ptr } { i32 65535, ptr @init_other, ptr @available },
  { i32, ptr, ptr } { i32 65535, ptr @init_other, ptr @elsewhere },
  { i32, ptr, ptr } { i32 65535, ptr @init_other, ptr @declared },
  { i32, ptr, ptr } { i32 65535, ptr @keyed_function, ptr @keyed_function },
  { i32, ptr, ptr } { i32 65535, ptr null, ptr null }]

@llvm.global_dtors = appending global [3 x { i32, ptr, ptr }] [
  { i32, ptr, ptr } { i32 65535, ptr @init_x, ptr @_ZN1SIiE1xE },
  { i32, ptr, ptr } { i32 200, ptr @init_plain, ptr @_ZN1SIiE1xE },
  { i32, ptr, ptr } { i32 300, ptr @init_plain, ptr null }]

declare void @declared()

define internal void @init_x() comdat($_ZN1SIiE1xE) {
  store i32 1, ptr @_ZN1SIiE1xE, align 4
  ret void
}

define internal void @init_plain() {
  ret void
}

define internal void @init_other() {
  ret void
}

define linkonce_odr void @keyed_function() comdat {
  ret void
}
