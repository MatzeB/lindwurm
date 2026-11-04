; Stack-derived addresses are formed directly during selection, before combine.
target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-f80:128-n8:16:32:64-S128"
%Key = type { [8 x float] }
%Entry = type { i64, %Key, i64 }
declare void @make_key(ptr, ptr, ptr)
declare float @measure_key(ptr byval(%Key) align 8)

define float @stack_copies(ptr byval(%Entry) align 8 %a, ptr byval(%Entry) align 8 %b) #0 {
  %local = alloca %Key, align 8
  %ap = getelementptr inbounds i8, ptr %a, i64 8
  %bp = getelementptr inbounds i8, ptr %b, i64 8
  call void @make_key(ptr %ap, ptr %bp, ptr %local)
  %x = call float @measure_key(ptr byval(%Key) align 8 %local)
  %y = call float @measure_key(ptr byval(%Key) align 8 %ap)
  %r = fsub float %x, %y
  ret float %r
}

define float @stack_copies_fp(ptr byval(%Entry) align 8 %a, ptr byval(%Entry) align 8 %b) #1 {
  %local = alloca %Key, align 8
  %ap = getelementptr inbounds i8, ptr %a, i64 8
  %bp = getelementptr inbounds i8, ptr %b, i64 8
  call void @make_key(ptr %ap, ptr %bp, ptr %local)
  %x = call float @measure_key(ptr byval(%Key) align 8 %local)
  %y = call float @measure_key(ptr byval(%Key) align 8 %ap)
  %r = fsub float %x, %y
  ret float %r
}

define float @dynamic_forward(ptr byval(%Entry) align 8 %a, i64 %n) #0 {
  %local = alloca i8, i64 %n, align 16
  %lastidx = sub i64 %n, 1
  %last = getelementptr inbounds i8, ptr %local, i64 %lastidx
  store volatile i8 13, ptr %local
  store volatile i8 29, ptr %last
  %ap = getelementptr inbounds i8, ptr %a, i64 8
  %x = call float @measure_key(ptr byval(%Key) align 8 %ap)
  %first = load volatile i8, ptr %local
  %end = load volatile i8, ptr %last
  %sum = add i8 %first, %end
  %add = uitofp i8 %sum to float
  %r = fadd float %x, %add
  ret float %r
}

; An ordinary address must retain its register dependency across the call.
define float @ordinary_offset(ptr %a) #0 {
  %ap = getelementptr inbounds i8, ptr %a, i64 8
  %x = call float @measure_key(ptr byval(%Key) align 8 %ap)
  %y = call float @measure_key(ptr byval(%Key) align 8 %ap)
  %r = fadd float %x, %y
  ret float %r
}

; A narrowed pointer is not the original symbolic frame-object address.
define i64 @truncated_stack(ptr byval(%Entry) align 8 %a) #0 {
  %p = ptrtoint ptr %a to i64
  %narrow = trunc i64 %p to i32
  %base = zext i32 %narrow to i64
  %r = add i64 %base, 8
  ret i64 %r
}
attributes #0 = { "target-features"="+avx2" }
attributes #1 = { "target-features"="+avx2" "frame-pointer"="all" }
