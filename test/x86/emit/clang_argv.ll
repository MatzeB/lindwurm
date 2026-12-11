source_filename = "example.c"
target triple = "x86_64-unknown-linux-gnu"
$g = comdat any
@x = global i32 0
@y = private global i32 3
@u = internal unnamed_addr global i32 2
@t = thread_local global i32 0
@ref = global ptr @ext
@fa = alias void (), ptr @f
@llvm.global_ctors = appending global [2 x {i32,ptr,ptr}] [{i32,ptr,ptr} {i32 22,ptr @f,ptr null}, {i32,ptr,ptr} {i32 65535,ptr @f,ptr null}]
declare void @ext(ptr)
define void @f() {
  call void @ext(ptr @x)
  call void @ext(ptr @y)
  call void @ext(ptr @u)
  call void @ext(ptr @t)
  ret void
}
define linkonce_odr void @g() comdat {
  ret void
}
define void @dyn(i64 %x) {
  %a = alloca i8, i64 %x, align 16
  call void @ext(ptr %a)
  ret void
}
define void @z() section ".text.mine" {
  ret void
}
define void @zz() section ".text.mine" {
  ret void
}

@unspecified_zero = global i32 0
@explicit_zero = global i64 0, section ".bss.explicit"
@unnamed_pointer = global ptr @local_address
@global_pointer = global ptr @global_address
@alias_pointer = global ptr @fa
@llvm.global_dtors = appending global [1 x {i32,ptr,ptr}] [{i32,ptr,ptr} {i32 101,ptr @f,ptr null}]

define internal void @local_address() local_unnamed_addr {
  ret void
}

define internal void @global_address() unnamed_addr {
  ret void
}

define void @loop(ptr %flag) {
entry:
  store volatile i8 1, ptr %flag
  br label %again
again:
  %test = load volatile i8, ptr %flag
  %keep = icmp ne i8 %test, 0
  br i1 %keep, label %again, label %done
done:
  ret void
}
