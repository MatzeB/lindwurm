; Runs demanded_low_bits.ll's functions and prints what they compute, for
; comparison with llc's build of them.

@format = private constant [5 x i8] c"%ld\0A\00"
@bytes = private constant [4 x i8] c"\80\7F\FF\01"

declare i32 @printf(ptr, ...)
declare signext i8 @byte_at(ptr, i64)
declare i32 @widened(ptr, i64)
declare void @remainders(ptr, i32)
declare i8 @times_255(i32, i32)
declare i8 @times_254(i32, i32)
declare i16 @times_255_wide(i32, i32)

define void @print(i64 %v) {
  %r = call i32 (ptr, ...) @printf(ptr @format, i64 %v)
  ret void
}

define i32 @main() {
entry:
  %buffer = alloca [600 x i8]
  br label %bytes

bytes:
  %i = phi i64 [ 0, %entry ], [ %i.next, %bytes ]
  %v = call i32 @widened(ptr @bytes, i64 %i)
  %v.64 = sext i32 %v to i64
  call void @print(i64 %v.64)
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 4
  br i1 %more, label %bytes, label %rest

rest:
  call void @remainders(ptr %buffer, i32 600)
  br label %sum

sum:
  %j = phi i64 [ 0, %rest ], [ %j.next, %sum ]
  %total = phi i64 [ 0, %rest ], [ %total.next, %sum ]
  %a = getelementptr i8, ptr %buffer, i64 %j
  %b = load i8, ptr %a
  %b.64 = zext i8 %b to i64
  %weighted = mul i64 %b.64, %j
  %total.next = add i64 %total, %weighted
  %j.next = add i64 %j, 1
  %again = icmp ult i64 %j.next, 600
  br i1 %again, label %sum, label %products

products:
  call void @print(i64 %total.next)
  %p1 = call i8 @times_255(i32 1000, i32 77)
  %p1.64 = sext i8 %p1 to i64
  call void @print(i64 %p1.64)
  %p2 = call i8 @times_254(i32 1000, i32 77)
  %p2.64 = sext i8 %p2 to i64
  call void @print(i64 %p2.64)
  %p3 = call i16 @times_255_wide(i32 100000, i32 77)
  %p3.64 = sext i16 %p3 to i64
  call void @print(i64 %p3.64)
  ret i32 0
}
