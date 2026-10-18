declare i64 @llvm.smax.i64(i64, i64)
declare i64 @llvm.smin.i64(i64, i64)
declare i64 @llvm.umax.i64(i64, i64)
declare i64 @llvm.umin.i64(i64, i64)
define i64 @minmax(i64 %a, i64 %b, i64 %c, ptr %base, i1 %choose) {
entry:
  %outside = call i64 @llvm.smax.i64(i64 %a, i64 %b)
  br label %loop
loop:
  %iv = phi i64 [0, %entry], [%next, %loop]
  %smax = call i64 @llvm.smax.i64(i64 %a, i64 %b)
  %smin = call i64 @llvm.smin.i64(i64 %a, i64 %b)
  %umax = call i64 @llvm.umax.i64(i64 %a, i64 %b)
  %umin = call i64 @llvm.umin.i64(i64 %a, i64 %b)
  %nested = call i64 @llvm.smax.i64(i64 %smax, i64 %c)
  %duplicate = call i64 @llvm.smax.i64(i64 %smax, i64 %a)
  %constant = call i64 @llvm.smax.i64(i64 -1, i64 7)
  %unsigned = call i64 @llvm.umax.i64(i64 -1, i64 7)
  %with_constant = call i64 @llvm.smax.i64(i64 %nested, i64 11)
  %more_constants = call i64 @llvm.smax.i64(i64 %with_constant, i64 -7)
  %cmp = icmp sgt i64 %a, %b
  %select_max = select i1 %cmp, i64 %a, i64 %b
  %select_min = select i1 %cmp, i64 %b, i64 %a
  %sge.cmp = icmp sge i64 %a, %b
  %sge.direct = select i1 %sge.cmp, i64 %a, i64 %b
  %sge.reverse = select i1 %sge.cmp, i64 %b, i64 %a
  %slt.cmp = icmp slt i64 %a, %b
  %slt.direct = select i1 %slt.cmp, i64 %a, i64 %b
  %slt.reverse = select i1 %slt.cmp, i64 %b, i64 %a
  %sle.cmp = icmp sle i64 %a, %b
  %sle.direct = select i1 %sle.cmp, i64 %a, i64 %b
  %sle.reverse = select i1 %sle.cmp, i64 %b, i64 %a
  %ugt.cmp = icmp ugt i64 %a, %b
  %ugt.direct = select i1 %ugt.cmp, i64 %a, i64 %b
  %ugt.reverse = select i1 %ugt.cmp, i64 %b, i64 %a
  %uge.cmp = icmp uge i64 %a, %b
  %uge.direct = select i1 %uge.cmp, i64 %a, i64 %b
  %uge.reverse = select i1 %uge.cmp, i64 %b, i64 %a
  %ult.cmp = icmp ult i64 %a, %b
  %ult.direct = select i1 %ult.cmp, i64 %a, i64 %b
  %ult.reverse = select i1 %ult.cmp, i64 %b, i64 %a
  %ule.cmp = icmp ule i64 %a, %b
  %ule.direct = select i1 %ule.cmp, i64 %a, i64 %b
  %ule.reverse = select i1 %ule.cmp, i64 %b, i64 %a
  %equal = icmp eq i64 %a, %b
  %not_minmax = select i1 %equal, i64 %a, i64 %b
  %unrelated = select i1 %cmp, i64 %a, i64 %c
  %progressing = call i64 @llvm.smax.i64(i64 %iv, i64 %a)
  %load = load i64, ptr %base
  %varying = call i64 @llvm.umax.i64(i64 %load, i64 %a)
  %product = mul i64 %iv, %umax
  %next = add i64 %iv, %smin
  br i1 %choose, label %loop, label %exit
exit:
  ret i64 %product
}
