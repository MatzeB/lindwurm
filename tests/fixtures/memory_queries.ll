define i32 @pure(ptr %p) memory(none) {
entry:
  ret i32 0
}
declare i32 @read(ptr) #0
declare i32 @write(ptr) writeonly
declare i32 @unknown(ptr)
declare i32 @parameter_only(ptr readnone)
declare void @llvm.assume(i1) memory(none)
@alias = alias i32 (ptr), ptr @pure
define i32 @calls(ptr %p, ptr %fp) {
entry:
  %a = call i32 @pure(ptr %p)
  %b = call i32 @read(ptr %p)
  %c = call i32 @write(ptr %p)
  %d = call i32 @unknown(ptr %p)
  %e = call i32 @read(ptr %p) memory(write)
  %f = call i32 %fp(ptr %p) memory(read)
  %g = call i32 @alias(ptr %p)
  %h = call i32 @pure(ptr %p) [ "deopt"(i32 0) ]
  %i = call i32 @pure(ptr %p) [ "custom"() ]
  %j = call i32 @pure(ptr %p) memory(none) [ "custom"() ]
  %k = call i32 @pure(ptr %p) [ "kcfi"(i32 0) ]
  call void @llvm.assume(i1 true) [ "nonnull"(ptr %p) ]
  %l = call i32 @read(ptr %p) memory(inaccessiblemem: read)
  %m = call i32 @unknown(ptr %p) #1
  ret i32 %a
}
define void @operations(ptr %p) {
entry:
  %ordinary = load i32, ptr %p
  %unordered = load atomic i32, ptr %p unordered, align 4
  %monotonic = load atomic i32, ptr %p monotonic, align 4
  %volatile = load volatile i32, ptr %p
  store i32 0, ptr %p
  store atomic i32 0, ptr %p unordered, align 4
  store atomic i32 0, ptr %p release, align 4
  store volatile i32 0, ptr %p
  %pair = cmpxchg ptr %p, i32 0, i32 1 monotonic monotonic
  %old = atomicrmw add ptr %p, i32 1 monotonic
  fence seq_cst
  %argument = va_arg ptr %p, i32
  %sum = add i32 %ordinary, %old
  ret void
}
attributes #0 = { readonly argmemonly }
attributes #1 = { memory(write) }
