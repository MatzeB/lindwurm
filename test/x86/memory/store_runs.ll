; Runs of stores to adjacent bytes merged in address order
; (isel/store_merging.py): constants of any width, null pointers and
; floating-point values among them, across stores the alias query keeps
; apart, and zero runs of 16 bytes as one vector store.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@marker = external global i8

; An object initialized field by field out of address order: two null
; pointers become one 16-byte zero store, two bytes one 16-bit store.
define void @init_object(ptr %o) {
  %f16 = getelementptr inbounds nuw i8, ptr %o, i64 16
  store ptr null, ptr %f16, align 8
  %f10 = getelementptr inbounds nuw i8, ptr %o, i64 10
  store i8 -1, ptr %f10, align 2
  %f24 = getelementptr inbounds nuw i8, ptr %o, i64 24
  store ptr null, ptr %f24, align 8
  %f56 = getelementptr inbounds nuw i8, ptr %o, i64 56
  store i32 0, ptr %f56, align 8
  %f11 = getelementptr inbounds nuw i8, ptr %o, i64 11
  store i8 0, ptr %f11, align 1
  %f32 = getelementptr inbounds nuw i8, ptr %o, i64 32
  store ptr @marker, ptr %f32, align 8
  ret void
}

; Floating-point zeros, and other floating-point constants as their bits.
define void @double_zeros(ptr %p) {
  store double 0.0, ptr %p, align 8
  %b = getelementptr inbounds nuw i8, ptr %p, i64 8
  store double 0.0, ptr %b, align 8
  ret void
}

define void @float_pair(ptr %p) {
  store float 1.0, ptr %p, align 4
  %b = getelementptr inbounds nuw i8, ptr %p, i64 4
  store float -2.0, ptr %b, align 4
  ret void
}

; Stores of different widths that tile a word.
define void @mixed_widths(ptr %p) {
  %b1 = getelementptr inbounds nuw i8, ptr %p, i64 1
  store i8 2, ptr %b1, align 1
  %b2 = getelementptr inbounds nuw i8, ptr %p, i64 2
  store i16 772, ptr %b2, align 2
  store i8 1, ptr %p, align 1
  ret void
}

; A store of a variable to another field of the object lies between.
define void @variable_between(ptr %p, i32 %v) {
  store i32 1, ptr %p, align 4
  %c = getelementptr inbounds nuw i8, ptr %p, i64 8
  store i32 %v, ptr %c, align 4
  %b = getelementptr inbounds nuw i8, ptr %p, i64 4
  store i32 2, ptr %b, align 4
  ret void
}

; A store through a pointer that cannot alias lies between.
define void @noalias_between(ptr %p, ptr noalias %q, i32 %v) {
  store i32 1, ptr %p, align 4
  store i32 %v, ptr %q, align 4
  %b = getelementptr inbounds nuw i8, ptr %p, i64 4
  store i32 2, ptr %b, align 4
  ret void
}

; Four zero words in two runs of 16 bytes.
define void @zero_words(ptr %p) {
  store i32 0, ptr %p, align 4
  %b = getelementptr inbounds nuw i8, ptr %p, i64 4
  store i32 0, ptr %b, align 4
  %c = getelementptr inbounds nuw i8, ptr %p, i64 8
  store i64 0, ptr %c, align 4
  ret void
}

; These stay apart.

; The store between may write one of the merged fields.
define void @aliased_between(ptr %p, ptr %q, i32 %v) {
  store i32 1, ptr %p, align 4
  store i32 %v, ptr %q, align 4
  %b = getelementptr inbounds nuw i8, ptr %p, i64 4
  store i32 2, ptr %b, align 4
  ret void
}

; The stores overlap: the later one wins its bytes.
define void @overlapping(ptr %p) {
  store i32 287454020, ptr %p, align 4
  %b = getelementptr inbounds nuw i8, ptr %p, i64 2
  store i16 -1, ptr %b, align 2
  %c = getelementptr inbounds nuw i8, ptr %p, i64 4
  store i16 5, ptr %c, align 2
  ret void
}

; A volatile store between ends the run.
define void @volatile_between(ptr %p, ptr %q) {
  store i32 1, ptr %p, align 4
  store volatile i32 3, ptr %q, align 4
  %b = getelementptr inbounds nuw i8, ptr %p, i64 4
  store i32 2, ptr %b, align 4
  ret void
}

; A gap between the fields.
define void @gap(ptr %p) {
  store i32 1, ptr %p, align 4
  %b = getelementptr inbounds nuw i8, ptr %p, i64 8
  store i32 2, ptr %b, align 4
  ret void
}
