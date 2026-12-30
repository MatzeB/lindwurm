target triple = "aarch64-unknown-linux-gnu"

declare void @through(i64, i32, i32, i32, i32, i32, i32, i32, i32)
declare i32 @__gxx_personality_v0(...)
@seen = external thread_local global i64
declare void @before_resume()

; Both the handler and the back edge read the walking pointer.
; There are more live values across the invoke than preserved registers.
define void @walk(ptr %start) uwtable personality ptr @__gxx_personality_v0 {
entry:
  br label %loop
loop:
  %p = phi ptr [ %start, %entry ], [ %next, %continue ]
  %n = load i64, ptr %p
  %count = add i64 %n, 1
  %vla = alloca i64, i64 %count, align 32
  store volatile i64 %n, ptr %vla
  %next = getelementptr i64, ptr %p, i64 1
  %x1 = load volatile i64, ptr %p
  %x2 = load volatile i64, ptr %p
  %x3 = load volatile i64, ptr %p
  %x4 = load volatile i64, ptr %p
  %x5 = load volatile i64, ptr %p
  %x6 = load volatile i64, ptr %p
  %x7 = load volatile i64, ptr %p
  %x8 = load volatile i64, ptr %p
  %x9 = load volatile i64, ptr %p
  %x10 = load volatile i64, ptr %p
  %x11 = load volatile i64, ptr %p
  %x12 = load volatile i64, ptr %p
  invoke void @through(i64 %n, i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 42)
          to label %continue unwind label %cleanup
continue:
  %stop = icmp eq i64 %n, 4
  br i1 %stop, label %end, label %loop
end:
  ret void
cleanup:
  %pad = landingpad { ptr, i32 } cleanup
  call void asm sideeffect "mov x0, xzr", "~{x0},~{cc}"()
  call void @before_resume()
  %sum0 = load i64, ptr %next
  %saved = load volatile i64, ptr %vla
  %same = icmp eq i64 %saved, %x1
  %checked = select i1 %same, i64 %x1, i64 0
  %sum1 = add i64 %sum0, %checked
  %sum2 = add i64 %sum1, %x2
  %sum3 = add i64 %sum2, %x3
  %sum4 = add i64 %sum3, %x4
  %sum5 = add i64 %sum4, %x5
  %sum6 = add i64 %sum5, %x6
  %sum7 = add i64 %sum6, %x7
  %sum8 = add i64 %sum7, %x8
  %sum9 = add i64 %sum8, %x9
  %sum10 = add i64 %sum9, %x10
  %sum11 = add i64 %sum10, %x11
  %sum12 = add i64 %sum11, %x12
  store volatile i64 %sum12, ptr @seen
  resume { ptr, i32 } %pad
}
