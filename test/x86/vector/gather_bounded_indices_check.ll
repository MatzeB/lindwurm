; Scalar volatile reads check positive, negative and unsigned-boundary indices.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
@table = internal global [512 x i32] zeroinitializer
@positive = private constant [4 x i32] [i32 2147483644, i32 2147483645, i32 2147483646, i32 2147483647]
@bytes = private constant [4 x i32] [i32 -1, i32 -2147483520, i32 2147483456, i32 305419896]
@signed = private constant [4 x i64] [i64 -25769803776, i64 34359738368, i64 -8589934592, i64 0]
@unsigned = private constant [4 x i32] [i32 2147483648, i32 2147483649, i32 2147483650, i32 2147483651]
@shifted = private constant [4 x i64] [i64 -9223372036854775808, i64 -9223372032559808512, i64 -9223372028264841216, i64 -9223372023969873920]
@permutation = private constant [4 x i64] [i64 3, i64 0, i64 1, i64 2]
@out = internal global [4 x i32] zeroinitializer
@failures = internal global i32 0
@name = private constant [21 x i8] c"bounded gather index\00"
declare i32 @puts(ptr)
declare void @lookup_nneg(ptr, ptr, ptr)
declare void @lookup_byte(ptr, ptr, ptr)
declare void @lookup_signed(ptr, ptr, ptr)
declare void @lookup_unsigned(ptr, ptr, ptr)
declare void @lookup_unsigned_shift(ptr, ptr, ptr)

define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr @name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

; kind 0: permuted nonnegative i32; 1: byte; 2: signed i64 >> 33;
; 3: unsigned i32; 4: unsigned i64 >> 32.
define internal void @run(ptr %fn, ptr %base, ptr %input, i32 %kind) {
  call void %fn(ptr %base, ptr %input, ptr @out)
  br label %loop
loop:
  %lane = phi i64 [0, %0], [%next, %compare]
  switch i32 %kind, label %unsigned [i32 0, label %permuted i32 1, label %byte i32 2, label %signed i32 4, label %shifted]
permuted:
  %pp = getelementptr i64, ptr @permutation, i64 %lane
  %pl = load volatile i64, ptr %pp
  %pi = getelementptr i32, ptr %input, i64 %pl
  %pv = load volatile i32, ptr %pi
  %px = zext i32 %pv to i64
  br label %compare
byte:
  %bp = getelementptr i32, ptr %input, i64 %lane
  %bv = load volatile i32, ptr %bp
  %bi = and i32 %bv, 255
  %bx = zext i32 %bi to i64
  br label %compare
signed:
  %sp = getelementptr i64, ptr %input, i64 %lane
  %sv = load volatile i64, ptr %sp
  %sx = ashr i64 %sv, 33
  br label %compare
unsigned:
  %up = getelementptr i32, ptr %input, i64 %lane
  %uv = load volatile i32, ptr %up
  %ux = zext i32 %uv to i64
  br label %compare
shifted:
  %hp = getelementptr i64, ptr %input, i64 %lane
  %hv = load volatile i64, ptr %hp
  %hx = lshr i64 %hv, 32
  br label %compare
compare:
  %index = phi i64 [%px, %permuted], [%bx, %byte], [%sx, %signed], [%ux, %unsigned], [%hx, %shifted]
  %tp = getelementptr i32, ptr %base, i64 %index
  %want = load volatile i32, ptr %tp
  %op = getelementptr i32, ptr @out, i64 %lane
  %got = load i32, ptr %op
  %ok = icmp eq i32 %want, %got
  call void @check(i1 %ok)
  %next = add i64 %lane, 1
  %done = icmp eq i64 %next, 4
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define i32 @main() {
entry:
  br label %init
init:
  %i = phi i64 [0, %entry], [%next, %init]
  %small = trunc i64 %i to i32
  %product = mul i32 %small, 37
  %value = xor i32 %product, -123456
  %p = getelementptr i32, ptr @table, i64 %i
  store i32 %value, ptr %p
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, 512
  br i1 %done, label %run, label %init
run:
  ; Non-inbounds GEPs offset the base; every final address is inside table.
  %positive_base = getelementptr i32, ptr @table, i64 -2147483644
  %unsigned_base = getelementptr i32, ptr @table, i64 -2147483648
  %signed_base = getelementptr i32, ptr @table, i64 256
  call void @run(ptr @lookup_nneg, ptr %positive_base, ptr @positive, i32 0)
  call void @run(ptr @lookup_byte, ptr @table, ptr @bytes, i32 1)
  call void @run(ptr @lookup_signed, ptr %signed_base, ptr @signed, i32 2)
  call void @run(ptr @lookup_unsigned, ptr %unsigned_base, ptr @unsigned, i32 3)
  call void @run(ptr @lookup_unsigned_shift, ptr %unsigned_base, ptr @shifted, i32 4)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
