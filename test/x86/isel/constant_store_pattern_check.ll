target triple = "x86_64-unknown-linux-gnu"

@failure = private constant [23 x i8] c"constant store pattern\00"
declare void @init_pattern(ptr)
declare void @init_destination(ptr)
declare i64 @local_reload(ptr, i64)
declare i32 @puts(ptr)

define void @consume(ptr %input, ptr %output) {
  %bytes = load <8 x i64>, ptr %input, align 8
  store <8 x i64> %bytes, ptr %output, align 8
  ret void
}

define i1 @matches(ptr %out) {
  %p0 = getelementptr i64, ptr %out, i64 0
  %v0 = load i64, ptr %p0, align 8
  %ok0 = icmp eq i64 %v0, 1
  %p1 = getelementptr i64, ptr %out, i64 1
  %v1 = load i64, ptr %p1, align 8
  %ok1 = icmp eq i64 %v1, 0
  %p2 = getelementptr i64, ptr %out, i64 2
  %v2 = load i64, ptr %p2, align 8
  %ok2 = icmp eq i64 %v2, 1
  %p3 = getelementptr i64, ptr %out, i64 3
  %v3 = load i64, ptr %p3, align 8
  %ok3 = icmp eq i64 %v3, 0
  %p4 = getelementptr i64, ptr %out, i64 4
  %v4 = load i64, ptr %p4, align 8
  %ok4 = icmp eq i64 %v4, 1
  %p5 = getelementptr i64, ptr %out, i64 5
  %v5 = load i64, ptr %p5, align 8
  %ok5 = icmp eq i64 %v5, 0
  %p6 = getelementptr i64, ptr %out, i64 6
  %v6 = load i64, ptr %p6, align 8
  %ok6 = icmp eq i64 %v6, 1
  %p7 = getelementptr i64, ptr %out, i64 7
  %v7 = load i64, ptr %p7, align 8
  %ok7 = icmp eq i64 %v7, 0
  %all1 = and i1 %ok0, %ok1
  %all2 = and i1 %all1, %ok2
  %all3 = and i1 %all2, %ok3
  %all4 = and i1 %all3, %ok4
  %all5 = and i1 %all4, %ok5
  %all6 = and i1 %all5, %ok6
  %all7 = and i1 %all6, %ok7
  ret i1 %all7
}

define i32 @main() {
  %out = alloca [8 x i64], align 16
  call void @init_pattern(ptr %out)
  %stack = call i1 @matches(ptr %out)
  store <8 x i64> zeroinitializer, ptr %out, align 16
  call void @init_destination(ptr %out)
  %dest = call i1 @matches(ptr %out)
  %val = call i64 @local_reload(ptr %out, i64 6)
  %reload = icmp eq i64 %val, 1
  %a = and i1 %stack, %dest
  %all = and i1 %a, %reload
  br i1 %all, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr @failure)
  ret i32 1
}
