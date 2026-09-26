target triple = "x86_64-unknown-linux-gnu"

@first = global i32 17
@second = global i32 29

; The loop carries both addresses across a backedge and an ordinary call.
define void @clobber() #0 {
  ret void
}

define void @swap_loop(ptr %in, ptr %out, i32 %count) #0 {
entry:
  %initial = load <2 x ptr>, ptr %in, align 1
  br label %loop
loop:
  %v = phi <2 x ptr> [%initial, %entry], [%swap, %loop]
  %i = phi i32 [0, %entry], [%next, %loop]
  call void @clobber()
  %swap = shufflevector <2 x ptr> %v, <2 x ptr> poison, <2 x i32> <i32 1, i32 0>
  %next = add i32 %i, 1
  %done = icmp eq i32 %next, %count
  br i1 %done, label %exit, label %loop
exit:
  store <2 x ptr> %swap, ptr %out, align 1
  ret void
}

define void @broadcast(ptr %p, ptr %out) #0 {
  %v = insertelement <2 x ptr> poison, ptr %p, i32 0
  %s = shufflevector <2 x ptr> %v, <2 x ptr> poison, <2 x i32> zeroinitializer
  store <2 x ptr> %s, ptr %out, align 1
  ret void
}

define ptr @replace(ptr %p) #0 {
  %v = insertelement <2 x ptr> <ptr @first, ptr null>, ptr %p, i32 1
  %r = extractelement <2 x ptr> %v, i32 1
  ret ptr %r
}

define ptr @single(ptr %p) #0 {
  %v = insertelement <1 x ptr> <ptr null>, ptr %p, i32 0
  %r = extractelement <1 x ptr> %v, i32 0
  ret ptr %r
}

define i32 @main() #0 {
  %buf = alloca [40 x i8], align 16
  %in = getelementptr i8, ptr %buf, i64 1
  %out = getelementptr i8, ptr %buf, i64 18
  %out1 = getelementptr i8, ptr %out, i64 8
  %end = getelementptr i8, ptr %out, i64 16
  store i8 42, ptr %end
  store <2 x ptr> <ptr @first, ptr @second>, ptr %in, align 1
  call void @swap_loop(ptr %in, ptr %out, i32 3)
  %p0 = load ptr, ptr %out, align 1
  %p1 = load ptr, ptr %out1, align 1
  %v0 = load i32, ptr %p0
  %v1 = load i32, ptr %p1
  %ok0 = icmp eq i32 %v0, 29
  %ok1 = icmp eq i32 %v1, 17
  call void @broadcast(ptr @second, ptr %out)
  %b0 = load ptr, ptr %out, align 1
  %b1 = load ptr, ptr %out1, align 1
  %ok2 = icmp eq ptr %b0, @second
  %ok3 = icmp eq ptr %b1, @second
  %r = call ptr @replace(ptr @second)
  %ok4 = icmp eq ptr %r, @second
  %s = call ptr @single(ptr @first)
  %ok5 = icmp eq ptr %s, @first
  store <2 x ptr> <ptr null, ptr @second>, ptr %out, align 1
  %null = load ptr, ptr %out, align 1
  %ok6 = icmp eq ptr %null, null
  %canary = load i8, ptr %end
  %ok7 = icmp eq i8 %canary, 42
  %a = and i1 %ok0, %ok1
  %b = and i1 %ok2, %ok3
  %c = and i1 %ok4, %ok5
  %d = and i1 %ok6, %ok7
  %e = and i1 %a, %b
  %f = and i1 %c, %d
  %ok = and i1 %e, %f
  %status = select i1 %ok, i32 0, i32 1
  ret i32 %status
}

attributes #0 = { "target-cpu"="x86-64" "target-features"="+sse2,-sse3,-ssse3,-sse4.1,-sse4.2,-avx,-avx2,-fma" }
