; Execution checker compiled by cg_test.py, independently of the tested module
; transpose.ll. A failed check prints its name; main returns the number of
; failures.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

@failures = internal global i32 0
@matrix = internal global [64 x i32] zeroinitializer, align 16
@columns = internal global [16 x i32] zeroinitializer, align 16
@lanes_in = internal global [64 x i8] zeroinitializer, align 16
@lanes_out = internal global [64 x i8] zeroinitializer, align 16

@columns_name = private constant [9 x i8] c"columns4\00"
@sum_name = private constant [13 x i8] c"abs_columns8\00"
@dword_name = private constant [10 x i8] c"abs dword\00"
@word_name = private constant [9 x i8] c"abs word\00"
@byte_name = private constant [9 x i8] c"abs byte\00"
@qword_name = private constant [10 x i8] c"abs qword\00"
@words_name = private constant [14 x i8] c"columns_words\00"
@idct_name = private constant [9 x i8] c"idct_row\00"
@sitofp_name = private constant [7 x i8] c"sitofp\00"
@uitofp_name = private constant [7 x i8] c"uitofp\00"
@fptosi_name = private constant [7 x i8] c"fptosi\00"
@fptoui_name = private constant [7 x i8] c"fptoui\00"
@words_out = internal global [32 x i16] zeroinitializer, align 16
@coefficients = internal constant [8 x double] [double 1.0, double 2.0, double 3.0, double 4.0, double 5.0, double 6.0, double 7.0, double 8.0]
@idct_out = internal global [4 x double] zeroinitializer, align 16
; Words, bytes, padding, doubles and floats at 0, 16, 24, 32 and 64.
@conv_in = internal constant <{ [8 x i16], [8 x i8], [8 x i8], [4 x double], [8 x float] }> <{
  [8 x i16] [i16 0, i16 -1, i16 32767, i16 -32768, i16 1234, i16 -4321, i16 7, i16 -300],
  [8 x i8] [i8 0, i8 1, i8 127, i8 -128, i8 -1, i8 200, i8 55, i8 -56],
  [8 x i8] zeroinitializer,
  [4 x double] [double -30000.75, double 12345.5, double -1.5, double 32767.0],
  [8 x float] [float 0.5, float 255.75, float 128.0, float 1.0, float 7.25, float 200.0, float 0.0, float 99.5]
}>, align 16
@conv_out = internal global [80 x i8] zeroinitializer, align 16

declare i32 @puts(ptr)
declare void @columns4(ptr, ptr)
declare i32 @abs_columns8(ptr)
declare void @abs_lanes(ptr, ptr)
declare void @columns_words(ptr, ptr)
declare void @idct_row(ptr, ptr, ptr)
declare void @conversions(ptr, ptr)

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  %ignored = call i32 @puts(ptr %name)
  %n = load i32, ptr @failures
  %next = add i32 %n, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}

; Distinct values of both signs: i * 2654435761 shifted right by `shift`.
define internal void @fill(ptr %p, i64 %count, i32 %shift) {
entry:
  br label %loop
loop:
  %i = phi i64 [0, %entry], [%next, %loop]
  %i32 = trunc i64 %i to i32
  %x = mul i32 %i32, -1640531535
  %y = ashr i32 %x, %shift
  %q = getelementptr inbounds i32, ptr %p, i64 %i
  store i32 %y, ptr %q
  %next = add i64 %i, 1
  %done = icmp eq i64 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  ret void
}

define internal i32 @abs32(i32 %x) {
  %negative = icmp slt i32 %x, 0
  %minus = sub i32 0, %x
  %r = select i1 %negative, i32 %minus, i32 %x
  ret i32 %r
}

; out[4k + i] = in[4i + k] for the 4x4 matrix in the first 16 dwords.
define internal i1 @check_columns() {
entry:
  call void @columns4(ptr @matrix, ptr @columns)
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %loop]
  %ok = phi i1 [true, %entry], [%ok.next, %loop]
  %k = lshr i64 %n, 2
  %i = and i64 %n, 3
  %row = shl i64 %i, 2
  %source = add i64 %row, %k
  %sp = getelementptr inbounds i32, ptr @matrix, i64 %source
  %expected = load i32, ptr %sp
  %dp = getelementptr inbounds i32, ptr @columns, i64 %n
  %actual = load i32, ptr %dp
  %same = icmp eq i32 %expected, %actual
  %ok.next = and i1 %ok, %same
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

define internal i1 @check_sum() {
entry:
  %actual = call i32 @abs_columns8(ptr @matrix)
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %loop]
  %sum = phi i32 [0, %entry], [%sum.next, %loop]
  %p = getelementptr inbounds i32, ptr @matrix, i64 %n
  %x = load i32, ptr %p
  %a = call i32 @abs32(i32 %x)
  %sum.next = add i32 %sum, %a
  %next = add i64 %n, 1
  %done = icmp eq i64 %next, 64
  br i1 %done, label %exit, label %loop
exit:
  %ok = icmp eq i32 %sum.next, %actual
  ret i1 %ok
}

