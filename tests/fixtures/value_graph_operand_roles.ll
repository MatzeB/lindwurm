define i32 @data(ptr %p, ptr %q, i32 %a, i32 %b, i1 %c, <2 x i32> %v) {
entry:
  %sum = add i32 %a, %b
  %chosen = select i1 %c, i32 %a, i32 %b
  %slot = alloca i32, i32 %a, align 4
  store i32 %a, ptr %p, align 4
  %loaded = load i32, ptr %p, align 4
  %old = atomicrmw add ptr %p, i32 %b monotonic
  %pair = cmpxchg ptr %p, i32 %a, i32 %b monotonic monotonic
  %agg = insertvalue { i32, i32 } undef, i32 %a, 0
  %field = extractvalue { i32, i32 } %agg, 0
  %lane = extractelement <2 x i32> %v, i32 1
  %insert = insertelement <2 x i32> %v, i32 %a, i32 0
  %shuffle = shufflevector <2 x i32> %v, <2 x i32> %v, <2 x i32> <i32 1, i32 0>
  %frozen = freeze i32 %loaded
  %wide = zext i32 %sum to i64
  ret i32 %field
}
