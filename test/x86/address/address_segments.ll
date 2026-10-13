; Pointers in the x86 segment address spaces: 256 is %gs, 257 %fs and 258 %ss
; (address_segments.mi was captured from this module).

target triple = "x86_64-unknown-linux-gnu"

@g = global i32 0
@local = dso_local addrspace(256) global i32 0

define i32 @gs_index(ptr addrspace(256) %p, i64 %i) {
  %q = getelementptr i32, ptr addrspace(256) %p, i64 %i
  %v = load i32, ptr addrspace(256) %q
  ret i32 %v
}

define void @fs_offset(ptr addrspace(257) %p, i32 %v) {
  %q = getelementptr i32, ptr addrspace(257) %p, i64 4
  store i32 %v, ptr addrspace(257) %q
  ret void
}

define i64 @fs_absolute() {
  %v = load i64, ptr addrspace(257) inttoptr (i64 40 to ptr addrspace(257))
  ret i64 %v
}

define i32 @ss_load(ptr addrspace(258) %p) {
  %v = load i32, ptr addrspace(258) %p
  ret i32 %v
}

define void @gs_increment(ptr addrspace(256) %p) {
  %v = load i32, ptr addrspace(256) %p
  %w = add i32 %v, 1
  store i32 %w, ptr addrspace(256) %p
  ret void
}

define i32 @gs_compare(ptr addrspace(256) %p, i32 %x) {
  %v = load i32, ptr addrspace(256) %p
  %c = icmp eq i32 %v, %x
  %r = zext i1 %c to i32
  ret i32 %r
}

define void @gs_vector(ptr addrspace(256) %p, ptr addrspace(256) %q) {
  %v = load <4 x i32>, ptr addrspace(256) %p
  store <4 x i32> %v, ptr addrspace(256) %q
  ret void
}

define i32 @gs_global() {
  %v = load i32, ptr addrspace(256) @local
  ret i32 %v
}

define i32 @gs_cast(ptr %p) {
  %q = addrspacecast ptr @g to ptr addrspace(256)
  %v = load i32, ptr addrspace(256) %q
  ret i32 %v
}

define ptr addrspace(256) @gs_address(ptr addrspace(256) %p, i64 %i) {
  %q = getelementptr i32, ptr addrspace(256) %p, i64 %i
  ret ptr addrspace(256) %q
}
