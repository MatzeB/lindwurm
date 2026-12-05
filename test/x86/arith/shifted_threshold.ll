target triple = "x86_64-unknown-linux-gnu"

define i32 @threshold(i64 %n) {
  %under11 = icmp ult i64 %n, 100000000000
  br i1 %under11, label %short, label %next
next:
  %over12 = icmp uge i64 %n, 1000000000000
  br i1 %over12, label %long, label %medium
short:
  ret i32 11
medium:
  ret i32 12
long:
  ret i32 13
}

define i32 @threshold_unaligned(i64 %n) {
  %under = icmp ult i64 %n, 100000000001
  br i1 %under, label %short, label %long
short:
  ret i32 11
long:
  ret i32 12
}

define i32 @threshold_in_memory(ptr %p) {
  %n = load i64, ptr %p, align 8
  %under = icmp ult i64 %n, 100000000000
  br i1 %under, label %short, label %long
short:
  ret i32 11
long:
  ret i32 12
}