; Every lane of `bytes` bytes at `offset` of @lanes_out is abs of that of
; @lanes_in, for lanes of `width` bytes.
define internal i1 @check_lanes(i64 %offset, i64 %width) {
entry:
  br label %loop
loop:
  %n = phi i64 [0, %entry], [%next, %join]
  %ok = phi i1 [true, %entry], [%ok.next, %join]
  %at = add i64 %offset, %n
  %ip = getelementptr inbounds i8, ptr @lanes_in, i64 %at
  %op = getelementptr inbounds i8, ptr @lanes_out, i64 %at
  switch i64 %width, label %qword [i64 1, label %byte
                                   i64 2, label %word
                                   i64 4, label %dword]
byte:
  %b = load i8, ptr %ip
  %bn = icmp slt i8 %b, 0
  %bm = sub i8 0, %b
  %be = select i1 %bn, i8 %bm, i8 %b
  %ba = load i8, ptr %op
  %bs = icmp eq i8 %be, %ba
  br label %join
word:
  %w = load i16, ptr %ip
  %wn = icmp slt i16 %w, 0
  %wm = sub i16 0, %w
  %we = select i1 %wn, i16 %wm, i16 %w
  %wa = load i16, ptr %op
  %ws = icmp eq i16 %we, %wa
  br label %join
dword:
  %d = load i32, ptr %ip
  %de = call i32 @abs32(i32 %d)
  %da = load i32, ptr %op
  %ds = icmp eq i32 %de, %da
  br label %join
qword:
  %q = load i64, ptr %ip
  %qn = icmp slt i64 %q, 0
  %qm = sub i64 0, %q
  %qe = select i1 %qn, i64 %qm, i64 %q
  %qa = load i64, ptr %op
  %qs = icmp eq i64 %qe, %qa
  br label %join
join:
  %same = phi i1 [%bs, %byte], [%ws, %word], [%ds, %dword], [%qs, %qword]
  %ok.next = and i1 %ok, %same
  %next = add i64 %n, %width
  %done = icmp eq i64 %next, 16
  br i1 %done, label %exit, label %loop
exit:
  ret i1 %ok.next
}

