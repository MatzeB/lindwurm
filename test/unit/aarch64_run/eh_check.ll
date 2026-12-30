target triple = "aarch64-unknown-linux-gnu"

@_ZTIi = external constant ptr
@_ZTIl = external constant ptr
@input = global [4 x i64] [i64 1, i64 2, i64 3, i64 4]
@seen = thread_local global i64 0
@message = private constant [9 x i8] c"unwinder\00"
declare void @walk(ptr)
declare i32 @__gxx_personality_v0(...)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
declare void @__cxa_rethrow() noreturn
declare i32 @llvm.eh.typeid.for(ptr)
declare i32 @puts(ptr)

; Check a typed mismatch, then rethrow through the cleanup of the catch.
define void @rethrow() noinline personality ptr @__gxx_personality_v0 {
  invoke void @walk(ptr @input) to label %done unwind label %pad
done:
  ret void
pad:
  %p = landingpad { ptr, i32 } catch ptr @_ZTIl catch ptr @_ZTIi
  %sel = extractvalue { ptr, i32 } %p, 1
  %id = call i32 @llvm.eh.typeid.for(ptr @_ZTIi)
  %matches = icmp eq i32 %sel, %id
  br i1 %matches, label %catch, label %wrong
wrong:
  store volatile i64 0, ptr @seen
  br label %catch
catch:
  %obj = extractvalue { ptr, i32 } %p, 0
  %caught = call ptr @__cxa_begin_catch(ptr %obj)
  invoke void @__cxa_rethrow() to label %never unwind label %cleanup
never:
  unreachable
cleanup:
  %q = landingpad { ptr, i32 } cleanup
  call void @__cxa_end_catch()
  %x = load volatile i64, ptr @seen
  %v = add i64 %x, 1
  store volatile i64 %v, ptr @seen
  resume { ptr, i32 } %q
}

define i32 @check(i1 %ok) {
  br i1 %ok, label %pass, label %fail
pass:
  ret i32 0
fail:
  call i32 @puts(ptr @message)
  ret i32 1
}

define i32 @main() nounwind personality ptr @__gxx_personality_v0 {
  invoke void @rethrow() to label %unexpected unwind label %pad
unexpected:
  %error = call i32 @check(i1 false)
  ret i32 %error
pad:
  %p = landingpad { ptr, i32 } catch ptr @_ZTIi
  %obj = extractvalue { ptr, i32 } %p, 0
  %payload = call ptr @__cxa_begin_catch(ptr %obj)
  %v = load i32, ptr %payload
  call void @__cxa_end_catch()
  %clean = load volatile i64, ptr @seen
  %a = icmp eq i32 %v, 42
  %b = icmp eq i64 %clean, 41
  %ok = and i1 %a, %b
  %rc = call i32 @check(i1 %ok)
  ret i32 %rc
}
