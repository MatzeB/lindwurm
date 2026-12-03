; Runs the functions of cache_state.ll that user code may run on an AVX2
; machine: a failed check prints its name, and the exit status counts the
; failures. With an argument it also runs the WAITPKG waits.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

declare void @spin(ptr)
declare i32 @pause_between(ptr, i32)
declare void @fences(ptr, i32)
declare i32 @flush_between(ptr, i32)
declare i32 @mxcsr(ptr, i32)
declare void @mxcsr_vex(ptr)
declare <2 x double> @vzeroupper_live(<2 x double>, <2 x double>, ptr)
declare void @ymm_across_vzeroupper(ptr, ptr)
declare <2 x double> @vzeroall_live(<2 x double>, <2 x double>, ptr)
declare void @vzeroall_then_ymm(ptr, ptr)
declare void @ymm_then_vzeroupper(ptr, ptr)
declare void @ymm_then_vzeroall(ptr, ptr)
declare i8 @user_wait(ptr, i32, i64)
declare i32 @pause_until(i32, i32, i32)
declare i64 @llvm.x86.rdtsc()
declare i32 @puts(ptr)

@failures = internal global i32 0
@name_spin = private constant [5 x i8] c"spin\00"
@name_pause = private constant [14 x i8] c"pause_between\00"
@name_fences = private constant [7 x i8] c"fences\00"
@name_flush = private constant [14 x i8] c"flush_between\00"
@name_ftz = private constant [10 x i8] c"mxcsr ftz\00"
@name_default = private constant [14 x i8] c"mxcsr default\00"
@name_vex_store = private constant [16 x i8] c"mxcsr_vex store\00"
@name_vex_load = private constant [15 x i8] c"mxcsr_vex load\00"
@name_live = private constant [16 x i8] c"vzeroupper_live\00"
@name_all_live = private constant [14 x i8] c"vzeroall_live\00"
@name_across = private constant [22 x i8] c"ymm_across_vzeroupper\00"
@name_vzeroall_then = private constant [18 x i8] c"vzeroall_then_ymm\00"
@name_then_vzeroupper = private constant [20 x i8] c"ymm_then_vzeroupper\00"
@name_then_vzeroall = private constant [18 x i8] c"ymm_then_vzeroall\00"
@name_user_wait = private constant [10 x i8] c"user_wait\00"
@name_pause_until = private constant [12 x i8] c"pause_until\00"

define internal void @check(i1 %ok, ptr %name) {
  br i1 %ok, label %done, label %fail

fail:
  call i32 @puts(ptr %name)
  %count = load i32, ptr @failures, align 4
  %next = add i32 %count, 1
  store i32 %next, ptr @failures, align 4
  br label %done

done:
  ret void
}

; Runs `%shuffle` on bytes 15 - (i & 15), which PSHUFB maps to i & 15 in
; each lane, and checks all 32.
define internal void @check_shuffle(ptr %shuffle, ptr %name) {
entry:
  %source = alloca [32 x i8], align 32
  %result = alloca [32 x i8], align 32
  br label %fill

fill:
  %i = phi i64 [ 0, %entry ], [ %i.next, %fill ]
  %low = and i64 %i, 15
  %reversed = sub i64 15, %low
  %byte = trunc i64 %reversed to i8
  %at = getelementptr inbounds i8, ptr %source, i64 %i
  store i8 %byte, ptr %at, align 1
  %out = getelementptr inbounds i8, ptr %result, i64 %i
  store i8 -86, ptr %out, align 1
  %i.next = add i64 %i, 1
  %filled = icmp eq i64 %i.next, 32
  br i1 %filled, label %run, label %fill

run:
  call void %shuffle(ptr %result, ptr %source)
  br label %compare

compare:
  %j = phi i64 [ 0, %run ], [ %j.next, %compare ]
  %bad = phi i1 [ false, %run ], [ %bad.next, %compare ]
  %got.at = getelementptr inbounds i8, ptr %result, i64 %j
  %got = load i8, ptr %got.at, align 1
  %want64 = and i64 %j, 15
  %want = trunc i64 %want64 to i8
  %differs = icmp ne i8 %got, %want
  %bad.next = or i1 %bad, %differs
  %j.next = add i64 %j, 1
  %compared = icmp eq i64 %j.next, 32
  br i1 %compared, label %done, label %compare

done:
  %ok = xor i1 %bad.next, true
  call void @check(i1 %ok, ptr %name)
  ret void
}

define internal i1 @is_11_525(<2 x double> %v) {
  %v0 = extractelement <2 x double> %v, i64 0
  %v1 = extractelement <2 x double> %v, i64 1
  %v0.ok = fcmp oeq double %v0, 11.0
  %v1.ok = fcmp oeq double %v1, 5.25
  %ok = and i1 %v0.ok, %v1.ok
  ret i1 %ok
}

