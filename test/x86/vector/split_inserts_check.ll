; Runtime checks of test/x86/vector/split_inserts.ll: each function's lanes
; against the same values computed lane by lane with scalars. The exit
; status is the number of failures; each failure prints its name.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@failures = internal global i32 0
@in = internal global [2 x i64] [i64 81985529216486895, i64 -81985529216486896], align 16
@doubles = internal global [2 x double] [double 1.5, double -3.25], align 16

@l_gather_lanes = private constant [13 x i8] c"gather_lanes\00"
@l_upper_lanes = private constant [12 x i8] c"upper_lanes\00"
@l_both_halves = private constant [12 x i8] c"both_halves\00"
@l_upper_double = private constant [13 x i8] c"upper_double\00"
@l_reads_inserted = private constant [15 x i8] c"reads_inserted\00"
@l_chain_halves = private constant [13 x i8] c"chain_halves\00"
@ints = internal global [8 x i32] [i32 1, i32 -2, i32 3, i32 400, i32 5, i32 -60000, i32 7, i32 2000000], align 16
@ints3 = internal constant [8 x i32] [i32 3, i32 -6, i32 9, i32 1200, i32 15, i32 -180000, i32 21, i32 6000000], align 16
@ints6 = internal constant [4 x i32] [i32 6, i32 -12, i32 18, i32 2400], align 16

declare i32 @puts(ptr)
declare void @gather_lanes(ptr, ptr, i64)
declare void @upper_lanes(ptr, ptr, i64, i64)
declare void @both_halves(ptr, ptr, i64, i64)
declare void @upper_double(ptr, ptr, double)
declare void @reads_inserted(ptr, ptr, i64)
declare void @chain_halves(ptr, ptr, ptr)

define internal void @check(i1 %ok, ptr %label) {
entry:
  br i1 %ok, label %done, label %bad

bad:
  %n = load i32, ptr @failures, align 4
  %next = add i32 %n, 1
  store i32 %next, ptr @failures, align 4
  %ignored = call i32 @puts(ptr %label)
  br label %done

done:
  ret void
}

; Whether the first `n` qwords of `p` and `q` are equal.
define internal i1 @same(ptr %p, ptr %q, i64 %n) {
entry:
  br label %loop

loop:
  %i = phi i64 [ 0, %entry ], [ %i.next, %next ]
  %pi = getelementptr inbounds i64, ptr %p, i64 %i
  %qi = getelementptr inbounds i64, ptr %q, i64 %i
  %a = load i64, ptr %pi, align 8
  %b = load i64, ptr %qi, align 8
  %eq = icmp eq i64 %a, %b
  br i1 %eq, label %next, label %exit

next:
  %i.next = add i64 %i, 1
  %more = icmp ult i64 %i.next, %n
  br i1 %more, label %loop, label %exit

exit:
  %result = phi i1 [ false, %loop ], [ true, %next ]
  ret i1 %result
}

define internal void @put(ptr %p, i64 %i, i64 %v) {
entry:
  %q = getelementptr inbounds i64, ptr %p, i64 %i
  store i64 %v, ptr %q, align 8
  ret void
}

; Lane `i` of @gather_lanes: (lanes[i] >> shift) & 63.
define internal void @put_index(ptr %p, i64 %i, i64 %lane, i64 %shift) {
entry:
  %s = lshr i64 %lane, %shift
  %m = and i64 %s, 63
  call void @put(ptr %p, i64 %i, i64 %m)
  ret void
}

