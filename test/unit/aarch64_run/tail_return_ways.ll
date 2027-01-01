target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Calls that reach their return through lifetime ends, a join of joins, or
; return nothing; tail_return_ways_check.ll runs them against llc's copies.

declare i64 @f(i64)
declare void @use(ptr)
declare i64 @many(i64, i64, i64, i64, i64, i64, i64, i64, i64, i64)

define i64 @lifetime_end(i1 %c, i64 %x) nounwind {
entry:
  %a = alloca i64, align 8
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @use(ptr %a)
  br i1 %c, label %t, label %o
t:
  %r = tail call i64 @f(i64 %x)
  br label %o
o:
  %p = phi i64 [ %r, %t ], [ 7, %entry ]
  call void @llvm.lifetime.end.p0(ptr %a)
  ret i64 %p
}

define void @unused_result(i1 %c, i64 %x) nounwind {
entry:
  br i1 %c, label %t, label %o
t:
  %r = tail call i64 @f(i64 %x)
  br label %o
o:
  ret void
}

define i64 @nested_join(i32 %s, i64 %x, ptr %q) nounwind {
entry:
  switch i32 %s, label %o [ i32 0, label %t
    i32 1, label %u ]
t:
  %r = tail call i64 @f(i64 %x)
  br label %m
u:
  %l = load i64, ptr %q
  br label %m
m:
  %k = phi i64 [ %r, %t ], [ %l, %u ]
  br label %o
o:
  %p = phi i64 [ %k, %m ], [ 7, %entry ]
  ret i64 %p
}

define i64 @stack_arguments(i1 %c, i64 %x) nounwind {
entry:
  br i1 %c, label %t, label %o
t:
  %r = tail call i64 @many(i64 %x, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9)
  br label %o
o:
  %p = phi i64 [ %r, %t ], [ 7, %entry ]
  ret i64 %p
}

define i64 @lifetime_stack_arguments(i1 %c, i64 %x) nounwind {
entry:
  %a = alloca i64, align 8
  call void @llvm.lifetime.start.p0(ptr %a)
  call void @use(ptr %a)
  br i1 %c, label %t, label %o
t:
  %r = tail call i64 @many(i64 %x, i64 1, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7, i64 8, i64 9)
  br label %o
o:
  %p = phi i64 [ %r, %t ], [ 7, %entry ]
  call void @llvm.lifetime.end.p0(ptr %a)
  ret i64 %p
}

declare void @llvm.lifetime.start.p0(ptr)
declare void @llvm.lifetime.end.p0(ptr)
