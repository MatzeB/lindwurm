target datalayout = "e-m:e-i8:8:32-i16:16:32-i64:64-i128:128-n32:64-S128-Fn32"
target triple = "aarch64-unknown-linux-gnu"

; Masks of more than sixteen lanes, from compares of loaded lanes: whether
; any or all are set, their parity, their bits packed into an integer and
; the count of those bits, against their llc copies.

define i32 @any32(ptr %a, ptr %b) {
  %x = load <32 x i8>, ptr %a
  %y = load <32 x i8>, ptr %b
  %m = icmp ult <32 x i8> %x, %y
  %bits = bitcast <32 x i1> %m to i32
  %any = icmp ne i32 %bits, 0
  %r = zext i1 %any to i32
  ret i32 %r
}

define i32 @any32_words(ptr %a, ptr %b) {
  %x = load <32 x i32>, ptr %a
  %y = load <32 x i32>, ptr %b
  %m = icmp slt <32 x i32> %x, %y
  %n = icmp ne <32 x i32> %x, zeroinitializer
  %both = and <32 x i1> %m, %n
  %bits = bitcast <32 x i1> %both to i32
  %any = icmp ne i32 %bits, 0
  %r = zext i1 %any to i32
  ret i32 %r
}

define i32 @none64(ptr %a, ptr %b) {
  %x = load <64 x i8>, ptr %a
  %y = load <64 x i8>, ptr %b
  %m = icmp eq <64 x i8> %x, %y
  %bits = bitcast <64 x i1> %m to i64
  %none = icmp eq i64 %bits, 0
  %r = zext i1 %none to i32
  ret i32 %r
}

define i32 @all32(ptr %a, ptr %b) {
  %x = load <32 x i8>, ptr %a
  %y = load <32 x i8>, ptr %b
  %m = icmp ule <32 x i8> %x, %y
  %all = call i1 @llvm.vector.reduce.and.v32i1(<32 x i1> %m)
  %r = zext i1 %all to i32
  ret i32 %r
}

define i32 @parity32(ptr %a, ptr %b) {
  %x = load <32 x i8>, ptr %a
  %y = load <32 x i8>, ptr %b
  %m = icmp ugt <32 x i8> %x, %y
  %odd = call i1 @llvm.vector.reduce.xor.v32i1(<32 x i1> %m)
  %r = zext i1 %odd to i32
  ret i32 %r
}

define i32 @bits32(ptr %a, ptr %b) {
  %x = load <32 x i8>, ptr %a
  %y = load <32 x i8>, ptr %b
  %m = icmp sgt <32 x i8> %x, %y
  %bits = bitcast <32 x i1> %m to i32
  ret i32 %bits
}

define i64 @bits64(ptr %a, ptr %b) {
  %x = load <64 x i8>, ptr %a
  %y = load <64 x i8>, ptr %b
  %m = icmp ult <64 x i8> %x, %y
  %bits = bitcast <64 x i1> %m to i64
  ret i64 %bits
}

define i64 @bits33(ptr %a, ptr %b) {
  %x = load <33 x i8>, ptr %a
  %y = load <33 x i8>, ptr %b
  %m = icmp ult <33 x i8> %x, %y
  %bits = bitcast <33 x i1> %m to i33
  %wide = zext i33 %bits to i64
  ret i64 %wide
}

define i64 @bits40(ptr %a, ptr %b) {
  %x = load <40 x i8>, ptr %a
  %y = load <40 x i8>, ptr %b
  %m = icmp ult <40 x i8> %x, %y
  %bits = bitcast <40 x i1> %m to i40
  %wide = zext i40 %bits to i64
  ret i64 %wide
}

define i64 @bits48(ptr %a, ptr %b) {
  %x = load <48 x i8>, ptr %a
  %y = load <48 x i8>, ptr %b
  %m = icmp ult <48 x i8> %x, %y
  %bits = bitcast <48 x i1> %m to i48
  %wide = zext i48 %bits to i64
  ret i64 %wide
}

define i64 @bits63(ptr %a, ptr %b) {
  %x = load <63 x i8>, ptr %a
  %y = load <63 x i8>, ptr %b
  %m = icmp ult <63 x i8> %x, %y
  %bits = bitcast <63 x i1> %m to i63
  %wide = zext i63 %bits to i64
  ret i64 %wide
}

define i32 @count20(ptr %a, ptr %b) {
  %x = load <20 x i8>, ptr %a
  %y = load <20 x i8>, ptr %b
  %m = icmp ult <20 x i8> %x, %y
  %bits = bitcast <20 x i1> %m to i20
  %c = call i20 @llvm.ctpop.i20(i20 %bits)
  %r = zext i20 %c to i32
  ret i32 %r
}

declare i1 @llvm.vector.reduce.and.v32i1(<32 x i1>)
declare i1 @llvm.vector.reduce.xor.v32i1(<32 x i1>)
declare i20 @llvm.ctpop.i20(i20)
