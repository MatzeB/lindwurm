target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"

define void @copy80(ptr %source, ptr %destination) {
  %x = load x86_fp80, ptr %source, align 1
  store x86_fp80 %x, ptr %destination, align 1
  ret void
}

define void @volatile80(ptr %source, ptr %destination) {
  %x = load volatile x86_fp80, ptr %source, align 1
  store volatile x86_fp80 %x, ptr %destination, align 1
  ret void
}

define void @add80(ptr %source, ptr %destination) {
  %x = load x86_fp80, ptr %source, align 1
  %sum = fadd x86_fp80 %x, 0xK3FFF8000000000000000
  store x86_fp80 %sum, ptr %destination, align 1
  ret void
}

declare x86_fp80 @llvm.fabs.f80(x86_fp80)
declare x86_fp80 @llvm.copysign.f80(x86_fp80, x86_fp80)
declare x86_fp80 @llvm.sqrt.f80(x86_fp80)

define void @absolute80(ptr %source, ptr %destination) {
  %x = load x86_fp80, ptr %source, align 1
  %absolute = call x86_fp80 @llvm.fabs.f80(x86_fp80 %x)
  store x86_fp80 %absolute, ptr %destination, align 1
  ret void
}

define void @sign80(ptr %source, ptr %sign, ptr %destination) {
  %x = load x86_fp80, ptr %source, align 1
  %s = load x86_fp80, ptr %sign, align 1
  %result = call x86_fp80 @llvm.copysign.f80(x86_fp80 %x, x86_fp80 %s)
  store x86_fp80 %result, ptr %destination, align 1
  ret void
}

define void @sqrt80(ptr %source, ptr %destination) {
  %x = load x86_fp80, ptr %source, align 1
  %result = call x86_fp80 @llvm.sqrt.f80(x86_fp80 %x)
  store x86_fp80 %result, ptr %destination, align 1
  ret void
}
