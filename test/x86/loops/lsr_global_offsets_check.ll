; Runs the kernels of lsr_global_offsets.ll on arrays in @data and compares
; the sum of each written array with the value a model of the kernels
; worked out beforehand; all values are integers, so the sums are exact. A
; failed check prints its number, and the exit status counts the failures.
; Generated.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@data = external global [1081344 x i8], align 64
@ip = global [1024 x i32] zeroinitializer, align 4
@format = private constant [11 x i8] c"failed %d\0A\00"

declare i32 @printf(ptr, ...)
declare void @gather(ptr, i32)
declare void @strided(i32, i32)
declare void @countdown()
declare void @rows()

define void @fill_zero_all() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = add i64 0, 0
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 0
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 135168
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define void @fill_index_a() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = add i64 %i, 0
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 0
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 1024
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define void @fill_index_b() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = add i64 %i, 0
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 8192
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 1024
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define void @fill_double_b() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = shl i64 %i, 1
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 8192
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 1024
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define void @fill_mod7_c() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = urem i64 %i, 7
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 16384
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 1024
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define void @fill_one_c() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = add i64 1, 0
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 16384
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 1024
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define void @fill_two_d() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = add i64 2, 0
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 24576
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 1024
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define void @fill_mod3_d() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = urem i64 %i, 3
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 24576
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 1024
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define void @fill_aa_row0() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = add i64 %i, 0
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 32768
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 256
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define void @fill_bb_rows() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %v = lshr i64 %i, 8
  %f = sitofp i64 %v to double
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 557056
  %p = getelementptr i8, ptr @data, i64 %at
  store double %f, ptr %p, align 8
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 65536
  br i1 %more, label %loop, label %exit
exit:
  ret void
}


define double @sum_a() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi double [ 0.0, %entry ], [ %s.next, %loop ]
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 0
  %p = getelementptr i8, ptr @data, i64 %at
  %x = load double, ptr %p, align 8
  %s.next = fadd double %s, %x
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 1024
  br i1 %more, label %loop, label %exit
exit:
  ret double %s.next
}


define double @sum_ab() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi double [ 0.0, %entry ], [ %s.next, %loop ]
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 0
  %p = getelementptr i8, ptr @data, i64 %at
  %x = load double, ptr %p, align 8
  %s.next = fadd double %s, %x
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 2048
  br i1 %more, label %loop, label %exit
exit:
  ret double %s.next
}


define double @sum_aa() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %s = phi double [ 0.0, %entry ], [ %s.next, %loop ]
  %scaled = shl i64 %i, 3
  %at = add i64 %scaled, 32768
  %p = getelementptr i8, ptr @data, i64 %at
  %x = load double, ptr %p, align 8
  %s.next = fadd double %s, %x
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 65536
  br i1 %more, label %loop, label %exit
exit:
  ret double %s.next
}


define void @fill_ip() {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %loop ]
  %times3 = mul i64 %i, 3
  %v = urem i64 %times3, 1024
  %v32 = trunc i64 %v to i32
  %p = getelementptr i32, ptr @ip, i64 %i
  store i32 %v32, ptr %p, align 4
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, 1024
  br i1 %more, label %loop, label %exit
exit:
  ret void
}

define i32 @check(i32 %number, double %got, double %want, i32 %failures) {
  %ok = fcmp oeq double %got, %want
  br i1 %ok, label %pass, label %fail
fail:
  %ignored = call i32 (ptr, ...) @printf(ptr @format, i32 %number)
  %more = add i32 %failures, 1
  ret i32 %more
pass:
  ret i32 %failures
}

define i32 @main() {
  call void @fill_zero_all()
  call void @fill_index_b()
  call void @fill_mod7_c()
  call void @fill_two_d()
  call void @fill_ip()
  call void @gather(ptr @ip, i32 5)
  %gather = call double @sum_a()
  %f1 = call i32 @check(i32 1, double %gather, double 529876.0, i32 0)

  call void @fill_zero_all()
  call void @fill_index_a()
  call void @fill_double_b()
  call void @strided(i32 3, i32 5)
  %strided = call double @sum_a()
  %f2 = call i32 @check(i32 2, double %strided, double 733696.0, i32 %f1)

  call void @fill_zero_all()
  call void @fill_index_b()
  call void @fill_one_c()
  call void @fill_mod3_d()
  call void @countdown()
  %countdown = call double @sum_ab()
  %f3 = call i32 @check(i32 3, double %countdown, double 1046530.0, i32 %f2)

  call void @fill_zero_all()
  call void @fill_aa_row0()
  call void @fill_bb_rows()
  call void @rows()
  %rows = call double @sum_aa()
  %f4 = call i32 @check(i32 4, double %rows, double 724172800.0, i32 %f3)
  ret i32 %f4
}
