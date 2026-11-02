; Equal literal spellings share values; reference-bearing expressions retain
; their mutable references. Distinct encodings and spellings stay distinct.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@integer_a = global i64 17
@integer_b = global i64 17
@wrapped_a = global i8 255
@wrapped_b = global i8 -1
@positive_zero = global double 0.0
@negative_zero = global double -0.0
@nan_a = global double 0x7FF8000000000001
@nan_b = global double 0x7FF8000000000001
@nan_other = global double 0x7FF8000000000002
@null_a = global ptr null
@null_b = global ptr null
@undef_a = global i64 undef
@undef_b = global i64 undef
@poison_a = global i64 poison
@poison_b = global i64 poison
@vector_a = global <2 x i32> <i32 3, i32 3>
@vector_b = global <2 x i32> <i32 3, i32 3>
@vector_zero = global <2 x i32> <i32 0, i32 0>
@aggregate_zero = global <2 x i32> zeroinitializer
@bytes_a = global [2 x i8] c"ab"
@bytes_b = global [2 x i8] c"ab"
@byte_array = global [2 x i8] [i8 97, i8 98]
@expr_a = global i64 add (i64 1, i64 2)
@expr_b = global i64 add (i64 1, i64 2)
@expr_nsw = global i64 add nsw (i64 1, i64 2)
@address_a = global ptr getelementptr (i8, ptr @later_data, i64 1)
@address_b = global ptr getelementptr (i8, ptr @later_data, i64 1)
@later_data = global [2 x i8] c"xy"
@labels = constant [2 x ptr] [ptr blockaddress(@choose, %one), ptr blockaddress(@choose, %two)]

define i64 @choose(i1 %condition) {
entry:
  br i1 %condition, label %one, label %two
one:
  ret i64 17
two:
  ret i64 17
}

define i64 @equal_phi(i1 %condition) {
entry:
  br i1 %condition, label %left, label %right
left:
  br label %join
right:
  br label %join
join:
  %same = phi i64 [ 17, %left ], [ 17, %right ]
  ret i64 %same
}

define ptr @indexed(ptr %base, i64 %index) {
entry:
  %result = getelementptr inbounds i32, ptr %base, i64 %index
  ret ptr %result
}

define <2 x i32> @vector_uses(<2 x i32> %input) {
entry:
  %added = add <2 x i32> %input, <i32 3, i32 3>
  %changed = xor <2 x i32> %added, <i32 3, i32 3>
  ret <2 x i32> %changed
}

!values = !{!0}
!0 = !{i64 17, i64 17}
