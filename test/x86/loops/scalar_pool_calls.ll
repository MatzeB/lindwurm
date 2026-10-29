target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

declare double @touch(double)
declare float @touch_float(float)
@shared_quotient = internal global double 0.0

; The shared divisor is read in two different loops. Calls destroy the XMM
; bank in both scopes. Fold both reads, retaining the row value across calls.
define double @pool_calls(i32 %n) #0 {
entry:
  br label %outer
outer:
  %i = phi i32 [ 1, %entry ], [ %next_i, %row_done ]
  %total = phi double [ 0.0, %entry ], [ %sum, %row_done ]
  %row = sitofp i32 %i to double
  %scaled = fdiv double %row, 8.0
  br label %inner
inner:
  %j = phi i32 [ 1, %outer ], [ %next_j, %inner ]
  %acc = phi double [ %total, %outer ], [ %sum, %inner ]
  %column = sitofp i32 %j to double
  %point = fadd double %scaled, %column
  %part = fdiv double %point, 8.0
  %value = call double @touch(double %part)
  %sum = fadd double %acc, %value
  %next_j = add i32 %j, 1
  %more = icmp ult i32 %j, 2
  br i1 %more, label %inner, label %row_done
row_done:
  %next_i = add i32 %i, 1
  %again = icmp ult i32 %i, %n
  br i1 %again, label %outer, label %done
done:
  ret double %sum
}

define float @pool_calls_float(i32 %n) #0 {
entry:
  br label %outer
outer:
  %i = phi i32 [ 1, %entry ], [ %next_i, %row_done ]
  %total = phi float [ 0.0, %entry ], [ %sum, %row_done ]
  %row = sitofp i32 %i to float
  %scaled = fdiv float %row, 8.0
  br label %inner
inner:
  %j = phi i32 [ 1, %outer ], [ %next_j, %inner ]
  %acc = phi float [ %total, %outer ], [ %sum, %inner ]
  %column = sitofp i32 %j to float
  %point = fadd float %scaled, %column
  %part = fdiv float %point, 8.0
  %value = call float @touch_float(float %part)
  %sum = fadd float %acc, %value
  %next_j = add i32 %j, 1
  %more = icmp ult i32 %j, 2
  br i1 %more, label %inner, label %row_done
row_done:
  %next_i = add i32 %i, 1
  %again = icmp ult i32 %i, %n
  br i1 %again, label %outer, label %done
done:
  ret float %sum
}

; No clobber in the loop: leave the hoisted constant in its register.
define double @pool_no_calls(i32 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 1, %entry ], [ %next, %body ]
  %acc = phi double [ 0.0, %entry ], [ %sum, %body ]
  %number = sitofp i32 %i to double
  %part = fdiv double %number, 8.0
  br label %body
body:
  %scaled = fdiv double %part, 8.0
  %sum = fadd double %acc, %scaled
  %next = add i32 %i, 1
  %more = icmp ult i32 %i, %n
  br i1 %more, label %loop, label %done
done:
  ret double %sum
}

; A constant reused within a block stays shared even in a clobbering loop.
define double @pool_shared(i32 %n) #0 {
entry:
  br label %loop
loop:
  %i = phi i32 [ 1, %entry ], [ %next, %loop ]
  %acc = phi double [ 0.0, %entry ], [ %sum, %loop ]
  %number = sitofp i32 %i to double
  %part = fdiv double %number, 8.0
  %other = fadd double %part, 8.0
  %value = call double @touch(double %other)
  %sum = fadd double %acc, %value
  %next = add i32 %i, 1
  %more = icmp ult i32 %i, %n
  br i1 %more, label %loop, label %done
done:
  ret double %sum
}

; The left operand of subtraction has no memory form. Do not partially fold
; the other reader and leave the original materialization live as well.
define double @pool_left_sub(i32 %n) #0 {
entry:
  br label %outer
outer:
  %i = phi i32 [ 1, %entry ], [ %next, %inner ]
  %acc = phi double [ 0.0, %entry ], [ %sum, %inner ]
  %number = sitofp i32 %i to double
  %part = fdiv double %number, 8.0
  store volatile double %part, ptr @shared_quotient
  br label %inner
inner:
  %other = fsub double 8.0, %part
  %value = call double @touch(double %other)
  %sum = fadd double %acc, %value
  %next = add i32 %i, 1
  %more = icmp ult i32 %i, %n
  br i1 %more, label %outer, label %done
done:
  ret double %sum
}

; A sole local reader folds even without a loop or call.
define double @pool_local(double %x) #0 {
  %result = fdiv double %x, 8.0
  ret double %result
}

; Exercise the legacy SSE forms too.
define double @pool_sse(i32 %n) #1 {
entry:
  br label %outer
outer:
  %i = phi i32 [ 1, %entry ], [ %next_i, %row_done ]
  %total = phi double [ 0.0, %entry ], [ %sum, %row_done ]
  %row = sitofp i32 %i to double
  %scaled = fdiv double %row, 8.0
  br label %inner
inner:
  %j = phi i32 [ 1, %outer ], [ %next_j, %inner ]
  %acc = phi double [ %total, %outer ], [ %sum, %inner ]
  %column = sitofp i32 %j to double
  %point = fadd double %scaled, %column
  %part = fdiv double %point, 8.0
  %value = call double @touch(double %part)
  %sum = fadd double %acc, %value
  %next_j = add i32 %j, 1
  %more = icmp ult i32 %j, 2
  br i1 %more, label %inner, label %row_done
row_done:
  %next_i = add i32 %i, 1
  %again = icmp ult i32 %i, %n
  br i1 %again, label %outer, label %done
done:
  ret double %sum
}


attributes #0 = { "target-features"="+avx" }
attributes #1 = { "target-features"="-avx" }
