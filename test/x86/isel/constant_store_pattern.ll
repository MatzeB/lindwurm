target triple = "x86_64-unknown-linux-gnu"

declare void @consume(ptr, ptr)

define void @init_pattern(ptr %out) "target-cpu"="haswell" {
  %slot = alloca [8 x i64], align 8
  store i64 1, ptr %slot, align 8
  %p1 = getelementptr i64, ptr %slot, i64 1
  store ptr null, ptr %p1, align 8
  %p2 = getelementptr i64, ptr %slot, i64 2
  store i64 1, ptr %p2, align 8
  %p3 = getelementptr i64, ptr %slot, i64 3
  store ptr null, ptr %p3, align 8
  %p4 = getelementptr i64, ptr %slot, i64 4
  store i64 1, ptr %p4, align 8
  %p5 = getelementptr i64, ptr %slot, i64 5
  store ptr null, ptr %p5, align 8
  %p6 = getelementptr i64, ptr %slot, i64 6
  store i64 1, ptr %p6, align 8
  %p7 = getelementptr i64, ptr %slot, i64 7
  store ptr null, ptr %p7, align 8
  call void @consume(ptr %slot, ptr %out)
  ret void
}

define i64 @local_reload(ptr %out, i64 %index) "target-cpu"="haswell" {
  %slot = alloca [8 x i64], align 8
  store i64 1, ptr %slot, align 8
  %p1 = getelementptr i64, ptr %slot, i64 1
  store ptr null, ptr %p1, align 8
  %p2 = getelementptr i64, ptr %slot, i64 2
  store i64 1, ptr %p2, align 8
  %p3 = getelementptr i64, ptr %slot, i64 3
  store ptr null, ptr %p3, align 8
  %p4 = getelementptr i64, ptr %slot, i64 4
  store i64 1, ptr %p4, align 8
  %p5 = getelementptr i64, ptr %slot, i64 5
  store ptr null, ptr %p5, align 8
  %p6 = getelementptr i64, ptr %slot, i64 6
  store i64 1, ptr %p6, align 8
  %p7 = getelementptr i64, ptr %slot, i64 7
  store ptr null, ptr %p7, align 8
  br label %reload
reload:
  %address = getelementptr i64, ptr %slot, i64 %index
  %value = load volatile i64, ptr %address, align 8
  ret i64 %value
}

define void @ordered_stores(ptr %out) "target-cpu"="haswell" {
  %slot = alloca [8 x i64], align 8
  store i64 1, ptr %slot, align 8
  %p1 = getelementptr i64, ptr %slot, i64 1
  store ptr null, ptr %p1, align 8
  %p2 = getelementptr i64, ptr %slot, i64 2
  store i64 1, ptr %p2, align 8
  %p3 = getelementptr i64, ptr %slot, i64 3
  store atomic ptr null, ptr %p3 monotonic, align 8
  %p4 = getelementptr i64, ptr %slot, i64 4
  store volatile i64 1, ptr %p4, align 8
  %p5 = getelementptr i64, ptr %slot, i64 5
  store ptr null, ptr %p5, align 8
  %p6 = getelementptr i64, ptr %slot, i64 6
  store i64 1, ptr %p6, align 8
  %p7 = getelementptr i64, ptr %slot, i64 7
  store ptr null, ptr %p7, align 8
  call void @consume(ptr %slot, ptr %out)
  ret void
}

define void @alias_between(ptr %out, i64 %index) "target-cpu"="haswell" {
  %slot = alloca [8 x i64], align 8
  store i64 1, ptr %slot, align 8
  %p1 = getelementptr i64, ptr %slot, i64 1
  store ptr null, ptr %p1, align 8
  %alias = getelementptr i64, ptr %slot, i64 %index
  store i64 %index, ptr %alias, align 8
  %p2 = getelementptr i64, ptr %slot, i64 2
  store i64 1, ptr %p2, align 8
  %p3 = getelementptr i64, ptr %slot, i64 3
  store ptr null, ptr %p3, align 8
  %p4 = getelementptr i64, ptr %slot, i64 4
  store i64 1, ptr %p4, align 8
  %p5 = getelementptr i64, ptr %slot, i64 5
  store ptr null, ptr %p5, align 8
  %p6 = getelementptr i64, ptr %slot, i64 6
  store i64 1, ptr %p6, align 8
  %p7 = getelementptr i64, ptr %slot, i64 7
  store ptr null, ptr %p7, align 8
  call void @consume(ptr %slot, ptr %out)
  ret void
}

define void @init_destination(ptr %slot) "target-cpu"="haswell" {
  store i64 1, ptr %slot, align 8
  %p1 = getelementptr i64, ptr %slot, i64 1
  store ptr null, ptr %p1, align 8
  %p2 = getelementptr i64, ptr %slot, i64 2
  store i64 1, ptr %p2, align 8
  %p3 = getelementptr i64, ptr %slot, i64 3
  store ptr null, ptr %p3, align 8
  %p4 = getelementptr i64, ptr %slot, i64 4
  store i64 1, ptr %p4, align 8
  %p5 = getelementptr i64, ptr %slot, i64 5
  store ptr null, ptr %p5, align 8
  %p6 = getelementptr i64, ptr %slot, i64 6
  store i64 1, ptr %p6, align 8
  %p7 = getelementptr i64, ptr %slot, i64 7
  store ptr null, ptr %p7, align 8
  ret void
}
