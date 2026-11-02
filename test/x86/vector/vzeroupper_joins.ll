target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
declare i32 @observe(ptr)

define i32 @cold_join(i1 %dirty, ptr %p, ptr %out) #0 {
 br i1 %dirty, label %wide, label %clean, !prof !0
wide:
 %a = load <8 x i32>, ptr %p, align 1
 %b = add <8 x i32> %a, <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
 store <8 x i32> %b, ptr %out, align 1
 br label %join
clean:
 store i32 11, ptr %out, align 1
 br label %join
join:
 %n = call i32 @observe(ptr %out)
 %r = add i32 %n, 7
 ret i32 %r
}

define i32 @live_upper_join(i1 %dirty, ptr %p, ptr %out) #0 {
 br i1 %dirty, label %wide, label %clean, !prof !0
wide:
 %a = load <8 x i32>, ptr %p, align 1
 %b = add <8 x i32> %a, <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
 br label %join
clean:
 br label %join
join:
 %v = phi <8 x i32> [%b, %wide], [zeroinitializer, %clean]
 %top = extractelement <8 x i32> %v, i32 7
 store i32 %top, ptr %out, align 1
 %n = call i32 @observe(ptr %out)
 %r = add i32 %n, 7
 ret i32 %r
}

define i32 @two_dirty_join(i32 %which, ptr %p, ptr %out) #0 {
 switch i32 %which, label %clean [i32 1, label %first i32 2, label %second]
first:
 %a = load <8 x i32>, ptr %p, align 1
 %b = add <8 x i32> %a, <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
 store <8 x i32> %b, ptr %out, align 1
 br label %join
second:
 %c = load <8 x i32>, ptr %p, align 1
 %d = sub <8 x i32> %c, <i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7, i32 8>
 store <8 x i32> %d, ptr %out, align 1
 br label %join
clean:
 store i32 11, ptr %out, align 1
 br label %join
join:
 %n = call i32 @observe(ptr %out)
 %r = add i32 %n, 7
 ret i32 %r
}

attributes #0 = { "target-features"="+avx,+avx2" }
!0 = !{!"branch_weights", i32 1, i32 1000}
