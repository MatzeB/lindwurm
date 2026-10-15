; A catch dispatch: the landing pad compares the selector the unwinder
; passes with llvm.eh.typeid.for of each caught type, clang's code for
;   try { f(x); } catch (B &) { return 2; } catch (A &) { return 1; }
;   catch (int) { return 3; } catch (...) { return 4; }
; and a typeid.for of a type no clause names.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"

@_ZTI1A = external constant ptr
@_ZTI1B = external constant ptr
@_ZTIi = external constant ptr
@_ZTId = external constant ptr

define i32 @dispatch(i32 %x) personality ptr @__gxx_personality_v0 {
entry:
  invoke void @f(i32 %x)
          to label %done unwind label %pad

pad:
  %lp = landingpad { ptr, i32 }
          catch ptr @_ZTI1B
          catch ptr @_ZTI1A
          catch ptr @_ZTIi
          catch ptr null
  %exception = extractvalue { ptr, i32 } %lp, 0
  %selector = extractvalue { ptr, i32 } %lp, 1
  %b = call i32 @llvm.eh.typeid.for.p0(ptr @_ZTI1B)
  %is_b = icmp eq i32 %selector, %b
  br i1 %is_b, label %caught_b, label %not_b

caught_b:
  call ptr @__cxa_begin_catch(ptr %exception)
  call void @__cxa_end_catch()
  br label %done

not_b:
  %a = call i32 @llvm.eh.typeid.for.p0(ptr @_ZTI1A)
  %is_a = icmp eq i32 %selector, %a
  br i1 %is_a, label %caught_a, label %not_a

caught_a:
  call ptr @__cxa_begin_catch(ptr %exception)
  call void @__cxa_end_catch()
  br label %done

not_a:
  %i = call i32 @llvm.eh.typeid.for.p0(ptr @_ZTIi)
  %is_int = icmp eq i32 %selector, %i
  call ptr @__cxa_begin_catch(ptr %exception)
  call void @__cxa_end_catch()
  %which = select i1 %is_int, i32 3, i32 4
  br label %done

done:
  %result = phi i32 [ 0, %entry ], [ 2, %caught_b ], [ 1, %caught_a ], [ %which, %not_a ]
  ret i32 %result
}

; A type no landing pad of the function names takes the next number.
define i32 @unnamed() {
  %d = call i32 @llvm.eh.typeid.for.p0(ptr @_ZTId)
  ret i32 %d
}

declare void @f(i32)
declare i32 @__gxx_personality_v0(...)
declare i32 @llvm.eh.typeid.for.p0(ptr)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
