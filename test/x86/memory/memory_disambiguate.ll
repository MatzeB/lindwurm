; Inputs of the shared contents proofs and of moving a load in the state
; chain (test/unit/test_memory_disambiguate.py): a load, a store in between
; that may or may not write its bytes, and a store back to the load's
; address, which a read-modify-write instruction takes once the load
; reads at the last store's input.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

declare void @observe(ptr)

define void @rmw_disjoint(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_alias(ptr %p, i32 %x, ptr %unknown) {
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i32 7, ptr %p, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_partial(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 1
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i8 7, ptr %q, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_unknown(ptr %p, i32 %x, ptr %unknown) {
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i32 7, ptr %unknown, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_volatile(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store volatile i32 7, ptr %q, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_atomic(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  store atomic i32 7, ptr %q monotonic, align 4
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @rmw_call(ptr %p, i32 %x, ptr %unknown) {
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  call void @observe(ptr %unknown)
  store i32 %sum, ptr %p, align 1
  ret void
}

define void @rmw_several(ptr %p, i32 %x, ptr %unknown) {
  %q = getelementptr i8, ptr %p, i64 8
  %r = getelementptr i8, ptr %p, i64 -8
  %old = load i32, ptr %p, align 1
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 1
  store i32 9, ptr %r, align 1
  store i32 %sum, ptr %p, align 1
  ret void
}

define i32 @stored_direct(ptr %p, i32 %value) {
  store i32 %value, ptr %p, align 1
  %read = load i32, ptr %p, align 1
  ret i32 %read
}

; Different underlying objects: LLVM's identified objects never share a
; byte, and a plain argument cannot point into the function's own objects.
@first = global i32 0
@second = global i32 0
@second_alias = alias i32, ptr @second
declare noalias ptr @fresh(i64)
; `allocsize` without `noalias`, as operator new where clang may not assume
; a fresh block, or realloc, which may return its argument: a size, no
; object of its own.
declare ptr @sized(i64) allocsize(0)

define void @obj_globals(i32 %x) {
  %old = load i32, ptr @first, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr @second, align 4
  store i32 %sum, ptr @first, align 4
  ret void
}

define void @obj_global_alias(i32 %x) {
  %old = load i32, ptr @first, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr @second_alias, align 4
  store i32 %sum, ptr @first, align 4
  ret void
}

define void @obj_alloca_argument(ptr %p, i32 %x) {
  %local = alloca [4 x i32], align 4
  call void @observe(ptr %local)
  %slot = getelementptr i8, ptr %local, i64 4
  %old = load i32, ptr %slot, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %p, align 4
  store i32 %sum, ptr %slot, align 4
  ret void
}

define void @obj_noalias_argument(ptr noalias %p, ptr %q, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 4
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @obj_arguments(ptr %p, ptr %q, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 4
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @obj_global_argument(ptr %q, i32 %x) {
  %old = load i32, ptr @first, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 4
  store i32 %sum, ptr @first, align 4
  ret void
}

define void @obj_fresh_argument(ptr %q, i32 %x) {
  %new = call ptr @fresh(i64 16)
  %slot = getelementptr i8, ptr %new, i64 8
  %old = load i32, ptr %slot, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 4
  store i32 %sum, ptr %slot, align 4
  ret void
}

define void @obj_sized_argument(ptr %q, i32 %x) {
  %new = call ptr @sized(i64 16)
  %slot = getelementptr i8, ptr %new, i64 8
  %old = load i32, ptr %slot, align 4
  %sum = add i32 %old, %x
  store i32 7, ptr %q, align 4
  store i32 %sum, ptr %slot, align 4
  ret void
}

; Calls whose memory attributes keep them off the loaded bytes.
declare void @args_only(ptr) memory(argmem: readwrite)
declare void @reads_arg(ptr readonly) memory(argmem: readwrite)
declare double @math(double) memory(errnomem: write)
declare void @hidden() memory(inaccessiblemem: readwrite)
declare void @anything()

define void @call_other_object(ptr noalias %p, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  call void @args_only(ptr @second)
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @call_same_object(ptr %p, i32 %x) {
  %q = getelementptr i8, ptr %p, i64 8
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  call void @args_only(ptr %q)
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @call_reads_argument(ptr %p, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  call void @reads_arg(ptr %p)
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @call_errno_wide(ptr %p, i64 %x, double %d) {
  %old = load i64, ptr %p, align 8
  %sum = add i64 %old, %x
  %r = call double @math(double %d)
  store i64 %sum, ptr %p, align 8
  ret void
}

define void @call_errno_int(ptr %p, i32 %x, double %d) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  %r = call double @math(double %d)
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @call_hidden(ptr %p, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  call void @hidden()
  store i32 %sum, ptr %p, align 4
  ret void
}

define void @call_private_alloca(i32 %x) {
  %local = alloca i32, align 4
  %old = load i32, ptr %local, align 4
  %sum = add i32 %old, %x
  call void @anything()
  store i32 %sum, ptr %local, align 4
  ret void
}

define void @call_escaped_alloca(i32 %x) {
  %local = alloca i32, align 4
  call void @observe(ptr %local)
  %old = load i32, ptr %local, align 4
  %sum = add i32 %old, %x
  call void @anything()
  store i32 %sum, ptr %local, align 4
  ret void
}

define void @call_unknown(ptr %p, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  call void @anything()
  store i32 %sum, ptr %p, align 4
  ret void
}

; What a `noalias` argument points to is reached only through it, and its
; address never escapes here.
define void @call_unknown_restrict(ptr noalias %p, i32 %x) {
  %old = load i32, ptr %p, align 4
  %sum = add i32 %old, %x
  call void @anything()
  store i32 %sum, ptr %p, align 4
  ret void
}
