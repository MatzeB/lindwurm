; Two halves of a word computed apart and then concatenated, as SROA leaves
; a two-field struct returned in one register: each half loads its field
; and applies the same bitwise operations, and `lo | hi << w` joins them.
; The halves combine into the operations on whole-word loads.
target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

define i64 @not_halves(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %nlo = xor i32 %lo, -1
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %nhi = xor i32 %hi, -1
  %zhi = zext i32 %nhi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %nlo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

define i64 @and_halves(ptr %p, ptr %q) {
  %a = load i32, ptr %p, align 4
  %b = load i32, ptr %q, align 4
  %lo = and i32 %b, %a
  %pa = getelementptr inbounds nuw i8, ptr %p, i64 4
  %c = load i32, ptr %pa, align 4
  %pb = getelementptr inbounds nuw i8, ptr %q, i64 4
  %d = load i32, ptr %pb, align 4
  %hi = and i32 %d, %c
  %zhi = zext i32 %hi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %lo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

define i64 @or_halves(ptr %p, ptr %q) {
  %a = load i32, ptr %p, align 4
  %b = load i32, ptr %q, align 4
  %lo = or i32 %b, %a
  %pa = getelementptr inbounds nuw i8, ptr %p, i64 4
  %c = load i32, ptr %pa, align 4
  %pb = getelementptr inbounds nuw i8, ptr %q, i64 4
  %d = load i32, ptr %pb, align 4
  %hi = or i32 %d, %c
  %zhi = zext i32 %hi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %lo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

; The second operand of the high half's xor comes first: the operations
; commute.
define i64 @xor_halves_commuted(ptr %p, ptr %q) {
  %a = load i32, ptr %p, align 4
  %b = load i32, ptr %q, align 4
  %lo = xor i32 %a, %b
  %pa = getelementptr inbounds nuw i8, ptr %p, i64 4
  %c = load i32, ptr %pa, align 4
  %pb = getelementptr inbounds nuw i8, ptr %q, i64 4
  %d = load i32, ptr %pb, align 4
  %hi = xor i32 %d, %c
  %zhi = zext i32 %hi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %lo to i64
  %r = or disjoint i64 %zlo, %shi
  ret i64 %r
}

; Different constants in the halves make one wide constant; `add` joins
; the disjoint halves as `or` does.
define i64 @masked_halves(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %olo = or i32 %lo, 16
  %alo = and i32 %olo, 255
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %ohi = or i32 %hi, 1
  %ahi = and i32 %ohi, 65535
  %zhi = zext i32 %ahi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %alo to i64
  %r = add i64 %shi, %zlo
  ret i64 %r
}

; Deeper trees: the complement of the AND of two words.
define i64 @nand_halves(ptr %p, ptr %q) {
  %a = load i32, ptr %p, align 4
  %b = load i32, ptr %q, align 4
  %x = and i32 %a, %b
  %lo = xor i32 %x, -1
  %pa = getelementptr inbounds nuw i8, ptr %p, i64 4
  %c = load i32, ptr %pa, align 4
  %pb = getelementptr inbounds nuw i8, ptr %q, i64 4
  %d = load i32, ptr %pb, align 4
  %y = and i32 %c, %d
  %hi = xor i32 %y, -1
  %zhi = zext i32 %hi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %lo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

; Halves of a value split apart join it again.
define i64 @split_value(ptr %p, i64 %v) {
  %a = load i32, ptr %p, align 4
  %vlo = trunc i64 %v to i32
  %lo = and i32 %a, %vlo
  %pa = getelementptr inbounds nuw i8, ptr %p, i64 4
  %c = load i32, ptr %pa, align 4
  %vs = lshr i64 %v, 32
  %vhi = trunc i64 %vs to i32
  %hi = and i32 %c, %vhi
  %zhi = zext i32 %hi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %lo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

; 16-bit halves of a 32-bit word.
define i32 @not_halves16(ptr %p) {
  %lo = load i16, ptr %p, align 2
  %nlo = xor i16 %lo, -1
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 2
  %hi = load i16, ptr %ph, align 2
  %nhi = xor i16 %hi, -1
  %zhi = zext i16 %nhi to i32
  %shi = shl nuw i32 %zhi, 16
  %zlo = zext i16 %nlo to i32
  %r = or disjoint i32 %shi, %zlo
  ret i32 %r
}

; Stores between the loads that write elsewhere: further along the same
; object, and to an object that nothing else reaches.
define i64 @store_between_disjoint(ptr %p, ptr noalias %q, i32 %v) {
  %lo = load i32, ptr %p, align 4
  %nlo = xor i32 %lo, -1
  %pv = getelementptr inbounds nuw i8, ptr %p, i64 8
  store i32 %v, ptr %pv, align 4
  store i32 %v, ptr %q, align 4
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %nhi = xor i32 %hi, -1
  %zhi = zext i32 %nhi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %nlo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

; Whether any bit of the word is set, or all of them. In the select form
; `c || d` the high half's test is frozen, which a word load in generic MIR
; would not keep from the poison of either half; x86 selection compares
; the word in memory instead.
define i1 @any_set(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %tlo = icmp ne i32 %lo, 0
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %thi = icmp ne i32 %hi, 0
  %r = select i1 %tlo, i1 true, i1 %thi
  ret i1 %r
}

; The select forms of all bits set, of byte halves, of a branch, of the
; high half at the lower address, and the freeze written out.
define i1 @all_set_select(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %tlo = icmp eq i32 %lo, -1
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %thi = icmp eq i32 %hi, -1
  %r = select i1 %tlo, i1 %thi, i1 false
  ret i1 %r
}

define i1 @any_set_bytes(ptr %p) {
  %lo = load i8, ptr %p, align 1
  %tlo = icmp ne i8 %lo, 0
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 1
  %hi = load i8, ptr %ph, align 1
  %thi = icmp ne i8 %hi, 0
  %r = select i1 %tlo, i1 true, i1 %thi
  ret i1 %r
}

define i32 @any_set_branch(ptr %p) {
entry:
  %lo = load i16, ptr %p, align 2
  %tlo = icmp ne i16 %lo, 0
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 2
  %hi = load i16, ptr %ph, align 2
  %thi = icmp ne i16 %hi, 0
  %c = select i1 %tlo, i1 true, i1 %thi
  br i1 %c, label %set, label %clear
set:
  ret i32 1
clear:
  ret i32 2
}

define i1 @any_set_high_first(ptr %p) {
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %thi = icmp ne i32 %hi, 0
  %lo = load i32, ptr %p, align 4
  %tlo = icmp ne i32 %lo, 0
  %r = select i1 %thi, i1 true, i1 %tlo
  ret i1 %r
}

define i1 @none_set_frozen(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %f = freeze i32 %hi
  %j = or i32 %f, %lo
  %r = icmp eq i32 %j, 0
  ret i1 %r
}

define i1 @none_set(ptr %p) {
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %lo = load i32, ptr %p, align 4
  %j = or i32 %hi, %lo
  %r = icmp eq i32 %j, 0
  ret i1 %r
}

define i1 @all_set(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %j = and i32 %lo, %hi
  %r = icmp eq i32 %j, -1
  ret i1 %r
}

; Two words equal in both halves.
define i1 @equal_words(ptr %p, ptr %q) {
  %a = load i32, ptr %p, align 4
  %b = load i32, ptr %q, align 4
  %x = xor i32 %a, %b
  %pa = getelementptr inbounds nuw i8, ptr %p, i64 4
  %c = load i32, ptr %pa, align 4
  %pb = getelementptr inbounds nuw i8, ptr %q, i64 4
  %d = load i32, ptr %pb, align 4
  %y = xor i32 %c, %d
  %j = or i32 %x, %y
  %r = icmp eq i32 %j, 0
  ret i1 %r
}

; A small vector copied and returned as an integer loads into an integer
; register.
define i64 @copy_as_integer(ptr %d, ptr %s) {
  %v = load <2 x i32>, ptr %s, align 4
  store <2 x i32> %v, ptr %d, align 4
  %r = bitcast <2 x i32> %v to i64
  ret i64 %r
}

; Only the low half of the copied word is defined: the vector store keeps
; it, where an integer copy would be poison as a whole (generic MIR keeps the
; vector; x86 copies the bits through a general register).
define i64 @copy_partly_defined(ptr %d, i32 %x) {
  %m = alloca i64, align 8
  store i32 %x, ptr %m, align 8
  %v = load <2 x i32>, ptr %m, align 8
  store <2 x i32> %v, ptr %d, align 4
  %r = bitcast <2 x i32> %v to i64
  ret i64 %r
}

define i32 @bytes_as_integer(ptr %s) {
  %v = load <4 x i8>, ptr %s, align 1
  %r = bitcast <4 x i8> %v to i32
  ret i32 %r
}

; These stay apart.

; The high half is loaded below the low one.
define i64 @swapped_halves(ptr %p) {
  %pl = getelementptr inbounds nuw i8, ptr %p, i64 4
  %lo = load i32, ptr %pl, align 4
  %nlo = xor i32 %lo, -1
  %hi = load i32, ptr %p, align 4
  %nhi = xor i32 %hi, -1
  %zhi = zext i32 %nhi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %nlo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

define i64 @gap_between(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %nlo = xor i32 %lo, -1
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 8
  %hi = load i32, ptr %ph, align 4
  %nhi = xor i32 %hi, -1
  %zhi = zext i32 %nhi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %nlo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

define i64 @different_operations(ptr %p, ptr %q) {
  %a = load i32, ptr %p, align 4
  %b = load i32, ptr %q, align 4
  %lo = and i32 %a, %b
  %pa = getelementptr inbounds nuw i8, ptr %p, i64 4
  %c = load i32, ptr %pa, align 4
  %pb = getelementptr inbounds nuw i8, ptr %q, i64 4
  %d = load i32, ptr %pb, align 4
  %hi = or i32 %c, %d
  %zhi = zext i32 %hi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %lo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

; The low half is used on its own as well.
define i64 @shared_half(ptr %p, ptr %out) {
  %lo = load i32, ptr %p, align 4
  %nlo = xor i32 %lo, -1
  store i32 %nlo, ptr %out, align 4
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %nhi = xor i32 %hi, -1
  %zhi = zext i32 %nhi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %nlo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

; A store between the loads may write the high half.
define i64 @store_between(ptr %p, ptr %q, i32 %v) {
  %lo = load i32, ptr %p, align 4
  %nlo = xor i32 %lo, -1
  store i32 %v, ptr %q, align 4
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %nhi = xor i32 %hi, -1
  %zhi = zext i32 %nhi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %nlo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

define i64 @volatile_half(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %nlo = xor i32 %lo, -1
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load volatile i32, ptr %ph, align 4
  %nhi = xor i32 %hi, -1
  %zhi = zext i32 %nhi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %nlo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

define i64 @atomic_half(ptr %p) {
  %lo = load atomic i32, ptr %p monotonic, align 4
  %nlo = xor i32 %lo, -1
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %nhi = xor i32 %hi, -1
  %zhi = zext i32 %nhi to i64
  %shi = shl nuw i64 %zhi, 32
  %zlo = zext i32 %nlo to i64
  %r = or disjoint i64 %shi, %zlo
  ret i64 %r
}

; The halves of the test are not adjacent.
define i1 @any_set_apart(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 8
  %hi = load i32, ptr %ph, align 4
  %j = or i32 %lo, %hi
  %r = icmp ne i32 %j, 0
  ret i1 %r
}

; The select form across a store that may write the high half, with a
; volatile half, and with a half that is used on its own too.
define i1 @any_set_store_between(ptr %p, ptr %q, i32 %v) {
  %lo = load i32, ptr %p, align 4
  %tlo = icmp ne i32 %lo, 0
  store i32 %v, ptr %q, align 4
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %thi = icmp ne i32 %hi, 0
  %r = select i1 %tlo, i1 true, i1 %thi
  ret i1 %r
}

define i1 @any_set_volatile(ptr %p) {
  %lo = load i32, ptr %p, align 4
  %tlo = icmp ne i32 %lo, 0
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load volatile i32, ptr %ph, align 4
  %thi = icmp ne i32 %hi, 0
  %r = select i1 %tlo, i1 true, i1 %thi
  ret i1 %r
}

define i32 @any_set_shared(ptr %p, ptr %out) {
  %lo = load i32, ptr %p, align 4
  %tlo = icmp ne i32 %lo, 0
  %ph = getelementptr inbounds nuw i8, ptr %p, i64 4
  %hi = load i32, ptr %ph, align 4
  %thi = icmp ne i32 %hi, 0
  %c = select i1 %tlo, i1 true, i1 %thi
  %r = select i1 %c, i32 %hi, i32 -1
  ret i32 %r
}

; The vector has a lane operation too.
define i64 @copy_with_lane_use(ptr %d, ptr %s) {
  %v = load <2 x i32>, ptr %s, align 4
  %w = add <2 x i32> %v, %v
  store <2 x i32> %w, ptr %d, align 4
  %r = bitcast <2 x i32> %v to i64
  ret i64 %r
}
