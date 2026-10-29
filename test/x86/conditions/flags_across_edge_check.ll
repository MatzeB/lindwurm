; Named checks of flags_across_edge.ll: equal and different bytes at each
; position, unsigned and signed orders, the stored load, the subtraction in
; between and both paths of the shrink-wrapped frame.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p:64:64-i64:64-n8:16:32:64-S128"

declare i32 @puts(ptr)
declare i32 @first_greater(ptr, i32, i32)
declare i32 @first_less(ptr, ptr)
declare i32 @stored_too(ptr, ptr, ptr)
declare i32 @sub_in_between(i32, i32, i32)
declare i32 @call_or_compare(i32, i32)
declare i32 @compare_then_call(i32, i32)

; "abcabd", then 0xff and 0x01.
@bytes = private constant [8 x i8] c"abcabd\FF\01"
@words_a = private constant [2 x i32] [i32 5, i32 7]
@words_b = private constant [2 x i32] [i32 5, i32 9]
@words_negative = private constant [2 x i32] [i32 -3, i32 0]
@words_two = private constant [2 x i32] [i32 2, i32 0]

@greater_third_name = private constant [14 x i8] c"greater_third\00"
@less_third_name = private constant [11 x i8] c"less_third\00"
@greater_first_name = private constant [14 x i8] c"greater_first\00"
@less_first_name = private constant [11 x i8] c"less_first\00"
@same_name = private constant [5 x i8] c"same\00"
@unsigned_name = private constant [9 x i8] c"unsigned\00"
@unsigned_less_name = private constant [14 x i8] c"unsigned_less\00"
@less_second_name = private constant [12 x i8] c"less_second\00"
@not_less_second_name = private constant [16 x i8] c"not_less_second\00"
@negative_name = private constant [9 x i8] c"negative\00"
@positive_name = private constant [9 x i8] c"positive\00"
@stored_greater_name = private constant [15 x i8] c"stored_greater\00"
@stored_value_name = private constant [13 x i8] c"stored_value\00"
@stored_same_name = private constant [12 x i8] c"stored_same\00"
@sub_taken_name = private constant [10 x i8] c"sub_taken\00"
@sub_kept_name = private constant [9 x i8] c"sub_kept\00"
@sub_equal_name = private constant [10 x i8] c"sub_equal\00"
@called_name = private constant [7 x i8] c"called\00"
@greater_name = private constant [8 x i8] c"greater\00"
@not_greater_name = private constant [12 x i8] c"not_greater\00"
@call_same_name = private constant [10 x i8] c"call_same\00"
@call_greater_name = private constant [13 x i8] c"call_greater\00"
@call_less_name = private constant [10 x i8] c"call_less\00"

define i32 @check(ptr %name, i1 %ok, i32 %failures) {
  br i1 %ok, label %pass, label %fail
fail:
  %unused = call i32 @puts(ptr %name)
  %next = add i32 %failures, 1
  ret i32 %next
pass:
  ret i32 %failures
}

