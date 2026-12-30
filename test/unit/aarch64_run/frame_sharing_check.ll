; Calls each function of frame_sharing.ll as our backend compiled it and as
; llc did (ref_ prefix) and reports those that differ; returns how many.
target triple = "aarch64-unknown-linux-gnu"

@kept = global ptr null
@inputs = constant [6 x i64] [i64 0, i64 1, i64 6, i64 7, i64 -3, i64 1000003]

@n.sequential = constant [11 x i8] c"sequential\00"
@n.overlapping = constant [12 x i8] c"overlapping\00"
@n.escape_before_start = constant [20 x i8] c"escape_before_start\00"
@n.escape_after_end = constant [17 x i8] c"escape_after_end\00"
@n.one_arm = constant [8 x i8] c"one_arm\00"
@n.loop = constant [5 x i8] c"loop\00"
@n.noreturn_path = constant [14 x i8] c"noreturn_path\00"
@n.spills = constant [7 x i8] c"spills\00"

declare i32 @puts(ptr)
declare void @exit(i32)

define void @fill(ptr %p, i64 %x) {
entry:
  br label %l
l:
  %i = phi i64 [ 0, %entry ], [ %i1, %l ]
  %q = getelementptr i64, ptr %p, i64 %i
  %m = mul i64 %i, 2654435761
  %v = xor i64 %m, %x
  store i64 %v, ptr %q
  %i1 = add i64 %i, 1
  %d = icmp eq i64 %i1, 8
  br i1 %d, label %out, label %l
out:
  ret void
}

define i64 @sum(ptr %p) {
entry:
  br label %l
l:
  %i = phi i64 [ 0, %entry ], [ %i1, %l ]
  %s = phi i64 [ 0, %entry ], [ %s1, %l ]
  %q = getelementptr i64, ptr %p, i64 %i
  %v = load i64, ptr %q
  %r = mul i64 %s, 31
  %s1 = add i64 %r, %v
  %i1 = add i64 %i, 1
  %d = icmp eq i64 %i1, 8
  br i1 %d, label %out, label %l
out:
  ret i64 %s1
}

define void @keep(ptr %p) {
  store ptr %p, ptr @kept
  ret void
}

define i64 @read_kept() {
  %p = load ptr, ptr @kept
  %s = call i64 @sum(ptr %p)
  ret i64 %s
}

define i64 @opaque(i64 %x) noinline {
  %m = mul i64 %x, 6364136223846793005
  %r = add i64 %m, 1442695040888963407
  ret i64 %r
}

define void @die(ptr %p) noreturn {
  call void @exit(i32 99)
  unreachable
}

define i32 @check(ptr %f, ptr %ref, ptr %name) {
entry:
  br label %l
l:
  %i = phi i64 [ 0, %entry ], [ %i1, %next ]
  %bad = phi i32 [ 0, %entry ], [ %bad1, %next ]
  %q = getelementptr i64, ptr @inputs, i64 %i
  %x = load i64, ptr %q
  %a = call i64 %f(i64 %x)
  %b = call i64 %ref(i64 %x)
  %same = icmp eq i64 %a, %b
  br i1 %same, label %next, label %fail
fail:
  br label %next
next:
  %wrong = phi i32 [ 0, %l ], [ 1, %fail ]
  %bad1 = or i32 %bad, %wrong
  %i1 = add i64 %i, 1
  %d = icmp eq i64 %i1, 6
  br i1 %d, label %done, label %l
done:
  %failed = icmp ne i32 %bad1, 0
  br i1 %failed, label %report, label %out
report:
  call i32 @puts(ptr %name)
  br label %out
out:
  ret i32 %bad1
}

declare i64 @sequential(i64)
declare i64 @ref_sequential(i64)
declare i64 @overlapping(i64)
declare i64 @ref_overlapping(i64)
declare i64 @escape_before_start(i64)
declare i64 @ref_escape_before_start(i64)
declare i64 @escape_after_end(i64)
declare i64 @ref_escape_after_end(i64)
declare i64 @one_arm(i64)
declare i64 @ref_one_arm(i64)
declare i64 @loop(i64)
declare i64 @ref_loop(i64)
declare i64 @noreturn_path(i64)
declare i64 @ref_noreturn_path(i64)
declare i64 @spills(i64)
declare i64 @ref_spills(i64)

define i32 @main() {
  %c0 = call i32 @check(ptr @sequential, ptr @ref_sequential, ptr @n.sequential)
  %c1 = call i32 @check(ptr @overlapping, ptr @ref_overlapping, ptr @n.overlapping)
  %c2 = call i32 @check(ptr @escape_before_start, ptr @ref_escape_before_start, ptr @n.escape_before_start)
  %c3 = call i32 @check(ptr @escape_after_end, ptr @ref_escape_after_end, ptr @n.escape_after_end)
  %c4 = call i32 @check(ptr @one_arm, ptr @ref_one_arm, ptr @n.one_arm)
  %c5 = call i32 @check(ptr @loop, ptr @ref_loop, ptr @n.loop)
  %c6 = call i32 @check(ptr @noreturn_path, ptr @ref_noreturn_path, ptr @n.noreturn_path)
  %c7 = call i32 @check(ptr @spills, ptr @ref_spills, ptr @n.spills)
  %s1 = add i32 %c0, %c1
  %s2 = add i32 %s1, %c2
  %s3 = add i32 %s2, %c3
  %s4 = add i32 %s3, %c4
  %s5 = add i32 %s4, %c5
  %s6 = add i32 %s5, %c6
  %s7 = add i32 %s6, %c7
  ret i32 %s7
}
