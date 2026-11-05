; Two adjacent fields of one type, each loaded and stored on its own,
; copied as one vector (isel/store_merging.py, merge_field_copies()): the
; lanes keep each field's value, poison included, as the two copies did.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

; Both loads before the stores.
define void @pointers(ptr %d, ptr %s) {
  %a = load ptr, ptr %s, align 8
  %s8 = getelementptr inbounds nuw i8, ptr %s, i64 8
  %b = load ptr, ptr %s8, align 8
  store ptr %a, ptr %d, align 8
  %d8 = getelementptr inbounds nuw i8, ptr %d, i64 8
  store ptr %b, ptr %d8, align 8
  ret void
}

; Load, store, load, store, where the first store cannot write the second
; source field.
define void @interleaved(ptr noalias %d, ptr %s) {
  %a = load i32, ptr %s, align 4
  store i32 %a, ptr %d, align 4
  %s4 = getelementptr inbounds nuw i8, ptr %s, i64 4
  %b = load i32, ptr %s4, align 4
  %d4 = getelementptr inbounds nuw i8, ptr %d, i64 4
  store i32 %b, ptr %d4, align 4
  ret void
}

define void @doubles(ptr noalias %d, ptr %s) {
  %a = load double, ptr %s, align 8
  store double %a, ptr %d, align 8
  %s8 = getelementptr inbounds nuw i8, ptr %s, i64 8
  %b = load double, ptr %s8, align 8
  %d8 = getelementptr inbounds nuw i8, ptr %d, i64 8
  store double %b, ptr %d8, align 8
  ret void
}

; The high field first, unaligned.
define void @high_first(ptr %d, ptr %s) {
  %s4 = getelementptr inbounds nuw i8, ptr %s, i64 4
  %b = load float, ptr %s4, align 1
  %a = load float, ptr %s, align 1
  %d4 = getelementptr inbounds nuw i8, ptr %d, i64 4
  store float %b, ptr %d4, align 1
  store float %a, ptr %d, align 1
  ret void
}

define void @words(ptr %d, ptr %s) {
  %a = load i64, ptr %s, align 8
  %s8 = getelementptr inbounds nuw i8, ptr %s, i64 8
  %b = load i64, ptr %s8, align 8
  store i64 %a, ptr %d, align 8
  %d8 = getelementptr inbounds nuw i8, ptr %d, i64 8
  store i64 %b, ptr %d8, align 8
  ret void
}

; These stay apart.

; The first store may write the second source field.
define void @interleaved_aliased(ptr %d, ptr %s) {
  %a = load i32, ptr %s, align 4
  store i32 %a, ptr %d, align 4
  %s4 = getelementptr inbounds nuw i8, ptr %s, i64 4
  %b = load i32, ptr %s4, align 4
  %d4 = getelementptr inbounds nuw i8, ptr %d, i64 4
  store i32 %b, ptr %d4, align 4
  ret void
}

; The fields cross: the low source field goes to the high target field.
define void @crossed(ptr %d, ptr %s) {
  %a = load i32, ptr %s, align 4
  %s4 = getelementptr inbounds nuw i8, ptr %s, i64 4
  %b = load i32, ptr %s4, align 4
  %d4 = getelementptr inbounds nuw i8, ptr %d, i64 4
  store i32 %a, ptr %d4, align 4
  store i32 %b, ptr %d, align 4
  ret void
}

; A copied value is used on its own too.
define i32 @value_used(ptr %d, ptr %s) {
  %a = load i32, ptr %s, align 4
  %s4 = getelementptr inbounds nuw i8, ptr %s, i64 4
  %b = load i32, ptr %s4, align 4
  store i32 %a, ptr %d, align 4
  %d4 = getelementptr inbounds nuw i8, ptr %d, i64 4
  store i32 %b, ptr %d4, align 4
  ret i32 %a
}

; The fields have different types.
define void @mixed_types(ptr %d, ptr %s) {
  %a = load i64, ptr %s, align 8
  %s8 = getelementptr inbounds nuw i8, ptr %s, i64 8
  %b = load ptr, ptr %s8, align 8
  store i64 %a, ptr %d, align 8
  %d8 = getelementptr inbounds nuw i8, ptr %d, i64 8
  store ptr %b, ptr %d8, align 8
  ret void
}

define void @volatile_load(ptr %d, ptr %s) {
  %a = load i32, ptr %s, align 4
  %s4 = getelementptr inbounds nuw i8, ptr %s, i64 4
  %b = load volatile i32, ptr %s4, align 4
  store i32 %a, ptr %d, align 4
  %d4 = getelementptr inbounds nuw i8, ptr %d, i64 4
  store i32 %b, ptr %d4, align 4
  ret void
}

define void @gap(ptr %d, ptr %s) {
  %a = load i32, ptr %s, align 4
  %s8 = getelementptr inbounds nuw i8, ptr %s, i64 8
  %b = load i32, ptr %s8, align 4
  store i32 %a, ptr %d, align 4
  %d4 = getelementptr inbounds nuw i8, ptr %d, i64 4
  store i32 %b, ptr %d4, align 4
  ret void
}
