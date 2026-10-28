target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@failures = internal global i32 0
@name = private constant [12 x i8] c"fp80.region\00"
declare i32 @puts(ptr)
declare double @region_shared(double)
declare double @region_loop(double, i32)
declare i1 @region_edge(double, i32, ptr)
declare double @region_call(double)
declare double @region_join(double, i1)

define i1 @region_empty() noinline {
  %buffer = alloca [512 x i8], align 16
  call void asm sideeffect "fxsave ($0)", "r,~{memory}"(ptr %buffer)
  %tagp = getelementptr i8, ptr %buffer, i64 4
  %tag = load i8, ptr %tagp
  %empty = icmp eq i8 %tag, 0
  ret i1 %empty
}
define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %bad
bad:
  %unused = call i32 @puts(ptr @name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define i32 @main() {
  %slot = alloca x86_fp80, align 16
  br label %loop
loop:
  %index = phi i32 [0, %0], [%inc, %loop]
  %shared = call double @region_shared(double 0x43E0000000000000)
  %sharedok = fcmp oeq double %shared, 1.0
  call void @check(i1 %sharedok)
  %sum = call double @region_loop(double 0x43E0000000000000, i32 100)
  %sumok = fcmp oeq double %sum, 100.0
  call void @check(i1 %sumok)
  %edge = call i1 @region_edge(double 0x43E0000000000000, i32 100, ptr %slot)
  call void @check(i1 %edge)
  %edgevalue = load x86_fp80, ptr %slot
  %edgeok = fcmp oeq x86_fp80 %edgevalue, 0xK403E8000000000000064
  call void @check(i1 %edgeok)
  %call = call double @region_call(double 0x43E0000000000000)
  %callok = fcmp oeq double %call, 2.0
  call void @check(i1 %callok)
  %yes = call double @region_join(double 0x43D0000000000000, i1 true)
  %yesok = fcmp oeq double %yes, 1.0
  call void @check(i1 %yesok)
  %no = call double @region_join(double 0x43D0000000000000, i1 false)
  %nook = fcmp oeq double %no, -1.0
  call void @check(i1 %nook)
  %empty = call i1 @region_empty()
  call void @check(i1 %empty)
  %inc = add i32 %index, 1
  %done = icmp eq i32 %inc, 100
  br i1 %done, label %exit, label %loop
exit:
  %failures = load i32, ptr @failures
  ret i32 %failures
}
