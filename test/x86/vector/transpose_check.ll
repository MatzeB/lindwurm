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
@partial_name = private constant [20 x i8] c"abs_columns_partial\00"
@twice_name = private constant [18 x i8] c"abs_columns_twice\00"
@xor_name = private constant [13 x i8] c"xor_columns8\00"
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
declare i32 @abs_columns_partial(ptr)
declare i32 @abs_columns_twice(ptr)
declare i32 @xor_columns8(ptr)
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

define internal i1 @check_abs_columns_partial() {
  %actual = call i32 @abs_columns_partial(ptr @matrix)
  %p0 = getelementptr inbounds i32, ptr @matrix, i64 0
  %x0 = load i32, ptr %p0
  %v0 = call i32 @abs32(i32 %x0)
  %t0 = add i32 0, %v0
  %p1 = getelementptr inbounds i32, ptr @matrix, i64 8
  %x1 = load i32, ptr %p1
  %v1 = call i32 @abs32(i32 %x1)
  %t1 = add i32 %t0, %v1
  %p2 = getelementptr inbounds i32, ptr @matrix, i64 16
  %x2 = load i32, ptr %p2
  %v2 = call i32 @abs32(i32 %x2)
  %t2 = add i32 %t1, %v2
  %p3 = getelementptr inbounds i32, ptr @matrix, i64 24
  %x3 = load i32, ptr %p3
  %v3 = call i32 @abs32(i32 %x3)
  %t3 = add i32 %t2, %v3
  %p4 = getelementptr inbounds i32, ptr @matrix, i64 32
  %x4 = load i32, ptr %p4
  %v4 = call i32 @abs32(i32 %x4)
  %t4 = add i32 %t3, %v4
  %p5 = getelementptr inbounds i32, ptr @matrix, i64 40
  %x5 = load i32, ptr %p5
  %v5 = call i32 @abs32(i32 %x5)
  %t5 = add i32 %t4, %v5
  %p6 = getelementptr inbounds i32, ptr @matrix, i64 48
  %x6 = load i32, ptr %p6
  %v6 = call i32 @abs32(i32 %x6)
  %t6 = add i32 %t5, %v6
  %p7 = getelementptr inbounds i32, ptr @matrix, i64 56
  %x7 = load i32, ptr %p7
  %v7 = call i32 @abs32(i32 %x7)
  %t7 = add i32 %t6, %v7
  %p8 = getelementptr inbounds i32, ptr @matrix, i64 1
  %x8 = load i32, ptr %p8
  %v8 = call i32 @abs32(i32 %x8)
  %t8 = add i32 %t7, %v8
  %p9 = getelementptr inbounds i32, ptr @matrix, i64 9
  %x9 = load i32, ptr %p9
  %v9 = call i32 @abs32(i32 %x9)
  %t9 = add i32 %t8, %v9
  %p10 = getelementptr inbounds i32, ptr @matrix, i64 17
  %x10 = load i32, ptr %p10
  %v10 = call i32 @abs32(i32 %x10)
  %t10 = add i32 %t9, %v10
  %p11 = getelementptr inbounds i32, ptr @matrix, i64 25
  %x11 = load i32, ptr %p11
  %v11 = call i32 @abs32(i32 %x11)
  %t11 = add i32 %t10, %v11
  %p12 = getelementptr inbounds i32, ptr @matrix, i64 33
  %x12 = load i32, ptr %p12
  %v12 = call i32 @abs32(i32 %x12)
  %t12 = add i32 %t11, %v12
  %p13 = getelementptr inbounds i32, ptr @matrix, i64 41
  %x13 = load i32, ptr %p13
  %v13 = call i32 @abs32(i32 %x13)
  %t13 = add i32 %t12, %v13
  %p14 = getelementptr inbounds i32, ptr @matrix, i64 49
  %x14 = load i32, ptr %p14
  %v14 = call i32 @abs32(i32 %x14)
  %t14 = add i32 %t13, %v14
  %p15 = getelementptr inbounds i32, ptr @matrix, i64 57
  %x15 = load i32, ptr %p15
  %v15 = call i32 @abs32(i32 %x15)
  %t15 = add i32 %t14, %v15
  %p16 = getelementptr inbounds i32, ptr @matrix, i64 2
  %x16 = load i32, ptr %p16
  %v16 = call i32 @abs32(i32 %x16)
  %t16 = add i32 %t15, %v16
  %p17 = getelementptr inbounds i32, ptr @matrix, i64 10
  %x17 = load i32, ptr %p17
  %v17 = call i32 @abs32(i32 %x17)
  %t17 = add i32 %t16, %v17
  %p18 = getelementptr inbounds i32, ptr @matrix, i64 18
  %x18 = load i32, ptr %p18
  %v18 = call i32 @abs32(i32 %x18)
  %t18 = add i32 %t17, %v18
  %p19 = getelementptr inbounds i32, ptr @matrix, i64 26
  %x19 = load i32, ptr %p19
  %v19 = call i32 @abs32(i32 %x19)
  %t19 = add i32 %t18, %v19
  %p20 = getelementptr inbounds i32, ptr @matrix, i64 34
  %x20 = load i32, ptr %p20
  %v20 = call i32 @abs32(i32 %x20)
  %t20 = add i32 %t19, %v20
  %p21 = getelementptr inbounds i32, ptr @matrix, i64 42
  %x21 = load i32, ptr %p21
  %v21 = call i32 @abs32(i32 %x21)
  %t21 = add i32 %t20, %v21
  %p22 = getelementptr inbounds i32, ptr @matrix, i64 50
  %x22 = load i32, ptr %p22
  %v22 = call i32 @abs32(i32 %x22)
  %t22 = add i32 %t21, %v22
  %p23 = getelementptr inbounds i32, ptr @matrix, i64 58
  %x23 = load i32, ptr %p23
  %v23 = call i32 @abs32(i32 %x23)
  %t23 = add i32 %t22, %v23
  %p24 = getelementptr inbounds i32, ptr @matrix, i64 3
  %x24 = load i32, ptr %p24
  %v24 = call i32 @abs32(i32 %x24)
  %t24 = add i32 %t23, %v24
  %p25 = getelementptr inbounds i32, ptr @matrix, i64 11
  %x25 = load i32, ptr %p25
  %v25 = call i32 @abs32(i32 %x25)
  %t25 = add i32 %t24, %v25
  %p26 = getelementptr inbounds i32, ptr @matrix, i64 19
  %x26 = load i32, ptr %p26
  %v26 = call i32 @abs32(i32 %x26)
  %t26 = add i32 %t25, %v26
  %p27 = getelementptr inbounds i32, ptr @matrix, i64 27
  %x27 = load i32, ptr %p27
  %v27 = call i32 @abs32(i32 %x27)
  %t27 = add i32 %t26, %v27
  %p28 = getelementptr inbounds i32, ptr @matrix, i64 35
  %x28 = load i32, ptr %p28
  %v28 = call i32 @abs32(i32 %x28)
  %t28 = add i32 %t27, %v28
  %p29 = getelementptr inbounds i32, ptr @matrix, i64 43
  %x29 = load i32, ptr %p29
  %v29 = call i32 @abs32(i32 %x29)
  %t29 = add i32 %t28, %v29
  %p30 = getelementptr inbounds i32, ptr @matrix, i64 51
  %x30 = load i32, ptr %p30
  %v30 = call i32 @abs32(i32 %x30)
  %t30 = add i32 %t29, %v30
  %p31 = getelementptr inbounds i32, ptr @matrix, i64 59
  %x31 = load i32, ptr %p31
  %v31 = call i32 @abs32(i32 %x31)
  %t31 = add i32 %t30, %v31
  %ok = icmp eq i32 %t31, %actual
  ret i1 %ok
}