; out[4k + i] = in[8i + k] for the 4x8 matrix of words in @matrix.
define internal i1 @check_words() {
  call void @columns_words(ptr @matrix, ptr @words_out)
  %s0 = getelementptr inbounds i16, ptr @matrix, i64 0
  %e0 = load i16, ptr %s0
  %d0 = getelementptr inbounds i16, ptr @words_out, i64 0
  %a0 = load i16, ptr %d0
  %c0 = icmp eq i16 %e0, %a0
  %ok0 = and i1 true, %c0
  %s1 = getelementptr inbounds i16, ptr @matrix, i64 8
  %e1 = load i16, ptr %s1
  %d1 = getelementptr inbounds i16, ptr @words_out, i64 1
  %a1 = load i16, ptr %d1
  %c1 = icmp eq i16 %e1, %a1
  %ok1 = and i1 %ok0, %c1
  %s2 = getelementptr inbounds i16, ptr @matrix, i64 16
  %e2 = load i16, ptr %s2
  %d2 = getelementptr inbounds i16, ptr @words_out, i64 2
  %a2 = load i16, ptr %d2
  %c2 = icmp eq i16 %e2, %a2
  %ok2 = and i1 %ok1, %c2
  %s3 = getelementptr inbounds i16, ptr @matrix, i64 24
  %e3 = load i16, ptr %s3
  %d3 = getelementptr inbounds i16, ptr @words_out, i64 3
  %a3 = load i16, ptr %d3
  %c3 = icmp eq i16 %e3, %a3
  %ok3 = and i1 %ok2, %c3
  %s4 = getelementptr inbounds i16, ptr @matrix, i64 1
  %e4 = load i16, ptr %s4
  %d4 = getelementptr inbounds i16, ptr @words_out, i64 4
  %a4 = load i16, ptr %d4
  %c4 = icmp eq i16 %e4, %a4
  %ok4 = and i1 %ok3, %c4
  %s5 = getelementptr inbounds i16, ptr @matrix, i64 9
  %e5 = load i16, ptr %s5
  %d5 = getelementptr inbounds i16, ptr @words_out, i64 5
  %a5 = load i16, ptr %d5
  %c5 = icmp eq i16 %e5, %a5
  %ok5 = and i1 %ok4, %c5
  %s6 = getelementptr inbounds i16, ptr @matrix, i64 17
  %e6 = load i16, ptr %s6
  %d6 = getelementptr inbounds i16, ptr @words_out, i64 6
  %a6 = load i16, ptr %d6
  %c6 = icmp eq i16 %e6, %a6
  %ok6 = and i1 %ok5, %c6
  %s7 = getelementptr inbounds i16, ptr @matrix, i64 25
  %e7 = load i16, ptr %s7
  %d7 = getelementptr inbounds i16, ptr @words_out, i64 7
  %a7 = load i16, ptr %d7
  %c7 = icmp eq i16 %e7, %a7
  %ok7 = and i1 %ok6, %c7
  %s8 = getelementptr inbounds i16, ptr @matrix, i64 2
  %e8 = load i16, ptr %s8
  %d8 = getelementptr inbounds i16, ptr @words_out, i64 8
  %a8 = load i16, ptr %d8
  %c8 = icmp eq i16 %e8, %a8
  %ok8 = and i1 %ok7, %c8
  %s9 = getelementptr inbounds i16, ptr @matrix, i64 10
  %e9 = load i16, ptr %s9
  %d9 = getelementptr inbounds i16, ptr @words_out, i64 9
  %a9 = load i16, ptr %d9
  %c9 = icmp eq i16 %e9, %a9
  %ok9 = and i1 %ok8, %c9
  %s10 = getelementptr inbounds i16, ptr @matrix, i64 18
  %e10 = load i16, ptr %s10
  %d10 = getelementptr inbounds i16, ptr @words_out, i64 10
  %a10 = load i16, ptr %d10
  %c10 = icmp eq i16 %e10, %a10
  %ok10 = and i1 %ok9, %c10
  %s11 = getelementptr inbounds i16, ptr @matrix, i64 26
  %e11 = load i16, ptr %s11
  %d11 = getelementptr inbounds i16, ptr @words_out, i64 11
  %a11 = load i16, ptr %d11
  %c11 = icmp eq i16 %e11, %a11
  %ok11 = and i1 %ok10, %c11
  %s12 = getelementptr inbounds i16, ptr @matrix, i64 3
  %e12 = load i16, ptr %s12
  %d12 = getelementptr inbounds i16, ptr @words_out, i64 12
  %a12 = load i16, ptr %d12
  %c12 = icmp eq i16 %e12, %a12
  %ok12 = and i1 %ok11, %c12
  %s13 = getelementptr inbounds i16, ptr @matrix, i64 11
  %e13 = load i16, ptr %s13
  %d13 = getelementptr inbounds i16, ptr @words_out, i64 13
  %a13 = load i16, ptr %d13
  %c13 = icmp eq i16 %e13, %a13
  %ok13 = and i1 %ok12, %c13
  %s14 = getelementptr inbounds i16, ptr @matrix, i64 19
  %e14 = load i16, ptr %s14
  %d14 = getelementptr inbounds i16, ptr @words_out, i64 14
  %a14 = load i16, ptr %d14
  %c14 = icmp eq i16 %e14, %a14
  %ok14 = and i1 %ok13, %c14
  %s15 = getelementptr inbounds i16, ptr @matrix, i64 27
  %e15 = load i16, ptr %s15
  %d15 = getelementptr inbounds i16, ptr @words_out, i64 15
  %a15 = load i16, ptr %d15
  %c15 = icmp eq i16 %e15, %a15
  %ok15 = and i1 %ok14, %c15
  %s16 = getelementptr inbounds i16, ptr @matrix, i64 4
  %e16 = load i16, ptr %s16
  %d16 = getelementptr inbounds i16, ptr @words_out, i64 16
  %a16 = load i16, ptr %d16
  %c16 = icmp eq i16 %e16, %a16
  %ok16 = and i1 %ok15, %c16
  %s17 = getelementptr inbounds i16, ptr @matrix, i64 12
  %e17 = load i16, ptr %s17
  %d17 = getelementptr inbounds i16, ptr @words_out, i64 17
  %a17 = load i16, ptr %d17
  %c17 = icmp eq i16 %e17, %a17
  %ok17 = and i1 %ok16, %c17
  %s18 = getelementptr inbounds i16, ptr @matrix, i64 20
  %e18 = load i16, ptr %s18
  %d18 = getelementptr inbounds i16, ptr @words_out, i64 18
  %a18 = load i16, ptr %d18
  %c18 = icmp eq i16 %e18, %a18
  %ok18 = and i1 %ok17, %c18
  %s19 = getelementptr inbounds i16, ptr @matrix, i64 28
  %e19 = load i16, ptr %s19
  %d19 = getelementptr inbounds i16, ptr @words_out, i64 19
  %a19 = load i16, ptr %d19
  %c19 = icmp eq i16 %e19, %a19
  %ok19 = and i1 %ok18, %c19
  %s20 = getelementptr inbounds i16, ptr @matrix, i64 5
  %e20 = load i16, ptr %s20
  %d20 = getelementptr inbounds i16, ptr @words_out, i64 20
  %a20 = load i16, ptr %d20
  %c20 = icmp eq i16 %e20, %a20
  %ok20 = and i1 %ok19, %c20
  %s21 = getelementptr inbounds i16, ptr @matrix, i64 13
  %e21 = load i16, ptr %s21
  %d21 = getelementptr inbounds i16, ptr @words_out, i64 21
  %a21 = load i16, ptr %d21
  %c21 = icmp eq i16 %e21, %a21
  %ok21 = and i1 %ok20, %c21
  %s22 = getelementptr inbounds i16, ptr @matrix, i64 21
  %e22 = load i16, ptr %s22
  %d22 = getelementptr inbounds i16, ptr @words_out, i64 22
  %a22 = load i16, ptr %d22
  %c22 = icmp eq i16 %e22, %a22
  %ok22 = and i1 %ok21, %c22
  %s23 = getelementptr inbounds i16, ptr @matrix, i64 29
  %e23 = load i16, ptr %s23
  %d23 = getelementptr inbounds i16, ptr @words_out, i64 23
  %a23 = load i16, ptr %d23
  %c23 = icmp eq i16 %e23, %a23
  %ok23 = and i1 %ok22, %c23
  %s24 = getelementptr inbounds i16, ptr @matrix, i64 6
  %e24 = load i16, ptr %s24
  %d24 = getelementptr inbounds i16, ptr @words_out, i64 24
  %a24 = load i16, ptr %d24
  %c24 = icmp eq i16 %e24, %a24
  %ok24 = and i1 %ok23, %c24
  %s25 = getelementptr inbounds i16, ptr @matrix, i64 14
  %e25 = load i16, ptr %s25
  %d25 = getelementptr inbounds i16, ptr @words_out, i64 25
  %a25 = load i16, ptr %d25
  %c25 = icmp eq i16 %e25, %a25
  %ok25 = and i1 %ok24, %c25
  %s26 = getelementptr inbounds i16, ptr @matrix, i64 22
  %e26 = load i16, ptr %s26
  %d26 = getelementptr inbounds i16, ptr @words_out, i64 26
  %a26 = load i16, ptr %d26
  %c26 = icmp eq i16 %e26, %a26
  %ok26 = and i1 %ok25, %c26
  %s27 = getelementptr inbounds i16, ptr @matrix, i64 30
  %e27 = load i16, ptr %s27
  %d27 = getelementptr inbounds i16, ptr @words_out, i64 27
  %a27 = load i16, ptr %d27
  %c27 = icmp eq i16 %e27, %a27
  %ok27 = and i1 %ok26, %c27
  %s28 = getelementptr inbounds i16, ptr @matrix, i64 7
  %e28 = load i16, ptr %s28
  %d28 = getelementptr inbounds i16, ptr @words_out, i64 28
  %a28 = load i16, ptr %d28
  %c28 = icmp eq i16 %e28, %a28
  %ok28 = and i1 %ok27, %c28
  %s29 = getelementptr inbounds i16, ptr @matrix, i64 15
  %e29 = load i16, ptr %s29
  %d29 = getelementptr inbounds i16, ptr @words_out, i64 29
  %a29 = load i16, ptr %d29
  %c29 = icmp eq i16 %e29, %a29
  %ok29 = and i1 %ok28, %c29
  %s30 = getelementptr inbounds i16, ptr @matrix, i64 23
  %e30 = load i16, ptr %s30
  %d30 = getelementptr inbounds i16, ptr @words_out, i64 30
  %a30 = load i16, ptr %d30
  %c30 = icmp eq i16 %e30, %a30
  %ok30 = and i1 %ok29, %c30
  %s31 = getelementptr inbounds i16, ptr @matrix, i64 31
  %e31 = load i16, ptr %s31
  %d31 = getelementptr inbounds i16, ptr @words_out, i64 31
  %a31 = load i16, ptr %d31
  %c31 = icmp eq i16 %e31, %a31
  %ok31 = and i1 %ok30, %c31
  ret i1 %ok31
}

