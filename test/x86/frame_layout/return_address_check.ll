target triple = "x86_64-unknown-linux-gnu"

declare ptr @llvm.returnaddress(i32 immarg)
declare ptr @llvm.frameaddress.p0(i32 immarg)
declare ptr @llvm.addressofreturnaddress.p0()
declare ptr @llvm.sponentry.p0()
declare i1 @caller_addresses(ptr, ptr)
declare i32 @puts(ptr)

@failures = internal global i32 0
@slot_name = private constant [12 x i8] c"return slot\00"
@frame_name = private constant [15 x i8] c"caller records\00"
@ok = private constant [18 x i8] c"return address ok\00"

define void @observe(ptr %address) {
  store volatile i8 13, ptr %address, align 1
  ret void
}

define internal void @check(i1 %ok, ptr %name) {
entry:
  br i1 %ok, label %done, label %failed
failed:
  call i32 @puts(ptr %name)
  %count = load i32, ptr @failures
  %more = add i32 %count, 1
  store i32 %more, ptr @failures
  br label %done
done:
  ret void
}

define internal void @check_current(i64 %bytes) "frame-pointer"="all" {
  %scratch = alloca i8, i64 %bytes, align 16
  call void @observe(ptr %scratch)
  %frame = call ptr @llvm.frameaddress.p0(i32 0)
  %pc = call ptr @llvm.returnaddress(i32 0)
  %slot = call ptr @llvm.addressofreturnaddress.p0()
  %sp = call ptr @llvm.sponentry.p0()
  %expected_slot = getelementptr i8, ptr %frame, i64 8
  %expected_pc = call ptr asm sideeffect "movq 8(%rbp), $0", "=r,~{memory}"()
  %pc_ok = icmp eq ptr %pc, %expected_pc
  %slot_ok = icmp eq ptr %expected_slot, %slot
  %sp_ok = icmp eq ptr %slot, %sp
  %both = and i1 %pc_ok, %slot_ok
  %current_ok = and i1 %both, %sp_ok
  call void @check(i1 %current_ok, ptr @slot_name)
  %caller_ok = notail call i1 @caller_addresses(ptr %frame, ptr %expected_pc)
  call void @check(i1 %caller_ok, ptr @frame_name)
  ret void
}

define i32 @main(i32 %argc) {
  %bytes = zext i32 %argc to i64
  call void @check_current(i64 %bytes)
  %result = load i32, ptr @failures
  %passed = icmp eq i32 %result, 0
  br i1 %passed, label %success, label %done
success:
  call i32 @puts(ptr @ok)
  br label %done
done:
  ret i32 %result
}
