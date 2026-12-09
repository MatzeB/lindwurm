target triple = "x86_64-unknown-linux-gnu"

@failure0 = private unnamed_addr constant [14 x i8] c"RDRAND status\00"

declare {i16, i32} @llvm.x86.rdrand.16()
declare {i32, i32} @llvm.x86.rdrand.32()
declare {i64, i32} @llvm.x86.rdrand.64()

define i1 @random16() "target-features"="+rdrnd" {
  %pair = call {i16, i32} @llvm.x86.rdrand.16()
  %random = extractvalue {i16, i32} %pair, 0
  %status = extractvalue {i16, i32} %pair, 1
  %success = icmp eq i32 %status, 1
  %failure = icmp eq i32 %status, 0
  %zero = icmp eq i16 %random, 0
  %failed_cleanly = and i1 %failure, %zero
  %valid = or i1 %success, %failed_cleanly
  ret i1 %valid
}


define i1 @random32() "target-features"="+rdrnd" {
  %pair = call {i32, i32} @llvm.x86.rdrand.32()
  %random = extractvalue {i32, i32} %pair, 0
  %status = extractvalue {i32, i32} %pair, 1
  %success = icmp eq i32 %status, 1
  %failure = icmp eq i32 %status, 0
  %zero = icmp eq i32 %random, 0
  %failed_cleanly = and i1 %failure, %zero
  %valid = or i1 %success, %failed_cleanly
  ret i1 %valid
}


define i1 @random64() "target-features"="+rdrnd" {
  %pair = call {i64, i32} @llvm.x86.rdrand.64()
  %random = extractvalue {i64, i32} %pair, 0
  %status = extractvalue {i64, i32} %pair, 1
  %success = icmp eq i32 %status, 1
  %failure = icmp eq i32 %status, 0
  %zero = icmp eq i64 %random, 0
  %failed_cleanly = and i1 %failure, %zero
  %valid = or i1 %success, %failed_cleanly
  ret i1 %valid
}


declare i32 @puts(ptr)

define internal i32 @check(i1 %bad, ptr %message) {
  br i1 %bad, label %fail, label %pass
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %a = call i1 @random16()
  %b = call i1 @random32()
  %c = call i1 @random64()
  %ab = and i1 %a, %b
  %all = and i1 %ab, %c
  %bad = xor i1 %all, true
  %result = call i32 @check(i1 %bad, ptr @failure0)
  ret i32 %result
}
