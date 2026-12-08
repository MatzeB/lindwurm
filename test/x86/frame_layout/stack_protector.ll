; The stack protector of `ssp`, `sspstrong` and `sspreq`
; (llvm_transform/stack_protector.py): which functions get one, the checks
; in front of returns, tail calls and throwing `noreturn` calls, and the
; guard's slot above the other locals.

target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

declare void @use(ptr)
declare void @throw() noreturn

; An array of any size under sspstrong.
define i32 @array(i64 %i) sspstrong {
entry:
  %buf = alloca [16 x i8], align 16
  %x = alloca i64, align 8
  call void @use(ptr %buf)
  call void @use(ptr %x)
  %p = getelementptr i8, ptr %buf, i64 %i
  %v = load i8, ptr %p, align 1
  %r = zext i8 %v to i32
  ret i32 %r
}

; A scalar whose address only loads and stores use: none.
define i32 @scalar(i32 %x) sspstrong {
entry:
  %s = alloca i32, align 4
  store volatile i32 %x, ptr %s, align 4
  %v = load volatile i32, ptr %s, align 4
  ret i32 %v
}

; A scalar whose address escapes: protected under sspstrong.
define void @address_taken() sspstrong {
entry:
  %s = alloca i32, align 4
  call void @use(ptr %s)
  ret void
}

; ssp protects character arrays of stack-protector-buffer-size bytes.
define void @ssp_small() ssp "stack-protector-buffer-size"="8" {
entry:
  %buf = alloca [7 x i8], align 1
  call void @use(ptr %buf)
  ret void
}

define void @ssp_large() ssp "stack-protector-buffer-size"="8" {
entry:
  %buf = alloca [8 x i8], align 1
  call void @use(ptr %buf)
  ret void
}

; ssp: no other arrays.
define void @ssp_ints() ssp {
entry:
  %buf = alloca [8 x i32], align 4
  call void @use(ptr %buf)
  ret void
}

; sspreq: always.
define i32 @required(i32 %x) sspreq {
entry:
  ret i32 %x
}

; The check goes in front of a tail call, which stays one; two returns
; share the failure block.
define void @tail(i1 %c) sspstrong {
entry:
  %buf = alloca [4 x i32], align 16
  call void @use(ptr %buf)
  br i1 %c, label %then, label %else

then:
  tail call void @use(ptr null)
  ret void

else:
  ret void
}

; A noreturn call that may throw is checked; the unreachable after it is
; not.
define void @throws() sspstrong {
entry:
  %buf = alloca [4 x i32], align 16
  call void @use(ptr %buf)
  call void @throw()
  unreachable
}
