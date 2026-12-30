; The exception table of a function whose landing pads catch two types,
; clean up and catch, filter, and catch three types with a catch-all
; (asm_emit/lsda.py, mir/exceptions.py). Its action records, types and filters
; match llc's byte for byte. Captured after the last pass for
; exception_table.mi.

target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
target triple = "x86_64-unknown-linux-gnu"
@_ZTIi = external constant ptr
@_ZTIc = external constant ptr
@_ZTId = external constant ptr
declare void @may_throw(i32)
declare i32 @__gxx_personality_v0(...)
declare i32 @llvm.eh.typeid.for.p0(ptr)
declare void @sink(i32)

define i32 @rich(i32 %x) personality ptr @__gxx_personality_v0 {
entry:
  invoke void @may_throw(i32 1) to label %a unwind label %lp1
a:
  invoke void @may_throw(i32 2) to label %b unwind label %lp2
b:
  invoke void @may_throw(i32 3) to label %c unwind label %lp3
c:
  invoke void @may_throw(i32 4) to label %d unwind label %lp4
d:
  ret i32 0
lp1:
  %p1 = landingpad { ptr, i32 } catch ptr @_ZTIi catch ptr @_ZTIc
  %s1 = extractvalue { ptr, i32 } %p1, 1
  %t1 = call i32 @llvm.eh.typeid.for.p0(ptr @_ZTIc)
  %m1 = icmp eq i32 %s1, %t1
  %r1 = select i1 %m1, i32 1, i32 2
  ret i32 %r1
lp2:
  %p2 = landingpad { ptr, i32 } cleanup catch ptr @_ZTId
  call void @sink(i32 2)
  resume { ptr, i32 } %p2
lp3:
  %p3 = landingpad { ptr, i32 } filter [2 x ptr] [ptr @_ZTIi, ptr @_ZTIc]
  %s3 = extractvalue { ptr, i32 } %p3, 1
  ret i32 %s3
lp4:
  %p4 = landingpad { ptr, i32 } catch ptr @_ZTIi catch ptr @_ZTIc catch ptr null
  ret i32 4
}
