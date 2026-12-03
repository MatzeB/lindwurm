; Checks the SSE4.2 string comparisons of pcmpstr_forms.ll against a scalar
; reference of the instructions (Intel SDM, "Programming with SSE4.2"): for
; pseudo-random strings over a small alphabet with zeros, and explicit
; lengths from -20 to 20, every immediate of `@forms_immediates` must give
; the reference's index, flags and mask in both families. A failed check
; prints "explicit 0x.." or "implicit 0x.." once for the immediate, and the
; exit status counts the failures.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@forms_immediates = external constant [32 x i32]
@forms_table = external constant [32 x ptr]

declare i32 @puts(ptr)
declare i32 @memcmp(ptr, ptr, i64)

@failures = internal global i32 0
@name_explicit = internal global [14 x i8] c"explicit 0x..\00"
@name_implicit = internal global [14 x i8] c"implicit 0x..\00"
@hex = private constant [16 x i8] c"0123456789abcdef"
@alphabet = private constant [8 x i8] c"\00ab\01\7F\80\FFa"
@seed = internal global i64 1

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed

failed:
  %puts = call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done

done:
  ret void
}

; A linear congruential generator's next 31 bits.
define internal i32 @random() {
  %s = load i64, ptr @seed
  %m = mul i64 %s, 6364136223846793005
  %n = add i64 %m, 1442695040888963407
  store i64 %n, ptr @seed
  %h = lshr i64 %n, 33
  %r = trunc i64 %h to i32
  ret i32 %r
}

; The number of elements: 16 bytes or 8 words (imm bit 0).
define internal i32 @elements(i32 %imm) {
  %word = and i32 %imm, 1
  %is_word = icmp ne i32 %word, 0
  %n = select i1 %is_word, i32 8, i32 16
  ret i32 %n
}

; Element `j` of `p`, signed for imm bit 1, a word for imm bit 0.
define internal i32 @element(ptr %p, i32 %j, i32 %imm) {
entry:
  %word = and i32 %imm, 1
  %signed = and i32 %imm, 2
  %is_word = icmp ne i32 %word, 0
  %is_signed = icmp ne i32 %signed, 0
  %j64 = zext i32 %j to i64
  br i1 %is_word, label %words, label %bytes

words:
  %wp = getelementptr i16, ptr %p, i64 %j64
  %w = load i16, ptr %wp, align 1
  %ws = sext i16 %w to i32
  %wz = zext i16 %w to i32
  %wv = select i1 %is_signed, i32 %ws, i32 %wz
  ret i32 %wv

bytes:
  %bp = getelementptr i8, ptr %p, i64 %j64
  %b = load i8, ptr %bp
  %bs = sext i8 %b to i32
  %bz = zext i8 %b to i32
  %bv = select i1 %is_signed, i32 %bs, i32 %bz
  ret i32 %bv
}

; An explicit length: its absolute value, at most `n`.
define internal i32 @explicit_length(i32 %l, i32 %n) {
  %wide = sext i32 %l to i64
  %negative = icmp slt i64 %wide, 0
  %negated = sub i64 0, %wide
  %abs = select i1 %negative, i64 %negated, i64 %wide
  %n64 = zext i32 %n to i64
  %over = icmp ugt i64 %abs, %n64
  %clamped = select i1 %over, i64 %n64, i64 %abs
  %r = trunc i64 %clamped to i32
  ret i32 %r
}

; An implicit length: the index of the first zero element, or `n`.
define internal i32 @implicit_length(ptr %p, i32 %imm) {
entry:
  %n = call i32 @elements(i32 %imm)
  br label %loop

loop:
  %j = phi i32 [ 0, %entry ], [ %next, %nonzero ]
  %end = icmp eq i32 %j, %n
  br i1 %end, label %done, label %body

body:
  %e = call i32 @element(ptr %p, i32 %j, i32 %imm)
  %zero = icmp eq i32 %e, 0
  br i1 %zero, label %done, label %nonzero

nonzero:
  %next = add i32 %j, 1
  br label %loop

done:
  %r = phi i32 [ %n, %loop ], [ %j, %body ]
  ret i32 %r
}