define internal i1 @check_abs_columns_twice() {
  %actual = call i32 @abs_columns_twice(ptr @matrix)
  %p0 = getelementptr inbounds i32, ptr @matrix, i64 0
  %x0 = load i32, ptr %p0
  %v0 = call i32 @abs32(i32 %x0)
  %t0 = add i32 0, %v0
  %p1 = getelementptr inbounds i32, ptr @matrix, i64 8
  %x1 = load i32, ptr %p1
  %v1 = call i32 @abs32(i32 %x1)
  %t1 = add i32 %t0, %v1
  %p2 = getelementptr inbounds i32, ptr @matrix, i64 16
  %x2 = load i32, ptr %p2
  %v2 = call i32 @abs32(i32 %x2)
  %t2 = add i32 %t1, %v2
  %p3 = getelementptr inbounds i32, ptr @matrix, i64 24
  %x3 = load i32, ptr %p3
  %v3 = call i32 @abs32(i32 %x3)
  %t3 = add i32 %t2, %v3
  %p4 = getelementptr inbounds i32, ptr @matrix, i64 32
  %x4 = load i32, ptr %p4
  %v4 = call i32 @abs32(i32 %x4)
  %t4 = add i32 %t3, %v4
  %p5 = getelementptr inbounds i32, ptr @matrix, i64 40
  %x5 = load i32, ptr %p5
  %v5 = call i32 @abs32(i32 %x5)
  %t5 = add i32 %t4, %v5
  %p6 = getelementptr inbounds i32, ptr @matrix, i64 48
  %x6 = load i32, ptr %p6
  %v6 = call i32 @abs32(i32 %x6)
  %t6 = add i32 %t5, %v6
  %p7 = getelementptr inbounds i32, ptr @matrix, i64 56
  %x7 = load i32, ptr %p7
  %v7 = call i32 @abs32(i32 %x7)
  %t7 = add i32 %t6, %v7
  %p8 = getelementptr inbounds i32, ptr @matrix, i64 0
  %x8 = load i32, ptr %p8
  %v8 = call i32 @abs32(i32 %x8)
  %t8 = add i32 %t7, %v8
  %p9 = getelementptr inbounds i32, ptr @matrix, i64 8
  %x9 = load i32, ptr %p9
  %v9 = call i32 @abs32(i32 %x9)
  %t9 = add i32 %t8, %v9
  %p10 = getelementptr inbounds i32, ptr @matrix, i64 16
  %x10 = load i32, ptr %p10
  %v10 = call i32 @abs32(i32 %x10)
  %t10 = add i32 %t9, %v10
  %p11 = getelementptr inbounds i32, ptr @matrix, i64 24
  %x11 = load i32, ptr %p11
  %v11 = call i32 @abs32(i32 %x11)
  %t11 = add i32 %t10, %v11
  %p12 = getelementptr inbounds i32, ptr @matrix, i64 32
  %x12 = load i32, ptr %p12
  %v12 = call i32 @abs32(i32 %x12)
  %t12 = add i32 %t11, %v12
  %p13 = getelementptr inbounds i32, ptr @matrix, i64 40
  %x13 = load i32, ptr %p13
  %v13 = call i32 @abs32(i32 %x13)
  %t13 = add i32 %t12, %v13
  %p14 = getelementptr inbounds i32, ptr @matrix, i64 48
  %x14 = load i32, ptr %p14
  %v14 = call i32 @abs32(i32 %x14)
  %t14 = add i32 %t13, %v14
  %p15 = getelementptr inbounds i32, ptr @matrix, i64 56
  %x15 = load i32, ptr %p15
  %v15 = call i32 @abs32(i32 %x15)
  %t15 = add i32 %t14, %v15
  %p16 = getelementptr inbounds i32, ptr @matrix, i64 1
  %x16 = load i32, ptr %p16
  %v16 = call i32 @abs32(i32 %x16)
  %t16 = add i32 %t15, %v16
  %p17 = getelementptr inbounds i32, ptr @matrix, i64 9
  %x17 = load i32, ptr %p17
  %v17 = call i32 @abs32(i32 %x17)
  %t17 = add i32 %t16, %v17
  %p18 = getelementptr inbounds i32, ptr @matrix, i64 17
  %x18 = load i32, ptr %p18
  %v18 = call i32 @abs32(i32 %x18)
  %t18 = add i32 %t17, %v18
  %p19 = getelementptr inbounds i32, ptr @matrix, i64 25
  %x19 = load i32, ptr %p19
  %v19 = call i32 @abs32(i32 %x19)
  %t19 = add i32 %t18, %v19
  %p20 = getelementptr inbounds i32, ptr @matrix, i64 33
  %x20 = load i32, ptr %p20
  %v20 = call i32 @abs32(i32 %x20)
  %t20 = add i32 %t19, %v20
  %p21 = getelementptr inbounds i32, ptr @matrix, i64 41
  %x21 = load i32, ptr %p21
  %v21 = call i32 @abs32(i32 %x21)
  %t21 = add i32 %t20, %v21
  %p22 = getelementptr inbounds i32, ptr @matrix, i64 49
  %x22 = load i32, ptr %p22
  %v22 = call i32 @abs32(i32 %x22)
  %t22 = add i32 %t21, %v22
  %p23 = getelementptr inbounds i32, ptr @matrix, i64 57
  %x23 = load i32, ptr %p23
  %v23 = call i32 @abs32(i32 %x23)
  %t23 = add i32 %t22, %v23
  %p24 = getelementptr inbounds i32, ptr @matrix, i64 2
  %x24 = load i32, ptr %p24
  %v24 = call i32 @abs32(i32 %x24)
  %t24 = add i32 %t23, %v24
  %p25 = getelementptr inbounds i32, ptr @matrix, i64 10
  %x25 = load i32, ptr %p25
  %v25 = call i32 @abs32(i32 %x25)
  %t25 = add i32 %t24, %v25
  %p26 = getelementptr inbounds i32, ptr @matrix, i64 18
  %x26 = load i32, ptr %p26
  %v26 = call i32 @abs32(i32 %x26)
  %t26 = add i32 %t25, %v26
  %p27 = getelementptr inbounds i32, ptr @matrix, i64 26
  %x27 = load i32, ptr %p27
  %v27 = call i32 @abs32(i32 %x27)
  %t27 = add i32 %t26, %v27
  %p28 = getelementptr inbounds i32, ptr @matrix, i64 34
  %x28 = load i32, ptr %p28
  %v28 = call i32 @abs32(i32 %x28)
  %t28 = add i32 %t27, %v28
  %p29 = getelementptr inbounds i32, ptr @matrix, i64 42
  %x29 = load i32, ptr %p29
  %v29 = call i32 @abs32(i32 %x29)
  %t29 = add i32 %t28, %v29
  %p30 = getelementptr inbounds i32, ptr @matrix, i64 50
  %x30 = load i32, ptr %p30
  %v30 = call i32 @abs32(i32 %x30)
  %t30 = add i32 %t29, %v30
  %p31 = getelementptr inbounds i32, ptr @matrix, i64 58
  %x31 = load i32, ptr %p31
  %v31 = call i32 @abs32(i32 %x31)
  %t31 = add i32 %t30, %v31
  %p32 = getelementptr inbounds i32, ptr @matrix, i64 3
  %x32 = load i32, ptr %p32
  %v32 = call i32 @abs32(i32 %x32)
  %t32 = add i32 %t31, %v32
  %p33 = getelementptr inbounds i32, ptr @matrix, i64 11
  %x33 = load i32, ptr %p33
  %v33 = call i32 @abs32(i32 %x33)
  %t33 = add i32 %t32, %v33
  %p34 = getelementptr inbounds i32, ptr @matrix, i64 19
  %x34 = load i32, ptr %p34
  %v34 = call i32 @abs32(i32 %x34)
  %t34 = add i32 %t33, %v34
  %p35 = getelementptr inbounds i32, ptr @matrix, i64 27
  %x35 = load i32, ptr %p35
  %v35 = call i32 @abs32(i32 %x35)
  %t35 = add i32 %t34, %v35
  %p36 = getelementptr inbounds i32, ptr @matrix, i64 35
  %x36 = load i32, ptr %p36
  %v36 = call i32 @abs32(i32 %x36)
  %t36 = add i32 %t35, %v36
  %p37 = getelementptr inbounds i32, ptr @matrix, i64 43
  %x37 = load i32, ptr %p37
  %v37 = call i32 @abs32(i32 %x37)
  %t37 = add i32 %t36, %v37
  %p38 = getelementptr inbounds i32, ptr @matrix, i64 51
  %x38 = load i32, ptr %p38
  %v38 = call i32 @abs32(i32 %x38)
  %t38 = add i32 %t37, %v38
  %p39 = getelementptr inbounds i32, ptr @matrix, i64 59
  %x39 = load i32, ptr %p39
  %v39 = call i32 @abs32(i32 %x39)
  %t39 = add i32 %t38, %v39
  %p40 = getelementptr inbounds i32, ptr @matrix, i64 4
  %x40 = load i32, ptr %p40
  %v40 = call i32 @abs32(i32 %x40)
  %t40 = add i32 %t39, %v40
  %p41 = getelementptr inbounds i32, ptr @matrix, i64 12
  %x41 = load i32, ptr %p41
  %v41 = call i32 @abs32(i32 %x41)
  %t41 = add i32 %t40, %v41
  %p42 = getelementptr inbounds i32, ptr @matrix, i64 20
  %x42 = load i32, ptr %p42
  %v42 = call i32 @abs32(i32 %x42)
  %t42 = add i32 %t41, %v42
  %p43 = getelementptr inbounds i32, ptr @matrix, i64 28
  %x43 = load i32, ptr %p43
  %v43 = call i32 @abs32(i32 %x43)
  %t43 = add i32 %t42, %v43
  %p44 = getelementptr inbounds i32, ptr @matrix, i64 36
  %x44 = load i32, ptr %p44
  %v44 = call i32 @abs32(i32 %x44)
  %t44 = add i32 %t43, %v44
  %p45 = getelementptr inbounds i32, ptr @matrix, i64 44
  %x45 = load i32, ptr %p45
  %v45 = call i32 @abs32(i32 %x45)
  %t45 = add i32 %t44, %v45
  %p46 = getelementptr inbounds i32, ptr @matrix, i64 52
  %x46 = load i32, ptr %p46
  %v46 = call i32 @abs32(i32 %x46)
  %t46 = add i32 %t45, %v46
  %p47 = getelementptr inbounds i32, ptr @matrix, i64 60
  %x47 = load i32, ptr %p47
  %v47 = call i32 @abs32(i32 %x47)
  %t47 = add i32 %t46, %v47
  %p48 = getelementptr inbounds i32, ptr @matrix, i64 5
  %x48 = load i32, ptr %p48
  %v48 = call i32 @abs32(i32 %x48)
  %t48 = add i32 %t47, %v48
  %p49 = getelementptr inbounds i32, ptr @matrix, i64 13
  %x49 = load i32, ptr %p49
  %v49 = call i32 @abs32(i32 %x49)
  %t49 = add i32 %t48, %v49
  %p50 = getelementptr inbounds i32, ptr @matrix, i64 21
  %x50 = load i32, ptr %p50
  %v50 = call i32 @abs32(i32 %x50)
  %t50 = add i32 %t49, %v50
  %p51 = getelementptr inbounds i32, ptr @matrix, i64 29
  %x51 = load i32, ptr %p51
  %v51 = call i32 @abs32(i32 %x51)
  %t51 = add i32 %t50, %v51
  %p52 = getelementptr inbounds i32, ptr @matrix, i64 37
  %x52 = load i32, ptr %p52
  %v52 = call i32 @abs32(i32 %x52)
  %t52 = add i32 %t51, %v52
  %p53 = getelementptr inbounds i32, ptr @matrix, i64 45
  %x53 = load i32, ptr %p53
  %v53 = call i32 @abs32(i32 %x53)
  %t53 = add i32 %t52, %v53
  %p54 = getelementptr inbounds i32, ptr @matrix, i64 53
  %x54 = load i32, ptr %p54
  %v54 = call i32 @abs32(i32 %x54)
  %t54 = add i32 %t53, %v54
  %p55 = getelementptr inbounds i32, ptr @matrix, i64 61
  %x55 = load i32, ptr %p55
  %v55 = call i32 @abs32(i32 %x55)
  %t55 = add i32 %t54, %v55
  %p56 = getelementptr inbounds i32, ptr @matrix, i64 6
  %x56 = load i32, ptr %p56
  %v56 = call i32 @abs32(i32 %x56)
  %t56 = add i32 %t55, %v56
  %p57 = getelementptr inbounds i32, ptr @matrix, i64 14
  %x57 = load i32, ptr %p57
  %v57 = call i32 @abs32(i32 %x57)
  %t57 = add i32 %t56, %v57
  %p58 = getelementptr inbounds i32, ptr @matrix, i64 22
  %x58 = load i32, ptr %p58
  %v58 = call i32 @abs32(i32 %x58)
  %t58 = add i32 %t57, %v58
  %p59 = getelementptr inbounds i32, ptr @matrix, i64 30
  %x59 = load i32, ptr %p59
  %v59 = call i32 @abs32(i32 %x59)
  %t59 = add i32 %t58, %v59
  %p60 = getelementptr inbounds i32, ptr @matrix, i64 38
  %x60 = load i32, ptr %p60
  %v60 = call i32 @abs32(i32 %x60)
  %t60 = add i32 %t59, %v60
  %p61 = getelementptr inbounds i32, ptr @matrix, i64 46
  %x61 = load i32, ptr %p61
  %v61 = call i32 @abs32(i32 %x61)
  %t61 = add i32 %t60, %v61
  %p62 = getelementptr inbounds i32, ptr @matrix, i64 54
  %x62 = load i32, ptr %p62
  %v62 = call i32 @abs32(i32 %x62)
  %t62 = add i32 %t61, %v62
  %p63 = getelementptr inbounds i32, ptr @matrix, i64 62
  %x63 = load i32, ptr %p63
  %v63 = call i32 @abs32(i32 %x63)
  %t63 = add i32 %t62, %v63
  %ok = icmp eq i32 %t63, %actual
  ret i1 %ok
}