; out[i] = sum of (k + 1) * in[8i + k] over k, exact in doubles.
define internal i1 @check_idct() {
  call void @idct_row(ptr @matrix, ptr @coefficients, ptr @idct_out)
  %s0_0 = getelementptr inbounds i16, ptr @matrix, i64 0
  %w0_0 = load i16, ptr %s0_0
  %v0_0 = sitofp i16 %w0_0 to double
  %m0_0 = fmul double %v0_0, 1.0
  %t0_0 = fadd double 0.0, %m0_0
  %s0_1 = getelementptr inbounds i16, ptr @matrix, i64 1
  %w0_1 = load i16, ptr %s0_1
  %v0_1 = sitofp i16 %w0_1 to double
  %m0_1 = fmul double %v0_1, 2.0
  %t0_1 = fadd double %t0_0, %m0_1
  %s0_2 = getelementptr inbounds i16, ptr @matrix, i64 2
  %w0_2 = load i16, ptr %s0_2
  %v0_2 = sitofp i16 %w0_2 to double
  %m0_2 = fmul double %v0_2, 3.0
  %t0_2 = fadd double %t0_1, %m0_2
  %s0_3 = getelementptr inbounds i16, ptr @matrix, i64 3
  %w0_3 = load i16, ptr %s0_3
  %v0_3 = sitofp i16 %w0_3 to double
  %m0_3 = fmul double %v0_3, 4.0
  %t0_3 = fadd double %t0_2, %m0_3
  %s0_4 = getelementptr inbounds i16, ptr @matrix, i64 4
  %w0_4 = load i16, ptr %s0_4
  %v0_4 = sitofp i16 %w0_4 to double
  %m0_4 = fmul double %v0_4, 5.0
  %t0_4 = fadd double %t0_3, %m0_4
  %s0_5 = getelementptr inbounds i16, ptr @matrix, i64 5
  %w0_5 = load i16, ptr %s0_5
  %v0_5 = sitofp i16 %w0_5 to double
  %m0_5 = fmul double %v0_5, 6.0
  %t0_5 = fadd double %t0_4, %m0_5
  %s0_6 = getelementptr inbounds i16, ptr @matrix, i64 6
  %w0_6 = load i16, ptr %s0_6
  %v0_6 = sitofp i16 %w0_6 to double
  %m0_6 = fmul double %v0_6, 7.0
  %t0_6 = fadd double %t0_5, %m0_6
  %s0_7 = getelementptr inbounds i16, ptr @matrix, i64 7
  %w0_7 = load i16, ptr %s0_7
  %v0_7 = sitofp i16 %w0_7 to double
  %m0_7 = fmul double %v0_7, 8.0
  %t0_7 = fadd double %t0_6, %m0_7
  %o0 = getelementptr inbounds double, ptr @idct_out, i64 0
  %a0 = load double, ptr %o0
  %c0 = fcmp oeq double %t0_7, %a0
  %ok0 = and i1 true, %c0
  %s1_0 = getelementptr inbounds i16, ptr @matrix, i64 8
  %w1_0 = load i16, ptr %s1_0
  %v1_0 = sitofp i16 %w1_0 to double
  %m1_0 = fmul double %v1_0, 1.0
  %t1_0 = fadd double 0.0, %m1_0
  %s1_1 = getelementptr inbounds i16, ptr @matrix, i64 9
  %w1_1 = load i16, ptr %s1_1
  %v1_1 = sitofp i16 %w1_1 to double
  %m1_1 = fmul double %v1_1, 2.0
  %t1_1 = fadd double %t1_0, %m1_1
  %s1_2 = getelementptr inbounds i16, ptr @matrix, i64 10
  %w1_2 = load i16, ptr %s1_2
  %v1_2 = sitofp i16 %w1_2 to double
  %m1_2 = fmul double %v1_2, 3.0
  %t1_2 = fadd double %t1_1, %m1_2
  %s1_3 = getelementptr inbounds i16, ptr @matrix, i64 11
  %w1_3 = load i16, ptr %s1_3
  %v1_3 = sitofp i16 %w1_3 to double
  %m1_3 = fmul double %v1_3, 4.0
  %t1_3 = fadd double %t1_2, %m1_3
  %s1_4 = getelementptr inbounds i16, ptr @matrix, i64 12
  %w1_4 = load i16, ptr %s1_4
  %v1_4 = sitofp i16 %w1_4 to double
  %m1_4 = fmul double %v1_4, 5.0
  %t1_4 = fadd double %t1_3, %m1_4
  %s1_5 = getelementptr inbounds i16, ptr @matrix, i64 13
  %w1_5 = load i16, ptr %s1_5
  %v1_5 = sitofp i16 %w1_5 to double
  %m1_5 = fmul double %v1_5, 6.0
  %t1_5 = fadd double %t1_4, %m1_5
  %s1_6 = getelementptr inbounds i16, ptr @matrix, i64 14
  %w1_6 = load i16, ptr %s1_6
  %v1_6 = sitofp i16 %w1_6 to double
  %m1_6 = fmul double %v1_6, 7.0
  %t1_6 = fadd double %t1_5, %m1_6
  %s1_7 = getelementptr inbounds i16, ptr @matrix, i64 15
  %w1_7 = load i16, ptr %s1_7
  %v1_7 = sitofp i16 %w1_7 to double
  %m1_7 = fmul double %v1_7, 8.0
  %t1_7 = fadd double %t1_6, %m1_7
  %o1 = getelementptr inbounds double, ptr @idct_out, i64 1
  %a1 = load double, ptr %o1
  %c1 = fcmp oeq double %t1_7, %a1
  %ok1 = and i1 %ok0, %c1
  %s2_0 = getelementptr inbounds i16, ptr @matrix, i64 16
  %w2_0 = load i16, ptr %s2_0
  %v2_0 = sitofp i16 %w2_0 to double
  %m2_0 = fmul double %v2_0, 1.0
  %t2_0 = fadd double 0.0, %m2_0
  %s2_1 = getelementptr inbounds i16, ptr @matrix, i64 17
  %w2_1 = load i16, ptr %s2_1
  %v2_1 = sitofp i16 %w2_1 to double
  %m2_1 = fmul double %v2_1, 2.0
  %t2_1 = fadd double %t2_0, %m2_1
  %s2_2 = getelementptr inbounds i16, ptr @matrix, i64 18
  %w2_2 = load i16, ptr %s2_2
  %v2_2 = sitofp i16 %w2_2 to double
  %m2_2 = fmul double %v2_2, 3.0
  %t2_2 = fadd double %t2_1, %m2_2
  %s2_3 = getelementptr inbounds i16, ptr @matrix, i64 19
  %w2_3 = load i16, ptr %s2_3
  %v2_3 = sitofp i16 %w2_3 to double
  %m2_3 = fmul double %v2_3, 4.0
  %t2_3 = fadd double %t2_2, %m2_3
  %s2_4 = getelementptr inbounds i16, ptr @matrix, i64 20
  %w2_4 = load i16, ptr %s2_4
  %v2_4 = sitofp i16 %w2_4 to double
  %m2_4 = fmul double %v2_4, 5.0
  %t2_4 = fadd double %t2_3, %m2_4
  %s2_5 = getelementptr inbounds i16, ptr @matrix, i64 21
  %w2_5 = load i16, ptr %s2_5
  %v2_5 = sitofp i16 %w2_5 to double
  %m2_5 = fmul double %v2_5, 6.0
  %t2_5 = fadd double %t2_4, %m2_5
  %s2_6 = getelementptr inbounds i16, ptr @matrix, i64 22
  %w2_6 = load i16, ptr %s2_6
  %v2_6 = sitofp i16 %w2_6 to double
  %m2_6 = fmul double %v2_6, 7.0
  %t2_6 = fadd double %t2_5, %m2_6
  %s2_7 = getelementptr inbounds i16, ptr @matrix, i64 23
  %w2_7 = load i16, ptr %s2_7
  %v2_7 = sitofp i16 %w2_7 to double
  %m2_7 = fmul double %v2_7, 8.0
  %t2_7 = fadd double %t2_6, %m2_7
  %o2 = getelementptr inbounds double, ptr @idct_out, i64 2
  %a2 = load double, ptr %o2
  %c2 = fcmp oeq double %t2_7, %a2
  %ok2 = and i1 %ok1, %c2
  %s3_0 = getelementptr inbounds i16, ptr @matrix, i64 24
  %w3_0 = load i16, ptr %s3_0
  %v3_0 = sitofp i16 %w3_0 to double
  %m3_0 = fmul double %v3_0, 1.0
  %t3_0 = fadd double 0.0, %m3_0
  %s3_1 = getelementptr inbounds i16, ptr @matrix, i64 25
  %w3_1 = load i16, ptr %s3_1
  %v3_1 = sitofp i16 %w3_1 to double
  %m3_1 = fmul double %v3_1, 2.0
  %t3_1 = fadd double %t3_0, %m3_1
  %s3_2 = getelementptr inbounds i16, ptr @matrix, i64 26
  %w3_2 = load i16, ptr %s3_2
  %v3_2 = sitofp i16 %w3_2 to double
  %m3_2 = fmul double %v3_2, 3.0
  %t3_2 = fadd double %t3_1, %m3_2
  %s3_3 = getelementptr inbounds i16, ptr @matrix, i64 27
  %w3_3 = load i16, ptr %s3_3
  %v3_3 = sitofp i16 %w3_3 to double
  %m3_3 = fmul double %v3_3, 4.0
  %t3_3 = fadd double %t3_2, %m3_3
  %s3_4 = getelementptr inbounds i16, ptr @matrix, i64 28
  %w3_4 = load i16, ptr %s3_4
  %v3_4 = sitofp i16 %w3_4 to double
  %m3_4 = fmul double %v3_4, 5.0
  %t3_4 = fadd double %t3_3, %m3_4
  %s3_5 = getelementptr inbounds i16, ptr @matrix, i64 29
  %w3_5 = load i16, ptr %s3_5
  %v3_5 = sitofp i16 %w3_5 to double
  %m3_5 = fmul double %v3_5, 6.0
  %t3_5 = fadd double %t3_4, %m3_5
  %s3_6 = getelementptr inbounds i16, ptr @matrix, i64 30
  %w3_6 = load i16, ptr %s3_6
  %v3_6 = sitofp i16 %w3_6 to double
  %m3_6 = fmul double %v3_6, 7.0
  %t3_6 = fadd double %t3_5, %m3_6
  %s3_7 = getelementptr inbounds i16, ptr @matrix, i64 31
  %w3_7 = load i16, ptr %s3_7
  %v3_7 = sitofp i16 %w3_7 to double
  %m3_7 = fmul double %v3_7, 8.0
  %t3_7 = fadd double %t3_6, %m3_7
  %o3 = getelementptr inbounds double, ptr @idct_out, i64 3
  %a3 = load double, ptr %o3
  %c3 = fcmp oeq double %t3_7, %a3
  %ok3 = and i1 %ok2, %c3
  ret i1 %ok3
}

