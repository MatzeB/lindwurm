target triple = "x86_64-unknown-linux-gnu"

@symbol_failure = private unnamed_addr constant [24 x i8] c"volatile member pointer\00"
@padding_failure = private unnamed_addr constant [26 x i8] c"volatile aggregate layout\00"

declare i32 @puts(ptr)

define internal i32 @check(i1 %ok, ptr %message) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr %message)
  ret i32 1
pass:
  ret i32 0
}

@pair = private global { i64, i64 } { i64 0, i64 -1 }, align 8
@bytes = private global [16 x i8] [i8 0, i8 11, i8 22, i8 33, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 0, i8 44, i8 55, i8 66, i8 77], align 8
%layout = type { i8, [2 x i32] }

define void @dtor() {
  ret void
}

define void @store_symbol(ptr %slot) {
  store volatile { i64, i64 } { i64 ptrtoint (ptr @dtor to i64), i64 0 }, ptr %slot, align 8
  ret void
}

define void @store_layout(ptr %slot, i32 %last) {
  %v = insertvalue %layout { i8 42, [2 x i32] [i32 256, i32 0] }, i32 %last, 1, 1
  store volatile %layout %v, ptr %slot, align 8
  ret void
}

define i32 @main() {
  call void @store_symbol(ptr @pair)
  %stored = load volatile i64, ptr @pair, align 8
  %adj = load volatile i64, ptr getelementptr ({ i64, i64 }, ptr @pair, i32 0, i32 1), align 8
  %target_ok = icmp eq i64 %stored, ptrtoint (ptr @dtor to i64)
  %adj_ok = icmp eq i64 %adj, 0
  %ptr_ok = and i1 %target_ok, %adj_ok
  %e0 = call i32 @check(i1 %ptr_ok, ptr @symbol_failure)
  call void @store_layout(ptr @bytes, i32 65537)
  %head = load volatile i64, ptr @bytes, align 8
  %tail = load volatile i64, ptr getelementptr (i8, ptr @bytes, i64 8), align 8
  %first_ok = icmp eq i64 %head, 1100066720554
  %last_ok = icmp eq i64 %tail, 5567072751501508609
  %bytes_ok = and i1 %first_ok, %last_ok
  %e1 = call i32 @check(i1 %bytes_ok, ptr @padding_failure)
  %status = add i32 %e0, %e1
  ret i32 %status
}
