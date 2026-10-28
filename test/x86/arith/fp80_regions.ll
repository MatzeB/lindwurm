target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

; Reuse shared nodes; no rounding to binary64 is valid between the adds.
define double @region_shared(double %x) uwtable {
  %a = fpext double %x to x86_fp80
  %shared = fadd x86_fp80 %a, 0xK3FFF8000000000000000
  %b = fsub x86_fp80 %shared, %a
  %c = fmul x86_fp80 %shared, %b
  %d = fdiv x86_fp80 %c, %shared
  %result = fptrunc x86_fp80 %d to double
  ret double %result
}

; A block argument stays resident around the back edge. The exit must drop
; exactly one mirror, even when layout requires a separate edge trampoline.
define double @region_loop(double %x, i32 %count) uwtable {
entry:
  %a = fpext double %x to x86_fp80
  br label %loop
loop:
  %value = phi x86_fp80 [%a, %entry], [%next, %loop]
  %index = phi i32 [0, %entry], [%inc, %loop]
  %next = fadd x86_fp80 %value, 0xK3FFF8000000000000000
  %inc = add i32 %index, 1
  %done = icmp eq i32 %inc, %count
  br i1 %done, label %exit, label %loop
exit:
  %difference = fsub x86_fp80 %next, %a
  %result = fptrunc x86_fp80 %difference to double
  ret double %result
}

declare i1 @region_empty()
define double @region_call(double %x) uwtable {
  %a = fpext double %x to x86_fp80
  %b = fadd x86_fp80 %a, 0xK3FFF8000000000000000
  %c = fsub x86_fp80 %b, %a
  %empty = call i1 @region_empty()
  %d = fdiv x86_fp80 %b, %b
  %sum = fadd x86_fp80 %c, %d
  %result = fptrunc x86_fp80 %sum to double
  %checked = select i1 %empty, double %result, double -1.0
  ret double %checked
}

; Both sides provide the same phi, with no edge reloads.
define double @region_join(double %x, i1 %choose) uwtable {
entry:
  %a = fpext double %x to x86_fp80
  br i1 %choose, label %yes, label %no
yes:
  %plus = fadd x86_fp80 %a, 0xK3FFF8000000000000000
  br label %join
no:
  %minus = fsub x86_fp80 %a, 0xK3FFF8000000000000000
  br label %join
join:
  %value = phi x86_fp80 [%plus, %yes], [%minus, %no]
  %d = fsub x86_fp80 %value, %a
  %r = fptrunc x86_fp80 %d to double
  ret double %r
}

; An early call on the exit ends the region on just that CFG edge.
define i1 @region_edge(double %x, i32 %count, ptr %out) uwtable {
entry:
  %a = fpext double %x to x86_fp80
  br label %loop
loop:
  %value = phi x86_fp80 [%a, %entry], [%next, %loop]
  %index = phi i32 [0, %entry], [%inc, %loop]
  %next = fadd x86_fp80 %value, 0xK3FFF8000000000000000
  store volatile x86_fp80 %next, ptr %out, align 1
  %inc = add i32 %index, 1
  %done = icmp eq i32 %inc, %count
  br i1 %done, label %exit, label %loop
exit:
  %empty = call i1 @region_empty()
  ret i1 %empty
}
