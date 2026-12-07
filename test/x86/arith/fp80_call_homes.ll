target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define double @call_homes(ptr %left, ptr %right, ptr %observed) {
  %a = call x86_fp80 @read_extended(ptr %left)
  %b = call x86_fp80 @read_extended(ptr %right)
  %quotient = fdiv x86_fp80 %a, %b
  store x86_fp80 %a, ptr %observed, align 16
  %result = fptrunc x86_fp80 %quotient to double
  ret double %result
}

define i64 @opaque_call_home(ptr %source) {
  %value = call x86_fp80 @read_extended(ptr %source)
  %bits = bitcast x86_fp80 %value to i80
  %low = trunc i80 %bits to i64
  ret i64 %low
}
declare x86_fp80 @read_extended(ptr)

define x86_fp80 @literal_zero() {
  ret x86_fp80 0xK00000000000000000000
}

define x86_fp80 @literal_one() {
  ret x86_fp80 0xK3FFF8000000000000000
}

define x86_fp80 @literal_negative_zero() {
  ret x86_fp80 0xK80000000000000000000
}

define x86_fp80 @literal_single() {
  ret x86_fp80 0xK4000A000000000000000
}

define x86_fp80 @literal_double() {
  ret x86_fp80 0xK3FFF8000000000800000
}

define void @literal_store(ptr %destination) {
  store x86_fp80 0xK3FFF8000000000000001, ptr %destination, align 16
  ret void
}
