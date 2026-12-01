; Checks signed_saturation_overflow.ll: every pair of i8 values, and pairs
; of edge values of the wider widths, against the exact sum or difference
; in i128 clamped to the width's range.
target triple = "x86_64-unknown-linux-gnu"
@failures = internal global i32 0
@seeds = private constant [16 x i64] [i64 0, i64 1, i64 -1, i64 2, i64 -2, i64 127, i64 -128, i64 32767, i64 -32768, i64 2147483647, i64 -2147483648, i64 9223372036854775807, i64 -9223372036854775808, i64 4611686018427387904, i64 12345, i64 -98765]
@name.sadd8 = private constant [17 x i8] c"saturation.sadd8\00"
declare i64 @sadd8(i64, i64)
@name.ssub8 = private constant [17 x i8] c"saturation.ssub8\00"
declare i64 @ssub8(i64, i64)
@name.sadd16 = private constant [18 x i8] c"saturation.sadd16\00"
declare i64 @sadd16(i64, i64)
@name.ssub16 = private constant [18 x i8] c"saturation.ssub16\00"
declare i64 @ssub16(i64, i64)
@name.sadd32 = private constant [18 x i8] c"saturation.sadd32\00"
declare i64 @sadd32(i64, i64)
@name.ssub32 = private constant [18 x i8] c"saturation.ssub32\00"
declare i64 @ssub32(i64, i64)
@name.sadd64 = private constant [18 x i8] c"saturation.sadd64\00"
declare i64 @sadd64(i64, i64)
@name.ssub64 = private constant [18 x i8] c"saturation.ssub64\00"
declare i64 @ssub64(i64, i64)
declare i32 @puts(ptr)

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %bad
bad:
  %ignore = call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

; The saturated result of `x op y` at `bits` bits, both sign-extended from it.
define internal i64 @expected(i64 %x, i64 %y, i64 %bits, i1 %adding) {
  %shift = sub i64 64, %bits
  %xs = shl i64 %x, %shift
  %xa = ashr i64 %xs, %shift
  %ys = shl i64 %y, %shift
  %ya = ashr i64 %ys, %shift
  %xw = sext i64 %xa to i128
  %yw = sext i64 %ya to i128
  %sum = add i128 %xw, %yw
  %dif = sub i128 %xw, %yw
  %exact = select i1 %adding, i128 %sum, i128 %dif
  %bm1 = sub i64 %bits, 1
  %bm1w = zext i64 %bm1 to i128
  %one = shl i128 1, %bm1w
  %max = sub i128 %one, 1
  %min = sub i128 0, %one
  %over = icmp sgt i128 %exact, %max
  %under = icmp slt i128 %exact, %min
  %c1 = select i1 %over, i128 %max, i128 %exact
  %c2 = select i1 %under, i128 %min, i128 %c1
  %r = trunc i128 %c2 to i64
  ret i64 %r
}

define internal void @pair(ptr %f, ptr %name, i64 %x, i64 %y, i64 %bits, i1 %adding) {
  %got = call i64 %f(i64 %x, i64 %y)
  %want = call i64 @expected(i64 %x, i64 %y, i64 %bits, i1 %adding)
  %ok = icmp eq i64 %got, %want
  call void @check(i1 %ok, ptr %name)
  ret void
}

; Every pair of i8 values.
define internal void @bytes(ptr %f, ptr %name, i1 %adding) {
entry:
  br label %outer
outer:
  %i = phi i64 [ -128, %entry ], [ %i.next, %outer.latch ]
  br label %inner
inner:
  %j = phi i64 [ -128, %outer ], [ %j.next, %inner ]
  call void @pair(ptr %f, ptr %name, i64 %i, i64 %j, i64 8, i1 %adding)
  %j.next = add i64 %j, 1
  %jd = icmp eq i64 %j.next, 128
  br i1 %jd, label %outer.latch, label %inner
outer.latch:
  %i.next = add i64 %i, 1
  %id = icmp eq i64 %i.next, 128
  br i1 %id, label %done, label %outer
done:
  ret void
}

; Every pair of seeds.
define internal void @edges(ptr %f, ptr %name, i64 %bits, i1 %adding) {
entry:
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.latch ]
  %pi = getelementptr [16 x i64], ptr @seeds, i64 0, i64 %i
  %x = load i64, ptr %pi
  br label %inner
inner:
  %j = phi i64 [ 0, %outer ], [ %j.next, %inner ]
  %pj = getelementptr [16 x i64], ptr @seeds, i64 0, i64 %j
  %y = load i64, ptr %pj
  call void @pair(ptr %f, ptr %name, i64 %x, i64 %y, i64 %bits, i1 %adding)
  %j.next = add i64 %j, 1
  %jd = icmp eq i64 %j.next, 16
  br i1 %jd, label %outer.latch, label %inner
outer.latch:
  %i.next = add i64 %i, 1
  %id = icmp eq i64 %i.next, 16
  br i1 %id, label %done, label %outer
done:
  ret void
}

define i32 @main() {
  call void @bytes(ptr @sadd8, ptr @name.sadd8, i1 true)
  call void @edges(ptr @sadd8, ptr @name.sadd8, i64 8, i1 true)
  call void @bytes(ptr @ssub8, ptr @name.ssub8, i1 false)
  call void @edges(ptr @ssub8, ptr @name.ssub8, i64 8, i1 false)
  call void @edges(ptr @sadd16, ptr @name.sadd16, i64 16, i1 true)
  call void @edges(ptr @ssub16, ptr @name.ssub16, i64 16, i1 false)
  call void @edges(ptr @sadd32, ptr @name.sadd32, i64 32, i1 true)
  call void @edges(ptr @ssub32, ptr @name.ssub32, i64 32, i1 false)
  call void @edges(ptr @sadd64, ptr @name.sadd64, i64 64, i1 true)
  call void @edges(ptr @ssub64, ptr @name.ssub64, i64 64, i1 false)
  %f = load i32, ptr @failures
  ret i32 %f
}