define internal void @check_waits() {
  %line = alloca i64, align 64
  %now = call i64 @llvm.x86.rdtsc()
  %deadline = add i64 %now, 2000
  %waited = call i8 @user_wait(ptr %line, i32 0, i64 %deadline)
  %waited.ok = icmp ule i8 %waited, 2
  call void @check(i1 %waited.ok, ptr @name_user_wait)
  %again = call i64 @llvm.x86.rdtsc()
  %until = add i64 %again, 2000
  %high64 = lshr i64 %until, 32
  %high = trunc i64 %high64 to i32
  %low = trunc i64 %until to i32
  %which = call i32 @pause_until(i32 0, i32 %high, i32 %low)
  %which.low = icmp uge i32 %which, 1
  %which.high = icmp ule i32 %which, 2
  %which.ok = and i1 %which.low, %which.high
  call void @check(i1 %which.ok, ptr @name_pause_until)
  ret void
}

define i32 @main(i32 %argc, ptr %argv) {
entry:
  %cell = alloca i32, align 4
  store i32 0, ptr %cell, align 4
  call void @spin(ptr %cell)
  call void @check(i1 true, ptr @name_spin)

  ; The second load reads what the store between the PAUSEs wrote.
  store i32 3, ptr %cell, align 4
  %sum = call i32 @pause_between(ptr %cell, i32 5)
  %sum.ok = icmp eq i32 %sum, 8
  call void @check(i1 %sum.ok, ptr @name_pause)

  call void @fences(ptr %cell, i32 7)
  %fenced = load i32, ptr %cell, align 4
  %fenced.ok = icmp eq i32 %fenced, 8
  call void @check(i1 %fenced.ok, ptr @name_fences)

  %flushed = call i32 @flush_between(ptr %cell, i32 42)
  %flushed.ok = icmp eq i32 %flushed, 42
  call void @check(i1 %flushed.ok, ptr @name_flush)

  ; MXCSR reads back what was loaded: flush-to-zero and denormals-are-zero
  ; on, then the default again.
  %ftz = call i32 @mxcsr(ptr %cell, i32 40896)
  %ftz.ok = icmp eq i32 %ftz, 40896
  call void @check(i1 %ftz.ok, ptr @name_ftz)
  %default = call i32 @mxcsr(ptr %cell, i32 8064)
  %default.ok = icmp eq i32 %default, 8064
  call void @check(i1 %default.ok, ptr @name_default)

  ; VSTMXCSR stores the word before VLDMXCSR loads the next one.
  %pair = alloca [2 x i32], align 4
  %second = getelementptr inbounds i32, ptr %pair, i64 1
  store i32 40896, ptr %second, align 4
  call void @mxcsr_vex(ptr %pair)
  %before = load i32, ptr %pair, align 4
  %before.ok = icmp eq i32 %before, 8064
  call void @check(i1 %before.ok, ptr @name_vex_store)
  store i32 8064, ptr %second, align 4
  call void @mxcsr_vex(ptr %pair)
  %loaded = load i32, ptr %pair, align 4
  %loaded.ok = icmp eq i32 %loaded, 40896
  call void @check(i1 %loaded.ok, ptr @name_vex_load)

  ; (1.5 + 4) * 2 and (2.5 + 8) * 0.5, through a vzeroupper and a vzeroall.
  %factors = alloca <2 x double>, align 16
  store <2 x double> <double 2.0, double 0.5>, ptr %factors, align 16
  %live = call <2 x double> @vzeroupper_live(<2 x double> <double 1.5, double 2.5>, <2 x double> <double 4.0, double 8.0>, ptr %factors)
  %live.ok = call i1 @is_11_525(<2 x double> %live)
  call void @check(i1 %live.ok, ptr @name_live)
  %all = call <2 x double> @vzeroall_live(<2 x double> <double 1.5, double 2.5>, <2 x double> <double 4.0, double 8.0>, ptr %factors)
  %all.ok = call i1 @is_11_525(<2 x double> %all)
  call void @check(i1 %all.ok, ptr @name_all_live)

  call void @check_shuffle(ptr @ymm_across_vzeroupper, ptr @name_across)
  call void @check_shuffle(ptr @vzeroall_then_ymm, ptr @name_vzeroall_then)
  call void @check_shuffle(ptr @ymm_then_vzeroupper, ptr @name_then_vzeroupper)
  call void @check_shuffle(ptr @ymm_then_vzeroall, ptr @name_then_vzeroall)

  %waits = icmp sgt i32 %argc, 1
  br i1 %waits, label %wait, label %done

wait:
  call void @check_waits()
  br label %done

done:
  %failed = load i32, ptr @failures, align 4
  ret i32 %failed
}
