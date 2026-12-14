; Calls the functions of nested_aggregates.ll and checks each scalar of their
; results. A failed check puts its name; returns the number of failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@x = global i64 100
@failures = internal global i32 0
@name_shuffle = private constant [8 x i8] c"shuffle\00"
@name_taken = private constant [6 x i8] c"taken\00"
@name_passed = private constant [7 x i8] c"passed\00"
@name_large = private constant [6 x i8] c"large\00"

declare i32 @puts(ptr)
declare { i64, { i32, float }, [2 x i16] } @shuffle({ i64, { i32, float }, [2 x i16] }, float)
declare { i64, { i32, float }, [2 x i16] } @whole(i1, { i32, float }, { i64, { i32, float }, [2 x i16] })
declare { [3 x { i64, double }], i8 } @large(i64, double)

define internal void @check(i1 %wrong, ptr %name) noinline {
  br i1 %wrong, label %bad, label %done
bad:
  call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %m = add i32 %n, 1
  store i32 %m, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() {
  %i0 = load i64, ptr @x
  %v0 = insertvalue { i64, { i32, float }, [2 x i16] } { i64 0, { i32, float } { i32 20, float 1.5 }, [2 x i16] [i16 30, i16 40] }, i64 %i0, 0
  %s = call { i64, { i32, float }, [2 x i16] } @shuffle({ i64, { i32, float }, [2 x i16] } %v0, float 2.5)
  %shuffle0 = extractvalue { i64, { i32, float }, [2 x i16] } %s, 0
  %b1 = icmp ne i64 %shuffle0, 140
  call void @check(i1 %b1, ptr @name_shuffle)
  %shuffle1 = extractvalue { i64, { i32, float }, [2 x i16] } %s, 1, 0
  %b2 = icmp ne i32 %shuffle1, 21
  call void @check(i1 %b2, ptr @name_shuffle)
  %shuffle2 = extractvalue { i64, { i32, float }, [2 x i16] } %s, 1, 1
  %b3 = fcmp une float %shuffle2, 2.5
  call void @check(i1 %b3, ptr @name_shuffle)
  %shuffle3 = extractvalue { i64, { i32, float }, [2 x i16] } %s, 2, 0
  %b4 = icmp ne i16 %shuffle3, 30
  call void @check(i1 %b4, ptr @name_shuffle)
  %shuffle4 = extractvalue { i64, { i32, float }, [2 x i16] } %s, 2, 1
  %b5 = icmp ne i16 %shuffle4, 40
  call void @check(i1 %b5, ptr @name_shuffle)
  %w_taken = call { i64, { i32, float }, [2 x i16] } @whole(i1 true, { i32, float } { i32 50, float 4.5 }, { i64, { i32, float }, [2 x i16] } %v0)
  %taken0 = extractvalue { i64, { i32, float }, [2 x i16] } %w_taken, 0
  %b6 = icmp ne i64 %taken0, 7
  call void @check(i1 %b6, ptr @name_taken)
  %taken1 = extractvalue { i64, { i32, float }, [2 x i16] } %w_taken, 1, 0
  %b7 = icmp ne i32 %taken1, 20
  call void @check(i1 %b7, ptr @name_taken)
  %taken2 = extractvalue { i64, { i32, float }, [2 x i16] } %w_taken, 1, 1
  %b8 = fcmp une float %taken2, 3.0
  call void @check(i1 %b8, ptr @name_taken)
  %taken3 = extractvalue { i64, { i32, float }, [2 x i16] } %w_taken, 2, 0
  %b9 = icmp ne i16 %taken3, 3
  call void @check(i1 %b9, ptr @name_taken)
  %taken4 = extractvalue { i64, { i32, float }, [2 x i16] } %w_taken, 2, 1
  %b10 = icmp ne i16 %taken4, 4
  call void @check(i1 %b10, ptr @name_taken)
  %w_passed = call { i64, { i32, float }, [2 x i16] } @whole(i1 false, { i32, float } { i32 50, float 4.5 }, { i64, { i32, float }, [2 x i16] } %v0)
  %passed0 = extractvalue { i64, { i32, float }, [2 x i16] } %w_passed, 0
  %b11 = icmp ne i64 %passed0, 7
  call void @check(i1 %b11, ptr @name_passed)
  %passed1 = extractvalue { i64, { i32, float }, [2 x i16] } %w_passed, 1, 0
  %b12 = icmp ne i32 %passed1, 50
  call void @check(i1 %b12, ptr @name_passed)
  %passed2 = extractvalue { i64, { i32, float }, [2 x i16] } %w_passed, 1, 1
  %b13 = fcmp une float %passed2, 9.0
  call void @check(i1 %b13, ptr @name_passed)
  %passed3 = extractvalue { i64, { i32, float }, [2 x i16] } %w_passed, 2, 0
  %b14 = icmp ne i16 %passed3, 3
  call void @check(i1 %b14, ptr @name_passed)
  %passed4 = extractvalue { i64, { i32, float }, [2 x i16] } %w_passed, 2, 1
  %b15 = icmp ne i16 %passed4, 4
  call void @check(i1 %b15, ptr @name_passed)
  %l = call { [3 x { i64, double }], i8 } @large(i64 %i0, double 8.5)
  %large0 = extractvalue { [3 x { i64, double }], i8 } %l, 0, 0, 0
  %b16 = icmp ne i64 %large0, 0
  call void @check(i1 %b16, ptr @name_large)
  %large1 = extractvalue { [3 x { i64, double }], i8 } %l, 0, 1, 0
  %b17 = icmp ne i64 %large1, 100
  call void @check(i1 %b17, ptr @name_large)
  %large2 = extractvalue { [3 x { i64, double }], i8 } %l, 0, 1, 1
  %b18 = fcmp une double %large2, 0.0
  call void @check(i1 %b18, ptr @name_large)
  %large3 = extractvalue { [3 x { i64, double }], i8 } %l, 0, 2, 0
  %b19 = icmp ne i64 %large3, 0
  call void @check(i1 %b19, ptr @name_large)
  %large4 = extractvalue { [3 x { i64, double }], i8 } %l, 0, 2, 1
  %b20 = fcmp une double %large4, 8.5
  call void @check(i1 %b20, ptr @name_large)
  %large5 = extractvalue { [3 x { i64, double }], i8 } %l, 1
  %b21 = icmp ne i8 %large5, 9
  call void @check(i1 %b21, ptr @name_large)
  %r = load i32, ptr @failures
  ret i32 %r
}