define internal i1 @check_sitofp() {
  %s0 = getelementptr inbounds i8, ptr @conv_in, i64 0
  %x0 = load i16, ptr %s0
  %e0 = sitofp i16 %x0 to float
  %d0 = getelementptr inbounds i8, ptr @conv_out, i64 0
  %y0 = load float, ptr %d0
  %c0 = fcmp oeq float %e0, %y0
  %ok0 = and i1 true, %c0
  %s1 = getelementptr inbounds i8, ptr @conv_in, i64 2
  %x1 = load i16, ptr %s1
  %e1 = sitofp i16 %x1 to float
  %d1 = getelementptr inbounds i8, ptr @conv_out, i64 4
  %y1 = load float, ptr %d1
  %c1 = fcmp oeq float %e1, %y1
  %ok1 = and i1 %ok0, %c1
  %s2 = getelementptr inbounds i8, ptr @conv_in, i64 4
  %x2 = load i16, ptr %s2
  %e2 = sitofp i16 %x2 to float
  %d2 = getelementptr inbounds i8, ptr @conv_out, i64 8
  %y2 = load float, ptr %d2
  %c2 = fcmp oeq float %e2, %y2
  %ok2 = and i1 %ok1, %c2
  %s3 = getelementptr inbounds i8, ptr @conv_in, i64 6
  %x3 = load i16, ptr %s3
  %e3 = sitofp i16 %x3 to float
  %d3 = getelementptr inbounds i8, ptr @conv_out, i64 12
  %y3 = load float, ptr %d3
  %c3 = fcmp oeq float %e3, %y3
  %ok3 = and i1 %ok2, %c3
  %s4 = getelementptr inbounds i8, ptr @conv_in, i64 8
  %x4 = load i16, ptr %s4
  %e4 = sitofp i16 %x4 to float
  %d4 = getelementptr inbounds i8, ptr @conv_out, i64 16
  %y4 = load float, ptr %d4
  %c4 = fcmp oeq float %e4, %y4
  %ok4 = and i1 %ok3, %c4
  %s5 = getelementptr inbounds i8, ptr @conv_in, i64 10
  %x5 = load i16, ptr %s5
  %e5 = sitofp i16 %x5 to float
  %d5 = getelementptr inbounds i8, ptr @conv_out, i64 20
  %y5 = load float, ptr %d5
  %c5 = fcmp oeq float %e5, %y5
  %ok5 = and i1 %ok4, %c5
  %s6 = getelementptr inbounds i8, ptr @conv_in, i64 12
  %x6 = load i16, ptr %s6
  %e6 = sitofp i16 %x6 to float
  %d6 = getelementptr inbounds i8, ptr @conv_out, i64 24
  %y6 = load float, ptr %d6
  %c6 = fcmp oeq float %e6, %y6
  %ok6 = and i1 %ok5, %c6
  %s7 = getelementptr inbounds i8, ptr @conv_in, i64 14
  %x7 = load i16, ptr %s7
  %e7 = sitofp i16 %x7 to float
  %d7 = getelementptr inbounds i8, ptr @conv_out, i64 28
  %y7 = load float, ptr %d7
  %c7 = fcmp oeq float %e7, %y7
  %ok7 = and i1 %ok6, %c7
  ret i1 %ok7
}

