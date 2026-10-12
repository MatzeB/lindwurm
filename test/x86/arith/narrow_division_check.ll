; Sums every function of narrow_division.ll over all inputs of its width
; and prints the sums, for comparison with llc's build.

@format = private constant [5 x i8] c"%ld\0A\00"
declare i32 @printf(ptr, ...)
declare i8 @sdiv8_3(ptr)
declare i8 @srem8_3(ptr)
declare i8 @sdiv8_5(ptr)
declare i8 @srem8_5(ptr)
declare i8 @sdiv8_7(ptr)
declare i8 @srem8_7(ptr)
declare i8 @sdiv8_10(ptr)
declare i8 @srem8_10(ptr)
declare i8 @sdiv8_100(ptr)
declare i8 @srem8_100(ptr)
declare i8 @sdiv8_m3(ptr)
declare i8 @srem8_m3(ptr)
declare i8 @sdiv8_m7(ptr)
declare i8 @srem8_m7(ptr)
declare i8 @sdiv8_127(ptr)
declare i8 @srem8_127(ptr)
declare i8 @sdiv8_m127(ptr)
declare i8 @srem8_m127(ptr)
declare i16 @sdiv16_3(ptr)
declare i16 @srem16_3(ptr)
declare i16 @sdiv16_7(ptr)
declare i16 @srem16_7(ptr)
declare i16 @sdiv16_10(ptr)
declare i16 @srem16_10(ptr)
declare i16 @sdiv16_255(ptr)
declare i16 @srem16_255(ptr)
declare i16 @sdiv16_1000(ptr)
declare i16 @srem16_1000(ptr)
declare i16 @sdiv16_m5(ptr)
declare i16 @srem16_m5(ptr)
declare i16 @sdiv16_m7(ptr)
declare i16 @srem16_m7(ptr)
declare i16 @sdiv16_32767(ptr)
declare i16 @srem16_32767(ptr)

define void @sum8(ptr %f) {
entry:
  %slot = alloca i8
  br label %loop
loop:
  %i = phi i32 [ -128, %entry ], [ %i.next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %s.next, %loop ]
  %b = trunc i32 %i to i8
  store i8 %b, ptr %slot
  %r = call i8 %f(ptr %slot)
  %w = sext i8 %r to i64
  %k = sext i32 %i to i64
  %t = mul i64 %w, %k
  %s.next = add i64 %s, %t
  %i.next = add i32 %i, 1
  %more = icmp slt i32 %i.next, 128
  br i1 %more, label %loop, label %done
done:
  %x = call i32 (ptr, ...) @printf(ptr @format, i64 %s.next)
  ret void
}

define void @sum16(ptr %f) {
entry:
  %slot = alloca i16
  br label %loop
loop:
  %i = phi i32 [ -32768, %entry ], [ %i.next, %loop ]
  %s = phi i64 [ 0, %entry ], [ %s.next, %loop ]
  %b = trunc i32 %i to i16
  store i16 %b, ptr %slot
  %r = call i16 %f(ptr %slot)
  %w = sext i16 %r to i64
  %k = sext i32 %i to i64
  %t = mul i64 %w, %k
  %s.next = add i64 %s, %t
  %i.next = add i32 %i, 1
  %more = icmp slt i32 %i.next, 32768
  br i1 %more, label %loop, label %done
done:
  %x = call i32 (ptr, ...) @printf(ptr @format, i64 %s.next)
  ret void
}

define i32 @main() {
  call void @sum8(ptr @sdiv8_3)
  call void @sum8(ptr @srem8_3)
  call void @sum8(ptr @sdiv8_5)
  call void @sum8(ptr @srem8_5)
  call void @sum8(ptr @sdiv8_7)
  call void @sum8(ptr @srem8_7)
  call void @sum8(ptr @sdiv8_10)
  call void @sum8(ptr @srem8_10)
  call void @sum8(ptr @sdiv8_100)
  call void @sum8(ptr @srem8_100)
  call void @sum8(ptr @sdiv8_m3)
  call void @sum8(ptr @srem8_m3)
  call void @sum8(ptr @sdiv8_m7)
  call void @sum8(ptr @srem8_m7)
  call void @sum8(ptr @sdiv8_127)
  call void @sum8(ptr @srem8_127)
  call void @sum8(ptr @sdiv8_m127)
  call void @sum8(ptr @srem8_m127)
  call void @sum16(ptr @sdiv16_3)
  call void @sum16(ptr @srem16_3)
  call void @sum16(ptr @sdiv16_7)
  call void @sum16(ptr @srem16_7)
  call void @sum16(ptr @sdiv16_10)
  call void @sum16(ptr @srem16_10)
  call void @sum16(ptr @sdiv16_255)
  call void @sum16(ptr @srem16_255)
  call void @sum16(ptr @sdiv16_1000)
  call void @sum16(ptr @srem16_1000)
  call void @sum16(ptr @sdiv16_m5)
  call void @sum16(ptr @srem16_m5)
  call void @sum16(ptr @sdiv16_m7)
  call void @sum16(ptr @srem16_m7)
  call void @sum16(ptr @sdiv16_32767)
  call void @sum16(ptr @srem16_32767)
  ret i32 0
}
