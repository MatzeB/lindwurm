declare i32 @__gxx_personality_v0(...)
declare i32 @thrower(i32)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()

define i32 @f(i1 %c, i32 %x) personality ptr @__gxx_personality_v0 {
entry:
  br i1 %c, label %a, label %b
a:
  %av = invoke i32 @thrower(i32 %x) to label %aok unwind label %handler
b:
  %neg = sub i32 0, %x
  %bv = invoke i32 @thrower(i32 %neg) to label %bok unwind label %handler
aok:
  ret i32 %av
bok:
  ret i32 %bv
handler:
  %tag = phi i32 [11, %a], [22, %b]
  %pad = landingpad {ptr, i32} cleanup catch ptr null
  %exception = extractvalue {ptr, i32} %pad, 0
  %object = call ptr @__cxa_begin_catch(ptr %exception)
  %caught = load i32, ptr %object
  call void @__cxa_end_catch()
  %result = add i32 %tag, %caught
  ret i32 %result
}
