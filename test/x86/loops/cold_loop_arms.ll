target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare double @recover(double)
declare double @observe(double)

; A pair of rare NaN arms belongs to the inner loop. Rotating them along
; with its hot members used to put the pixel setup behind a taken jump.
define double @cold_loop_arms(double %seed, i32 %n) #0 {
entry:
  br label %pixel
pixel:
  %i = phi i32 [ 0, %entry ], [ %next_i, %pixel_done ]
  %total = phi double [ 0.0, %entry ], [ %sum, %pixel_done ]
  %column = sitofp i32 %i to double
  %start = fadd double %seed, %column
  br label %inner
inner:
  %z = phi double [ %start, %pixel ], [ %next_z, %retry ]
  %attempt = phi i32 [ 0, %pixel ], [ %next_attempt, %retry ]
  %square = fmul double %z, %z
  %bad = fcmp uno double %square, 0.0
  br i1 %bad, label %cold_first, label %normal
cold_first:
  %bad_again = fcmp uno double %z, 0.0
  br i1 %bad_again, label %cold_recover, label %normal
cold_recover:
  %fixed = call double @recover(double %z)
  br label %normal
normal:
  %value = phi double [ %square, %inner ], [ %square, %cold_first ], [ %fixed, %cold_recover ]
  %magnitude = call double @observe(double %value)
  %small = fcmp olt double %magnitude, 2.0
  br i1 %small, label %check_attempt, label %pixel_done
check_attempt:
  %more = icmp ult i32 %attempt, 9
  br i1 %more, label %retry, label %pixel_done
retry:
  %next_attempt = add i32 %attempt, 1
  %next_z = fadd double %value, 1.0
  br label %inner
pixel_done:
  %sum = fadd double %total, %value
  %next_i = add i32 %i, 1
  %again = icmp ult i32 %next_i, %n
  br i1 %again, label %pixel, label %done
done:
  ret double %sum
}

; A cold recovery call alone does not qualify the loop for outlining.
define double @cold_loop_no_hot_call(double %seed, i32 %n) #0 {
entry:
  br label %pixel
pixel:
  %i = phi i32 [ 0, %entry ], [ %next_i, %pixel_done ]
  %total = phi double [ 0.0, %entry ], [ %sum, %pixel_done ]
  %column = sitofp i32 %i to double
  %start = fadd double %seed, %column
  br label %inner
inner:
  %z = phi double [ %start, %pixel ], [ %next_z, %retry ]
  %attempt = phi i32 [ 0, %pixel ], [ %next_attempt, %retry ]
  %square = fmul double %z, %z
  %bad = fcmp uno double %square, 0.0
  br i1 %bad, label %cold_first, label %normal
cold_first:
  %bad_again = fcmp uno double %z, 0.0
  br i1 %bad_again, label %cold_recover, label %normal
cold_recover:
  %fixed = call double @recover(double %z)
  br label %normal
normal:
  %value = phi double [ %square, %inner ], [ %square, %cold_first ], [ %fixed, %cold_recover ]
  %small = fcmp olt double %value, 2.0
  br i1 %small, label %check_attempt, label %pixel_done
check_attempt:
  %more = icmp ult i32 %attempt, 9
  br i1 %more, label %retry, label %pixel_done
retry:
  %next_attempt = add i32 %attempt, 1
  %next_z = fadd double %value, 1.0
  br label %inner
pixel_done:
  %sum = fadd double %total, %value
  %next_i = add i32 %i, 1
  %again = icmp ult i32 %next_i, %n
  br i1 %again, label %pixel, label %done
done:
  ret double %sum
}

attributes #0 = { "target-features"="+avx" }
