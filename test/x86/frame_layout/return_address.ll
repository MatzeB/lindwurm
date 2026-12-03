target triple = "x86_64-unknown-linux-gnu"

declare ptr @llvm.returnaddress(i32 immarg)

define ptr @return_pc() {
  %pc = call ptr @llvm.returnaddress(i32 0)
  ret ptr %pc
}

declare ptr @llvm.frameaddress.p0(i32 immarg)
declare ptr @llvm.addressofreturnaddress.p0()
declare ptr @llvm.sponentry.p0()
declare void @observe(ptr)

define ptr @return_pc_dynamic(i64 %bytes) {
  %temp = alloca i8, i64 %bytes, align 16
  call void @observe(ptr %temp)
  %result = call ptr @llvm.returnaddress(i32 0)
  ret ptr %result
}

define i1 @caller_addresses(ptr %expected_fp, ptr %expected_pc) #0 {
  %fp = call ptr @llvm.frameaddress.p0(i32 1)
  %pc = call ptr @llvm.returnaddress(i32 1)
  %fp_ok = icmp eq ptr %fp, %expected_fp
  %pc_ok = icmp eq ptr %pc, %expected_pc
  %ok = and i1 %fp_ok, %pc_ok
  ret i1 %ok
}

define ptr @grandcaller_frame() #0 {
  %fp = call ptr @llvm.frameaddress.p0(i32 2)
  ret ptr %fp
}

define ptr @saved_pc_address() {
  %slot = call ptr @llvm.addressofreturnaddress.p0()
  ret ptr %slot
}

define ptr @entry_sp() {
  %sp = call ptr @llvm.sponentry.p0()
  ret ptr %sp
}

attributes #0 = { "frame-pointer"="all" }
