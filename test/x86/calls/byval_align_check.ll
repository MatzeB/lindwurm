target triple = "x86_64-unknown-linux-gnu"

%B32 = type { [4 x i64] }
%B64 = type { [8 x i64] }

@a = private constant %B32 { [4 x i64] [i64 0, i64 0, i64 0, i64 101] }, align 32
@b = private constant %B64 { [8 x i64] [i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 0, i64 151] }, align 64
@dynamic = private constant [14 x i8] c"dynamic byval\00"
@fixed = private constant [12 x i8] c"fixed byval\00"

declare fastcc i64 @pass_aligned(ptr, ptr, i64)
declare fastcc i64 @pass_aligned_fixed(ptr, ptr)
declare i32 @puts(ptr)

define fastcc i64 @probe_align(ptr byval(%B32) align 32 %a, ptr byval(%B64) align 64 %b) {
  ; Obscure the addresses to observe the actual stack alignment.
  %aa = call i64 asm "movq $1, $0", "=r,r"(ptr %a)
  %ba = call i64 asm "movq $1, $0", "=r,r"(ptr %b)
  %am = and i64 %aa, 31
  %bm = and i64 %ba, 63
  %low = or i64 %am, %bm
  %aligned = icmp eq i64 %low, 0
  br i1 %aligned, label %read, label %wrong
read:
  %ap = getelementptr %B32, ptr %a, i64 0, i32 0, i64 3
  %bp = getelementptr %B64, ptr %b, i64 0, i32 0, i64 7
  %av = load i64, ptr %ap, align 8
  %bv = load i64, ptr %bp, align 8
  %sum = add i64 %av, %bv
  ret i64 %sum
wrong:
  ret i64 -1
}

define i32 @check(i1 %ok, ptr %name) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %a = call fastcc i64 @pass_aligned(ptr @a, ptr @b, i64 51)
  %aok = icmp eq i64 %a, 259
  %afail = call i32 @check(i1 %aok, ptr @dynamic)
  %b = call fastcc i64 @pass_aligned_fixed(ptr @a, ptr @b)
  %bok = icmp eq i64 %b, 252
  %bfail = call i32 @check(i1 %bok, ptr @fixed)
  %failures = add i32 %afail, %bfail
  ret i32 %failures
}
