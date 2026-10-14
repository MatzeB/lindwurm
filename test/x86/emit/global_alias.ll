; Aliases as clang makes them: the complete-object constructor names the
; base-object one (C1 of C2), and aliases of data, with an offset, weak,
; hidden, internal, and an alias of an alias.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

%struct.S = type { i32, i32 }

@table = global [4 x i32] [i32 1, i32 2, i32 3, i32 4], align 16
@second = alias i32, getelementptr inbounds ([4 x i32], ptr @table, i64 0, i64 1)
@weak_table = weak alias [4 x i32], ptr @table
@hidden_table = hidden alias [4 x i32], ptr @table
@local_table = internal alias [4 x i32], ptr @table

@_ZN1SC1Ev = unnamed_addr alias void (ptr), ptr @_ZN1SC2Ev
@_ZN1SC1Ei = weak_odr unnamed_addr alias void (ptr, i32), ptr @_ZN1SC2Ei
@again = alias void (ptr), ptr @_ZN1SC1Ev

define void @_ZN1SC2Ev(ptr %this) unnamed_addr {
  store i32 0, ptr %this, align 4
  ret void
}

define weak_odr void @_ZN1SC2Ei(ptr %this, i32 %v) unnamed_addr comdat {
  store i32 %v, ptr %this, align 4
  ret void
}
$_ZN1SC2Ei = comdat any

define i32 @use(ptr %p) {
  call void @_ZN1SC1Ev(ptr %p)
  call void @_ZN1SC1Ei(ptr %p, i32 3)
  %a = load i32, ptr @second, align 4
  %b = load i32, ptr @local_table, align 4
  %c = add i32 %a, %b
  ret i32 %c
}
