; Runs the functions of cmov_conversion.ll on fixed arrays and prints what
; they return and leave behind, for comparison with llc's build of them.

@keys = private constant [15 x double] [double 9.0, double 3.0, double 8.0,
  double 1.0, double 7.0, double 2.0, double 6.0, double 0.5, double 0.25,
  double 5.0, double 4.0, double 1.5, double 1.75, double 3.5, double 3.25]
@ints = private constant [15 x i64] [i64 90, i64 30, i64 80, i64 -10, i64 70,
  i64 20, i64 60, i64 5, i64 -25, i64 50, i64 40, i64 15, i64 17, i64 35,
  i64 32]
@format = private constant [11 x i8] c"%s %ld %ld\00"
@newline = private constant [2 x i8] c"\0A\00"
@sift.name = private constant [5 x i8] c"sift\00"
@pair.name = private constant [10 x i8] c"sift_pair\00"
@maximum.name = private constant [8 x i8] c"maximum\00"
@child.name = private constant [13 x i8] c"larger_child\00"
@minimum.name = private constant [14 x i8] c"minimum_index\00"

declare i32 @printf(ptr, ...)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1)
declare i64 @sift(ptr, i64, i64)
declare i64 @sift_pair(ptr, i64, i64)
declare i64 @maximum(ptr, i64)
declare i64 @larger_child(ptr, i64)
declare i64 @minimum_index(ptr, i64)

; Prints `name result checksum`, the checksum summing the array's elements
; times their positions plus one, as integers.
define void @report(ptr %name, i64 %result, ptr %a, i1 %doubles) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %sum = phi i64 [ 0, %entry ], [ %sum.next, %next ]
  %p = getelementptr i64, ptr %a, i64 %i
  br i1 %doubles, label %double, label %integer

double:
  %d = load double, ptr %p
  %scaled = fmul double %d, 4.0
  %d.int = fptosi double %scaled to i64
  br label %next

integer:
  %v = load i64, ptr %p
  br label %next

next:
  %value = phi i64 [ %d.int, %double ], [ %v, %integer ]
  %weight = add i64 %i, 1
  %term = mul i64 %value, %weight
  %sum.next = add i64 %sum, %term
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 15
  br i1 %more, label %loop, label %done

done:
  %r = call i32 (ptr, ...) @printf(ptr @format, ptr %name, i64 %result, i64 %sum.next)
  %r2 = call i32 (ptr, ...) @printf(ptr @newline)
  ret void
}

define i32 @main() {
  %keys = alloca [15 x double]
  %ints = alloca [15 x i64]
  call void @llvm.memcpy.p0.p0.i64(ptr %keys, ptr @keys, i64 120, i1 false)
  %sifted = call i64 @sift(ptr %keys, i64 15, i64 0)
  call void @report(ptr @sift.name, i64 %sifted, ptr %keys, i1 true)
  call void @llvm.memcpy.p0.p0.i64(ptr %keys, ptr @keys, i64 120, i1 false)
  %sifted.1 = call i64 @sift(ptr %keys, i64 15, i64 1)
  call void @report(ptr @sift.name, i64 %sifted.1, ptr %keys, i1 true)
  call void @llvm.memcpy.p0.p0.i64(ptr %ints, ptr @ints, i64 120, i1 false)
  %pair = call i64 @sift_pair(ptr %ints, i64 15, i64 0)
  call void @report(ptr @pair.name, i64 %pair, ptr %ints, i1 false)
  call void @llvm.memcpy.p0.p0.i64(ptr %ints, ptr @ints, i64 120, i1 false)
  %pair.2 = call i64 @sift_pair(ptr %ints, i64 15, i64 2)
  call void @report(ptr @pair.name, i64 %pair.2, ptr %ints, i1 false)
  %max = call i64 @maximum(ptr @ints, i64 15)
  call void @report(ptr @maximum.name, i64 %max, ptr @ints, i1 false)
  %child = call i64 @larger_child(ptr @keys, i64 3)
  call void @report(ptr @child.name, i64 %child, ptr @keys, i1 true)
  %smallest = call i64 @minimum_index(ptr @ints, i64 9)
  call void @report(ptr @minimum.name, i64 %smallest, ptr @ints, i1 false)
  %tail = getelementptr i64, ptr @ints, i64 6
  %smallest.6 = call i64 @minimum_index(ptr %tail, i64 9)
  call void @report(ptr @minimum.name, i64 %smallest.6, ptr @ints, i1 false)
  ret i32 0
}
