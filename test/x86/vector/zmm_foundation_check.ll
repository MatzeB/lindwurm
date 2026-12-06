target triple = "x86_64-unknown-linux-gnu"

declare void @fold_foundation(ptr, ptr, ptr)
declare i32 @puts(ptr)

@input = private constant <8 x i64> <i64 1, i64 2, i64 4, i64 8, i64 16, i64 32, i64 64, i64 128>, align 64
@factors = private constant <8 x i64> splat (i64 1), align 64
@output = private global <8 x i64> splat (i64 256), align 64
@message = private constant [16 x i8] c"foundation fold\00"

define internal i32 @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr %name)
  ret i32 1
}

define i32 @main() {
entry:
  call void @fold_foundation(ptr @output, ptr @input, ptr @factors)
  %got = load <8 x i64>, ptr @output, align 64
  %match = icmp eq <8 x i64> %got, <i64 259, i64 258, i64 268, i64 264, i64 304, i64 288, i64 448, i64 384>
  %all = call i1 @llvm.vector.reduce.and.v8i1(<8 x i1> %match)
  %result = call i32 @check(i1 %all, ptr @message)
  ret i32 %result
}

declare i1 @llvm.vector.reduce.and.v8i1(<8 x i1>)
