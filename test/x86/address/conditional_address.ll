; Indexed pointers used locally as addresses and conditionally as registers.
; Keep this reduction and the all-path/escaping controls for address policy.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare i32 @read_field(ptr)
declare i32 @read_byte(ptr)

define i32 @indexed_conditional_call(ptr %base, i64 %index, i32 %tag) {
entry:
  %p = getelementptr i64, ptr %base, i64 %index
  %field = getelementptr i8, ptr %p, i64 4
  %value = load i32, ptr %field, align 1
  %same = icmp eq i32 %value, %tag
  br i1 %same, label %materialize, label %done
materialize:
  %called = call i32 @read_field(ptr %p)
  ret i32 %called
done:
  ret i32 %value
}

define i32 @byte_conditional_call(ptr %base, i64 %index, i32 %tag) {
entry:
  %p = getelementptr i8, ptr %base, i64 %index
  %value = load i8, ptr %p, align 1
  %wide = zext i8 %value to i32
  %same = icmp eq i32 %wide, %tag
  br i1 %same, label %materialize, label %done
materialize:
  %called = call i32 @read_byte(ptr %p)
  ret i32 %called
done:
  ret i32 %wide
}

; Each alternative materializes the pointer. Do not retain its inputs too.
define i32 @indexed_covered_call(ptr %base, i64 %index, i32 %tag) {
entry:
  %p = getelementptr i64, ptr %base, i64 %index
  %field = getelementptr i8, ptr %p, i64 4
  %value = load i32, ptr %field, align 1
  %same = icmp eq i32 %value, %tag
  br i1 %same, label %left, label %right
left:
  %a = call i32 @read_field(ptr %p)
  ret i32 %a
right:
  %b = call i32 @read_byte(ptr %p)
  ret i32 %b
}

; An escaping edge retains the pointer, rather than its base and index.
define ptr @indexed_escape(ptr %base, i64 %index, ptr %out, i1 %choose) {
entry:
  %p = getelementptr i64, ptr %base, i64 %index
  %field = getelementptr i8, ptr %p, i64 4
  %value = load i32, ptr %field, align 1
  store i32 %value, ptr %out, align 1
  br i1 %choose, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %selected = phi ptr [ %p, %left ], [ %base, %right ]
  ret ptr %selected
}

; A memory use in another block keeps the existing shared-address policy.
define i32 @cross_block_address(ptr %base, i64 %index, i32 %tag) {
entry:
  %p = getelementptr i64, ptr %base, i64 %index
  %field = getelementptr i8, ptr %p, i64 4
  %value = load i32, ptr %field, align 1
  %same = icmp eq i32 %value, %tag
  br i1 %same, label %materialize, label %other_read
materialize:
  %called = call i32 @read_field(ptr %p)
  ret i32 %called
other_read:
  %other = load volatile i32, ptr %p, align 1
  ret i32 %other
}