define internal i1 @check_uitofp() {
  %s0 = getelementptr inbounds i8, ptr @conv_in, i64 16
  %x0 = load i8, ptr %s0
  %e0 = uitofp i8 %x0 to float
  %d0 = getelementptr inbounds i8, ptr @conv_out, i64 32
  %y0 = load float, ptr %d0
  %c0 = fcmp oeq float %e0, %y0
  %ok0 = and i1 true, %c0
  %s1 = getelementptr inbounds i8, ptr @conv_in, i64 17
  %x1 = load i8, ptr %s1
  %e1 = uitofp i8 %x1 to float
  %d1 = getelementptr inbounds i8, ptr @conv_out, i64 36
  %y1 = load float, ptr %d1
  %c1 = fcmp oeq float %e1, %y1
  %ok1 = and i1 %ok0, %c1
  %s2 = getelementptr inbounds i8, ptr @conv_in, i64 18
  %x2 = load i8, ptr %s2
  %e2 = uitofp i8 %x2 to float
  %d2 = getelementptr inbounds i8, ptr @conv_out, i64 40
  %y2 = load float, ptr %d2
  %c2 = fcmp oeq float %e2, %y2
  %ok2 = and i1 %ok1, %c2
  %s3 = getelementptr inbounds i8, ptr @conv_in, i64 19
  %x3 = load i8, ptr %s3
  %e3 = uitofp i8 %x3 to float
  %d3 = getelementptr inbounds i8, ptr @conv_out, i64 44
  %y3 = load float, ptr %d3
  %c3 = fcmp oeq float %e3, %y3
  %ok3 = and i1 %ok2, %c3
  %s4 = getelementptr inbounds i8, ptr @conv_in, i64 20
  %x4 = load i8, ptr %s4
  %e4 = uitofp i8 %x4 to float
  %d4 = getelementptr inbounds i8, ptr @conv_out, i64 48
  %y4 = load float, ptr %d4
  %c4 = fcmp oeq float %e4, %y4
  %ok4 = and i1 %ok3, %c4
  %s5 = getelementptr inbounds i8, ptr @conv_in, i64 21
  %x5 = load i8, ptr %s5
  %e5 = uitofp i8 %x5 to float
  %d5 = getelementptr inbounds i8, ptr @conv_out, i64 52
  %y5 = load float, ptr %d5
  %c5 = fcmp oeq float %e5, %y5
  %ok5 = and i1 %ok4, %c5
  %s6 = getelementptr inbounds i8, ptr @conv_in, i64 22
  %x6 = load i8, ptr %s6
  %e6 = uitofp i8 %x6 to float
  %d6 = getelementptr inbounds i8, ptr @conv_out, i64 56
  %y6 = load float, ptr %d6
  %c6 = fcmp oeq float %e6, %y6
  %ok6 = and i1 %ok5, %c6
  %s7 = getelementptr inbounds i8, ptr @conv_in, i64 23
  %x7 = load i8, ptr %s7
  %e7 = uitofp i8 %x7 to float
  %d7 = getelementptr inbounds i8, ptr @conv_out, i64 60
  %y7 = load float, ptr %d7
  %c7 = fcmp oeq float %e7, %y7
  %ok7 = and i1 %ok6, %c7
  ret i1 %ok7
}

