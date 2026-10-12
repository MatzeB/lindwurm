; Darwin's thread-local variables: whatever the model, code calls the
; function in the variable's descriptor with its address, which keeps all
; registers but RAX and RDI (and the vector registers). The image of the
; variable is `<symbol>$tlv$init`.

target triple = "x86_64-apple-macosx11.0.0"

@counter = thread_local global i32 1, align 4
@zero = internal thread_local(localexec) global [4 x i64] zeroinitializer, align 16

define i32 @bump(i32 %d) {
  %v = load i32, ptr @counter
  %v.1 = add i32 %v, %d
  store i32 %v.1, ptr @counter
  ret i32 %v.1
}

define i64 @element(i64 %i, i64 %d) {
  %p = getelementptr [4 x i64], ptr @zero, i64 0, i64 %i
  %v = load i64, ptr %p
  %v.1 = add i64 %v, %d
  ret i64 %v.1
}

define ptr @address() {
  ret ptr @counter
}
