; Runs the functions of narrow_chunks.ll on bytes 0x80 to 0x9f, whose top
; bits tell sign and zero extension apart, and compares every lane with a
; scalar extension. A failed check puts its name, and the exit status
; counts the failures.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@input = global [32 x i8] zeroinitializer, align 16
@output = global [80 x i8] zeroinitializer, align 16
@name.zext_5xi16 = private constant [11 x i8] c"zext_5xi16\00"
@name.zext_5xi16_avx2 = private constant [16 x i8] c"zext_5xi16_avx2\00"
@name.sext_5xi8 = private constant [10 x i8] c"sext_5xi8\00"
@name.zext_9xi8 = private constant [10 x i8] c"zext_9xi8\00"
@name.sext_xor_5xi8 = private constant [14 x i8] c"sext_xor_5xi8\00"
@name.sext_xor_5xi8_sse41 = private constant [20 x i8] c"sext_xor_5xi8_sse41\00"
@name.zext_xor_5xi16 = private constant [15 x i8] c"zext_xor_5xi16\00"
@name.zext_xor_9xi8 = private constant [14 x i8] c"zext_xor_9xi8\00"
@name.sext_xor_3xi8 = private constant [14 x i8] c"sext_xor_3xi8\00"

declare i32 @puts(ptr)
declare void @zext_5xi16(ptr, ptr)
declare void @zext_5xi16_avx2(ptr, ptr)
declare void @sext_5xi8(ptr, ptr)
declare void @zext_9xi8(ptr, ptr)
declare void @sext_xor_5xi8(ptr, ptr)
declare void @sext_xor_5xi8_sse41(ptr, ptr)
declare void @zext_xor_5xi16(ptr, ptr)
declare void @zext_xor_9xi8(ptr, ptr)
declare void @sext_xor_3xi8(ptr, ptr)

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %1 = call i32 @puts(ptr %name)
  %2 = add i32 %failures, 1
  ret i32 %2
pass:
  ret i32 %failures
}