define internal i1 @check_fptosi() {
  %s0 = getelementptr inbounds i8, ptr @conv_in, i64 32
  %x0 = load double, ptr %s0
  %e0 = fptosi double %x0 to i16
  %d0 = getelementptr inbounds i8, ptr @conv_out, i64 64
  %y0 = load i16, ptr %d0
  %c0 = icmp eq i16 %e0, %y0
  %ok0 = and i1 true, %c0
  %s1 = getelementptr inbounds i8, ptr @conv_in, i64 40
  %x1 = load double, ptr %s1
  %e1 = fptosi double %x1 to i16
  %d1 = getelementptr inbounds i8, ptr @conv_out, i64 66
  %y1 = load i16, ptr %d1
  %c1 = icmp eq i16 %e1, %y1
  %ok1 = and i1 %ok0, %c1
  %s2 = getelementptr inbounds i8, ptr @conv_in, i64 48
  %x2 = load double, ptr %s2
  %e2 = fptosi double %x2 to i16
  %d2 = getelementptr inbounds i8, ptr @conv_out, i64 68
  %y2 = load i16, ptr %d2
  %c2 = icmp eq i16 %e2, %y2
  %ok2 = and i1 %ok1, %c2
  %s3 = getelementptr inbounds i8, ptr @conv_in, i64 56
  %x3 = load double, ptr %s3
  %e3 = fptosi double %x3 to i16
  %d3 = getelementptr inbounds i8, ptr @conv_out, i64 70
  %y3 = load i16, ptr %d3
  %c3 = icmp eq i16 %e3, %y3
  %ok3 = and i1 %ok2, %c3
  ret i1 %ok3
}