define i32 @main() {
entry:
  %got = alloca [8 x i64], align 32
  %want = alloca [8 x i64], align 32
  %in0 = load i64, ptr @in, align 8
  %in1.p = getelementptr inbounds i64, ptr @in, i64 1
  %in1 = load i64, ptr %in1.p, align 8
  %x = add i64 1085102592571150095, 0

  ; gather_lanes
  call void @gather_lanes(ptr %got, ptr @in, i64 %x)
  %u0 = xor i64 %in0, %x
  %u1 = xor i64 %in1, %x
  %hi = lshr i64 %u1, 4
  %lo = shl i64 %u1, 28
  %r = add i64 %hi, %lo
  call void @put_index(ptr %want, i64 0, i64 %u0, i64 2)
  call void @put_index(ptr %want, i64 1, i64 %u0, i64 10)
  call void @put_index(ptr %want, i64 2, i64 %u0, i64 18)
  call void @put_index(ptr %want, i64 3, i64 %u0, i64 26)
  call void @put_index(ptr %want, i64 4, i64 %u1, i64 6)
  call void @put_index(ptr %want, i64 5, i64 %u1, i64 14)
  call void @put_index(ptr %want, i64 6, i64 %u1, i64 22)
  call void @put_index(ptr %want, i64 7, i64 %r, i64 26)
  %ok.gather = call i1 @same(ptr %got, ptr %want, i64 8)
  call void @check(i1 %ok.gather, ptr @l_gather_lanes)

  ; upper_lanes: in0, in1, a, b, doubled
  call void @upper_lanes(ptr %got, ptr @in, i64 %x, i64 %r)
  %d0 = add i64 %in0, %in0
  %d1 = add i64 %in1, %in1
  %dx = add i64 %x, %x
  %dr = add i64 %r, %r
  call void @put(ptr %want, i64 0, i64 %d0)
  call void @put(ptr %want, i64 1, i64 %d1)
  call void @put(ptr %want, i64 2, i64 %dx)
  call void @put(ptr %want, i64 3, i64 %dr)
  %ok.upper = call i1 @same(ptr %got, ptr %want, i64 4)
  call void @check(i1 %ok.upper, ptr @l_upper_lanes)

  ; both_halves: in0, a, b, doubled; lane 3 is undefined
  call void @both_halves(ptr %got, ptr @in, i64 %x, i64 %r)
  call void @put(ptr %want, i64 1, i64 %dx)
  call void @put(ptr %want, i64 2, i64 %dr)
  %ok.both = call i1 @same(ptr %got, ptr %want, i64 3)
  call void @check(i1 %ok.both, ptr @l_both_halves)

  ; upper_double: 3.0, -6.5, 2a
  call void @upper_double(ptr %got, ptr @doubles, double 4.75)
  store double 3.0, ptr %want, align 8
  %w1 = getelementptr inbounds double, ptr %want, i64 1
  store double -6.5, ptr %w1, align 8
  %w2 = getelementptr inbounds double, ptr %want, i64 2
  store double 9.5, ptr %w2, align 8
  %ok.double = call i1 @same(ptr %got, ptr %want, i64 3)
  call void @check(i1 %ok.double, ptr @l_upper_double)

  ; reads_inserted: 2x in four lanes, then 2 in0 in four
  call void @reads_inserted(ptr %got, ptr @in, i64 %x)
  call void @put(ptr %want, i64 0, i64 %dx)
  call void @put(ptr %want, i64 1, i64 %dx)
  call void @put(ptr %want, i64 2, i64 %dx)
  call void @put(ptr %want, i64 3, i64 %dx)
  call void @put(ptr %want, i64 4, i64 %d0)
  call void @put(ptr %want, i64 5, i64 %d0)
  call void @put(ptr %want, i64 6, i64 %d0)
  call void @put(ptr %want, i64 7, i64 %d0)
  %ok.reads = call i1 @same(ptr %got, ptr %want, i64 8)
  call void @check(i1 %ok.reads, ptr @l_reads_inserted)

  ; chain_halves: three times each int, and the low four doubled again
  call void @chain_halves(ptr %got, ptr %want, ptr @ints)
  %ok.chain = call i1 @same(ptr %got, ptr @ints3, i64 4)
  %ok.low = call i1 @same(ptr %want, ptr @ints6, i64 2)
  %ok.chain.both = and i1 %ok.chain, %ok.low
  call void @check(i1 %ok.chain.both, ptr @l_chain_halves)

  %failures = load i32, ptr @failures, align 4
  ret i32 %failures
}
