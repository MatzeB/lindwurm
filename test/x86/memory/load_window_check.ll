; Scalar reference caches all vector inputs before any aliased output.
; Check every buffer byte, including unaligned edges and untouched canaries.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"

@actual = internal global [514 x i8] zeroinitializer
@expected = internal global [514 x i8] zeroinitializer
@failures = internal global i32 0
@label = private constant [20 x i8] c"shifted load window\00"
declare i32 @puts(ptr)
declare void @shifted_window_f64(ptr, ptr, i64, ptr)
declare void @shifted_window_f32(ptr, ptr, i64, ptr)
declare void @window_f64x2(ptr, ptr, i64, ptr)
declare void @window_f32x8(ptr, ptr, i64, ptr)
declare void @window_i8(ptr, ptr, i64, ptr)
declare void @window_i16(ptr, ptr, i64, ptr)
declare void @window_i32(ptr, ptr, i64, ptr)
declare void @window_i64(ptr, ptr, i64, ptr)
declare void @window_overlap(ptr, ptr, i64, ptr)
declare void @window_future_store(ptr, ptr, i64, ptr)
declare void @window_partial_overlap(ptr, ptr, i64, ptr)
declare void @window_call(ptr, ptr, i64, ptr)
declare void @window_unknown(ptr, ptr, i64, ptr)
declare void @window_volatile_scalar(ptr, ptr, i64, ptr)
declare void @window_volatile_vector(ptr, ptr, i64, ptr)
declare void @window_permutation(ptr, ptr, i64, ptr)
declare void @window_wrong_prefix(ptr, ptr, i64, ptr)
declare void @window_shared_shift(ptr, ptr, i64, ptr)
declare void @window_ordered_use(ptr, ptr, i64, ptr)
declare void @window_raw_bits(ptr, ptr, i64, ptr)
declare void @window_raw_bits_f32(ptr, ptr, i64, ptr)
declare void @shuffle_window_f32(ptr, ptr, i64, ptr)
declare void @shuffle_window_f64(ptr, ptr, i64, ptr)
declare void @shuffle_window_bad_mask(ptr, ptr, i64, ptr)
declare void @shuffle_window_volatile(ptr, ptr, i64, ptr)
declare void @shuffle_window_raw_bits(ptr, ptr, i64, ptr)

define void @window_mutate(ptr %p) {
entry:
  store double 9.0, ptr %p, align 1
  ret void
}

define internal void @check(i1 %ok) {
entry:
  br i1 %ok, label %done, label %bad
bad:
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  %unused = call i32 @puts(ptr @label)
  br label %done
done:
  ret void
}

