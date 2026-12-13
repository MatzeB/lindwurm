target triple = "x86_64-unknown-linux-gnu"

declare void @use(ptr)

define void @over() "warn-stack-size"="519" {
  %a = alloca [512 x i8], align 16
  call void @use(ptr %a)
  ret void
}

define void @at_limit() "warn-stack-size"="520" {
  %a = alloca [512 x i8], align 16
  call void @use(ptr %a)
  ret void
}

define void @no_frame() "warn-stack-size"="0" {
  ret void
}