; Whether the 8 i32 lanes at @output are the i16 lanes at @input numbered
; 0 1 1 2 2 3 3 4, zero-extended.
define i1 @zext_5xi16_ok() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ok = phi i1 [ true, %entry ], [ %ok.next, %loop ]
  %plus = add i64 %i, 1
  %source = lshr i64 %plus, 1
  %in.address = getelementptr inbounds i16, ptr @input, i64 %source
  %in = load i16, ptr %in.address
  %expected = zext i16 %in to i32
  %out.address = getelementptr inbounds i32, ptr @output, i64 %i
  %actual = load i32, ptr %out.address
  %same = icmp eq i32 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 8
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define i1 @sext_5xi8_ok() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ok = phi i1 [ true, %entry ], [ %ok.next, %loop ]
  %in.address = getelementptr inbounds i8, ptr @input, i64 %i
  %in = load i8, ptr %in.address
  %expected = sext i8 %in to i64
  %out.address = getelementptr inbounds i64, ptr @output, i64 %i
  %actual = load i64, ptr %out.address
  %same = icmp eq i64 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 5
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define i1 @zext_9xi8_ok() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ok = phi i1 [ true, %entry ], [ %ok.next, %loop ]
  %in.address = getelementptr inbounds i8, ptr @input, i64 %i
  %in = load i8, ptr %in.address
  %expected = zext i8 %in to i16
  %out.address = getelementptr inbounds i16, ptr @output, i64 %i
  %actual = load i16, ptr %out.address
  %same = icmp eq i16 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 9
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define i1 @sext_xor_5xi8_ok() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ok = phi i1 [ true, %entry ], [ %ok.next, %loop ]
  %in.address = getelementptr inbounds i8, ptr @input, i64 %i
  %in = load i8, ptr %in.address
  %flipped = xor i8 %in, 21
  %expected = sext i8 %flipped to i64
  %out.address = getelementptr inbounds i64, ptr @output, i64 %i
  %actual = load i64, ptr %out.address
  %same = icmp eq i64 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 5
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define i1 @sext_xor_5xi8_sse41_ok() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ok = phi i1 [ true, %entry ], [ %ok.next, %loop ]
  %in.address = getelementptr inbounds i8, ptr @input, i64 %i
  %in = load i8, ptr %in.address
  %flipped = xor i8 %in, 21
  %expected = sext i8 %flipped to i64
  %out.address = getelementptr inbounds i64, ptr @output, i64 %i
  %actual = load i64, ptr %out.address
  %same = icmp eq i64 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 5
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define i1 @zext_xor_5xi16_ok() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ok = phi i1 [ true, %entry ], [ %ok.next, %loop ]
  %in.address = getelementptr inbounds i16, ptr @input, i64 %i
  %in = load i16, ptr %in.address
  %flipped = xor i16 %in, 4660
  %expected = zext i16 %flipped to i32
  %out.address = getelementptr inbounds i32, ptr @output, i64 %i
  %actual = load i32, ptr %out.address
  %same = icmp eq i32 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 5
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define i1 @zext_xor_9xi8_ok() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ok = phi i1 [ true, %entry ], [ %ok.next, %loop ]
  %in.address = getelementptr inbounds i8, ptr @input, i64 %i
  %in = load i8, ptr %in.address
  %flipped = xor i8 %in, 21
  %expected = zext i8 %flipped to i16
  %out.address = getelementptr inbounds i16, ptr @output, i64 %i
  %actual = load i16, ptr %out.address
  %same = icmp eq i16 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 9
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define i1 @sext_xor_3xi8_ok() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %ok = phi i1 [ true, %entry ], [ %ok.next, %loop ]
  %in.address = getelementptr inbounds i8, ptr @input, i64 %i
  %in = load i8, ptr %in.address
  %flipped = xor i8 %in, 21
  %expected = sext i8 %flipped to i32
  %out.address = getelementptr inbounds i32, ptr @output, i64 %i
  %actual = load i32, ptr %out.address
  %same = icmp eq i32 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 3
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define i32 @main() {
entry:
  br label %fill
fill:
  %i = phi i64 [ 0, %entry ], [ %next, %fill ]
  %p = getelementptr inbounds i8, ptr @input, i64 %i
  %byte64 = add i64 %i, 128
  %byte = trunc i64 %byte64 to i8
  store i8 %byte, ptr %p
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 32
  br i1 %done, label %run, label %fill
run:
  call void @zext_5xi16(ptr @output, ptr @input)
  %ok1 = call i1 @zext_5xi16_ok()
  %f1 = call i32 @check(ptr @name.zext_5xi16, i1 %ok1, i32 0)
  call void @zext_5xi16_avx2(ptr @output, ptr @input)
  %ok2 = call i1 @zext_5xi16_ok()
  %f2 = call i32 @check(ptr @name.zext_5xi16_avx2, i1 %ok2, i32 %f1)
  call void @sext_5xi8(ptr @output, ptr @input)
  %ok3 = call i1 @sext_5xi8_ok()
  %f3 = call i32 @check(ptr @name.sext_5xi8, i1 %ok3, i32 %f2)
  call void @zext_9xi8(ptr @output, ptr @input)
  %ok4 = call i1 @zext_9xi8_ok()
  %f4 = call i32 @check(ptr @name.zext_9xi8, i1 %ok4, i32 %f3)
  call void @sext_xor_5xi8(ptr @output, ptr @input)
  %ok5 = call i1 @sext_xor_5xi8_ok()
  %f5 = call i32 @check(ptr @name.sext_xor_5xi8, i1 %ok5, i32 %f4)
  call void @sext_xor_5xi8_sse41(ptr @output, ptr @input)
  %ok6 = call i1 @sext_xor_5xi8_sse41_ok()
  %f6 = call i32 @check(ptr @name.sext_xor_5xi8_sse41, i1 %ok6, i32 %f5)
  call void @zext_xor_5xi16(ptr @output, ptr @input)
  %ok7 = call i1 @zext_xor_5xi16_ok()
  %f7 = call i32 @check(ptr @name.zext_xor_5xi16, i1 %ok7, i32 %f6)
  call void @zext_xor_9xi8(ptr @output, ptr @input)
  %ok8 = call i1 @zext_xor_9xi8_ok()
  %f8 = call i32 @check(ptr @name.zext_xor_9xi8, i1 %ok8, i32 %f7)
  call void @sext_xor_3xi8(ptr @output, ptr @input)
  %ok9 = call i1 @sext_xor_3xi8_ok()
  %f9 = call i32 @check(ptr @name.sext_xor_3xi8, i1 %ok9, i32 %f8)
  ret i32 %f9
}