; BoolRes for element `i` of `a` and element `j` of `b`, with the override
; for elements past either length that the aggregation (imm bits 2-3)
; defines.
define internal i1 @bool_result(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %i, i32 %j, i32 %imm) {
entry:
  %shifted = lshr i32 %imm, 2
  %aggregation = and i32 %shifted, 3
  %a_valid = icmp ult i32 %i, %la
  %b_valid = icmp ult i32 %j, %lb
  br i1 %a_valid, label %a_in, label %a_out

a_out:
  ; Equal each is true where both ended, equal ordered wherever `a` ended.
  %each_or_ordered = icmp uge i32 %aggregation, 2
  %ordered = icmp eq i32 %aggregation, 3
  %out = select i1 %b_valid, i1 %ordered, i1 %each_or_ordered
  ret i1 %out

a_in:
  br i1 %b_valid, label %compare, label %b_out

b_out:
  ret i1 false

compare:
  %x = call i32 @element(ptr %a, i32 %i, i32 %imm)
  %y = call i32 @element(ptr %b, i32 %j, i32 %imm)
  %ranges = icmp eq i32 %aggregation, 1
  br i1 %ranges, label %range, label %equal

equal:
  %eq = icmp eq i32 %x, %y
  ret i1 %eq

range:
  ; Even elements of `a` are lower bounds, odd ones upper bounds.
  %odd = and i32 %i, 1
  %upper = icmp ne i32 %odd, 0
  %below = icmp sle i32 %y, %x
  %above = icmp sge i32 %y, %x
  %in = select i1 %upper, i1 %below, i1 %above
  ret i1 %in
}

; IntRes1 bit `j` by the aggregation.
define internal i1 @aggregate(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %j, i32 %imm) {
entry:
  %n = call i32 @elements(i32 %imm)
  %shifted = lshr i32 %imm, 2
  %aggregation = and i32 %shifted, 3
  switch i32 %aggregation, label %ordered [
    i32 0, label %any
    i32 1, label %ranges
    i32 2, label %each
  ]

any:
  %i0 = phi i32 [ 0, %entry ], [ %i0.next, %any.next ]
  %any.end = icmp eq i32 %i0, %n
  br i1 %any.end, label %false, label %any.body

any.body:
  %hit = call i1 @bool_result(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %i0, i32 %j, i32 %imm)
  br i1 %hit, label %true, label %any.next

any.next:
  %i0.next = add i32 %i0, 1
  br label %any

ranges:
  %i1 = phi i32 [ 0, %entry ], [ %i1.next, %ranges.next ]
  %ranges.end = icmp eq i32 %i1, %n
  br i1 %ranges.end, label %false, label %ranges.body

ranges.body:
  %low = call i1 @bool_result(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %i1, i32 %j, i32 %imm)
  %i1.odd = add i32 %i1, 1
  %high = call i1 @bool_result(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %i1.odd, i32 %j, i32 %imm)
  %inside = and i1 %low, %high
  br i1 %inside, label %true, label %ranges.next

ranges.next:
  %i1.next = add i32 %i1, 2
  br label %ranges

each:
  %same = call i1 @bool_result(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %j, i32 %j, i32 %imm)
  ret i1 %same

ordered:
  %k = phi i32 [ 0, %entry ], [ %k.next, %ordered.next ]
  %at = add i32 %j, %k
  %ordered.end = icmp eq i32 %at, %n
  br i1 %ordered.end, label %true, label %ordered.body

ordered.body:
  %match = call i1 @bool_result(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %k, i32 %at, i32 %imm)
  br i1 %match, label %ordered.next, label %false

ordered.next:
  %k.next = add i32 %k, 1
  br label %ordered

true:
  ret i1 true

false:
  ret i1 false
}

