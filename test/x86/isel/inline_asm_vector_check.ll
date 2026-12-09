target triple = "x86_64-unknown-linux-gnu"

@input = private constant [4 x i64] [i64 1, i64 2, i64 3, i64 4], align 32
@output = private global [8 x i64] zeroinitializer, align 32

@in128_expected = private constant [1 x i64] [i64 1]
@out128_expected = private constant [2 x i64] [i64 1, i64 0]
@tied128_expected = private constant [2 x i64] [i64 2, i64 4]
@inout256_expected = private constant [4 x i64] [i64 3, i64 6, i64 9, i64 12]
@two128_expected = private constant [4 x i64] [i64 1, i64 2, i64 2, i64 4]
@vector_pointer_expected = private constant [2 x i64] [i64 1, i64 2]
@clmul256_expected = private constant [8 x i64] [i64 1, i64 0, i64 5, i64 0, i64 4, i64 0, i64 16, i64 0]
@modifiers_expected = private constant [4 x i64] [i64 1, i64 2, i64 1, i64 2]
@named256_expected = private constant [4 x i64] [i64 1, i64 2, i64 3, i64 4]

@in128_name = private constant [14 x i8] c"asm vector in\00"
@out128_name = private constant [15 x i8] c"asm vector out\00"
@tied128_name = private constant [16 x i8] c"asm vector tied\00"
@inout256_name = private constant [17 x i8] c"asm vector inout\00"
@two128_name = private constant [15 x i8] c"asm vector two\00"
@vector_pointer_name = private constant [19 x i8] c"asm vector pointer\00"
@clmul256_name = private constant [17 x i8] c"asm vector clmul\00"
@modifiers_name = private constant [21 x i8] c"asm vector modifiers\00"
@named256_name = private constant [17 x i8] c"asm vector named\00"

declare void @asm_in128(ptr, ptr)
declare void @asm_out128(ptr, ptr)
declare void @asm_tied128(ptr, ptr)
declare void @asm_inout256(ptr, ptr)
declare void @asm_two128(ptr, ptr)
declare void @asm_vector_pointer(ptr, ptr)
declare void @asm_clmul256(ptr, ptr)
declare void @asm_modifiers(ptr, ptr)
declare void @asm_named256(ptr, ptr)
declare i32 @puts(ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1)

; Clears the output, runs %function and compares %count words of the
; output with %expected; 1 and the name on a mismatch.
define i32 @check(ptr %function, ptr %expected, i64 %count, ptr %name) {
entry:
  call void @llvm.memset.p0.i64(ptr @output, i8 0, i64 64, i1 false)
  call void %function(ptr @input, ptr @output)
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %same ]
  %done = icmp eq i64 %i, %count
  br i1 %done, label %pass, label %compare
compare:
  %got_at = getelementptr i64, ptr @output, i64 %i
  %want_at = getelementptr i64, ptr %expected, i64 %i
  %got = load i64, ptr %got_at, align 8
  %want = load i64, ptr %want_at, align 8
  %next = add i64 %i, 1
  %ok = icmp eq i64 %got, %want
  br i1 %ok, label %same, label %fail
same:
  br label %loop
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
  %a = call i32 @check(ptr @asm_in128, ptr @in128_expected, i64 1, ptr @in128_name)
  %b = call i32 @check(ptr @asm_out128, ptr @out128_expected, i64 2, ptr @out128_name)
  %c = call i32 @check(ptr @asm_tied128, ptr @tied128_expected, i64 2, ptr @tied128_name)
  %d = call i32 @check(ptr @asm_inout256, ptr @inout256_expected, i64 4, ptr @inout256_name)
  %e = call i32 @check(ptr @asm_two128, ptr @two128_expected, i64 4, ptr @two128_name)
  %f = call i32 @check(ptr @asm_vector_pointer, ptr @vector_pointer_expected, i64 2, ptr @vector_pointer_name)
  %g = call i32 @check(ptr @asm_clmul256, ptr @clmul256_expected, i64 8, ptr @clmul256_name)
  %h = call i32 @check(ptr @asm_modifiers, ptr @modifiers_expected, i64 4, ptr @modifiers_name)
  %k = call i32 @check(ptr @asm_named256, ptr @named256_expected, i64 4, ptr @named256_name)
  %ab = add i32 %a, %b
  %abc = add i32 %ab, %c
  %abcd = add i32 %abc, %d
  %abcde = add i32 %abcd, %e
  %abcdef = add i32 %abcde, %f
  %abcdefg = add i32 %abcdef, %g
  %abcdefgh = add i32 %abcdefg, %h
  %all = add i32 %abcdefgh, %k
  ret i32 %all
}
