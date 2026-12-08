@value = global i64 7, align 8
@context = global [64 x i64] zeroinitializer, align 16

declare i32 @_setjmp(ptr) returns_twice memory(argmem: readwrite, other: read)
declare void @longjmp(ptr, i32) noreturn

define i64 @guarded_setjmp() {
entry:
  %old = load i64, ptr @value, align 8
  %r = call i32 @_setjmp(ptr @context)
  %resumed = icmp ne i32 %r, 0
  br i1 %resumed, label %yes, label %no
yes:
  ret i64 %old
no:
  store i64 99, ptr @value, align 8
  call void @longjmp(ptr @context, i32 1)
  unreachable
}

; The attribute may be carried by an indirect call site instead of its callee.
define i64 @guarded_setjmp_indirect(ptr %fn) {
entry:
  %old = load i64, ptr @value, align 8
  %r = call i32 %fn(ptr @context) returns_twice memory(argmem: readwrite, other: read)
  %resumed = icmp ne i32 %r, 0
  br i1 %resumed, label %yes, label %no
yes:
  ret i64 %old
no:
  store i64 99, ptr @value, align 8
  call void @longjmp(ptr @context, i32 1)
  unreachable
}

declare i32 @resume_decl() returns_twice memory(none)
declare i32 @resume_site() memory(none)

; Nothing jumps back to these returns-twice calls, so only the call itself
; is on the abnormal path into its arrival.
define i64 @declaration_barrier() {
entry:
  %old = load i64, ptr @value, align 8
  %r = call i32 @resume_decl()
  %take = icmp ne i32 %r, 0
  br i1 %take, label %yes, label %no
yes:
  ret i64 %old
no:
  ret i64 0
}

define i64 @site_barrier() {
entry:
  %old = load i64, ptr @value, align 8
  %r = call i32 @resume_site() returns_twice memory(none)
  %take = icmp ne i32 %r, 0
  br i1 %take, label %yes, label %no
yes:
  ret i64 %old
no:
  ret i64 0
}

; The same with a private local.
define i64 @local_barrier() {
entry:
  %p = alloca i64, align 8
  store i64 7, ptr %p, align 8
  %old = load i64, ptr %p, align 8
  %r = call i32 @resume_decl()
  %take = icmp ne i32 %r, 0
  br i1 %take, label %yes, label %no
yes:
  ret i64 %old
no:
  ret i64 0
}

; Restoring a stack can invalidate a private allocation without writing bytes.
declare ptr @llvm.stacksave.p0()
declare void @llvm.stackrestore.p0(ptr)
declare void @fill(ptr)

define i64 @stack_restore_barrier(i64 %count, i1 %take) {
entry:
  %saved = call ptr @llvm.stacksave.p0()
  %p = alloca i64, i64 %count, align 8
  call void @fill(ptr %p)
  %old = load i64, ptr %p, align 8
  call void @llvm.stackrestore.p0(ptr %saved) memory(inaccessiblemem: readwrite)
  br i1 %take, label %yes, label %no
yes:
  ret i64 %old
no:
  ret i64 0
}
