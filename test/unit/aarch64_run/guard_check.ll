target triple = "aarch64-unknown-linux-gnu"

@guard_word = global i64 42
declare void @protected(i64, i32)
declare void @exit(i32) noreturn
@missed = private constant [18 x i8] c"missed corruption\00"
@early = private constant [16 x i8] c"early rejection\00"
declare i32 @puts(ptr)

define void @visit(ptr %area, i32 %change) {
  store volatile i8 1, ptr %area
  %x = zext i32 %change to i64
  %next = add i64 %x, 42
  store volatile i64 %next, ptr @guard_word
  ret void
}

define void @failure() noreturn {
  %word = load volatile i64, ptr @guard_word
  %ok = icmp eq i64 %word, 43
  br i1 %ok, label %done, label %bad
bad:
  call i32 @puts(ptr @early)
  call void @exit(i32 1)
  unreachable
done:
  call void @exit(i32 0)
  unreachable
}

define i32 @main() {
  call void @protected(i64 9, i32 0)
  call void @protected(i64 55, i32 1)
  call i32 @puts(ptr @missed)
  ret i32 1
}