define internal void @reset() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = getelementptr i8, ptr @actual, i64 %i
  %b = getelementptr i8, ptr @expected, i64 %i
  store i8 -91, ptr %a
  store i8 -91, ptr %b
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 514
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @compare() {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %a = getelementptr i8, ptr @actual, i64 %i
  %b = getelementptr i8, ptr @expected, i64 %i
  %av = load i8, ptr %a
  %bv = load i8, ptr %b
  %eq = icmp eq i8 %av, %bv
  call void @check(i1 %eq)
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 514
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @fill_f64(ptr %base, i32 %seed, i1 %raw) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %small = trunc i64 %i to i32
  %varied = xor i32 %seed, %small
  %masked = and i32 %varied, 15
  %signed = sub i32 %masked, 7
  %number = sitofp i32 %signed to double
  %seedwide = zext i32 %seed to i64
  %mixed = xor i64 %i, %seedwide
  %pattern = mul i64 %mixed, 6364136223846793005
  %rawint0 = add i64 %pattern, 0
  %zero = icmp eq i64 %i, 2
  %negativezero = icmp eq i64 %i, 3
  %quiet = icmp eq i64 %i, 4
  %signaling = icmp eq i64 %i, 5
  %b0 = select i1 %zero, i64 0, i64 %rawint0
  %b1 = select i1 %negativezero, i64 -9223372036854775808, i64 %b0
  %b2 = select i1 %quiet, i64 9221120237041095220, i64 %b1
  %rawint = select i1 %signaling, i64 9218868437227427448, i64 %b2
  %rawvalue = bitcast i64 %rawint to double
  %value = select i1 %raw, double %rawvalue, double %number
  %p = getelementptr double, ptr %base, i64 %i
  store double %value, ptr %p, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @reference_f64(ptr %base, ptr %out, i64 %index, ptr %q, i32 %mode, i64 %lanes) {
entry:
  %cache = alloca [16 x double], align 8
  %p = getelementptr double, ptr %base, i64 %index
  %prior = getelementptr double, ptr %p, i64 -2
  %wrong = icmp eq i32 %mode, 9
  %prefix = select i1 %wrong, ptr %prior, ptr %p
  %old = load double, ptr %prefix, align 1
  %raw = icmp eq i32 %mode, 12
  br i1 %raw, label %rawupdate, label %normalupdate
rawupdate:
  br label %updatejoin
normalupdate:
  %factor = load double, ptr %prior, align 1
  %product = fmul double %old, %factor
  br label %updatejoin
updatejoin:
  %update = phi double [0.0, %rawupdate], [%product, %normalupdate]
  %called = icmp eq i32 %mode, 4
  br i1 %called, label %call, label %testbyte
call:
  call void @window_mutate(ptr %p)
  br label %startread
testbyte:
  %partial = icmp eq i32 %mode, 3
  br i1 %partial, label %byte, label %normal
byte:
  %bytep = getelementptr i8, ptr %p, i64 3
  store i8 83, ptr %bytep, align 1
  br label %startread
normal:
  %overlap = icmp eq i32 %mode, 1
  %future = icmp eq i32 %mode, 2
  %unknown = icmp eq i32 %mode, 5
  %previousp = getelementptr double, ptr %p, i64 -1
  %nextp = getelementptr double, ptr %p, i64 1
  %p0 = select i1 %future, ptr %nextp, ptr %previousp
  %p1 = select i1 %overlap, ptr %p, ptr %p0
  %written = select i1 %unknown, ptr %q, ptr %p1
  store double %update, ptr %written, align 1
  br label %startread
startread:
  br label %read
read:
  %i = phi i64 [0, %startread], [%ni, %read]
  %src0 = getelementptr double, ptr %p, i64 %i
  %src = getelementptr double, ptr %src0, i64 1
  %dst = getelementptr double, ptr %cache, i64 %i
  %value = load double, ptr %src, align 1
  store double %value, ptr %dst, align 1
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, %lanes
  br i1 %more, label %read, label %sharedtest
sharedtest:
  %shared = icmp eq i32 %mode, 10
  br i1 %shared, label %sharedcase, label %retaintest
sharedcase:
  %sharedvalue = load double, ptr %cache, align 1
  store double %sharedvalue, ptr %q, align 1
  br label %retaintest
retaintest:
  %ordered = icmp eq i32 %mode, 11
  %retain = or i1 %ordered, %raw
  br i1 %retain, label %copy, label %startwrite
copy:
  %c = phi i64 [0, %retaintest], [%nc, %copy]
  %cp = getelementptr double, ptr %cache, i64 %c
  %dp = getelementptr double, ptr %p, i64 %c
  %cv = load double, ptr %cp, align 1
  store double %cv, ptr %dp, align 1
  %nc = add i64 %c, 1
  %morecopy = icmp ult i64 %nc, %lanes
  br i1 %morecopy, label %copy, label %startwrite
startwrite:
  br label %write
write:
  %j = phi i64 [0, %startwrite], [%nj, %emit]
  %fp = getelementptr double, ptr %cache, i64 %j
  %f = load double, ptr %fp, align 1
  %first = icmp eq i64 %j, 0
  br i1 %first, label %prefixcase, label %body
prefixcase:
  br label %result
body:
  %previous = sub i64 %j, 1
  %permutation = icmp eq i32 %mode, 8
  %firstswap = icmp eq i64 %j, 1
  %secondswap = icmp eq i64 %j, 2
  %pidx0 = select i1 %firstswap, i64 1, i64 %previous
  %pidx1 = select i1 %secondswap, i64 0, i64 %pidx0
  %pidx = select i1 %permutation, i64 %pidx1, i64 %previous
  %bp = getelementptr double, ptr %cache, i64 %pidx
  %b = load double, ptr %bp, align 1
  br label %result
result:
  %term = phi double [%old, %prefixcase], [%b, %body]
  br i1 %raw, label %rawresult, label %normalresult
rawresult:
  br label %emit
normalresult:
  %multiplied = fmul double %f, %term
  br label %emit
emit:
  %final = phi double [%term, %rawresult], [%multiplied, %normalresult]
  %op = getelementptr double, ptr %out, i64 %j
  store double %final, ptr %op, align 1
  %nj = add i64 %j, 1
  %keep = icmp ult i64 %nj, %lanes
  br i1 %keep, label %write, label %done
done:
  ret void
}

define internal void @fill_f32(ptr %base, i32 %seed, i1 %raw) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %small = trunc i64 %i to i32
  %varied = xor i32 %seed, %small
  %masked = and i32 %varied, 15
  %signed = sub i32 %masked, 7
  %number = sitofp i32 %signed to float
  %seedwide = zext i32 %seed to i64
  %mixed = xor i64 %i, %seedwide
  %pattern = mul i64 %mixed, 6364136223846793005
  %rawint0 = trunc i64 %pattern to i32
  %zero = icmp eq i64 %i, 2
  %negativezero = icmp eq i64 %i, 3
  %quiet = icmp eq i64 %i, 4
  %signaling = icmp eq i64 %i, 5
  %b0 = select i1 %zero, i32 0, i32 %rawint0
  %b1 = select i1 %negativezero, i32 -2147483648, i32 %b0
  %b2 = select i1 %quiet, i32 2143294004, i32 %b1
  %rawint = select i1 %signaling, i32 2139117176, i32 %b2
  %rawvalue = bitcast i32 %rawint to float
  %value = select i1 %raw, float %rawvalue, float %number
  %p = getelementptr float, ptr %base, i64 %i
  store float %value, ptr %p, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @reference_f32(ptr %base, ptr %out, i64 %index, ptr %q, i32 %mode, i64 %lanes) {
entry:
  %cache = alloca [16 x float], align 8
  %p = getelementptr float, ptr %base, i64 %index
  %prior = getelementptr float, ptr %p, i64 -2
  %wrong = icmp eq i32 %mode, 9
  %prefix = select i1 %wrong, ptr %prior, ptr %p
  %old = load float, ptr %prefix, align 1
  %raw = icmp eq i32 %mode, 12
  br i1 %raw, label %rawupdate, label %normalupdate
rawupdate:
  br label %updatejoin
normalupdate:
  %factor = load float, ptr %prior, align 1
  %product = fmul float %old, %factor
  br label %updatejoin
updatejoin:
  %update = phi float [0.0, %rawupdate], [%product, %normalupdate]
  %called = icmp eq i32 %mode, 4
  br i1 %called, label %call, label %testbyte
call:
  call void @window_mutate(ptr %p)
  br label %startread
testbyte:
  %partial = icmp eq i32 %mode, 3
  br i1 %partial, label %byte, label %normal
byte:
  %bytep = getelementptr i8, ptr %p, i64 3
  store i8 83, ptr %bytep, align 1
  br label %startread
normal:
  %overlap = icmp eq i32 %mode, 1
  %future = icmp eq i32 %mode, 2
  %unknown = icmp eq i32 %mode, 5
  %previousp = getelementptr float, ptr %p, i64 -1
  %nextp = getelementptr float, ptr %p, i64 1
  %p0 = select i1 %future, ptr %nextp, ptr %previousp
  %p1 = select i1 %overlap, ptr %p, ptr %p0
  %written = select i1 %unknown, ptr %q, ptr %p1
  store float %update, ptr %written, align 1
  br label %startread
startread:
  br label %read
read:
  %i = phi i64 [0, %startread], [%ni, %read]
  %src0 = getelementptr float, ptr %p, i64 %i
  %src = getelementptr float, ptr %src0, i64 1
  %dst = getelementptr float, ptr %cache, i64 %i
  %value = load float, ptr %src, align 1
  store float %value, ptr %dst, align 1
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, %lanes
  br i1 %more, label %read, label %sharedtest
sharedtest:
  %shared = icmp eq i32 %mode, 10
  br i1 %shared, label %sharedcase, label %retaintest
sharedcase:
  %sharedvalue = load float, ptr %cache, align 1
  store float %sharedvalue, ptr %q, align 1
  br label %retaintest
retaintest:
  %ordered = icmp eq i32 %mode, 11
  %retain = or i1 %ordered, %raw
  br i1 %retain, label %copy, label %startwrite
copy:
  %c = phi i64 [0, %retaintest], [%nc, %copy]
  %cp = getelementptr float, ptr %cache, i64 %c
  %dp = getelementptr float, ptr %p, i64 %c
  %cv = load float, ptr %cp, align 1
  store float %cv, ptr %dp, align 1
  %nc = add i64 %c, 1
  %morecopy = icmp ult i64 %nc, %lanes
  br i1 %morecopy, label %copy, label %startwrite
startwrite:
  br label %write
write:
  %j = phi i64 [0, %startwrite], [%nj, %emit]
  %fp = getelementptr float, ptr %cache, i64 %j
  %f = load float, ptr %fp, align 1
  %first = icmp eq i64 %j, 0
  br i1 %first, label %prefixcase, label %body
prefixcase:
  br label %result
body:
  %previous = sub i64 %j, 1
  %permutation = icmp eq i32 %mode, 8
  %firstswap = icmp eq i64 %j, 1
  %secondswap = icmp eq i64 %j, 2
  %pidx0 = select i1 %firstswap, i64 1, i64 %previous
  %pidx1 = select i1 %secondswap, i64 0, i64 %pidx0
  %pidx = select i1 %permutation, i64 %pidx1, i64 %previous
  %bp = getelementptr float, ptr %cache, i64 %pidx
  %b = load float, ptr %bp, align 1
  br label %result
result:
  %term = phi float [%old, %prefixcase], [%b, %body]
  br i1 %raw, label %rawresult, label %normalresult
rawresult:
  br label %emit
normalresult:
  %multiplied = fmul float %f, %term
  br label %emit
emit:
  %final = phi float [%term, %rawresult], [%multiplied, %normalresult]
  %op = getelementptr float, ptr %out, i64 %j
  store float %final, ptr %op, align 1
  %nj = add i64 %j, 1
  %keep = icmp ult i64 %nj, %lanes
  br i1 %keep, label %write, label %done
done:
  ret void
}

define internal void @fill_i8(ptr %base, i32 %seed, i1 %raw) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %small = trunc i64 %i to i32
  %varied = xor i32 %seed, %small
  %masked = and i32 %varied, 15
  %signed = sub i32 %masked, 7
  %value = trunc i32 %signed to i8
  %p = getelementptr i8, ptr %base, i64 %i
  store i8 %value, ptr %p, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @reference_i8(ptr %base, ptr %out, i64 %index, ptr %q, i32 %mode, i64 %lanes) {
entry:
  %cache = alloca [16 x i8], align 8
  %p = getelementptr i8, ptr %base, i64 %index
  %prior = getelementptr i8, ptr %p, i64 -2
  %wrong = icmp eq i32 %mode, 9
  %prefix = select i1 %wrong, ptr %prior, ptr %p
  %old = load i8, ptr %prefix, align 1
  %raw = icmp eq i32 %mode, 12
  br i1 %raw, label %rawupdate, label %normalupdate
rawupdate:
  br label %updatejoin
normalupdate:
  %factor = load i8, ptr %prior, align 1
  %product = xor i8 %old, %factor
  br label %updatejoin
updatejoin:
  %update = phi i8 [0, %rawupdate], [%product, %normalupdate]
  %called = icmp eq i32 %mode, 4
  br i1 %called, label %call, label %testbyte
call:
  call void @window_mutate(ptr %p)
  br label %startread
testbyte:
  %partial = icmp eq i32 %mode, 3
  br i1 %partial, label %byte, label %normal
byte:
  %bytep = getelementptr i8, ptr %p, i64 3
  store i8 83, ptr %bytep, align 1
  br label %startread
normal:
  %overlap = icmp eq i32 %mode, 1
  %future = icmp eq i32 %mode, 2
  %unknown = icmp eq i32 %mode, 5
  %previousp = getelementptr i8, ptr %p, i64 -1
  %nextp = getelementptr i8, ptr %p, i64 1
  %p0 = select i1 %future, ptr %nextp, ptr %previousp
  %p1 = select i1 %overlap, ptr %p, ptr %p0
  %written = select i1 %unknown, ptr %q, ptr %p1
  store i8 %update, ptr %written, align 1
  br label %startread
startread:
  br label %read
read:
  %i = phi i64 [0, %startread], [%ni, %read]
  %src0 = getelementptr i8, ptr %p, i64 %i
  %src = getelementptr i8, ptr %src0, i64 1
  %dst = getelementptr i8, ptr %cache, i64 %i
  %value = load i8, ptr %src, align 1
  store i8 %value, ptr %dst, align 1
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, %lanes
  br i1 %more, label %read, label %sharedtest
sharedtest:
  %shared = icmp eq i32 %mode, 10
  br i1 %shared, label %sharedcase, label %retaintest
sharedcase:
  %sharedvalue = load i8, ptr %cache, align 1
  store i8 %sharedvalue, ptr %q, align 1
  br label %retaintest
retaintest:
  %ordered = icmp eq i32 %mode, 11
  %retain = or i1 %ordered, %raw
  br i1 %retain, label %copy, label %startwrite
copy:
  %c = phi i64 [0, %retaintest], [%nc, %copy]
  %cp = getelementptr i8, ptr %cache, i64 %c
  %dp = getelementptr i8, ptr %p, i64 %c
  %cv = load i8, ptr %cp, align 1
  store i8 %cv, ptr %dp, align 1
  %nc = add i64 %c, 1
  %morecopy = icmp ult i64 %nc, %lanes
  br i1 %morecopy, label %copy, label %startwrite
startwrite:
  br label %write
write:
  %j = phi i64 [0, %startwrite], [%nj, %emit]
  %fp = getelementptr i8, ptr %cache, i64 %j
  %f = load i8, ptr %fp, align 1
  %first = icmp eq i64 %j, 0
  br i1 %first, label %prefixcase, label %body
prefixcase:
  br label %result
body:
  %previous = sub i64 %j, 1
  %permutation = icmp eq i32 %mode, 8
  %firstswap = icmp eq i64 %j, 1
  %secondswap = icmp eq i64 %j, 2
  %pidx0 = select i1 %firstswap, i64 1, i64 %previous
  %pidx1 = select i1 %secondswap, i64 0, i64 %pidx0
  %pidx = select i1 %permutation, i64 %pidx1, i64 %previous
  %bp = getelementptr i8, ptr %cache, i64 %pidx
  %b = load i8, ptr %bp, align 1
  br label %result
result:
  %term = phi i8 [%old, %prefixcase], [%b, %body]
  br i1 %raw, label %rawresult, label %normalresult
rawresult:
  br label %emit
normalresult:
  %multiplied = xor i8 %f, %term
  br label %emit
emit:
  %final = phi i8 [%term, %rawresult], [%multiplied, %normalresult]
  %op = getelementptr i8, ptr %out, i64 %j
  store i8 %final, ptr %op, align 1
  %nj = add i64 %j, 1
  %keep = icmp ult i64 %nj, %lanes
  br i1 %keep, label %write, label %done
done:
  ret void
}

define internal void @fill_i16(ptr %base, i32 %seed, i1 %raw) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %small = trunc i64 %i to i32
  %varied = xor i32 %seed, %small
  %masked = and i32 %varied, 15
  %signed = sub i32 %masked, 7
  %value = trunc i32 %signed to i16
  %p = getelementptr i16, ptr %base, i64 %i
  store i16 %value, ptr %p, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @reference_i16(ptr %base, ptr %out, i64 %index, ptr %q, i32 %mode, i64 %lanes) {
entry:
  %cache = alloca [16 x i16], align 8
  %p = getelementptr i16, ptr %base, i64 %index
  %prior = getelementptr i16, ptr %p, i64 -2
  %wrong = icmp eq i32 %mode, 9
  %prefix = select i1 %wrong, ptr %prior, ptr %p
  %old = load i16, ptr %prefix, align 1
  %raw = icmp eq i32 %mode, 12
  br i1 %raw, label %rawupdate, label %normalupdate
rawupdate:
  br label %updatejoin
normalupdate:
  %factor = load i16, ptr %prior, align 1
  %product = xor i16 %old, %factor
  br label %updatejoin
updatejoin:
  %update = phi i16 [0, %rawupdate], [%product, %normalupdate]
  %called = icmp eq i32 %mode, 4
  br i1 %called, label %call, label %testbyte
call:
  call void @window_mutate(ptr %p)
  br label %startread
testbyte:
  %partial = icmp eq i32 %mode, 3
  br i1 %partial, label %byte, label %normal
byte:
  %bytep = getelementptr i8, ptr %p, i64 3
  store i8 83, ptr %bytep, align 1
  br label %startread
normal:
  %overlap = icmp eq i32 %mode, 1
  %future = icmp eq i32 %mode, 2
  %unknown = icmp eq i32 %mode, 5
  %previousp = getelementptr i16, ptr %p, i64 -1
  %nextp = getelementptr i16, ptr %p, i64 1
  %p0 = select i1 %future, ptr %nextp, ptr %previousp
  %p1 = select i1 %overlap, ptr %p, ptr %p0
  %written = select i1 %unknown, ptr %q, ptr %p1
  store i16 %update, ptr %written, align 1
  br label %startread
startread:
  br label %read
read:
  %i = phi i64 [0, %startread], [%ni, %read]
  %src0 = getelementptr i16, ptr %p, i64 %i
  %src = getelementptr i16, ptr %src0, i64 1
  %dst = getelementptr i16, ptr %cache, i64 %i
  %value = load i16, ptr %src, align 1
  store i16 %value, ptr %dst, align 1
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, %lanes
  br i1 %more, label %read, label %sharedtest
sharedtest:
  %shared = icmp eq i32 %mode, 10
  br i1 %shared, label %sharedcase, label %retaintest
sharedcase:
  %sharedvalue = load i16, ptr %cache, align 1
  store i16 %sharedvalue, ptr %q, align 1
  br label %retaintest
retaintest:
  %ordered = icmp eq i32 %mode, 11
  %retain = or i1 %ordered, %raw
  br i1 %retain, label %copy, label %startwrite
copy:
  %c = phi i64 [0, %retaintest], [%nc, %copy]
  %cp = getelementptr i16, ptr %cache, i64 %c
  %dp = getelementptr i16, ptr %p, i64 %c
  %cv = load i16, ptr %cp, align 1
  store i16 %cv, ptr %dp, align 1
  %nc = add i64 %c, 1
  %morecopy = icmp ult i64 %nc, %lanes
  br i1 %morecopy, label %copy, label %startwrite
startwrite:
  br label %write
write:
  %j = phi i64 [0, %startwrite], [%nj, %emit]
  %fp = getelementptr i16, ptr %cache, i64 %j
  %f = load i16, ptr %fp, align 1
  %first = icmp eq i64 %j, 0
  br i1 %first, label %prefixcase, label %body
prefixcase:
  br label %result
body:
  %previous = sub i64 %j, 1
  %permutation = icmp eq i32 %mode, 8
  %firstswap = icmp eq i64 %j, 1
  %secondswap = icmp eq i64 %j, 2
  %pidx0 = select i1 %firstswap, i64 1, i64 %previous
  %pidx1 = select i1 %secondswap, i64 0, i64 %pidx0
  %pidx = select i1 %permutation, i64 %pidx1, i64 %previous
  %bp = getelementptr i16, ptr %cache, i64 %pidx
  %b = load i16, ptr %bp, align 1
  br label %result
result:
  %term = phi i16 [%old, %prefixcase], [%b, %body]
  br i1 %raw, label %rawresult, label %normalresult
rawresult:
  br label %emit
normalresult:
  %multiplied = xor i16 %f, %term
  br label %emit
emit:
  %final = phi i16 [%term, %rawresult], [%multiplied, %normalresult]
  %op = getelementptr i16, ptr %out, i64 %j
  store i16 %final, ptr %op, align 1
  %nj = add i64 %j, 1
  %keep = icmp ult i64 %nj, %lanes
  br i1 %keep, label %write, label %done
done:
  ret void
}

define internal void @fill_i32(ptr %base, i32 %seed, i1 %raw) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %small = trunc i64 %i to i32
  %varied = xor i32 %seed, %small
  %masked = and i32 %varied, 15
  %signed = sub i32 %masked, 7
  %value = add i32 %signed, 0
  %p = getelementptr i32, ptr %base, i64 %i
  store i32 %value, ptr %p, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @reference_i32(ptr %base, ptr %out, i64 %index, ptr %q, i32 %mode, i64 %lanes) {
entry:
  %cache = alloca [16 x i32], align 8
  %p = getelementptr i32, ptr %base, i64 %index
  %prior = getelementptr i32, ptr %p, i64 -2
  %wrong = icmp eq i32 %mode, 9
  %prefix = select i1 %wrong, ptr %prior, ptr %p
  %old = load i32, ptr %prefix, align 1
  %raw = icmp eq i32 %mode, 12
  br i1 %raw, label %rawupdate, label %normalupdate
rawupdate:
  br label %updatejoin
normalupdate:
  %factor = load i32, ptr %prior, align 1
  %product = xor i32 %old, %factor
  br label %updatejoin
updatejoin:
  %update = phi i32 [0, %rawupdate], [%product, %normalupdate]
  %called = icmp eq i32 %mode, 4
  br i1 %called, label %call, label %testbyte
call:
  call void @window_mutate(ptr %p)
  br label %startread
testbyte:
  %partial = icmp eq i32 %mode, 3
  br i1 %partial, label %byte, label %normal
byte:
  %bytep = getelementptr i8, ptr %p, i64 3
  store i8 83, ptr %bytep, align 1
  br label %startread
normal:
  %overlap = icmp eq i32 %mode, 1
  %future = icmp eq i32 %mode, 2
  %unknown = icmp eq i32 %mode, 5
  %previousp = getelementptr i32, ptr %p, i64 -1
  %nextp = getelementptr i32, ptr %p, i64 1
  %p0 = select i1 %future, ptr %nextp, ptr %previousp
  %p1 = select i1 %overlap, ptr %p, ptr %p0
  %written = select i1 %unknown, ptr %q, ptr %p1
  store i32 %update, ptr %written, align 1
  br label %startread
startread:
  br label %read
read:
  %i = phi i64 [0, %startread], [%ni, %read]
  %src0 = getelementptr i32, ptr %p, i64 %i
  %src = getelementptr i32, ptr %src0, i64 1
  %dst = getelementptr i32, ptr %cache, i64 %i
  %value = load i32, ptr %src, align 1
  store i32 %value, ptr %dst, align 1
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, %lanes
  br i1 %more, label %read, label %sharedtest
sharedtest:
  %shared = icmp eq i32 %mode, 10
  br i1 %shared, label %sharedcase, label %retaintest
sharedcase:
  %sharedvalue = load i32, ptr %cache, align 1
  store i32 %sharedvalue, ptr %q, align 1
  br label %retaintest
retaintest:
  %ordered = icmp eq i32 %mode, 11
  %retain = or i1 %ordered, %raw
  br i1 %retain, label %copy, label %startwrite
copy:
  %c = phi i64 [0, %retaintest], [%nc, %copy]
  %cp = getelementptr i32, ptr %cache, i64 %c
  %dp = getelementptr i32, ptr %p, i64 %c
  %cv = load i32, ptr %cp, align 1
  store i32 %cv, ptr %dp, align 1
  %nc = add i64 %c, 1
  %morecopy = icmp ult i64 %nc, %lanes
  br i1 %morecopy, label %copy, label %startwrite
startwrite:
  br label %write
write:
  %j = phi i64 [0, %startwrite], [%nj, %emit]
  %fp = getelementptr i32, ptr %cache, i64 %j
  %f = load i32, ptr %fp, align 1
  %first = icmp eq i64 %j, 0
  br i1 %first, label %prefixcase, label %body
prefixcase:
  br label %result
body:
  %previous = sub i64 %j, 1
  %permutation = icmp eq i32 %mode, 8
  %firstswap = icmp eq i64 %j, 1
  %secondswap = icmp eq i64 %j, 2
  %pidx0 = select i1 %firstswap, i64 1, i64 %previous
  %pidx1 = select i1 %secondswap, i64 0, i64 %pidx0
  %pidx = select i1 %permutation, i64 %pidx1, i64 %previous
  %bp = getelementptr i32, ptr %cache, i64 %pidx
  %b = load i32, ptr %bp, align 1
  br label %result
result:
  %term = phi i32 [%old, %prefixcase], [%b, %body]
  br i1 %raw, label %rawresult, label %normalresult
rawresult:
  br label %emit
normalresult:
  %multiplied = xor i32 %f, %term
  br label %emit
emit:
  %final = phi i32 [%term, %rawresult], [%multiplied, %normalresult]
  %op = getelementptr i32, ptr %out, i64 %j
  store i32 %final, ptr %op, align 1
  %nj = add i64 %j, 1
  %keep = icmp ult i64 %nj, %lanes
  br i1 %keep, label %write, label %done
done:
  ret void
}

define internal void @fill_i64(ptr %base, i32 %seed, i1 %raw) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %small = trunc i64 %i to i32
  %varied = xor i32 %seed, %small
  %masked = and i32 %varied, 15
  %signed = sub i32 %masked, 7
  %value = sext i32 %signed to i64
  %p = getelementptr i64, ptr %base, i64 %i
  store i64 %value, ptr %p, align 1
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, 64
  br i1 %more, label %loop, label %done
done:
  ret void
}