define i32 @main() {
  %r0 = call i32 @first_greater(ptr @bytes, i32 0, i32 3)
  %c0 = icmp eq i32 %r0, 0
  %f0 = call i32 @check(ptr @greater_third_name, i1 %c0, i32 0)
  %r1 = call i32 @first_greater(ptr @bytes, i32 3, i32 0)
  %c1 = icmp eq i32 %r1, 1
  %f1 = call i32 @check(ptr @less_third_name, i1 %c1, i32 %f0)
  %r2 = call i32 @first_greater(ptr @bytes, i32 1, i32 0)
  %c2 = icmp eq i32 %r2, 1
  %f2 = call i32 @check(ptr @greater_first_name, i1 %c2, i32 %f1)
  %r3 = call i32 @first_greater(ptr @bytes, i32 0, i32 1)
  %c3 = icmp eq i32 %r3, 0
  %f3 = call i32 @check(ptr @less_first_name, i1 %c3, i32 %f2)
  %r4 = call i32 @first_greater(ptr @bytes, i32 0, i32 0)
  %c4 = icmp eq i32 %r4, 0
  %f4 = call i32 @check(ptr @same_name, i1 %c4, i32 %f3)
  %r5 = call i32 @first_greater(ptr @bytes, i32 6, i32 7)
  %c5 = icmp eq i32 %r5, 1
  %f5 = call i32 @check(ptr @unsigned_name, i1 %c5, i32 %f4)
  %r6 = call i32 @first_greater(ptr @bytes, i32 7, i32 6)
  %c6 = icmp eq i32 %r6, 0
  %f6 = call i32 @check(ptr @unsigned_less_name, i1 %c6, i32 %f5)

  %r7 = call i32 @first_less(ptr @words_a, ptr @words_b)
  %c7 = icmp eq i32 %r7, 1
  %f7 = call i32 @check(ptr @less_second_name, i1 %c7, i32 %f6)
  %r8 = call i32 @first_less(ptr @words_b, ptr @words_a)
  %c8 = icmp eq i32 %r8, 0
  %f8 = call i32 @check(ptr @not_less_second_name, i1 %c8, i32 %f7)
  %r9 = call i32 @first_less(ptr @words_negative, ptr @words_two)
  %c9 = icmp eq i32 %r9, -1
  %f9 = call i32 @check(ptr @negative_name, i1 %c9, i32 %f8)
  %r10 = call i32 @first_less(ptr @words_two, ptr @words_negative)
  %c10 = icmp eq i32 %r10, 1
  %f10 = call i32 @check(ptr @positive_name, i1 %c10, i32 %f9)

  %out = alloca i32, align 4
  store i32 0, ptr %out, align 4
  %r11 = call i32 @stored_too(ptr getelementptr (i32, ptr @words_a, i64 1), ptr @words_b, ptr %out)
  %c11 = icmp eq i32 %r11, 1
  %f11 = call i32 @check(ptr @stored_greater_name, i1 %c11, i32 %f10)
  %stored = load i32, ptr %out, align 4
  %c12 = icmp eq i32 %stored, 7
  %f12 = call i32 @check(ptr @stored_value_name, i1 %c12, i32 %f11)
  %r13 = call i32 @stored_too(ptr @words_a, ptr @words_b, ptr %out)
  %c13 = icmp eq i32 %r13, 2
  %f13 = call i32 @check(ptr @stored_same_name, i1 %c13, i32 %f12)

  %r14 = call i32 @sub_in_between(i32 1, i32 2, i32 10)
  %c14 = icmp eq i32 %r14, 9
  %f14 = call i32 @check(ptr @sub_taken_name, i1 %c14, i32 %f13)
  %r15 = call i32 @sub_in_between(i32 3, i32 2, i32 10)
  %c15 = icmp eq i32 %r15, 10
  %f15 = call i32 @check(ptr @sub_kept_name, i1 %c15, i32 %f14)
  %r16 = call i32 @sub_in_between(i32 2, i32 2, i32 10)
  %c16 = icmp eq i32 %r16, 0
  %f16 = call i32 @check(ptr @sub_equal_name, i1 %c16, i32 %f15)

  %r17 = call i32 @call_or_compare(i32 4, i32 4)
  %c17 = icmp eq i32 %r17, 14
  %f17 = call i32 @check(ptr @called_name, i1 %c17, i32 %f16)
  %r18 = call i32 @call_or_compare(i32 5, i32 4)
  %c18 = icmp eq i32 %r18, 1
  %f18 = call i32 @check(ptr @greater_name, i1 %c18, i32 %f17)
  %r19 = call i32 @call_or_compare(i32 -5, i32 4)
  %c19 = icmp eq i32 %r19, 0
  %f19 = call i32 @check(ptr @not_greater_name, i1 %c19, i32 %f18)
  %r20 = call i32 @compare_then_call(i32 4, i32 4)
  %c20 = icmp eq i32 %r20, 7
  %f20 = call i32 @check(ptr @call_same_name, i1 %c20, i32 %f19)
  %r21 = call i32 @compare_then_call(i32 5, i32 4)
  %c21 = icmp eq i32 %r21, 4
  %f21 = call i32 @check(ptr @call_greater_name, i1 %c21, i32 %f20)
  %r22 = call i32 @compare_then_call(i32 3, i32 4)
  %c22 = icmp eq i32 %r22, 1
  %f22 = call i32 @check(ptr @call_less_name, i1 %c22, i32 %f21)
  ret i32 %f22
}
