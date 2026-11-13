; Checks narrow_overflow.ll: every pair of values of the widths up to 8
; bits, and pairs of edge values of the wider ones, against 64-bit
; arithmetic and a range comparison of its exact result.
target triple = "x86_64-unknown-linux-gnu"
@failures = internal global i32 0
@seeds = private constant [16 x i64] [i64 0, i64 1, i64 2, i64 3, i64 -1, i64 -2, i64 -3, i64 4611686018427387904, i64 4611686018427387903, i64 2147483648, i64 2147483647, i64 65536, i64 65535, i64 131071, i64 6148914691236517205, i64 -6148914691236517206]
@name.umul4 = private constant [22 x i8] c"narrow.overflow.umul4\00"
declare i64 @umul4(i64, i64)
@name.smul4 = private constant [22 x i8] c"narrow.overflow.smul4\00"
declare i64 @smul4(i64, i64)
@name.uadd4 = private constant [22 x i8] c"narrow.overflow.uadd4\00"
declare i64 @uadd4(i64, i64)
@name.sadd4 = private constant [22 x i8] c"narrow.overflow.sadd4\00"
declare i64 @sadd4(i64, i64)
@name.usub4 = private constant [22 x i8] c"narrow.overflow.usub4\00"
declare i64 @usub4(i64, i64)
@name.ssub4 = private constant [22 x i8] c"narrow.overflow.ssub4\00"
declare i64 @ssub4(i64, i64)
@name.umul8 = private constant [22 x i8] c"narrow.overflow.umul8\00"
declare i64 @umul8(i64, i64)
@name.smul8 = private constant [22 x i8] c"narrow.overflow.smul8\00"
declare i64 @smul8(i64, i64)
@name.umul16 = private constant [23 x i8] c"narrow.overflow.umul16\00"
declare i64 @umul16(i64, i64)
@name.smul17 = private constant [23 x i8] c"narrow.overflow.smul17\00"
declare i64 @smul17(i64, i64)
@name.uadd33 = private constant [23 x i8] c"narrow.overflow.uadd33\00"
declare i64 @uadd33(i64, i64)
@name.ssub63 = private constant [23 x i8] c"narrow.overflow.ssub63\00"
declare i64 @ssub63(i64, i64)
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

; The value of the low `bits` bits of %x, sign-extended if %signed.
define internal i64 @operand(i64 %x, i64 %bits, i1 %signed) {
  %unused = sub i64 64, %bits
  %top = shl i64 %x, %unused
  %s = ashr i64 %top, %unused
  %z = lshr i64 %top, %unused
  %r = select i1 %signed, i64 %s, i64 %z
  ret i64 %r
}

; What the intrinsic gives: the low bits of the exact result, and bit 63 if
; the exact result is outside the range of the type. %op: 0 add, 1 sub, 2 mul.
define internal i64 @expected(i64 %a, i64 %b, i64 %bits, i1 %signed, i32 %op) {
  %x = call i64 @operand(i64 %a, i64 %bits, i1 %signed)
  %y = call i64 @operand(i64 %b, i64 %bits, i1 %signed)
  %sum = add i64 %x, %y
  %difference = sub i64 %x, %y
  %product = mul i64 %x, %y
  %is.add = icmp eq i32 %op, 0
  %is.sub = icmp eq i32 %op, 1
  %other = select i1 %is.sub, i64 %difference, i64 %product
  %exact = select i1 %is.add, i64 %sum, i64 %other
  %low = call i64 @operand(i64 %exact, i64 %bits, i1 false)
  %umax = call i64 @operand(i64 -1, i64 %bits, i1 false)
  %smax = lshr i64 %umax, 1
  %smin = xor i64 %smax, -1
  %above.u = icmp ugt i64 %exact, %umax
  %above.s = icmp sgt i64 %exact, %smax
  %below.s = icmp slt i64 %exact, %smin
  %outside.s = or i1 %above.s, %below.s
  %outside = select i1 %signed, i1 %outside.s, i1 %above.u
  %bit = zext i1 %outside to i64
  %high = shl i64 %bit, 63
  %result = or i64 %low, %high
  ret i64 %result
}

; Every pair of %count patterns: the numbers themselves for the narrow types,
; else the seeds.
define internal void @run(ptr %function, i64 %bits, i1 %signed, i32 %op, ptr %name) {
entry:
  %narrow = icmp ule i64 %bits, 8
  %all = shl i64 1, %bits
  %count = select i1 %narrow, i64 %all, i64 16
  br label %outer
outer:
  %i = phi i64 [ 0, %entry ], [ %i.next, %outer.latch ]
  %seed.i = getelementptr [16 x i64], ptr @seeds, i64 0, i64 %i
  br i1 %narrow, label %have.a, label %load.a
load.a:
  %a.seed = load i64, ptr %seed.i
  br label %have.a
have.a:
  %a = phi i64 [ %i, %outer ], [ %a.seed, %load.a ]
  br label %inner
inner:
  %j = phi i64 [ 0, %have.a ], [ %j.next, %have.b ]
  %seed.j = getelementptr [16 x i64], ptr @seeds, i64 0, i64 %j
  br i1 %narrow, label %have.b, label %load.b
load.b:
  %b.seed = load i64, ptr %seed.j
  br label %have.b
have.b:
  %b = phi i64 [ %j, %inner ], [ %b.seed, %load.b ]
  %got = call i64 %function(i64 %a, i64 %b)
  %want = call i64 @expected(i64 %a, i64 %b, i64 %bits, i1 %signed, i32 %op)
  %ok = icmp eq i64 %got, %want
  call void @check(i1 %ok, ptr %name)
  %j.next = add i64 %j, 1
  %more.j = icmp ult i64 %j.next, %count
  br i1 %more.j, label %inner, label %outer.latch
outer.latch:
  %i.next = add i64 %i, 1
  %more.i = icmp ult i64 %i.next, %count
  br i1 %more.i, label %outer, label %done
done:
  ret void
}

define i32 @main() {
  call void @run(ptr @umul4, i64 4, i1 false, i32 2, ptr @name.umul4)
  call void @run(ptr @smul4, i64 4, i1 true, i32 2, ptr @name.smul4)
  call void @run(ptr @uadd4, i64 4, i1 false, i32 0, ptr @name.uadd4)
  call void @run(ptr @sadd4, i64 4, i1 true, i32 0, ptr @name.sadd4)
  call void @run(ptr @usub4, i64 4, i1 false, i32 1, ptr @name.usub4)
  call void @run(ptr @ssub4, i64 4, i1 true, i32 1, ptr @name.ssub4)
  call void @run(ptr @umul8, i64 8, i1 false, i32 2, ptr @name.umul8)
  call void @run(ptr @smul8, i64 8, i1 true, i32 2, ptr @name.smul8)
  call void @run(ptr @umul16, i64 16, i1 false, i32 2, ptr @name.umul16)
  call void @run(ptr @smul17, i64 17, i1 true, i32 2, ptr @name.smul17)
  call void @run(ptr @uadd33, i64 33, i1 false, i32 0, ptr @name.uadd33)
  call void @run(ptr @ssub63, i64 63, i1 true, i32 1, ptr @name.ssub63)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
