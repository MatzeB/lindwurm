target triple = "x86_64-unknown-linux-gnu"
declare {i8, i64} @llvm.x86.addcarry.64(i8, i64, i64)
declare {i8, i32} @llvm.x86.subborrow.32(i8, i32, i32)
define i64 @add_chain(i64 %a, i64 %b, i64 %c, i64 %d, ptr %out) {
  %s = call {i8, i64} @llvm.x86.addcarry.64(i8 0, i64 %a, i64 %b)
  %low = extractvalue {i8, i64} %s, 1
  store i64 %low, ptr %out
  %carry = extractvalue {i8, i64} %s, 0
  %s2 = call {i8, i64} @llvm.x86.addcarry.64(i8 %carry, i64 %c, i64 %d)
  %high = extractvalue {i8, i64} %s2, 1
  ret i64 %high
}
define i32 @sub_chain(i8 %initial, i32 %a, i32 %b, i32 %c, i32 %d, ptr %out) {
  %s = call {i8, i32} @llvm.x86.subborrow.32(i8 %initial, i32 %a, i32 %b)
  %low = extractvalue {i8, i32} %s, 1
  store i32 %low, ptr %out
  %carry = extractvalue {i8, i32} %s, 0
  %s2 = call {i8, i32} @llvm.x86.subborrow.32(i8 %carry, i32 %c, i32 %d)
  %high = extractvalue {i8, i32} %s2, 1
  ret i32 %high
}
declare i64 @uses_low(i64)
define i64 @add_across_call(i64 %a, i64 %b, i64 %d) {
  %s = call {i8, i64} @llvm.x86.addcarry.64(i8 0, i64 %a, i64 %b)
  %low = extractvalue {i8, i64} %s, 1
  %c = call i64 @uses_low(i64 %low)
  %carry = extractvalue {i8, i64} %s, 0
  %s2 = call {i8, i64} @llvm.x86.addcarry.64(i8 %carry, i64 %c, i64 %d)
  %high = extractvalue {i8, i64} %s2, 1
  ret i64 %high
}
define i64 @long_chain_call(i64 %a, i64 %b, i64 %c, i64 %d) {
  %s = call {i8, i64} @llvm.x86.addcarry.64(i8 0, i64 %a, i64 %b)
  %carry = extractvalue {i8, i64} %s, 0
  %s2 = call {i8, i64} @llvm.x86.addcarry.64(i8 %carry, i64 %c, i64 %d)
  %mid = extractvalue {i8, i64} %s2, 1
  %next = call i64 @uses_low(i64 %mid)
  %c2 = extractvalue {i8, i64} %s2, 0
  %s3 = call {i8, i64} @llvm.x86.addcarry.64(i8 %c2, i64 %next, i64 %b)
  %high = extractvalue {i8, i64} %s3, 1
  ret i64 %high
}

declare {i8, i32} @llvm.x86.addcarry.32(i8, i32, i32)
declare {i8, i64} @llvm.x86.subborrow.64(i8, i64, i64)

define i32 @add_chain32(i32 %a, i32 %b, i32 %c, i32 %d, ptr %out) {
  %s = call {i8, i32} @llvm.x86.addcarry.32(i8 0, i32 %a, i32 %b)
  %low = extractvalue {i8, i32} %s, 1
  store i32 %low, ptr %out, align 4
  %carry = extractvalue {i8, i32} %s, 0
  %s2 = call {i8, i32} @llvm.x86.addcarry.32(i8 %carry, i32 %c, i32 %d)
  %high = extractvalue {i8, i32} %s2, 1
  ret i32 %high
}

define {i8, i64} @borrow64(i8 %carry, i64 %a, i64 %b) {
  %s = call {i8, i64} @llvm.x86.subborrow.64(i8 %carry, i64 %a, i64 %b)
  ret {i8, i64} %s
}
