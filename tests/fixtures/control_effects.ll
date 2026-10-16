declare void @guaranteed() #0
declare void @never() noreturn
declare void @unwinds() noreturn willreturn
declare void @unknown()
declare i32 @personality(...)
@typeinfo = external constant ptr
@hidden = alias void (), ptr @local
define void @local() nounwind willreturn {
entry:
  ret void
}
define void @calls(ptr %fp) {
entry:
  call void @guaranteed()
  call void @never()
  call void @unknown() nounwind willreturn
  call void %fp() nounwind willreturn
  call void @hidden()
  call void @unknown()
  call void @local() [ "custom"() ]
  call void @unwinds()
  store volatile i8 0, ptr %fp
  store i8 0, ptr %fp
  ret void
}
define void @handling() personality ptr @personality {
entry:
  invoke void @unknown() to label %done unwind label %exception
done:
  ret void
exception:
  %tag = phi i32 [0, %entry]
  %pad = landingpad { ptr, i32 }
      catch ptr null
  resume { ptr, i32 } %pad
}
attributes #0 = { nounwind willreturn }
