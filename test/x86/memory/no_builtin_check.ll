; Execution checker compiled by cg_test.py, independently of the tested module.
; Its memcmp and bcmp count their calls: a function under "no-builtin-memcmp"
; or "no-builtins" calls them, one without expands memcmp inline. A failed
; check prints its name; main returns the number of failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@calls = internal global i32 0
@left = internal global [8 x i8] c"abcdefgh"
@right = internal global [8 x i8] c"abcdefgz"
@name.expanded = private constant [16 x i8] c"expanded_memcmp\00"
@name.kept = private constant [12 x i8] c"kept_memcmp\00"
@name.bcmp = private constant [10 x i8] c"kept_bcmp\00"

declare i32 @puts(ptr)
declare i32 @expanded_memcmp(ptr, ptr)
declare i32 @kept_memcmp(ptr, ptr)
declare i1 @kept_bcmp(ptr, ptr)

; The byte difference at the first position that differs, or 0.
define internal i32 @compare(ptr %a, ptr %b, i64 %n) noinline {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %same ]
  %more = icmp ult i64 %i, %n
  br i1 %more, label %compare, label %equal
compare:
  %pa = getelementptr i8, ptr %a, i64 %i
  %pb = getelementptr i8, ptr %b, i64 %i
  %x = load i8, ptr %pa
  %y = load i8, ptr %pb
  %xw = zext i8 %x to i32
  %yw = zext i8 %y to i32
  %d = sub i32 %xw, %yw
  %z = icmp eq i32 %d, 0
  br i1 %z, label %same, label %differ
same:
  %i.next = add i64 %i, 1
  br label %loop
differ:
  ret i32 %d
equal:
  ret i32 0
}

define i32 @memcmp(ptr %a, ptr %b, i64 %n) noinline {
  %c = load i32, ptr @calls
  %c.next = add i32 %c, 1
  store i32 %c.next, ptr @calls
  %r = call i32 @compare(ptr %a, ptr %b, i64 %n)
  ret i32 %r
}

define i32 @bcmp(ptr %a, ptr %b, i64 %n) noinline {
  %c = load i32, ptr @calls
  %c.next = add i32 %c, 1
  store i32 %c.next, ptr @calls
  %r = call i32 @compare(ptr %a, ptr %b, i64 %n)
  ret i32 %r
}

define internal void @check(ptr %name, i1 %ok) {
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

define i32 @main() {
  %e = call i32 @expanded_memcmp(ptr @left, ptr @right)
  %e.sign = icmp slt i32 %e, 0
  %e.calls = load i32, ptr @calls
  %e.none = icmp eq i32 %e.calls, 0
  %e.ok = and i1 %e.sign, %e.none
  call void @check(ptr @name.expanded, i1 %e.ok)
  %k = call i32 @kept_memcmp(ptr @left, ptr @right)
  %k.value = icmp eq i32 %k, -18
  %k.calls = load i32, ptr @calls
  %k.one = icmp eq i32 %k.calls, 1
  %k.ok = and i1 %k.value, %k.one
  call void @check(ptr @name.kept, i1 %k.ok)
  %b = call i1 @kept_bcmp(ptr @left, ptr @right)
  %b.calls = load i32, ptr @calls
  %b.two = icmp eq i32 %b.calls, 2
  %b.ok = and i1 %b, %b.two
  call void @check(ptr @name.bcmp, i1 %b.ok)
  %result = load i32, ptr @failures
  ret i32 %result
}
