; The executable half of run.thread_local.t. Its own variables are reached
; with local exec, those of the library with initial exec. A second thread
; has to see the initial values, and its changes must not reach the first.

target triple = "x86_64-unknown-linux-gnu"

@main_le = dso_local thread_local global i32 11, align 4
@main_zero = internal thread_local global i64 0, align 8
@lib_gd = external thread_local global i32
@lib_ie = external thread_local(initialexec) global i32

@failures = internal global i32 0
@mismatch = private constant [31 x i8] c"check %d: got %lld, want %lld\0A\00"
@ok = private constant [18 x i8] c"thread-local: OK\0A\00"
@failed = private constant [22 x i8] c"thread-local: failed\0A\00"

declare i32 @printf(ptr, ...)
declare i32 @pthread_create(ptr, ptr, ptr, ptr)
declare i32 @pthread_join(i64, ptr)
declare i64 @lib_bump(i32)
declare i32 @lib_ld_zero_sum()
declare ptr @lib_gd_address()
declare ptr @lib_ie_address()
declare i64 @lib_ld_value()

define void @expect(i32 %id, i64 %got, i64 %want) {
  %same = icmp eq i64 %got, %want
  br i1 %same, label %done, label %report

report:
  %p = call i32 (ptr, ...) @printf(ptr @mismatch, i32 %id, i64 %got, i64 %want)
  %f = load i32, ptr @failures
  %f.1 = add i32 %f, 1
  store i32 %f.1, ptr @failures
  br label %done

done:
  ret void
}

; What every thread finds before it changes anything, numbered from %base.
define void @expect_initial(i32 %base) {
  %le = load i32, ptr @main_le
  %le.64 = sext i32 %le to i64
  call void @expect(i32 %base, i64 %le.64, i64 11)
  %zero = load i64, ptr @main_zero
  %id.1 = add i32 %base, 1
  call void @expect(i32 %id.1, i64 %zero, i64 0)
  %gd = load i32, ptr @lib_gd
  %gd.64 = sext i32 %gd to i64
  %id.2 = add i32 %base, 2
  call void @expect(i32 %id.2, i64 %gd.64, i64 5)
  %ie = load i32, ptr @lib_ie
  %ie.64 = sext i32 %ie to i64
  %id.3 = add i32 %base, 3
  call void @expect(i32 %id.3, i64 %ie.64, i64 7)
  %ld = call i64 @lib_ld_value()
  %id.4 = add i32 %base, 4
  call void @expect(i32 %id.4, i64 %ld, i64 100)
  %sum = call i32 @lib_ld_zero_sum()
  %sum.64 = sext i32 %sum to i64
  %id.5 = add i32 %base, 5
  call void @expect(i32 %id.5, i64 %sum.64, i64 0)
  ; Initial exec here and general dynamic in the library find one variable.
  %here = ptrtoint ptr @lib_gd to i64
  %there.p = call ptr @lib_gd_address()
  %there = ptrtoint ptr %there.p to i64
  %id.6 = add i32 %base, 6
  call void @expect(i32 %id.6, i64 %here, i64 %there)
  %here.ie = ptrtoint ptr @lib_ie to i64
  %there.ie.p = call ptr @lib_ie_address()
  %there.ie = ptrtoint ptr %there.ie.p to i64
  %id.7 = add i32 %base, 7
  call void @expect(i32 %id.7, i64 %here.ie, i64 %there.ie)
  ret void
}

; Changes everything, %d at a time, and checks the result, from %base.
define void @bump(i32 %base, i32 %d) {
  %le = load i32, ptr @main_le
  %le.1 = add i32 %le, %d
  store i32 %le.1, ptr @main_le
  %zero = load i64, ptr @main_zero
  %d.64 = sext i32 %d to i64
  %zero.1 = add i64 %zero, %d.64
  store i64 %zero.1, ptr @main_zero
  %sum = call i64 @lib_bump(i32 %d)
  ; 5 + 100 + 0 + 7 before, each plus %d.
  %d.4 = mul i64 %d.64, 4
  %want = add i64 %d.4, 112
  call void @expect(i32 %base, i64 %sum, i64 %want)
  %gd = load i32, ptr @lib_gd
  %gd.64 = sext i32 %gd to i64
  %want.gd = add i64 %d.64, 5
  %id.1 = add i32 %base, 1
  call void @expect(i32 %id.1, i64 %gd.64, i64 %want.gd)
  %ie = load i32, ptr @lib_ie
  %ie.64 = sext i32 %ie to i64
  %want.ie = add i64 %d.64, 7
  %id.2 = add i32 %base, 2
  call void @expect(i32 %id.2, i64 %ie.64, i64 %want.ie)
  %zsum = call i32 @lib_ld_zero_sum()
  %zsum.64 = sext i32 %zsum to i64
  %id.3 = add i32 %base, 3
  call void @expect(i32 %id.3, i64 %zsum.64, i64 %d.64)
  ret void
}

; The second thread: its copies start out fresh, and its own address of
; @main_le differs from the first thread's, %arg.
define ptr @thread(ptr %arg) {
  call void @expect_initial(i32 100)
  call void @bump(i32 110, i32 2)
  %mine = ptrtoint ptr @main_le to i64
  %theirs = ptrtoint ptr %arg to i64
  %same = icmp eq i64 %mine, %theirs
  %same.64 = zext i1 %same to i64
  call void @expect(i32 120, i64 %same.64, i64 0)
  ret ptr null
}

define i32 @main() {
  call void @expect_initial(i32 0)
  call void @bump(i32 10, i32 1)
  %handle = alloca i64, align 8
  %created = call i32 @pthread_create(ptr %handle, ptr null, ptr @thread, ptr @main_le)
  %created.64 = sext i32 %created to i64
  call void @expect(i32 20, i64 %created.64, i64 0)
  %h = load i64, ptr %handle
  %joined = call i32 @pthread_join(i64 %h, ptr null)
  ; The second thread's changes stay with it.
  %le = load i32, ptr @main_le
  %le.64 = sext i32 %le to i64
  call void @expect(i32 21, i64 %le.64, i64 12)
  %gd = load i32, ptr @lib_gd
  %gd.64 = sext i32 %gd to i64
  call void @expect(i32 22, i64 %gd.64, i64 6)
  %ld = call i64 @lib_ld_value()
  call void @expect(i32 23, i64 %ld, i64 101)
  %f = load i32, ptr @failures
  %pass = icmp eq i32 %f, 0
  br i1 %pass, label %good, label %bad

good:
  %p = call i32 (ptr, ...) @printf(ptr @ok)
  ret i32 0

bad:
  %q = call i32 (ptr, ...) @printf(ptr @failed)
  ret i32 1
}