; The reference results as pcmpstr_forms.ll stores them: index, CF, ZF, SF,
; OF and "above" as i32, then the mask at offset 24.
define internal void @reference(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %imm, i1 %explicit, ptr %out) {
entry:
  %n = call i32 @elements(i32 %imm)
  br i1 %explicit, label %explicit_lengths, label %implicit_lengths

explicit_lengths:
  %ela = call i32 @explicit_length(i32 %la, i32 %n)
  %elb = call i32 @explicit_length(i32 %lb, i32 %n)
  br label %lengths

implicit_lengths:
  %ila = call i32 @implicit_length(ptr %a, i32 %imm)
  %ilb = call i32 @implicit_length(ptr %b, i32 %imm)
  br label %lengths

lengths:
  %va = phi i32 [ %ela, %explicit_lengths ], [ %ila, %implicit_lengths ]
  %vb = phi i32 [ %elb, %explicit_lengths ], [ %ilb, %implicit_lengths ]
  br label %bits

bits:
  %j = phi i32 [ 0, %lengths ], [ %j.next, %bits ]
  %r1 = phi i32 [ 0, %lengths ], [ %r1.next, %bits ]
  %bit = call i1 @aggregate(ptr %a, i32 %va, ptr %b, i32 %vb, i32 %j, i32 %imm)
  %bit32 = zext i1 %bit to i32
  %placed = shl i32 %bit32, %j
  %r1.next = or i32 %r1, %placed
  %j.next = add i32 %j, 1
  %bits.end = icmp eq i32 %j.next, %n
  br i1 %bits.end, label %polarity, label %bits

polarity:
  ; Negative polarity flips all bits, masked negative those before the end
  ; of `b`.
  %pshift = lshr i32 %imm, 4
  %pol = and i32 %pshift, 3
  %all = shl i32 1, %n
  %all.mask = sub i32 %all, 1
  %valid = shl i32 1, %vb
  %valid.mask = sub i32 %valid, 1
  %negative = icmp eq i32 %pol, 1
  %masked_negative = icmp eq i32 %pol, 3
  %flip.masked = select i1 %masked_negative, i32 %valid.mask, i32 0
  %flip = select i1 %negative, i32 %all.mask, i32 %flip.masked
  %r2 = xor i32 %r1.next, %flip
  ; The index: of the lowest set bit, or the highest with imm bit 6.
  %most = and i32 %imm, 64
  %is_most = icmp ne i32 %most, 0
  %low = call i32 @llvm.cttz.i32(i32 %r2, i1 false)
  %lz = call i32 @llvm.ctlz.i32(i32 %r2, i1 false)
  %high = sub i32 31, %lz
  %found = select i1 %is_most, i32 %high, i32 %low
  %none = icmp eq i32 %r2, 0
  %index = select i1 %none, i32 %n, i32 %found
  store i32 %index, ptr %out
  ; Flags: CF for a set bit, ZF and SF for the ends of `b` and `a`, OF for
  ; bit 0; "above" for neither CF nor ZF.
  %cf = zext i1 %none to i32
  %cf.set = xor i32 %cf, 1
  %b_ends = icmp ult i32 %vb, %n
  %zf = zext i1 %b_ends to i32
  %a_ends = icmp ult i32 %va, %n
  %sf = zext i1 %a_ends to i32
  %of = and i32 %r2, 1
  %neither = or i32 %cf.set, %zf
  %above = xor i32 %neither, 1
  %cf.p = getelementptr i8, ptr %out, i64 4
  store i32 %cf.set, ptr %cf.p
  %zf.p = getelementptr i8, ptr %out, i64 8
  store i32 %zf, ptr %zf.p
  %sf.p = getelementptr i8, ptr %out, i64 12
  store i32 %sf, ptr %sf.p
  %of.p = getelementptr i8, ptr %out, i64 16
  store i32 %of, ptr %of.p
  %above.p = getelementptr i8, ptr %out, i64 20
  store i32 %above, ptr %above.p
  ; The mask: the bits in the low word, or each element all ones or zero
  ; with imm bit 6.
  %mask.p = getelementptr i8, ptr %out, i64 24
  call void @llvm.memset.p0.i64(ptr %mask.p, i8 0, i64 16, i1 false)
  br i1 %is_most, label %elements, label %bitmask

bitmask:
  %r2.word = trunc i32 %r2 to i16
  store i16 %r2.word, ptr %mask.p, align 1
  ret void

elements:
  %e = phi i32 [ 0, %polarity ], [ %e.next, %element.next ]
  %e.end = icmp eq i32 %e, %n
  br i1 %e.end, label %done, label %element

element:
  %e.bit = lshr i32 %r2, %e
  %e.set = and i32 %e.bit, 1
  %e.on = icmp ne i32 %e.set, 0
  br i1 %e.on, label %fill, label %element.next

fill:
  %size.bytes = udiv i32 16, %n
  %offset = mul i32 %e, %size.bytes
  %offset64 = zext i32 %offset to i64
  %at = getelementptr i8, ptr %mask.p, i64 %offset64
  %size64 = zext i32 %size.bytes to i64
  call void @llvm.memset.p0.i64(ptr %at, i8 -1, i64 %size64, i1 false)
  br label %element.next

element.next:
  %e.next = add i32 %e, 1
  br label %elements

done:
  ret void
}

; Writes the immediate's two hex digits into a name.
define internal void @name_immediate(ptr %name, i32 %imm) {
  %high = lshr i32 %imm, 4
  %high64 = zext i32 %high to i64
  %low = and i32 %imm, 15
  %low64 = zext i32 %low to i64
  %hp = getelementptr i8, ptr @hex, i64 %high64
  %lp = getelementptr i8, ptr @hex, i64 %low64
  %h = load i8, ptr %hp
  %l = load i8, ptr %lp
  %d1 = getelementptr i8, ptr %name, i64 11
  %d2 = getelementptr i8, ptr %name, i64 12
  store i8 %h, ptr %d1
  store i8 %l, ptr %d2
  ret void
}

