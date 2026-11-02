; In a function with unwind tables, the trap after a noreturn call keeps the
; caller's values of the callee-saved registers (x86/trap.py): the path to it
; does not get RBX for its own values, and a value only in its slot there is
; read from the slot rather than reloaded. From McCat/15-trie's
; insertRestOfWord; captured before allocation as trap_keep.mi.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare noalias ptr @calloc(i64, i64) nounwind
declare void @abort() noreturn nounwind

define ptr @insert(ptr readonly captures(none) %0) uwtable {
  %2 = load i8, ptr %0, align 1
  %3 = icmp eq i8 %2, 0
  br i1 %3, label %14, label %4

4:
  %5 = tail call noalias ptr @calloc(i64 1, i64 32)
  %6 = icmp eq ptr %5, null
  br i1 %6, label %7, label %8

7:
  tail call void @abort()
  unreachable

8:
  store i8 %2, ptr %5, align 8
  %9 = getelementptr inbounds nuw i8, ptr %0, i64 1
  %10 = load i8, ptr %9, align 1
  %11 = icmp eq i8 %10, 0
  br i1 %11, label %12, label %16

12:
  %13 = getelementptr inbounds nuw i8, ptr %5, i64 4
  store i32 -1, ptr %13, align 4
  br label %14

14:
  %15 = phi ptr [ %5, %16 ], [ %5, %12 ], [ undef, %1 ]
  ret ptr %15

16:
  %17 = tail call ptr @insert(ptr nonnull %9)
  %18 = getelementptr inbounds nuw i8, ptr %5, i64 16
  store ptr %17, ptr %18, align 8
  br label %14
}