define internal void @reference_i64(ptr %base, ptr %out, i64 %index, ptr %q, i32 %mode, i64 %lanes) {
entry:
  %cache = alloca [16 x i64], align 8
  %p = getelementptr i64, ptr %base, i64 %index
  %prior = getelementptr i64, ptr %p, i64 -2
  %wrong = icmp eq i32 %mode, 9
  %prefix = select i1 %wrong, ptr %prior, ptr %p
  %old = load i64, ptr %prefix, align 1
  %raw = icmp eq i32 %mode, 12
  br i1 %raw, label %rawupdate, label %normalupdate
rawupdate:
  br label %updatejoin
normalupdate:
  %factor = load i64, ptr %prior, align 1
  %product = xor i64 %old, %factor
  br label %updatejoin
updatejoin:
  %update = phi i64 [0, %rawupdate], [%product, %normalupdate]
  %called = icmp eq i32 %mode, 4
  br i1 %called, label %call, label %testbyte
call:
  call void @window_mutate(ptr %p)
  br label %startread
testbyte:
  %partial = icmp eq i32 %mode, 3
  br i1 %partial, label %byte, label %normal
byte:
  %bytep = getelementptr i8, ptr %p, i64 3
  store i8 83, ptr %bytep, align 1
  br label %startread
normal:
  %overlap = icmp eq i32 %mode, 1
  %future = icmp eq i32 %mode, 2
  %unknown = icmp eq i32 %mode, 5
  %previousp = getelementptr i64, ptr %p, i64 -1
  %nextp = getelementptr i64, ptr %p, i64 1
  %p0 = select i1 %future, ptr %nextp, ptr %previousp
  %p1 = select i1 %overlap, ptr %p, ptr %p0
  %written = select i1 %unknown, ptr %q, ptr %p1
  store i64 %update, ptr %written, align 1
  br label %startread
startread:
  br label %read
read:
  %i = phi i64 [0, %startread], [%ni, %read]
  %src0 = getelementptr i64, ptr %p, i64 %i
  %src = getelementptr i64, ptr %src0, i64 1
  %dst = getelementptr i64, ptr %cache, i64 %i
  %value = load i64, ptr %src, align 1
  store i64 %value, ptr %dst, align 1
  %ni = add i64 %i, 1
  %more = icmp ult i64 %ni, %lanes
  br i1 %more, label %read, label %sharedtest
sharedtest:
  %shared = icmp eq i32 %mode, 10
  br i1 %shared, label %sharedcase, label %retaintest
sharedcase:
  %sharedvalue = load i64, ptr %cache, align 1
  store i64 %sharedvalue, ptr %q, align 1
  br label %retaintest
retaintest:
  %ordered = icmp eq i32 %mode, 11
  %retain = or i1 %ordered, %raw
  br i1 %retain, label %copy, label %startwrite
copy:
  %c = phi i64 [0, %retaintest], [%nc, %copy]
  %cp = getelementptr i64, ptr %cache, i64 %c
  %dp = getelementptr i64, ptr %p, i64 %c
  %cv = load i64, ptr %cp, align 1
  store i64 %cv, ptr %dp, align 1
  %nc = add i64 %c, 1
  %morecopy = icmp ult i64 %nc, %lanes
  br i1 %morecopy, label %copy, label %startwrite
startwrite:
  br label %write
write:
  %j = phi i64 [0, %startwrite], [%nj, %emit]
  %fp = getelementptr i64, ptr %cache, i64 %j
  %f = load i64, ptr %fp, align 1
  %first = icmp eq i64 %j, 0
  br i1 %first, label %prefixcase, label %body
prefixcase:
  br label %result
body:
  %previous = sub i64 %j, 1
  %permutation = icmp eq i32 %mode, 8
  %firstswap = icmp eq i64 %j, 1
  %secondswap = icmp eq i64 %j, 2
  %pidx0 = select i1 %firstswap, i64 1, i64 %previous
  %pidx1 = select i1 %secondswap, i64 0, i64 %pidx0
  %pidx = select i1 %permutation, i64 %pidx1, i64 %previous
  %bp = getelementptr i64, ptr %cache, i64 %pidx
  %b = load i64, ptr %bp, align 1
  br label %result
result:
  %term = phi i64 [%old, %prefixcase], [%b, %body]
  br i1 %raw, label %rawresult, label %normalresult
rawresult:
  br label %emit
normalresult:
  %multiplied = xor i64 %f, %term
  br label %emit
emit:
  %final = phi i64 [%term, %rawresult], [%multiplied, %normalresult]
  %op = getelementptr i64, ptr %out, i64 %j
  store i64 %final, ptr %op, align 1
  %nj = add i64 %j, 1
  %keep = icmp ult i64 %nj, %lanes
  br i1 %keep, label %write, label %done
done:
  ret void
}