; Fills `p` with 16 bytes of the alphabet, a zero one time in eight.
define internal void @fill(ptr %p) {
entry:
  br label %loop

loop:
  %j = phi i64 [ 0, %entry ], [ %j.next, %loop ]
  %r = call i32 @random()
  %pick = and i32 %r, 7
  %pick64 = zext i32 %pick to i64
  %cp = getelementptr i8, ptr @alphabet, i64 %pick64
  %c = load i8, ptr %cp
  %at = getelementptr i8, ptr %p, i64 %j
  store i8 %c, ptr %at
  %j.next = add i64 %j, 1
  %end = icmp eq i64 %j.next, 16
  br i1 %end, label %done, label %loop

done:
  ret void
}

; A length from -20 to 20.
define internal i32 @length() {
  %r = call i32 @random()
  %m = urem i32 %r, 41
  %l = sub i32 %m, 20
  ret i32 %l
}

define i32 @main() {
entry:
  %a = alloca [16 x i8], align 16
  %b = alloca [16 x i8], align 16
  %got_e = alloca [40 x i8], align 16
  %got_i = alloca [40 x i8], align 16
  %want = alloca [40 x i8], align 16
  %bad = alloca [64 x i8], align 16
  call void @llvm.memset.p0.i64(ptr %bad, i8 0, i64 64, i1 false)
  br label %round

round:
  %round.n = phi i32 [ 0, %entry ], [ %round.next, %round.end ]
  call void @fill(ptr %a)
  call void @fill(ptr %b)
  %la = call i32 @length()
  %lb = call i32 @length()
  br label %form

form:
  %f = phi i64 [ 0, %round ], [ %f.next, %form.next ]
  %fp = getelementptr ptr, ptr @forms_table, i64 %f
  %fn = load ptr, ptr %fp
  %ip = getelementptr i32, ptr @forms_immediates, i64 %f
  %imm = load i32, ptr %ip
  call void %fn(ptr %a, i32 %la, ptr %b, i32 %lb, ptr %got_e, ptr %got_i)
  call void @reference(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %imm, i1 true, ptr %want)
  %ce = call i32 @memcmp(ptr %got_e, ptr %want, i64 40)
  %e.wrong = icmp ne i32 %ce, 0
  %e.slot = shl i64 %f, 1
  %e.flag = getelementptr i8, ptr %bad, i64 %e.slot
  br i1 %e.wrong, label %e.mark, label %implicit

e.mark:
  store i8 1, ptr %e.flag
  br label %implicit

implicit:
  call void @reference(ptr %a, i32 %la, ptr %b, i32 %lb, i32 %imm, i1 false, ptr %want)
  %ci = call i32 @memcmp(ptr %got_i, ptr %want, i64 40)
  %i.wrong = icmp ne i32 %ci, 0
  %i.slot = or i64 %e.slot, 1
  %i.flag = getelementptr i8, ptr %bad, i64 %i.slot
  br i1 %i.wrong, label %i.mark, label %form.next

i.mark:
  store i8 1, ptr %i.flag
  br label %form.next

form.next:
  %f.next = add i64 %f, 1
  %forms.end = icmp eq i64 %f.next, 32
  br i1 %forms.end, label %round.end, label %form

round.end:
  %round.next = add i32 %round.n, 1
  %rounds.end = icmp eq i32 %round.next, 500
  br i1 %rounds.end, label %report, label %round

report:
  %r = phi i64 [ 0, %round.end ], [ %r.next, %report.next ]
  %rp = getelementptr i32, ptr @forms_immediates, i64 %r
  %rimm = load i32, ptr %rp
  %re.slot = shl i64 %r, 1
  %re.flag = getelementptr i8, ptr %bad, i64 %re.slot
  %re = load i8, ptr %re.flag
  %re.ok = icmp eq i8 %re, 0
  call void @name_immediate(ptr @name_explicit, i32 %rimm)
  call void @check(i1 %re.ok, ptr @name_explicit)
  %ri.slot = or i64 %re.slot, 1
  %ri.flag = getelementptr i8, ptr %bad, i64 %ri.slot
  %ri = load i8, ptr %ri.flag
  %ri.ok = icmp eq i8 %ri, 0
  call void @name_immediate(ptr @name_implicit, i32 %rimm)
  call void @check(i1 %ri.ok, ptr @name_implicit)
  br label %report.next

report.next:
  %r.next = add i64 %r, 1
  %report.end = icmp eq i64 %r.next, 32
  br i1 %report.end, label %exit, label %report

exit:
  %failed = load i32, ptr @failures
  ret i32 %failed
}

declare i32 @llvm.cttz.i32(i32, i1 immarg)
declare i32 @llvm.ctlz.i32(i32, i1 immarg)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
