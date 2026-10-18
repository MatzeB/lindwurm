declare i32 @__gxx_personality_v0(...)
declare i32 @thrower(i32)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()

define i32 @f(i32 %n, i32 %trigger, i1 %choice) personality ptr @__gxx_personality_v0 {
entry:
  %initial = invoke i32 @thrower(i32 %trigger) to label %loop unwind label %handler
loop:
  %i = phi i32 [0, %entry], [%next, %latch]
  %seed = phi i32 [%initial, %entry], [%seed, %latch]
  %scaled = mul i32 %i, 3
  %biased = add i32 %scaled, %seed
  %argument = sub i32 %trigger, %i
  br i1 %choice, label %a, label %b
a:
  %av = invoke i32 @thrower(i32 %argument) to label %latch unwind label %handler
b:
  %bv = invoke i32 @thrower(i32 %argument) to label %latch unwind label %handler
latch:
  %next = add i32 %i, 1
  %again = icmp ult i32 %next, %n
  br i1 %again, label %loop, label %exit
exit:
  %normal = add i32 %next, %seed
  ret i32 %normal
handler:
  %value = phi i32 [%biased, %a], [%biased, %b], [100, %entry]
  %tag = phi i32 [11, %a], [22, %b], [33, %entry]
  %pad = landingpad {ptr, i32} cleanup catch ptr null
  %exception = extractvalue {ptr, i32} %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  %caught = load i32, ptr %object
  call void @__cxa_end_catch()
  %sum = add i32 %value, %caught
  %result = add i32 %sum, %tag
  ret i32 %result
}
