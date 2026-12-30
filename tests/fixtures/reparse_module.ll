target triple = "x86_64-unknown-linux-gnu"
$first = comdat any
@number = global i32 42
@alias = alias i32, ptr @number
@address = global ptr blockaddress(@second, %taken)
declare i32 @__gxx_personality_v0(...)
declare void @other()

define linkonce_odr i32 @first() comdat !section_prefix !0 {
  %x = load i32, ptr @alias
  ret i32 %x
}

define void @second(i1 %cond) uwtable personality ptr @__gxx_personality_v0 {
  br i1 %cond, label %taken, label %done
taken:
  invoke void @other() to label %done unwind label %cleanup
cleanup:
  %p = landingpad { ptr, i32 } cleanup
  resume { ptr, i32 } %p
done:
  ret void
}

!0 = !{!"function_section_prefix", !"startup"}
!llvm.module.flags = !{!1}
!1 = !{i32 1, !"wchar_size", i32 4}
