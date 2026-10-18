define double @unsigned(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [1, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = uitofp i8 %iv to double
  %sum.next = fadd double %sum, %converted
  %next = add i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

define float @signed(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [-4, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi float [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i8 %iv to float
  %sum.next = fadd float %sum, %converted
  %next = add i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret float %sum.next
}

define double @decrement(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [4, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i8 %iv to double
  %sum.next = fadd double %sum, %converted
  %next = sub i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

define double @unsigned_decrement(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [8, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = uitofp i8 %iv to double
  %sum.next = fadd double %sum, %converted
  %next = sub i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

define float @commuted(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [-4, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi float [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i8 %iv to float
  %sum.next = fadd float %sum, %converted
  %next = add i8 1, %iv
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret float %sum.next
}

define double @flag_proof(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [124, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i8 %iv to double
  %sum.next = fadd double %sum, %converted
  %next = add nsw i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

define double @signed_wrap(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [124, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i8 %iv to double
  %sum.next = fadd double %sum, %converted
  %next = add i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

define double @unsigned_wrap(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [252, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = uitofp i8 %iv to double
  %sum.next = fadd double %sum, %converted
  %next = add i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

define float @too_wide(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i32 [0, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi float [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i32 %iv to float
  %sum.next = fadd float %sum, %converted
  %next = add i32 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret float %sum.next
}

define double @negative_step(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [4, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i8 %iv to double
  %sum.next = fadd double %sum, %converted
  %next = add i8 %iv, -1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

define double @strict(i8 %n) #0 {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i8 %iv to double
  %sum.next = fadd double %sum, %converted
  %next = add i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

define half @half(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi half [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i8 %iv to half
  %sum.next = fadd half %sum, %converted
  %next = add i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret half %sum.next
}

define x86_fp80 @extended(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i64 [18446744073709551608, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi x86_fp80 [0xK00000000000000000000, %entry], [%sum.next, %loop]
  %converted = uitofp i64 %iv to x86_fp80
  %sum.next = fadd x86_fp80 %sum, %converted
  %next = add i64 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret x86_fp80 %sum.next
}

define fp128 @quad(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i64 [18446744073709551608, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi fp128 [0xL00000000000000000000000000000000, %entry], [%sum.next, %loop]
  %converted = uitofp i64 %iv to fp128
  %sum.next = fadd fp128 %sum, %converted
  %next = add i64 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret fp128 %sum.next
}

define double @two_casts(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = sitofp i8 %iv to double
  %two = sitofp i8 %iv to double
  %twice = fadd double %converted, %two
  %sum.next = fadd double %sum, %twice
  %next = add i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

define double @after_loop(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [0, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %next = add i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:
  %converted = sitofp i8 %iv to double
  ret double %converted
}

define double @unsigned_flag_proof(i8 %n) {
entry:
  %masked = and i8 %n, 7
  %limit = add i8 %masked, 1
  br label %loop
loop:
  %iv = phi i8 [252, %entry], [%next, %loop]
  %count = phi i8 [0, %entry], [%count.next, %loop]
  %sum = phi double [0.0, %entry], [%sum.next, %loop]
  %converted = uitofp i8 %iv to double
  %sum.next = fadd double %sum, %converted
  %next = add nuw i8 %iv, 1
  %count.next = add i8 %count, 1
  %stop = icmp eq i8 %count.next, %limit
  br i1 %stop, label %exit, label %loop
exit:

  ret double %sum.next
}

attributes #0 = { strictfp }
