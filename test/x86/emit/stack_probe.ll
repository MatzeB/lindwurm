target triple = "x86_64-unknown-linux-gnu"

define void @fixed() #0 {
  %p = alloca [12320 x i8], align 16
  call void asm sideeffect "", "r"(ptr %p)
  ret void
}
define void @large() #0 {
  %p = alloca [36896 x i8], align 16
  call void asm sideeffect "", "r"(ptr %p)
  ret void
}
define void @dynamic(i64 %n) #0 {
  %p = alloca i8, i64 %n, align 16
  call void asm sideeffect "", "r"(ptr %p)
  ret void
}
define void @aligned(i64 %n) #0 {
  %p = alloca i8, i64 %n, align 8192
  call void asm sideeffect "", "r"(ptr %p)
  ret void
}
attributes #0 = { uwtable "probe-stack"="inline-asm" }

define void @small() #0 {
  %p = alloca [256 x i8], align 16
  call void asm sideeffect "", "r"(ptr %p)
  ret void
}

define void @custom_step() #1 {
  %p = alloca [2064 x i8], align 16
  call void asm sideeffect "", "r"(ptr %p)
  ret void
}

define void @disabled() #2 {
  %p = alloca [12320 x i8], align 16
  call void asm sideeffect "", "r"(ptr %p)
  ret void
}

attributes #1 = { uwtable "probe-stack"="inline-asm" "stack-probe-size"="1024" }
attributes #2 = { uwtable "probe-stack"="inline-asm" "no-stack-arg-probe" }

define void @outgoing(i64 %n) #0 {
  %p = alloca i8, i64 %n, align 16
  call void @consume(ptr %p, i64 2, i64 3, i64 4, i64 5, i64 6, i64 7)
  ret void
}

declare void @consume(ptr, i64, i64, i64, i64, i64, i64)
