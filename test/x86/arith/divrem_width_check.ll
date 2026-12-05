target triple = "x86_64-unknown-linux-gnu"
@failures = internal global i32 0
@out = internal global i64 0
@digits = internal global [32 x i8] zeroinitializer
@name = private constant [13 x i8] c"divrem.width\00"
declare i64 @narrow_pair(i32, i32, ptr)
declare i64 @guarded_pair(i64, i32, ptr)
declare i64 @wide_divisor(i32, i64, ptr)
declare i64 @guarded_wide(i64, i64, ptr)
declare i64 @guarded_signed(i64, i64, ptr)
declare i64 @guarded_divisor_in_rdx(i64, ptr, i64)
declare i64 @masked_pair(i64, i64, ptr)
declare i64 @digit_loop(i64, i8, ptr)
declare i32 @puts(ptr)
define internal void @check(i1 %ok) {
  br i1 %ok, label %done, label %bad
bad:
  %ignore = call i32 @puts(ptr @name)
  %old = load i32, ptr @failures
  %next = add i32 %old, 1
  store i32 %next, ptr @failures
  br label %done
done:
  ret void
}
define i32 @main() {
  %q0 = call i64 @narrow_pair(i32 0, i32 1, ptr @out)
  %r0 = load i64, ptr @out
  %qo0 = icmp eq i64 %q0, 0
  %ro0 = icmp eq i64 %r0, 0
  %ok0 = and i1 %qo0, %ro0
  call void @check(i1 %ok0)
  %q1 = call i64 @narrow_pair(i32 1, i32 1, ptr @out)
  %r1 = load i64, ptr @out
  %qo1 = icmp eq i64 %q1, 1
  %ro1 = icmp eq i64 %r1, 0
  %ok1 = and i1 %qo1, %ro1
  call void @check(i1 %ok1)
  %q2 = call i64 @narrow_pair(i32 4294967295, i32 255, ptr @out)
  %r2 = load i64, ptr @out
  %qo2 = icmp eq i64 %q2, 16843009
  %ro2 = icmp eq i64 %r2, 0
  %ok2 = and i1 %qo2, %ro2
  call void @check(i1 %ok2)
  %q3 = call i64 @guarded_pair(i64 0, i32 1, ptr @out)
  %r3 = load i64, ptr @out
  %qo3 = icmp eq i64 %q3, 0
  %ro3 = icmp eq i64 %r3, 0
  %ok3 = and i1 %qo3, %ro3
  call void @check(i1 %ok3)
  %q4 = call i64 @guarded_pair(i64 1, i32 1, ptr @out)
  %r4 = load i64, ptr @out
  %qo4 = icmp eq i64 %q4, 1
  %ro4 = icmp eq i64 %r4, 0
  %ok4 = and i1 %qo4, %ro4
  call void @check(i1 %ok4)
  %q5 = call i64 @guarded_pair(i64 4294967295, i32 255, ptr @out)
  %r5 = load i64, ptr @out
  %qo5 = icmp eq i64 %q5, 16843009
  %ro5 = icmp eq i64 %r5, 0
  %ok5 = and i1 %qo5, %ro5
  call void @check(i1 %ok5)
  %q6 = call i64 @guarded_pair(i64 4294967296, i32 10, ptr @out)
  %r6 = load i64, ptr @out
  %qo6 = icmp eq i64 %q6, 429496729
  %ro6 = icmp eq i64 %r6, 6
  %ok6 = and i1 %qo6, %ro6
  call void @check(i1 %ok6)
  %q7 = call i64 @guarded_pair(i64 9223372036854775808, i32 17, ptr @out)
  %r7 = load i64, ptr @out
  %qo7 = icmp eq i64 %q7, 542551296285575047
  %ro7 = icmp eq i64 %r7, 9
  %ok7 = and i1 %qo7, %ro7
  call void @check(i1 %ok7)
  %q8 = call i64 @guarded_pair(i64 18446744073709551615, i32 4294967295, ptr @out)
  %r8 = load i64, ptr @out
  %qo8 = icmp eq i64 %q8, 4294967297
  %ro8 = icmp eq i64 %r8, 0
  %ok8 = and i1 %qo8, %ro8
  call void @check(i1 %ok8)
  %q9 = call i64 @wide_divisor(i32 0, i64 1, ptr @out)
  %r9 = load i64, ptr @out
  %qo9 = icmp eq i64 %q9, 0
  %ro9 = icmp eq i64 %r9, 0
  %ok9 = and i1 %qo9, %ro9
  call void @check(i1 %ok9)
  %q10 = call i64 @wide_divisor(i32 1, i64 1, ptr @out)
  %r10 = load i64, ptr @out
  %qo10 = icmp eq i64 %q10, 1
  %ro10 = icmp eq i64 %r10, 0
  %ok10 = and i1 %qo10, %ro10
  call void @check(i1 %ok10)
  %q11 = call i64 @wide_divisor(i32 4294967295, i64 255, ptr @out)
  %r11 = load i64, ptr @out
  %qo11 = icmp eq i64 %q11, 16843009
  %ro11 = icmp eq i64 %r11, 0
  %ok11 = and i1 %qo11, %ro11
  call void @check(i1 %ok11)
  %q12 = call i64 @wide_divisor(i32 4294967295, i64 4294967297, ptr @out)
  %r12 = load i64, ptr @out
  %qo12 = icmp eq i64 %q12, 0
  %ro12 = icmp eq i64 %r12, 4294967295
  %ok12 = and i1 %qo12, %ro12
  call void @check(i1 %ok12)
  %q13 = call i64 @masked_pair(i64 0, i64 1, ptr @out)
  %r13 = load i64, ptr @out
  %qo13 = icmp eq i64 %q13, 0
  %ro13 = icmp eq i64 %r13, 0
  %ok13 = and i1 %qo13, %ro13
  call void @check(i1 %ok13)
  %q14 = call i64 @masked_pair(i64 1, i64 1, ptr @out)
  %r14 = load i64, ptr @out
  %qo14 = icmp eq i64 %q14, 1
  %ro14 = icmp eq i64 %r14, 0
  %ok14 = and i1 %qo14, %ro14
  call void @check(i1 %ok14)
  %q15 = call i64 @masked_pair(i64 4294967295, i64 255, ptr @out)
  %r15 = load i64, ptr @out
  %qo15 = icmp eq i64 %q15, 16843009
  %ro15 = icmp eq i64 %r15, 0
  %ok15 = and i1 %qo15, %ro15
  call void @check(i1 %ok15)
  %q16 = call i64 @masked_pair(i64 4294967296, i64 10, ptr @out)
  %r16 = load i64, ptr @out
  %qo16 = icmp eq i64 %q16, 0
  %ro16 = icmp eq i64 %r16, 0
  %ok16 = and i1 %qo16, %ro16
  call void @check(i1 %ok16)
  %q17 = call i64 @masked_pair(i64 9223372036854775808, i64 17, ptr @out)
  %r17 = load i64, ptr @out
  %qo17 = icmp eq i64 %q17, 0
  %ro17 = icmp eq i64 %r17, 0
  %ok17 = and i1 %qo17, %ro17
  call void @check(i1 %ok17)
  %q18 = call i64 @masked_pair(i64 18446744073709551615, i64 4294967295, ptr @out)
  %r18 = load i64, ptr @out
  %qo18 = icmp eq i64 %q18, 16843009
  %ro18 = icmp eq i64 %r18, 0
  %ok18 = and i1 %qo18, %ro18
  call void @check(i1 %ok18)
  %q19 = call i64 @masked_pair(i64 4294967295, i64 4294967297, ptr @out)
  %r19 = load i64, ptr @out
  %qo19 = icmp eq i64 %q19, 4294967295
  %ro19 = icmp eq i64 %r19, 0
  %ok19 = and i1 %qo19, %ro19
  call void @check(i1 %ok19)
  %g0q = call i64 @guarded_wide(i64 0, i64 1, ptr @out)
  %g0r = load i64, ptr @out
  %g0qo = icmp eq i64 %g0q, 0
  %g0ro = icmp eq i64 %g0r, 0
  %g0ok = and i1 %g0qo, %g0ro
  call void @check(i1 %g0ok)
  %g1q = call i64 @guarded_wide(i64 5, i64 7, ptr @out)
  %g1r = load i64, ptr @out
  %g1qo = icmp eq i64 %g1q, 0
  %g1ro = icmp eq i64 %g1r, 5
  %g1ok = and i1 %g1qo, %g1ro
  call void @check(i1 %g1ok)
  %g2q = call i64 @guarded_wide(i64 7, i64 5, ptr @out)
  %g2r = load i64, ptr @out
  %g2qo = icmp eq i64 %g2q, 1
  %g2ro = icmp eq i64 %g2r, 2
  %g2ok = and i1 %g2qo, %g2ro
  call void @check(i1 %g2ok)
  %g3q = call i64 @guarded_wide(i64 4294967295, i64 1, ptr @out)
  %g3r = load i64, ptr @out
  %g3qo = icmp eq i64 %g3q, 4294967295
  %g3ro = icmp eq i64 %g3r, 0
  %g3ok = and i1 %g3qo, %g3ro
  call void @check(i1 %g3ok)
  %g4q = call i64 @guarded_wide(i64 4294967295, i64 4294967295, ptr @out)
  %g4r = load i64, ptr @out
  %g4qo = icmp eq i64 %g4q, 1
  %g4ro = icmp eq i64 %g4r, 0
  %g4ok = and i1 %g4qo, %g4ro
  call void @check(i1 %g4ok)
  %g5q = call i64 @guarded_wide(i64 4294967296, i64 3, ptr @out)
  %g5r = load i64, ptr @out
  %g5qo = icmp eq i64 %g5q, 1431655765
  %g5ro = icmp eq i64 %g5r, 1
  %g5ok = and i1 %g5qo, %g5ro
  call void @check(i1 %g5ok)
  %g6q = call i64 @guarded_wide(i64 10, i64 4294967296, ptr @out)
  %g6r = load i64, ptr @out
  %g6qo = icmp eq i64 %g6q, 0
  %g6ro = icmp eq i64 %g6r, 10
  %g6ok = and i1 %g6qo, %g6ro
  call void @check(i1 %g6ok)
  %g7q = call i64 @guarded_wide(i64 -1, i64 4294967295, ptr @out)
  %g7r = load i64, ptr @out
  %g7qo = icmp eq i64 %g7q, 4294967297
  %g7ro = icmp eq i64 %g7r, 0
  %g7ok = and i1 %g7qo, %g7ro
  call void @check(i1 %g7ok)
  %g8q = call i64 @guarded_wide(i64 -9223372036854775808, i64 4294967297, ptr @out)
  %g8r = load i64, ptr @out
  %g8qo = icmp eq i64 %g8q, 2147483647
  %g8ro = icmp eq i64 %g8r, 2147483649
  %g8ok = and i1 %g8qo, %g8ro
  call void @check(i1 %g8ok)
  %g9q = call i64 @guarded_wide(i64 4294967295, i64 -9223372036854775808, ptr @out)
  %g9r = load i64, ptr @out
  %g9qo = icmp eq i64 %g9q, 0
  %g9ro = icmp eq i64 %g9r, 4294967295
  %g9ok = and i1 %g9qo, %g9ro
  call void @check(i1 %g9ok)
  %g10q = call i64 @guarded_signed(i64 7, i64 2, ptr @out)
  %g10r = load i64, ptr @out
  %g10qo = icmp eq i64 %g10q, 3
  %g10ro = icmp eq i64 %g10r, 1
  %g10ok = and i1 %g10qo, %g10ro
  call void @check(i1 %g10ok)
  %g11q = call i64 @guarded_signed(i64 -7, i64 2, ptr @out)
  %g11r = load i64, ptr @out
  %g11qo = icmp eq i64 %g11q, -3
  %g11ro = icmp eq i64 %g11r, -1
  %g11ok = and i1 %g11qo, %g11ro
  call void @check(i1 %g11ok)
  %g12q = call i64 @guarded_signed(i64 7, i64 -2, ptr @out)
  %g12r = load i64, ptr @out
  %g12qo = icmp eq i64 %g12q, -3
  %g12ro = icmp eq i64 %g12r, 1
  %g12ok = and i1 %g12qo, %g12ro
  call void @check(i1 %g12ok)
  %g13q = call i64 @guarded_signed(i64 -7, i64 -2, ptr @out)
  %g13r = load i64, ptr @out
  %g13qo = icmp eq i64 %g13q, 3
  %g13ro = icmp eq i64 %g13r, -1
  %g13ok = and i1 %g13qo, %g13ro
  call void @check(i1 %g13ok)
  %g14q = call i64 @guarded_signed(i64 4294967295, i64 2, ptr @out)
  %g14r = load i64, ptr @out
  %g14qo = icmp eq i64 %g14q, 2147483647
  %g14ro = icmp eq i64 %g14r, 1
  %g14ok = and i1 %g14qo, %g14ro
  call void @check(i1 %g14ok)
  %g15q = call i64 @guarded_signed(i64 2147483648, i64 2147483647, ptr @out)
  %g15r = load i64, ptr @out
  %g15qo = icmp eq i64 %g15q, 1
  %g15ro = icmp eq i64 %g15r, 1
  %g15ok = and i1 %g15qo, %g15ro
  call void @check(i1 %g15ok)
  %g16q = call i64 @guarded_signed(i64 1099511627776, i64 3, ptr @out)
  %g16r = load i64, ptr @out
  %g16qo = icmp eq i64 %g16q, 366503875925
  %g16ro = icmp eq i64 %g16r, 1
  %g16ok = and i1 %g16qo, %g16ro
  call void @check(i1 %g16ok)
  %g17q = call i64 @guarded_signed(i64 -9223372036854775808, i64 7, ptr @out)
  %g17r = load i64, ptr @out
  %g17qo = icmp eq i64 %g17q, -1317624576693539401
  %g17ro = icmp eq i64 %g17r, -1
  %g17ok = and i1 %g17qo, %g17ro
  call void @check(i1 %g17ok)
  %g18q = call i64 @guarded_signed(i64 -1, i64 4294967295, ptr @out)
  %g18r = load i64, ptr @out
  %g18qo = icmp eq i64 %g18q, 0
  %g18ro = icmp eq i64 %g18r, -1
  %g18ok = and i1 %g18qo, %g18ro
  call void @check(i1 %g18ok)
  %g19q = call i64 @guarded_signed(i64 5, i64 -9223372036854775808, ptr @out)
  %g19r = load i64, ptr @out
  %g19qo = icmp eq i64 %g19q, 0
  %g19ro = icmp eq i64 %g19r, 5
  %g19ok = and i1 %g19qo, %g19ro
  call void @check(i1 %g19ok)
  %rdxq = call i64 @guarded_divisor_in_rdx(i64 4294967296, ptr @out, i64 10)
  %rdxr = load i64, ptr @out
  %rdxqo = icmp eq i64 %rdxq, 429496729
  %rdxro = icmp eq i64 %rdxr, 6
  %rdxok = and i1 %rdxqo, %rdxro
  call void @check(i1 %rdxok)
  %length = call i64 @digit_loop(i64 -1, i8 10, ptr @digits)
  %lenok = icmp eq i64 %length, 20
  call void @check(i1 %lenok)
  %first = load i8, ptr @digits
  %firstok = icmp eq i8 %first, 5
  call void @check(i1 %firstok)
  %topaddr = getelementptr i8, ptr @digits, i64 19
  %top = load i8, ptr %topaddr
  %topok = icmp eq i8 %top, 1
  call void @check(i1 %topok)
  %result = load i32, ptr @failures
  ret i32 %result
}