define i32 @main() {
entry:
  %basea = getelementptr i8, ptr @actual, i64 1
  %baseb = getelementptr i8, ptr @expected, i64 1
  br label %loop
loop:
  %case = phi i32 [0, %entry], [%next, %loop]
  %seed = lshr i32 %case, 2
  %small = and i32 %case, 7
  %wide = zext i32 %small to i64
  %index = add i64 %wide, 2
  %mode = and i32 %case, 3
  %m0 = icmp eq i32 %mode, 0
  %m1 = icmp eq i32 %mode, 1
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea0 = getelementptr double, ptr %basea, i64 %index
  %sameb0 = getelementptr double, ptr %baseb, i64 %index
  %shifta0 = getelementptr double, ptr %samea0, i64 1
  %shiftb0 = getelementptr double, ptr %sameb0, i64 1
  %qa0 = getelementptr double, ptr %samea0, i64 -1
  %qb0 = getelementptr double, ptr %sameb0, i64 -1
  %qoa0 = select i1 %m0, ptr %samea0, ptr %qa0
  %qob0 = select i1 %m0, ptr %sameb0, ptr %qb0
  %sepa0 = getelementptr double, ptr %basea, i64 32
  %sepb0 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa0 = select i1 %m1, ptr %shifta0, ptr %sepa0
  %candidate_outb0 = select i1 %m1, ptr %shiftb0, ptr %sepb0
  %outa0 = select i1 %m0, ptr %samea0, ptr %candidate_outa0
  %outb0 = select i1 %m0, ptr %sameb0, ptr %candidate_outb0
  call void @shifted_window_f64(ptr %basea, ptr %outa0, i64 %index, ptr %qoa0)
  call void @reference_f64(ptr %baseb, ptr %outb0, i64 %index, ptr %qob0, i32 0, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %basea, i32 %seed, i1 false)
  call void @fill_f32(ptr %baseb, i32 %seed, i1 false)
  %samea1 = getelementptr float, ptr %basea, i64 %index
  %sameb1 = getelementptr float, ptr %baseb, i64 %index
  %shifta1 = getelementptr float, ptr %samea1, i64 1
  %shiftb1 = getelementptr float, ptr %sameb1, i64 1
  %qa1 = getelementptr float, ptr %samea1, i64 -1
  %qb1 = getelementptr float, ptr %sameb1, i64 -1
  %qoa1 = select i1 %m0, ptr %samea1, ptr %qa1
  %qob1 = select i1 %m0, ptr %sameb1, ptr %qb1
  %sepa1 = getelementptr float, ptr %basea, i64 32
  %sepb1 = getelementptr float, ptr %baseb, i64 32
  %candidate_outa1 = select i1 %m1, ptr %shifta1, ptr %sepa1
  %candidate_outb1 = select i1 %m1, ptr %shiftb1, ptr %sepb1
  %outa1 = select i1 %m0, ptr %samea1, ptr %candidate_outa1
  %outb1 = select i1 %m0, ptr %sameb1, ptr %candidate_outb1
  call void @shifted_window_f32(ptr %basea, ptr %outa1, i64 %index, ptr %qoa1)
  call void @reference_f32(ptr %baseb, ptr %outb1, i64 %index, ptr %qob1, i32 0, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea2 = getelementptr double, ptr %basea, i64 %index
  %sameb2 = getelementptr double, ptr %baseb, i64 %index
  %shifta2 = getelementptr double, ptr %samea2, i64 1
  %shiftb2 = getelementptr double, ptr %sameb2, i64 1
  %qa2 = getelementptr double, ptr %samea2, i64 -1
  %qb2 = getelementptr double, ptr %sameb2, i64 -1
  %qoa2 = select i1 %m0, ptr %samea2, ptr %qa2
  %qob2 = select i1 %m0, ptr %sameb2, ptr %qb2
  %sepa2 = getelementptr double, ptr %basea, i64 32
  %sepb2 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa2 = select i1 %m1, ptr %shifta2, ptr %sepa2
  %candidate_outb2 = select i1 %m1, ptr %shiftb2, ptr %sepb2
  %outa2 = select i1 %m0, ptr %samea2, ptr %candidate_outa2
  %outb2 = select i1 %m0, ptr %sameb2, ptr %candidate_outb2
  call void @window_f64x2(ptr %basea, ptr %outa2, i64 %index, ptr %qoa2)
  call void @reference_f64(ptr %baseb, ptr %outb2, i64 %index, ptr %qob2, i32 0, i64 2)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %basea, i32 %seed, i1 false)
  call void @fill_f32(ptr %baseb, i32 %seed, i1 false)
  %samea3 = getelementptr float, ptr %basea, i64 %index
  %sameb3 = getelementptr float, ptr %baseb, i64 %index
  %shifta3 = getelementptr float, ptr %samea3, i64 1
  %shiftb3 = getelementptr float, ptr %sameb3, i64 1
  %qa3 = getelementptr float, ptr %samea3, i64 -1
  %qb3 = getelementptr float, ptr %sameb3, i64 -1
  %qoa3 = select i1 %m0, ptr %samea3, ptr %qa3
  %qob3 = select i1 %m0, ptr %sameb3, ptr %qb3
  %sepa3 = getelementptr float, ptr %basea, i64 32
  %sepb3 = getelementptr float, ptr %baseb, i64 32
  %candidate_outa3 = select i1 %m1, ptr %shifta3, ptr %sepa3
  %candidate_outb3 = select i1 %m1, ptr %shiftb3, ptr %sepb3
  %outa3 = select i1 %m0, ptr %samea3, ptr %candidate_outa3
  %outb3 = select i1 %m0, ptr %sameb3, ptr %candidate_outb3
  call void @window_f32x8(ptr %basea, ptr %outa3, i64 %index, ptr %qoa3)
  call void @reference_f32(ptr %baseb, ptr %outb3, i64 %index, ptr %qob3, i32 0, i64 8)
  call void @compare()
  call void @reset()
  call void @fill_i8(ptr %basea, i32 %seed, i1 false)
  call void @fill_i8(ptr %baseb, i32 %seed, i1 false)
  %samea4 = getelementptr i8, ptr %basea, i64 %index
  %sameb4 = getelementptr i8, ptr %baseb, i64 %index
  %shifta4 = getelementptr i8, ptr %samea4, i64 1
  %shiftb4 = getelementptr i8, ptr %sameb4, i64 1
  %qa4 = getelementptr i8, ptr %samea4, i64 -1
  %qb4 = getelementptr i8, ptr %sameb4, i64 -1
  %qoa4 = select i1 %m0, ptr %samea4, ptr %qa4
  %qob4 = select i1 %m0, ptr %sameb4, ptr %qb4
  %sepa4 = getelementptr i8, ptr %basea, i64 32
  %sepb4 = getelementptr i8, ptr %baseb, i64 32
  %candidate_outa4 = select i1 %m1, ptr %shifta4, ptr %sepa4
  %candidate_outb4 = select i1 %m1, ptr %shiftb4, ptr %sepb4
  %outa4 = select i1 %m0, ptr %samea4, ptr %candidate_outa4
  %outb4 = select i1 %m0, ptr %sameb4, ptr %candidate_outb4
  call void @window_i8(ptr %basea, ptr %outa4, i64 %index, ptr %qoa4)
  call void @reference_i8(ptr %baseb, ptr %outb4, i64 %index, ptr %qob4, i32 0, i64 16)
  call void @compare()
  call void @reset()
  call void @fill_i16(ptr %basea, i32 %seed, i1 false)
  call void @fill_i16(ptr %baseb, i32 %seed, i1 false)
  %samea5 = getelementptr i16, ptr %basea, i64 %index
  %sameb5 = getelementptr i16, ptr %baseb, i64 %index
  %shifta5 = getelementptr i16, ptr %samea5, i64 1
  %shiftb5 = getelementptr i16, ptr %sameb5, i64 1
  %qa5 = getelementptr i16, ptr %samea5, i64 -1
  %qb5 = getelementptr i16, ptr %sameb5, i64 -1
  %qoa5 = select i1 %m0, ptr %samea5, ptr %qa5
  %qob5 = select i1 %m0, ptr %sameb5, ptr %qb5
  %sepa5 = getelementptr i16, ptr %basea, i64 32
  %sepb5 = getelementptr i16, ptr %baseb, i64 32
  %candidate_outa5 = select i1 %m1, ptr %shifta5, ptr %sepa5
  %candidate_outb5 = select i1 %m1, ptr %shiftb5, ptr %sepb5
  %outa5 = select i1 %m0, ptr %samea5, ptr %candidate_outa5
  %outb5 = select i1 %m0, ptr %sameb5, ptr %candidate_outb5
  call void @window_i16(ptr %basea, ptr %outa5, i64 %index, ptr %qoa5)
  call void @reference_i16(ptr %baseb, ptr %outb5, i64 %index, ptr %qob5, i32 0, i64 8)
  call void @compare()
  call void @reset()
  call void @fill_i32(ptr %basea, i32 %seed, i1 false)
  call void @fill_i32(ptr %baseb, i32 %seed, i1 false)
  %samea6 = getelementptr i32, ptr %basea, i64 %index
  %sameb6 = getelementptr i32, ptr %baseb, i64 %index
  %shifta6 = getelementptr i32, ptr %samea6, i64 1
  %shiftb6 = getelementptr i32, ptr %sameb6, i64 1
  %qa6 = getelementptr i32, ptr %samea6, i64 -1
  %qb6 = getelementptr i32, ptr %sameb6, i64 -1
  %qoa6 = select i1 %m0, ptr %samea6, ptr %qa6
  %qob6 = select i1 %m0, ptr %sameb6, ptr %qb6
  %sepa6 = getelementptr i32, ptr %basea, i64 32
  %sepb6 = getelementptr i32, ptr %baseb, i64 32
  %candidate_outa6 = select i1 %m1, ptr %shifta6, ptr %sepa6
  %candidate_outb6 = select i1 %m1, ptr %shiftb6, ptr %sepb6
  %outa6 = select i1 %m0, ptr %samea6, ptr %candidate_outa6
  %outb6 = select i1 %m0, ptr %sameb6, ptr %candidate_outb6
  call void @window_i32(ptr %basea, ptr %outa6, i64 %index, ptr %qoa6)
  call void @reference_i32(ptr %baseb, ptr %outb6, i64 %index, ptr %qob6, i32 0, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_i64(ptr %basea, i32 %seed, i1 false)
  call void @fill_i64(ptr %baseb, i32 %seed, i1 false)
  %samea7 = getelementptr i64, ptr %basea, i64 %index
  %sameb7 = getelementptr i64, ptr %baseb, i64 %index
  %shifta7 = getelementptr i64, ptr %samea7, i64 1
  %shiftb7 = getelementptr i64, ptr %sameb7, i64 1
  %qa7 = getelementptr i64, ptr %samea7, i64 -1
  %qb7 = getelementptr i64, ptr %sameb7, i64 -1
  %qoa7 = select i1 %m0, ptr %samea7, ptr %qa7
  %qob7 = select i1 %m0, ptr %sameb7, ptr %qb7
  %sepa7 = getelementptr i64, ptr %basea, i64 32
  %sepb7 = getelementptr i64, ptr %baseb, i64 32
  %candidate_outa7 = select i1 %m1, ptr %shifta7, ptr %sepa7
  %candidate_outb7 = select i1 %m1, ptr %shiftb7, ptr %sepb7
  %outa7 = select i1 %m0, ptr %samea7, ptr %candidate_outa7
  %outb7 = select i1 %m0, ptr %sameb7, ptr %candidate_outb7
  call void @window_i64(ptr %basea, ptr %outa7, i64 %index, ptr %qoa7)
  call void @reference_i64(ptr %baseb, ptr %outb7, i64 %index, ptr %qob7, i32 0, i64 2)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea8 = getelementptr double, ptr %basea, i64 %index
  %sameb8 = getelementptr double, ptr %baseb, i64 %index
  %shifta8 = getelementptr double, ptr %samea8, i64 1
  %shiftb8 = getelementptr double, ptr %sameb8, i64 1
  %qa8 = getelementptr double, ptr %samea8, i64 -1
  %qb8 = getelementptr double, ptr %sameb8, i64 -1
  %qoa8 = select i1 %m0, ptr %samea8, ptr %qa8
  %qob8 = select i1 %m0, ptr %sameb8, ptr %qb8
  %sepa8 = getelementptr double, ptr %basea, i64 32
  %sepb8 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa8 = select i1 %m1, ptr %shifta8, ptr %sepa8
  %candidate_outb8 = select i1 %m1, ptr %shiftb8, ptr %sepb8
  %outa8 = select i1 %m0, ptr %samea8, ptr %candidate_outa8
  %outb8 = select i1 %m0, ptr %sameb8, ptr %candidate_outb8
  call void @window_overlap(ptr %basea, ptr %outa8, i64 %index, ptr %qoa8)
  call void @reference_f64(ptr %baseb, ptr %outb8, i64 %index, ptr %qob8, i32 1, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea9 = getelementptr double, ptr %basea, i64 %index
  %sameb9 = getelementptr double, ptr %baseb, i64 %index
  %shifta9 = getelementptr double, ptr %samea9, i64 1
  %shiftb9 = getelementptr double, ptr %sameb9, i64 1
  %qa9 = getelementptr double, ptr %samea9, i64 -1
  %qb9 = getelementptr double, ptr %sameb9, i64 -1
  %qoa9 = select i1 %m0, ptr %samea9, ptr %qa9
  %qob9 = select i1 %m0, ptr %sameb9, ptr %qb9
  %sepa9 = getelementptr double, ptr %basea, i64 32
  %sepb9 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa9 = select i1 %m1, ptr %shifta9, ptr %sepa9
  %candidate_outb9 = select i1 %m1, ptr %shiftb9, ptr %sepb9
  %outa9 = select i1 %m0, ptr %samea9, ptr %candidate_outa9
  %outb9 = select i1 %m0, ptr %sameb9, ptr %candidate_outb9
  call void @window_future_store(ptr %basea, ptr %outa9, i64 %index, ptr %qoa9)
  call void @reference_f64(ptr %baseb, ptr %outb9, i64 %index, ptr %qob9, i32 2, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea10 = getelementptr double, ptr %basea, i64 %index
  %sameb10 = getelementptr double, ptr %baseb, i64 %index
  %shifta10 = getelementptr double, ptr %samea10, i64 1
  %shiftb10 = getelementptr double, ptr %sameb10, i64 1
  %qa10 = getelementptr double, ptr %samea10, i64 -1
  %qb10 = getelementptr double, ptr %sameb10, i64 -1
  %qoa10 = select i1 %m0, ptr %samea10, ptr %qa10
  %qob10 = select i1 %m0, ptr %sameb10, ptr %qb10
  %sepa10 = getelementptr double, ptr %basea, i64 32
  %sepb10 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa10 = select i1 %m1, ptr %shifta10, ptr %sepa10
  %candidate_outb10 = select i1 %m1, ptr %shiftb10, ptr %sepb10
  %outa10 = select i1 %m0, ptr %samea10, ptr %candidate_outa10
  %outb10 = select i1 %m0, ptr %sameb10, ptr %candidate_outb10
  call void @window_partial_overlap(ptr %basea, ptr %outa10, i64 %index, ptr %qoa10)
  call void @reference_f64(ptr %baseb, ptr %outb10, i64 %index, ptr %qob10, i32 3, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea11 = getelementptr double, ptr %basea, i64 %index
  %sameb11 = getelementptr double, ptr %baseb, i64 %index
  %shifta11 = getelementptr double, ptr %samea11, i64 1
  %shiftb11 = getelementptr double, ptr %sameb11, i64 1
  %qa11 = getelementptr double, ptr %samea11, i64 -1
  %qb11 = getelementptr double, ptr %sameb11, i64 -1
  %qoa11 = select i1 %m0, ptr %samea11, ptr %qa11
  %qob11 = select i1 %m0, ptr %sameb11, ptr %qb11
  %sepa11 = getelementptr double, ptr %basea, i64 32
  %sepb11 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa11 = select i1 %m1, ptr %shifta11, ptr %sepa11
  %candidate_outb11 = select i1 %m1, ptr %shiftb11, ptr %sepb11
  %outa11 = select i1 %m0, ptr %samea11, ptr %candidate_outa11
  %outb11 = select i1 %m0, ptr %sameb11, ptr %candidate_outb11
  call void @window_call(ptr %basea, ptr %outa11, i64 %index, ptr %qoa11)
  call void @reference_f64(ptr %baseb, ptr %outb11, i64 %index, ptr %qob11, i32 4, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea12 = getelementptr double, ptr %basea, i64 %index
  %sameb12 = getelementptr double, ptr %baseb, i64 %index
  %shifta12 = getelementptr double, ptr %samea12, i64 1
  %shiftb12 = getelementptr double, ptr %sameb12, i64 1
  %qa12 = getelementptr double, ptr %samea12, i64 -1
  %qb12 = getelementptr double, ptr %sameb12, i64 -1
  %qoa12 = select i1 %m0, ptr %samea12, ptr %qa12
  %qob12 = select i1 %m0, ptr %sameb12, ptr %qb12
  %sepa12 = getelementptr double, ptr %basea, i64 32
  %sepb12 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa12 = select i1 %m1, ptr %shifta12, ptr %sepa12
  %candidate_outb12 = select i1 %m1, ptr %shiftb12, ptr %sepb12
  %outa12 = select i1 %m0, ptr %samea12, ptr %candidate_outa12
  %outb12 = select i1 %m0, ptr %sameb12, ptr %candidate_outb12
  call void @window_unknown(ptr %basea, ptr %outa12, i64 %index, ptr %qoa12)
  call void @reference_f64(ptr %baseb, ptr %outb12, i64 %index, ptr %qob12, i32 5, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea13 = getelementptr double, ptr %basea, i64 %index
  %sameb13 = getelementptr double, ptr %baseb, i64 %index
  %shifta13 = getelementptr double, ptr %samea13, i64 1
  %shiftb13 = getelementptr double, ptr %sameb13, i64 1
  %qa13 = getelementptr double, ptr %samea13, i64 -1
  %qb13 = getelementptr double, ptr %sameb13, i64 -1
  %qoa13 = select i1 %m0, ptr %samea13, ptr %qa13
  %qob13 = select i1 %m0, ptr %sameb13, ptr %qb13
  %sepa13 = getelementptr double, ptr %basea, i64 32
  %sepb13 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa13 = select i1 %m1, ptr %shifta13, ptr %sepa13
  %candidate_outb13 = select i1 %m1, ptr %shiftb13, ptr %sepb13
  %outa13 = select i1 %m0, ptr %samea13, ptr %candidate_outa13
  %outb13 = select i1 %m0, ptr %sameb13, ptr %candidate_outb13
  call void @window_volatile_scalar(ptr %basea, ptr %outa13, i64 %index, ptr %qoa13)
  call void @reference_f64(ptr %baseb, ptr %outb13, i64 %index, ptr %qob13, i32 6, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea14 = getelementptr double, ptr %basea, i64 %index
  %sameb14 = getelementptr double, ptr %baseb, i64 %index
  %shifta14 = getelementptr double, ptr %samea14, i64 1
  %shiftb14 = getelementptr double, ptr %sameb14, i64 1
  %qa14 = getelementptr double, ptr %samea14, i64 -1
  %qb14 = getelementptr double, ptr %sameb14, i64 -1
  %qoa14 = select i1 %m0, ptr %samea14, ptr %qa14
  %qob14 = select i1 %m0, ptr %sameb14, ptr %qb14
  %sepa14 = getelementptr double, ptr %basea, i64 32
  %sepb14 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa14 = select i1 %m1, ptr %shifta14, ptr %sepa14
  %candidate_outb14 = select i1 %m1, ptr %shiftb14, ptr %sepb14
  %outa14 = select i1 %m0, ptr %samea14, ptr %candidate_outa14
  %outb14 = select i1 %m0, ptr %sameb14, ptr %candidate_outb14
  call void @window_volatile_vector(ptr %basea, ptr %outa14, i64 %index, ptr %qoa14)
  call void @reference_f64(ptr %baseb, ptr %outb14, i64 %index, ptr %qob14, i32 7, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea15 = getelementptr double, ptr %basea, i64 %index
  %sameb15 = getelementptr double, ptr %baseb, i64 %index
  %shifta15 = getelementptr double, ptr %samea15, i64 1
  %shiftb15 = getelementptr double, ptr %sameb15, i64 1
  %qa15 = getelementptr double, ptr %samea15, i64 -1
  %qb15 = getelementptr double, ptr %sameb15, i64 -1
  %qoa15 = select i1 %m0, ptr %samea15, ptr %qa15
  %qob15 = select i1 %m0, ptr %sameb15, ptr %qb15
  %sepa15 = getelementptr double, ptr %basea, i64 32
  %sepb15 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa15 = select i1 %m1, ptr %shifta15, ptr %sepa15
  %candidate_outb15 = select i1 %m1, ptr %shiftb15, ptr %sepb15
  %outa15 = select i1 %m0, ptr %samea15, ptr %candidate_outa15
  %outb15 = select i1 %m0, ptr %sameb15, ptr %candidate_outb15
  call void @window_permutation(ptr %basea, ptr %outa15, i64 %index, ptr %qoa15)
  call void @reference_f64(ptr %baseb, ptr %outb15, i64 %index, ptr %qob15, i32 8, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea16 = getelementptr double, ptr %basea, i64 %index
  %sameb16 = getelementptr double, ptr %baseb, i64 %index
  %shifta16 = getelementptr double, ptr %samea16, i64 1
  %shiftb16 = getelementptr double, ptr %sameb16, i64 1
  %qa16 = getelementptr double, ptr %samea16, i64 -1
  %qb16 = getelementptr double, ptr %sameb16, i64 -1
  %qoa16 = select i1 %m0, ptr %samea16, ptr %qa16
  %qob16 = select i1 %m0, ptr %sameb16, ptr %qb16
  %sepa16 = getelementptr double, ptr %basea, i64 32
  %sepb16 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa16 = select i1 %m1, ptr %shifta16, ptr %sepa16
  %candidate_outb16 = select i1 %m1, ptr %shiftb16, ptr %sepb16
  %outa16 = select i1 %m0, ptr %samea16, ptr %candidate_outa16
  %outb16 = select i1 %m0, ptr %sameb16, ptr %candidate_outb16
  call void @window_wrong_prefix(ptr %basea, ptr %outa16, i64 %index, ptr %qoa16)
  call void @reference_f64(ptr %baseb, ptr %outb16, i64 %index, ptr %qob16, i32 9, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea17 = getelementptr double, ptr %basea, i64 %index
  %sameb17 = getelementptr double, ptr %baseb, i64 %index
  %shifta17 = getelementptr double, ptr %samea17, i64 1
  %shiftb17 = getelementptr double, ptr %sameb17, i64 1
  %qa17 = getelementptr double, ptr %samea17, i64 -1
  %qb17 = getelementptr double, ptr %sameb17, i64 -1
  %qoa17 = select i1 %m0, ptr %samea17, ptr %qa17
  %qob17 = select i1 %m0, ptr %sameb17, ptr %qb17
  %sepa17 = getelementptr double, ptr %basea, i64 32
  %sepb17 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa17 = select i1 %m1, ptr %shifta17, ptr %sepa17
  %candidate_outb17 = select i1 %m1, ptr %shiftb17, ptr %sepb17
  %outa17 = select i1 %m0, ptr %samea17, ptr %candidate_outa17
  %outb17 = select i1 %m0, ptr %sameb17, ptr %candidate_outb17
  call void @window_shared_shift(ptr %basea, ptr %outa17, i64 %index, ptr %qoa17)
  call void @reference_f64(ptr %baseb, ptr %outb17, i64 %index, ptr %qob17, i32 10, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea18 = getelementptr double, ptr %basea, i64 %index
  %sameb18 = getelementptr double, ptr %baseb, i64 %index
  %shifta18 = getelementptr double, ptr %samea18, i64 1
  %shiftb18 = getelementptr double, ptr %sameb18, i64 1
  %qa18 = getelementptr double, ptr %samea18, i64 -1
  %qb18 = getelementptr double, ptr %sameb18, i64 -1
  %qoa18 = select i1 %m0, ptr %samea18, ptr %qa18
  %qob18 = select i1 %m0, ptr %sameb18, ptr %qb18
  %sepa18 = getelementptr double, ptr %basea, i64 32
  %sepb18 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa18 = select i1 %m1, ptr %shifta18, ptr %sepa18
  %candidate_outb18 = select i1 %m1, ptr %shiftb18, ptr %sepb18
  %outa18 = select i1 %m0, ptr %samea18, ptr %candidate_outa18
  %outb18 = select i1 %m0, ptr %sameb18, ptr %candidate_outb18
  call void @window_ordered_use(ptr %basea, ptr %outa18, i64 %index, ptr %qoa18)
  call void @reference_f64(ptr %baseb, ptr %outb18, i64 %index, ptr %qob18, i32 11, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 true)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 true)
  %samea19 = getelementptr double, ptr %basea, i64 %index
  %sameb19 = getelementptr double, ptr %baseb, i64 %index
  %shifta19 = getelementptr double, ptr %samea19, i64 1
  %shiftb19 = getelementptr double, ptr %sameb19, i64 1
  %qa19 = getelementptr double, ptr %samea19, i64 -1
  %qb19 = getelementptr double, ptr %sameb19, i64 -1
  %qoa19 = select i1 %m0, ptr %samea19, ptr %qa19
  %qob19 = select i1 %m0, ptr %sameb19, ptr %qb19
  %sepa19 = getelementptr double, ptr %basea, i64 32
  %sepb19 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa19 = select i1 %m1, ptr %shifta19, ptr %sepa19
  %candidate_outb19 = select i1 %m1, ptr %shiftb19, ptr %sepb19
  %outa19 = select i1 %m0, ptr %samea19, ptr %candidate_outa19
  %outb19 = select i1 %m0, ptr %sameb19, ptr %candidate_outb19
  call void @window_raw_bits(ptr %basea, ptr %outa19, i64 %index, ptr %qoa19)
  call void @reference_f64(ptr %baseb, ptr %outb19, i64 %index, ptr %qob19, i32 12, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %basea, i32 %seed, i1 true)
  call void @fill_f32(ptr %baseb, i32 %seed, i1 true)
  %samea20 = getelementptr float, ptr %basea, i64 %index
  %sameb20 = getelementptr float, ptr %baseb, i64 %index
  %shifta20 = getelementptr float, ptr %samea20, i64 1
  %shiftb20 = getelementptr float, ptr %sameb20, i64 1
  %qa20 = getelementptr float, ptr %samea20, i64 -1
  %qb20 = getelementptr float, ptr %sameb20, i64 -1
  %qoa20 = select i1 %m0, ptr %samea20, ptr %qa20
  %qob20 = select i1 %m0, ptr %sameb20, ptr %qb20
  %sepa20 = getelementptr float, ptr %basea, i64 32
  %sepb20 = getelementptr float, ptr %baseb, i64 32
  %candidate_outa20 = select i1 %m1, ptr %shifta20, ptr %sepa20
  %candidate_outb20 = select i1 %m1, ptr %shiftb20, ptr %sepb20
  %outa20 = select i1 %m0, ptr %samea20, ptr %candidate_outa20
  %outb20 = select i1 %m0, ptr %sameb20, ptr %candidate_outb20
  call void @window_raw_bits_f32(ptr %basea, ptr %outa20, i64 %index, ptr %qoa20)
  call void @reference_f32(ptr %baseb, ptr %outb20, i64 %index, ptr %qob20, i32 12, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %basea, i32 %seed, i1 false)
  call void @fill_f32(ptr %baseb, i32 %seed, i1 false)
  %samea21 = getelementptr float, ptr %basea, i64 %index
  %sameb21 = getelementptr float, ptr %baseb, i64 %index
  %shifta21 = getelementptr float, ptr %samea21, i64 1
  %shiftb21 = getelementptr float, ptr %sameb21, i64 1
  %qa21 = getelementptr float, ptr %samea21, i64 -1
  %qb21 = getelementptr float, ptr %sameb21, i64 -1
  %qoa21 = select i1 %m0, ptr %samea21, ptr %qa21
  %qob21 = select i1 %m0, ptr %sameb21, ptr %qb21
  %sepa21 = getelementptr float, ptr %basea, i64 32
  %sepb21 = getelementptr float, ptr %baseb, i64 32
  %candidate_outa21 = select i1 %m1, ptr %shifta21, ptr %sepa21
  %candidate_outb21 = select i1 %m1, ptr %shiftb21, ptr %sepb21
  %outa21 = select i1 %m0, ptr %samea21, ptr %candidate_outa21
  %outb21 = select i1 %m0, ptr %sameb21, ptr %candidate_outb21
  call void @shuffle_window_f32(ptr %basea, ptr %outa21, i64 %index, ptr %qoa21)
  call void @reference_f32(ptr %baseb, ptr %outb21, i64 %index, ptr %qob21, i32 0, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea22 = getelementptr double, ptr %basea, i64 %index
  %sameb22 = getelementptr double, ptr %baseb, i64 %index
  %shifta22 = getelementptr double, ptr %samea22, i64 1
  %shiftb22 = getelementptr double, ptr %sameb22, i64 1
  %qa22 = getelementptr double, ptr %samea22, i64 -1
  %qb22 = getelementptr double, ptr %sameb22, i64 -1
  %qoa22 = select i1 %m0, ptr %samea22, ptr %qa22
  %qob22 = select i1 %m0, ptr %sameb22, ptr %qb22
  %sepa22 = getelementptr double, ptr %basea, i64 32
  %sepb22 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa22 = select i1 %m1, ptr %shifta22, ptr %sepa22
  %candidate_outb22 = select i1 %m1, ptr %shiftb22, ptr %sepb22
  %outa22 = select i1 %m0, ptr %samea22, ptr %candidate_outa22
  %outb22 = select i1 %m0, ptr %sameb22, ptr %candidate_outb22
  call void @shuffle_window_f64(ptr %basea, ptr %outa22, i64 %index, ptr %qoa22)
  call void @reference_f64(ptr %baseb, ptr %outb22, i64 %index, ptr %qob22, i32 0, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %basea, i32 %seed, i1 false)
  call void @fill_f32(ptr %baseb, i32 %seed, i1 false)
  %samea23 = getelementptr float, ptr %basea, i64 %index
  %sameb23 = getelementptr float, ptr %baseb, i64 %index
  %shifta23 = getelementptr float, ptr %samea23, i64 1
  %shiftb23 = getelementptr float, ptr %sameb23, i64 1
  %qa23 = getelementptr float, ptr %samea23, i64 -1
  %qb23 = getelementptr float, ptr %sameb23, i64 -1
  %qoa23 = select i1 %m0, ptr %samea23, ptr %qa23
  %qob23 = select i1 %m0, ptr %sameb23, ptr %qb23
  %sepa23 = getelementptr float, ptr %basea, i64 32
  %sepb23 = getelementptr float, ptr %baseb, i64 32
  %candidate_outa23 = select i1 %m1, ptr %shifta23, ptr %sepa23
  %candidate_outb23 = select i1 %m1, ptr %shiftb23, ptr %sepb23
  %outa23 = select i1 %m0, ptr %samea23, ptr %candidate_outa23
  %outb23 = select i1 %m0, ptr %sameb23, ptr %candidate_outb23
  call void @shuffle_window_bad_mask(ptr %basea, ptr %outa23, i64 %index, ptr %qoa23)
  call void @reference_f32(ptr %baseb, ptr %outb23, i64 %index, ptr %qob23, i32 8, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f64(ptr %basea, i32 %seed, i1 false)
  call void @fill_f64(ptr %baseb, i32 %seed, i1 false)
  %samea24 = getelementptr double, ptr %basea, i64 %index
  %sameb24 = getelementptr double, ptr %baseb, i64 %index
  %shifta24 = getelementptr double, ptr %samea24, i64 1
  %shiftb24 = getelementptr double, ptr %sameb24, i64 1
  %qa24 = getelementptr double, ptr %samea24, i64 -1
  %qb24 = getelementptr double, ptr %sameb24, i64 -1
  %qoa24 = select i1 %m0, ptr %samea24, ptr %qa24
  %qob24 = select i1 %m0, ptr %sameb24, ptr %qb24
  %sepa24 = getelementptr double, ptr %basea, i64 32
  %sepb24 = getelementptr double, ptr %baseb, i64 32
  %candidate_outa24 = select i1 %m1, ptr %shifta24, ptr %sepa24
  %candidate_outb24 = select i1 %m1, ptr %shiftb24, ptr %sepb24
  %outa24 = select i1 %m0, ptr %samea24, ptr %candidate_outa24
  %outb24 = select i1 %m0, ptr %sameb24, ptr %candidate_outb24
  call void @shuffle_window_volatile(ptr %basea, ptr %outa24, i64 %index, ptr %qoa24)
  call void @reference_f64(ptr %baseb, ptr %outb24, i64 %index, ptr %qob24, i32 6, i64 4)
  call void @compare()
  call void @reset()
  call void @fill_f32(ptr %basea, i32 %seed, i1 true)
  call void @fill_f32(ptr %baseb, i32 %seed, i1 true)
  %samea25 = getelementptr float, ptr %basea, i64 %index
  %sameb25 = getelementptr float, ptr %baseb, i64 %index
  %shifta25 = getelementptr float, ptr %samea25, i64 1
  %shiftb25 = getelementptr float, ptr %sameb25, i64 1
  %qa25 = getelementptr float, ptr %samea25, i64 -1
  %qb25 = getelementptr float, ptr %sameb25, i64 -1
  %qoa25 = select i1 %m0, ptr %samea25, ptr %qa25
  %qob25 = select i1 %m0, ptr %sameb25, ptr %qb25
  %sepa25 = getelementptr float, ptr %basea, i64 32
  %sepb25 = getelementptr float, ptr %baseb, i64 32
  %candidate_outa25 = select i1 %m1, ptr %shifta25, ptr %sepa25
  %candidate_outb25 = select i1 %m1, ptr %shiftb25, ptr %sepb25
  %outa25 = select i1 %m0, ptr %samea25, ptr %candidate_outa25
  %outb25 = select i1 %m0, ptr %sameb25, ptr %candidate_outb25
  call void @shuffle_window_raw_bits(ptr %basea, ptr %outa25, i64 %index, ptr %qoa25)
  call void @reference_f32(ptr %baseb, ptr %outb25, i64 %index, ptr %qob25, i32 12, i64 4)
  call void @compare()
  %next = add i32 %case, 1
  %more = icmp ult i32 %next, 128
  br i1 %more, label %loop, label %done
done:
  %result = load i32, ptr @failures
  ret i32 %result
}