define internal i1 @check_xor_columns8() {
  %actual = call i32 @xor_columns8(ptr @matrix)
  %p0 = getelementptr inbounds i32, ptr @matrix, i64 3
  %x0 = load i32, ptr %p0
  %t0 = xor i32 0, %x0
  %p1 = getelementptr inbounds i32, ptr @matrix, i64 11
  %x1 = load i32, ptr %p1
  %t1 = xor i32 %t0, %x1
  %p2 = getelementptr inbounds i32, ptr @matrix, i64 19
  %x2 = load i32, ptr %p2
  %t2 = xor i32 %t1, %x2
  %p3 = getelementptr inbounds i32, ptr @matrix, i64 27
  %x3 = load i32, ptr %p3
  %t3 = xor i32 %t2, %x3
  %p4 = getelementptr inbounds i32, ptr @matrix, i64 35
  %x4 = load i32, ptr %p4
  %t4 = xor i32 %t3, %x4
  %p5 = getelementptr inbounds i32, ptr @matrix, i64 43
  %x5 = load i32, ptr %p5
  %t5 = xor i32 %t4, %x5
  %p6 = getelementptr inbounds i32, ptr @matrix, i64 51
  %x6 = load i32, ptr %p6
  %t6 = xor i32 %t5, %x6
  %p7 = getelementptr inbounds i32, ptr @matrix, i64 59
  %x7 = load i32, ptr %p7
  %t7 = xor i32 %t6, %x7
  %p8 = getelementptr inbounds i32, ptr @matrix, i64 1
  %x8 = load i32, ptr %p8
  %t8 = xor i32 %t7, %x8
  %p9 = getelementptr inbounds i32, ptr @matrix, i64 9
  %x9 = load i32, ptr %p9
  %t9 = xor i32 %t8, %x9
  %p10 = getelementptr inbounds i32, ptr @matrix, i64 17
  %x10 = load i32, ptr %p10
  %t10 = xor i32 %t9, %x10
  %p11 = getelementptr inbounds i32, ptr @matrix, i64 25
  %x11 = load i32, ptr %p11
  %t11 = xor i32 %t10, %x11
  %p12 = getelementptr inbounds i32, ptr @matrix, i64 33
  %x12 = load i32, ptr %p12
  %t12 = xor i32 %t11, %x12
  %p13 = getelementptr inbounds i32, ptr @matrix, i64 41
  %x13 = load i32, ptr %p13
  %t13 = xor i32 %t12, %x13
  %p14 = getelementptr inbounds i32, ptr @matrix, i64 49
  %x14 = load i32, ptr %p14
  %t14 = xor i32 %t13, %x14
  %p15 = getelementptr inbounds i32, ptr @matrix, i64 57
  %x15 = load i32, ptr %p15
  %t15 = xor i32 %t14, %x15
  %p16 = getelementptr inbounds i32, ptr @matrix, i64 4
  %x16 = load i32, ptr %p16
  %t16 = xor i32 %t15, %x16
  %p17 = getelementptr inbounds i32, ptr @matrix, i64 12
  %x17 = load i32, ptr %p17
  %t17 = xor i32 %t16, %x17
  %p18 = getelementptr inbounds i32, ptr @matrix, i64 20
  %x18 = load i32, ptr %p18
  %t18 = xor i32 %t17, %x18
  %p19 = getelementptr inbounds i32, ptr @matrix, i64 28
  %x19 = load i32, ptr %p19
  %t19 = xor i32 %t18, %x19
  %p20 = getelementptr inbounds i32, ptr @matrix, i64 36
  %x20 = load i32, ptr %p20
  %t20 = xor i32 %t19, %x20
  %p21 = getelementptr inbounds i32, ptr @matrix, i64 44
  %x21 = load i32, ptr %p21
  %t21 = xor i32 %t20, %x21
  %p22 = getelementptr inbounds i32, ptr @matrix, i64 52
  %x22 = load i32, ptr %p22
  %t22 = xor i32 %t21, %x22
  %p23 = getelementptr inbounds i32, ptr @matrix, i64 60
  %x23 = load i32, ptr %p23
  %t23 = xor i32 %t22, %x23
  %p24 = getelementptr inbounds i32, ptr @matrix, i64 0
  %x24 = load i32, ptr %p24
  %t24 = xor i32 %t23, %x24
  %p25 = getelementptr inbounds i32, ptr @matrix, i64 8
  %x25 = load i32, ptr %p25
  %t25 = xor i32 %t24, %x25
  %p26 = getelementptr inbounds i32, ptr @matrix, i64 16
  %x26 = load i32, ptr %p26
  %t26 = xor i32 %t25, %x26
  %p27 = getelementptr inbounds i32, ptr @matrix, i64 24
  %x27 = load i32, ptr %p27
  %t27 = xor i32 %t26, %x27
  %p28 = getelementptr inbounds i32, ptr @matrix, i64 32
  %x28 = load i32, ptr %p28
  %t28 = xor i32 %t27, %x28
  %p29 = getelementptr inbounds i32, ptr @matrix, i64 40
  %x29 = load i32, ptr %p29
  %t29 = xor i32 %t28, %x29
  %p30 = getelementptr inbounds i32, ptr @matrix, i64 48
  %x30 = load i32, ptr %p30
  %t30 = xor i32 %t29, %x30
  %p31 = getelementptr inbounds i32, ptr @matrix, i64 56
  %x31 = load i32, ptr %p31
  %t31 = xor i32 %t30, %x31
  %p32 = getelementptr inbounds i32, ptr @matrix, i64 7
  %x32 = load i32, ptr %p32
  %t32 = xor i32 %t31, %x32
  %p33 = getelementptr inbounds i32, ptr @matrix, i64 15
  %x33 = load i32, ptr %p33
  %t33 = xor i32 %t32, %x33
  %p34 = getelementptr inbounds i32, ptr @matrix, i64 23
  %x34 = load i32, ptr %p34
  %t34 = xor i32 %t33, %x34
  %p35 = getelementptr inbounds i32, ptr @matrix, i64 31
  %x35 = load i32, ptr %p35
  %t35 = xor i32 %t34, %x35
  %p36 = getelementptr inbounds i32, ptr @matrix, i64 39
  %x36 = load i32, ptr %p36
  %t36 = xor i32 %t35, %x36
  %p37 = getelementptr inbounds i32, ptr @matrix, i64 47
  %x37 = load i32, ptr %p37
  %t37 = xor i32 %t36, %x37
  %p38 = getelementptr inbounds i32, ptr @matrix, i64 55
  %x38 = load i32, ptr %p38
  %t38 = xor i32 %t37, %x38
  %p39 = getelementptr inbounds i32, ptr @matrix, i64 63
  %x39 = load i32, ptr %p39
  %t39 = xor i32 %t38, %x39
  %p40 = getelementptr inbounds i32, ptr @matrix, i64 5
  %x40 = load i32, ptr %p40
  %t40 = xor i32 %t39, %x40
  %p41 = getelementptr inbounds i32, ptr @matrix, i64 13
  %x41 = load i32, ptr %p41
  %t41 = xor i32 %t40, %x41
  %p42 = getelementptr inbounds i32, ptr @matrix, i64 21
  %x42 = load i32, ptr %p42
  %t42 = xor i32 %t41, %x42
  %p43 = getelementptr inbounds i32, ptr @matrix, i64 29
  %x43 = load i32, ptr %p43
  %t43 = xor i32 %t42, %x43
  %p44 = getelementptr inbounds i32, ptr @matrix, i64 37
  %x44 = load i32, ptr %p44
  %t44 = xor i32 %t43, %x44
  %p45 = getelementptr inbounds i32, ptr @matrix, i64 45
  %x45 = load i32, ptr %p45
  %t45 = xor i32 %t44, %x45
  %p46 = getelementptr inbounds i32, ptr @matrix, i64 53
  %x46 = load i32, ptr %p46
  %t46 = xor i32 %t45, %x46
  %p47 = getelementptr inbounds i32, ptr @matrix, i64 61
  %x47 = load i32, ptr %p47
  %t47 = xor i32 %t46, %x47
  %p48 = getelementptr inbounds i32, ptr @matrix, i64 2
  %x48 = load i32, ptr %p48
  %t48 = xor i32 %t47, %x48
  %p49 = getelementptr inbounds i32, ptr @matrix, i64 10
  %x49 = load i32, ptr %p49
  %t49 = xor i32 %t48, %x49
  %p50 = getelementptr inbounds i32, ptr @matrix, i64 18
  %x50 = load i32, ptr %p50
  %t50 = xor i32 %t49, %x50
  %p51 = getelementptr inbounds i32, ptr @matrix, i64 26
  %x51 = load i32, ptr %p51
  %t51 = xor i32 %t50, %x51
  %p52 = getelementptr inbounds i32, ptr @matrix, i64 34
  %x52 = load i32, ptr %p52
  %t52 = xor i32 %t51, %x52
  %p53 = getelementptr inbounds i32, ptr @matrix, i64 42
  %x53 = load i32, ptr %p53
  %t53 = xor i32 %t52, %x53
  %p54 = getelementptr inbounds i32, ptr @matrix, i64 50
  %x54 = load i32, ptr %p54
  %t54 = xor i32 %t53, %x54
  %p55 = getelementptr inbounds i32, ptr @matrix, i64 58
  %x55 = load i32, ptr %p55
  %t55 = xor i32 %t54, %x55
  %p56 = getelementptr inbounds i32, ptr @matrix, i64 6
  %x56 = load i32, ptr %p56
  %t56 = xor i32 %t55, %x56
  %p57 = getelementptr inbounds i32, ptr @matrix, i64 14
  %x57 = load i32, ptr %p57
  %t57 = xor i32 %t56, %x57
  %p58 = getelementptr inbounds i32, ptr @matrix, i64 22
  %x58 = load i32, ptr %p58
  %t58 = xor i32 %t57, %x58
  %p59 = getelementptr inbounds i32, ptr @matrix, i64 30
  %x59 = load i32, ptr %p59
  %t59 = xor i32 %t58, %x59
  %p60 = getelementptr inbounds i32, ptr @matrix, i64 38
  %x60 = load i32, ptr %p60
  %t60 = xor i32 %t59, %x60
  %p61 = getelementptr inbounds i32, ptr @matrix, i64 46
  %x61 = load i32, ptr %p61
  %t61 = xor i32 %t60, %x61
  %p62 = getelementptr inbounds i32, ptr @matrix, i64 54
  %x62 = load i32, ptr %p62
  %t62 = xor i32 %t61, %x62
  %p63 = getelementptr inbounds i32, ptr @matrix, i64 62
  %x63 = load i32, ptr %p63
  %t63 = xor i32 %t62, %x63
  %ok = icmp eq i32 %t63, %actual
  ret i1 %ok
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
  %partial = call i1 @check_abs_columns_partial()
  call void @check(i1 %partial, ptr @partial_name)
  %twice = call i1 @check_abs_columns_twice()
  call void @check(i1 %twice, ptr @twice_name)
  %xor = call i1 @check_xor_columns8()
  call void @check(i1 %xor, ptr @xor_name)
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
