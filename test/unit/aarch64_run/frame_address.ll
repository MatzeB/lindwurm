target triple = "aarch64-unknown-linux-gnu"

declare ptr @llvm.frameaddress.p0(i32 immarg)
declare ptr @llvm.returnaddress.p0(i32 immarg)
declare i32 @puts(ptr)
@message = private constant [24 x i8] c"frame or return address\00"

define internal void @clobber_lr() noinline {
  call void asm sideeffect "", ""()
  ret void
}

define internal i1 @child(ptr %parent, ptr %pc) noinline {
  call void @clobber_lr()
  %local = call ptr @llvm.frameaddress.p0(i32 0)
  %slot = getelementptr ptr, ptr %local, i64 1
  %link = load ptr, ptr %slot
  %saved = call ptr @llvm.returnaddress.p0(i32 0)
  %outer = call ptr @llvm.frameaddress.p0(i32 1)
  %caller = call ptr @llvm.returnaddress.p0(i32 1)
  %a = icmp eq ptr %link, %saved
  %b = icmp eq ptr %parent, %outer
  %c = icmp eq ptr %pc, %caller
  %ab = and i1 %a, %b
  %ok = and i1 %ab, %c
  ret i1 %ok
}

define internal i32 @check(i1 %ok) {
  br i1 %ok, label %pass, label %fail
fail:
  call i32 @puts(ptr @message)
  ret i32 1
pass:
  ret i32 0
}

define i32 @main() {
  %frame = call ptr @llvm.frameaddress.p0(i32 0)
  %pc = call ptr @llvm.returnaddress.p0(i32 0)
  %ok = call i1 @child(ptr %frame, ptr %pc)
  %failures = call i32 @check(i1 %ok)
  ret i32 %failures
}
