target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-p:64:64-i64:64-n8:16:32:64-S128"
declare void @poll()
define i32 @field_loop(ptr %p, i64 %n, ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i32 [0, %entry], [%added, %loop]
  %addr = getelementptr i64, ptr %p, i64 %i
  %v = load volatile i64, ptr %addr, align 8
  %shifted = lshr i64 %v, 30
  %field = trunc i64 %shifted to i32
  %low = trunc i64 %v to i32
  %masked = and i32 %low, 1073741823
  %subtotal = add i32 %sum, %masked
  %added = add i32 %subtotal, %field
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %done
done:
  ret i32 %added
}
define i32 @signed_field_loop(ptr %p, i64 %n, ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i32 [0, %entry], [%added, %loop]
  %addr = getelementptr i64, ptr %p, i64 %i
  %v = load volatile i64, ptr %addr, align 8
  %shifted = ashr i64 %v, 30
  %field = trunc i64 %shifted to i32
  %low = trunc i64 %v to i32
  %masked = and i32 %low, 1073741823
  %subtotal = add i32 %sum, %masked
  %added = add i32 %subtotal, %field
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %done
done:
  ret i32 %added
}
define i32 @keep_call_loop(ptr %p, i64 %n, ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i32 [0, %entry], [%added, %loop]
  %addr = getelementptr i64, ptr %p, i64 %i
  %v = load volatile i64, ptr %addr, align 8
  %shifted = lshr i64 %v, 30
  %field = trunc i64 %shifted to i32
  %low = trunc i64 %v to i32
  %masked = and i32 %low, 1073741823
  %subtotal = add i32 %sum, %masked
  %added = add i32 %subtotal, %field
  call void @poll()
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %done
done:
  ret i32 %added
}
define i32 @keep_shared_shift(ptr %p, i64 %n, ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i32 [0, %entry], [%added, %loop]
  %addr = getelementptr i64, ptr %p, i64 %i
  %v = load volatile i64, ptr %addr, align 8
  %shifted = lshr i64 %v, 30
  %field = trunc i64 %shifted to i32
  %low = trunc i64 %v to i32
  %masked = and i32 %low, 1073741823
  %subtotal = add i32 %sum, %masked
  %added = add i32 %subtotal, %field
  store volatile i64 %shifted, ptr %out, align 8
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %done
done:
  ret i32 %added
}
define i32 @keep_overrun(ptr %p, i64 %n, ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i32 [0, %entry], [%added, %loop]
  %addr = getelementptr i64, ptr %p, i64 %i
  %v = load volatile i64, ptr %addr, align 8
  %shifted = lshr i64 %v, 33
  %field = trunc i64 %shifted to i32
  %low = trunc i64 %v to i32
  %masked = and i32 %low, 1073741823
  %subtotal = add i32 %sum, %masked
  %added = add i32 %subtotal, %field
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %done
done:
  ret i32 %added
}
define i32 @keep_without_bmi(ptr %p, i64 %n, ptr %out) #1 {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i32 [0, %entry], [%added, %loop]
  %addr = getelementptr i64, ptr %p, i64 %i
  %v = load volatile i64, ptr %addr, align 8
  %shifted = lshr i64 %v, 30
  %field = trunc i64 %shifted to i32
  %low = trunc i64 %v to i32
  %masked = and i32 %low, 1073741823
  %subtotal = add i32 %sum, %masked
  %added = add i32 %subtotal, %field
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %done
done:
  ret i32 %added
}
define i32 @keep_outside_loop(i64 %v) #0 {
  %shifted = lshr i64 %v, 30
  %field = trunc i64 %shifted to i32
  ret i32 %field
}
attributes #0 = { "target-cpu"="znver4" }
attributes #1 = { "target-cpu"="znver4" "target-features"="-bmi" }

define i32 @keep_single_shift(ptr %p, i64 %n, ptr %out) #0 {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i32 [0, %entry], [%added, %loop]
  %addr = getelementptr i64, ptr %p, i64 %i
  %v = load volatile i64, ptr %addr, align 8
  %shifted = lshr i64 %v, 30
  %field = trunc i64 %shifted to i32
  %added = add i32 %sum, %field
  %next = add i64 %i, 1
  %again = icmp ult i64 %next, %n
  br i1 %again, label %loop, label %done
done:
  ret i32 %added
}
