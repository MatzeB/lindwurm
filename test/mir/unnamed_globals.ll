; Globals without names (`@0`) are named `__unnamed_N` before compilation,
; and the MIR data block declares them under those names: an internal
; function, variable, alias and ifunc stay local, and a private constant
; keeps its temporary label (unnamed_globals.t).
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@0 = internal global i32 7
@1 = private constant [3 x i8] c"hi\00"
@2 = internal alias i32, ptr @0
@3 = internal ifunc i32 (), ptr @resolve

define internal i32 @4() {
  %v = load i32, ptr @2
  ret i32 %v
}

define internal ptr @resolve() {
  ret ptr @4
}

define ptr @calls_unnamed() {
  %a = call i32 @4()
  %b = call i32 @3()
  %s = add i32 %a, %b
  store i32 %s, ptr @0
  ret ptr @1
}

define ptr @address_of_unnamed() {
  ret ptr @4
}