define internal i1 @check_fptoui() {
  %s0 = getelementptr inbounds i8, ptr @conv_in, i64 64
  %x0 = load float, ptr %s0
  %e0 = fptoui float %x0 to i8
  %d0 = getelementptr inbounds i8, ptr @conv_out, i64 72
  %y0 = load i8, ptr %d0
  %c0 = icmp eq i8 %e0, %y0
  %ok0 = and i1 true, %c0
  %s1 = getelementptr inbounds i8, ptr @conv_in, i64 68
  %x1 = load float, ptr %s1
  %e1 = fptoui float %x1 to i8
  %d1 = getelementptr inbounds i8, ptr @conv_out, i64 73
  %y1 = load i8, ptr %d1
  %c1 = icmp eq i8 %e1, %y1
  %ok1 = and i1 %ok0, %c1
  %s2 = getelementptr inbounds i8, ptr @conv_in, i64 72
  %x2 = load float, ptr %s2
  %e2 = fptoui float %x2 to i8
  %d2 = getelementptr inbounds i8, ptr @conv_out, i64 74
  %y2 = load i8, ptr %d2
  %c2 = icmp eq i8 %e2, %y2
  %ok2 = and i1 %ok1, %c2
  %s3 = getelementptr inbounds i8, ptr @conv_in, i64 76
  %x3 = load float, ptr %s3
  %e3 = fptoui float %x3 to i8
  %d3 = getelementptr inbounds i8, ptr @conv_out, i64 75
  %y3 = load i8, ptr %d3
  %c3 = icmp eq i8 %e3, %y3
  %ok3 = and i1 %ok2, %c3
  %s4 = getelementptr inbounds i8, ptr @conv_in, i64 80
  %x4 = load float, ptr %s4
  %e4 = fptoui float %x4 to i8
  %d4 = getelementptr inbounds i8, ptr @conv_out, i64 76
  %y4 = load i8, ptr %d4
  %c4 = icmp eq i8 %e4, %y4
  %ok4 = and i1 %ok3, %c4
  %s5 = getelementptr inbounds i8, ptr @conv_in, i64 84
  %x5 = load float, ptr %s5
  %e5 = fptoui float %x5 to i8
  %d5 = getelementptr inbounds i8, ptr @conv_out, i64 77
  %y5 = load i8, ptr %d5
  %c5 = icmp eq i8 %e5, %y5
  %ok5 = and i1 %ok4, %c5
  %s6 = getelementptr inbounds i8, ptr @conv_in, i64 88
  %x6 = load float, ptr %s6
  %e6 = fptoui float %x6 to i8
  %d6 = getelementptr inbounds i8, ptr @conv_out, i64 78
  %y6 = load i8, ptr %d6
  %c6 = icmp eq i8 %e6, %y6
  %ok6 = and i1 %ok5, %c6
  %s7 = getelementptr inbounds i8, ptr @conv_in, i64 92
  %x7 = load float, ptr %s7
  %e7 = fptoui float %x7 to i8
  %d7 = getelementptr inbounds i8, ptr @conv_out, i64 79
  %y7 = load i8, ptr %d7
  %c7 = icmp eq i8 %e7, %y7
  %ok7 = and i1 %ok6, %c7
  ret i1 %ok7
}

define i32 @main() {
entry:
  ; Shifted by 4, no lane is the minimum, whose abs is poison in
  ; abs_columns8.
  call void @fill(ptr @matrix, i64 64, i32 4)
  %columns = call i1 @check_columns()
  call void @check(i1 %columns, ptr @columns_name)
  %sum = call i1 @check_sum()
  call void @check(i1 %sum, ptr @sum_name)
  %words = call i1 @check_words()
  call void @check(i1 %words, ptr @words_name)
  %idct = call i1 @check_idct()
  call void @check(i1 %idct, ptr @idct_name)
  call void @conversions(ptr @conv_in, ptr @conv_out)
  %sitofp = call i1 @check_sitofp()
  call void @check(i1 %sitofp, ptr @sitofp_name)
  %uitofp = call i1 @check_uitofp()
  call void @check(i1 %uitofp, ptr @uitofp_name)
  %fptosi = call i1 @check_fptosi()
  call void @check(i1 %fptosi, ptr @fptosi_name)
  %fptoui = call i1 @check_fptoui()
  call void @check(i1 %fptoui, ptr @fptoui_name)
  ; abs_lanes keeps the minimum of each width: it maps to itself.
  call void @fill(ptr @lanes_in, i64 16, i32 0)
  store i32 -2147483648, ptr @lanes_in
  %w = getelementptr inbounds i8, ptr @lanes_in, i64 18
  store i16 -32768, ptr %w
  %b = getelementptr inbounds i8, ptr @lanes_in, i64 33
  store i8 -128, ptr %b
  %q = getelementptr inbounds i8, ptr @lanes_in, i64 56
  store i64 -9223372036854775808, ptr %q
  call void @abs_lanes(ptr @lanes_in, ptr @lanes_out)
  %dwords = call i1 @check_lanes(i64 0, i64 4)
  call void @check(i1 %dwords, ptr @dword_name)
  %word_lanes = call i1 @check_lanes(i64 16, i64 2)
  call void @check(i1 %word_lanes, ptr @word_name)
  %bytes = call i1 @check_lanes(i64 32, i64 1)
  call void @check(i1 %bytes, ptr @byte_name)
  %qwords = call i1 @check_lanes(i64 48, i64 8)
  call void @check(i1 %qwords, ptr @qword_name)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
