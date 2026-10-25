; Execution checker compiled by cg_test.py, independently of the tested module
; transpose.ll. A failed check prints its name; main returns the number of
; failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@matrix = internal global [64 x i32] zeroinitializer, align 16
@columns = internal global [16 x i32] zeroinitializer, align 16
@lanes_in = internal global [64 x i8] zeroinitializer, align 16
@lanes_out = internal global [64 x i8] zeroinitializer, align 16

@columns_name = private constant [9 x i8] c"columns4\00"
@sum_name = private constant [13 x i8] c"abs_columns8\00"
@dword_name = private constant [10 x i8] c"abs dword\00"
@word_name = private constant [9 x i8] c"abs word\00"
@byte_name = private constant [9 x i8] c"abs byte\00"
@qword_name = private constant [10 x i8] c"abs qword\00"

declare i32 @puts(ptr)
declare void @columns4(ptr, ptr)
declare i32 @abs_columns8(ptr)
declare void @abs_lanes(ptr, ptr)

define internal void @check(i1 %ok, ptr %name) {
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

; Distinct values of both signs: i * 2654435761 shifted right by `shift`.
define internal void @fill(ptr %p, i64 %count, i32 %shift) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %i32 = trunc i64 %i to i32
  %x = mul i32 %i32, -1640531535
  %y = ashr i32 %x, %shift
  %q = getelementptr inbounds i32, ptr %p, i64 %i
  store i32 %y, ptr %q
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal i32 @abs32(i32 %x) {
  %negative = icmp slt i32 %x, 0
  %minus = sub i32 0, %x
  %r = select i1 %negative, i32 %minus, i32 %x
  ret i32 %r
}

; out[4k + i] = in[4i + k] for the 4x4 matrix in the first 16 dwords.
define internal i1 @check_columns() {
entry:
  call void @columns4(ptr @matrix, ptr @columns)
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %loop]
  %ok = phi i1 [true, %entry], [%ok.next, %loop]
  %k = lshr i64 %n, 2
  %i = and i64 %n, 3
  %row = shl i64 %i, 2
  %source = add i64 %row, %k
  %sp = getelementptr inbounds i32, ptr @matrix, i64 %source
  %expected = load i32, ptr %sp
  %dp = getelementptr inbounds i32, ptr @columns, i64 %n
  %actual = load i32, ptr %dp
  %same = icmp eq i32 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define internal i1 @check_sum() {
entry:
  %actual = call i32 @abs_columns8(ptr @matrix)
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i32 [0, %entry], [%sum.next, %loop]
  %p = getelementptr inbounds i32, ptr @matrix, i64 %n
  %x = load i32, ptr %p
  %a = call i32 @abs32(i32 %x)
  %sum.next = add i32 %sum, %a
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  %ok = icmp eq i32 %sum.next, %actual
  ret i1 %ok
}

; Every lane of `bytes` bytes at `offset` of @lanes_out is abs of that of
; @lanes_in, for lanes of `width` bytes.
define internal i1 @check_lanes(i64 %offset, i64 %width) {
entry:
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %join]
  %ok = phi i1 [true, %entry], [%ok.next, %join]
  %at = add i64 %offset, %n
  %ip = getelementptr inbounds i8, ptr @lanes_in, i64 %at
  %op = getelementptr inbounds i8, ptr @lanes_out, i64 %at
  switch i64 %width, label %qword [i64 1, label %byte
                                   i64 2, label %word
                                   i64 4, label %dword]
byte:
  %b = load i8, ptr %ip
  %bn = icmp slt i8 %b, 0
  %bm = sub i8 0, %b
  %be = select i1 %bn, i8 %bm, i8 %b
  %ba = load i8, ptr %op
  %bs = icmp eq i8 %be, %ba
  br label %join
word:
  %w = load i16, ptr %ip
  %wn = icmp slt i16 %w, 0
  %wm = sub i16 0, %w
  %we = select i1 %wn, i16 %wm, i16 %w
  %wa = load i16, ptr %op
  %ws = icmp eq i16 %we, %wa
  br label %join
dword:
  %d = load i32, ptr %ip
  %de = call i32 @abs32(i32 %d)
  %da = load i32, ptr %op
  %ds = icmp eq i32 %de, %da
  br label %join
qword:
  %q = load i64, ptr %ip
  %qn = icmp slt i64 %q, 0
  %qm = sub i64 0, %q
  %qe = select i1 %qn, i64 %qm, i64 %q
  %qa = load i64, ptr %op
  %qs = icmp eq i64 %qe, %qa
  br label %join
join:
  %same = phi i1 [%bs, %byte], [%ws, %word], [%ds, %dword], [%qs, %qword]
  %ok.next = and i1 %ok, %same
  %next = add i64 %n, %width
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define i32 @main() {
entry:
  ; Shifted by 4, no lane is the minimum, whose abs is poison in
  ; abs_columns8.
  call void @fill(ptr @matrix, i64 64, i32 4)
  %columns = call i1 @check_columns()
  call void @check(i1 %columns, ptr @columns_name)
  %sum = call i1 @check_sum()
  call void @check(i1 %sum, ptr @sum_name)
  ; abs_lanes keeps the minimum of each width: it maps to itself.
  call void @fill(ptr @lanes_in, i64 16, i32 0)
  store i32 -2147483648, ptr @lanes_in
  %w = getelementptr inbounds i8, ptr @lanes_in, i64 18
  store i16 -32768, ptr %w
  %b = getelementptr inbounds i8, ptr @lanes_in, i64 33
  store i8 -128, ptr %b
  %q = getelementptr inbounds i8, ptr @lanes_in, i64 56
  store i64 -9223372036854775808, ptr %q
  call void @abs_lanes(ptr @lanes_in, ptr @lanes_out)
  %dwords = call i1 @check_lanes(i64 0, i64 4)
  call void @check(i1 %dwords, ptr @dword_name)
  %words = call i1 @check_lanes(i64 16, i64 2)
  call void @check(i1 %words, ptr @word_name)
  %bytes = call i1 @check_lanes(i64 32, i64 1)
  call void @check(i1 %bytes, ptr @byte_name)
  %qwords = call i1 @check_lanes(i64 48, i64 8)
  call void @check(i1 %qwords, ptr @qword_name)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
