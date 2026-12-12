target triple = "x86_64-unknown-linux-gnu"
target datalayout = "e-m:e-i64:64-n8:16:32:64-S128"

; Runs each function of lifetime_throw.ll, with and without its throws.
; A case fails if an object lost its pattern or the wrong value was thrown.

@_ZTIi = external constant ptr
@failures = internal global i32 0
@lost = internal global i32 0
@published = internal global ptr null
@name0 = private constant [9 x i8] c"no throw\00"
@name1 = private constant [16 x i8] c"first temporary\00"
@name2 = private constant [17 x i8] c"second temporary\00"
@name3 = private constant [7 x i8] c"nested\00"
@name4 = private constant [21 x i8] c"nested, inner throws\00"
@name5 = private constant [20 x i8] c"nested, next throws\00"
@name6 = private constant [11 x i8] c"no rethrow\00"
@name7 = private constant [8 x i8] c"rethrow\00"
@name8 = private constant [6 x i8] c"reuse\00"
@name9 = private constant [18 x i8] c"catch, then reuse\00"
@name10 = private constant [5 x i8] c"loop\00"
@name11 = private constant [21 x i8] c"loop left by a throw\00"
@name12 = private constant [8 x i8] c"escaped\00"
@name13 = private constant [20 x i8] c"escaped, first live\00"
@name14 = private constant [21 x i8] c"escaped, second live\00"
@name15 = private constant [8 x i8] c"no jump\00"
@name16 = private constant [10 x i8] c"jump back\00"

declare i32 @puts(ptr)
declare void @longjmp(ptr, i32) noreturn
declare ptr @__cxa_allocate_exception(i64)
declare void @__cxa_throw(ptr, ptr, ptr) noreturn
declare i32 @__gxx_personality_v0(...)
declare ptr @__cxa_begin_catch(ptr)
declare void @__cxa_end_catch()
declare void @two_temporaries(i1, i1)
declare void @nested(i32)
declare void @rethrow(i1)
declare void @catch_then_reuse(i1)
declare void @throwing_loop(i64)
declare void @escaped(i32)
declare i32 @jump_back(i1)

define internal void @throw(i64 %value) noreturn {
  %exception = call ptr @__cxa_allocate_exception(i64 4)
  %narrow = trunc i64 %value to i32
  store i32 %narrow, ptr %exception, align 4
  call void @__cxa_throw(ptr %exception, ptr @_ZTIi, ptr null)
  unreachable
}

; Writes %seed, %seed + 1, ... into %words words, then throws %seed if asked.
define void @fill(ptr %slot, i64 %seed, i64 %words, i1 %throws) {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %loop ]
  %address = getelementptr i64, ptr %slot, i64 %i
  %value = add i64 %seed, %i
  store volatile i64 %value, ptr %address, align 8
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %words
  br i1 %more, label %loop, label %written
written:
  br i1 %throws, label %throw, label %done
throw:
  call void @throw(i64 %seed)
  unreachable
done:
  ret void
}

define void @verify(ptr %slot, i64 %seed, i64 %words) nounwind {
entry:
  br label %loop
loop:
  %i = phi i64 [ 0, %entry ], [ %next, %latch ]
  %address = getelementptr i64, ptr %slot, i64 %i
  %expected = add i64 %seed, %i
  %value = load volatile i64, ptr %address, align 8
  %same = icmp eq i64 %value, %expected
  br i1 %same, label %latch, label %wrong
wrong:
  %old = load i32, ptr @lost
  %new = add i32 %old, 1
  store i32 %new, ptr @lost
  br label %latch
latch:
  %next = add i64 %i, 1
  %more = icmp ult i64 %next, %words
  br i1 %more, label %loop, label %done
done:
  ret void
}

define void @publish(ptr %slot) nounwind {
  store volatile ptr %slot, ptr @published
  ret void
}

define void @throw_published(i64 %seed) noreturn {
  %slot = load volatile ptr, ptr @published
  call void @verify(ptr %slot, i64 %seed, i64 8)
  call void @throw(i64 %seed)
  unreachable
}

define void @jump_published(ptr %context, i64 %seed) noreturn {
  %slot = load volatile ptr, ptr @published
  call void @verify(ptr %slot, i64 %seed, i64 8)
  call void @longjmp(ptr %context, i32 7)
  unreachable
}

define internal void @check(i1 %ok, ptr %name) {
  %lost = load i32, ptr @lost
  store i32 0, ptr @lost
  %intact = icmp eq i32 %lost, 0
  %good = and i1 %ok, %intact
  br i1 %good, label %done, label %fail
fail:
  call i32 @puts(ptr %name)
  %old = load i32, ptr @failures
  %new = add i32 %old, 1
  store i32 %new, ptr @failures
  br label %done
done:
  ret void
}

define i32 @main() personality ptr @__gxx_personality_v0 {
entry:
  br label %case0

case0:
  invoke void @two_temporaries(i1 false, i1 false) to label %checked0 unwind label %pad0
pad0:
  %lp0 = landingpad { ptr, i32 } catch ptr null
  %object0 = extractvalue { ptr, i32 } %lp0, 0
  %address0 = call ptr @__cxa_begin_catch(ptr %object0)
  %caught0 = load i32, ptr %address0
  call void @__cxa_end_catch()
  br label %checked0
checked0:
  %thrown0 = phi i32 [ 0, %case0 ], [ %caught0, %pad0 ]
  %ok0 = icmp eq i32 %thrown0, 0
  call void @check(i1 %ok0, ptr @name0)
  br label %case1
case1:
  invoke void @two_temporaries(i1 true, i1 false) to label %checked1 unwind label %pad1
pad1:
  %lp1 = landingpad { ptr, i32 } catch ptr null
  %object1 = extractvalue { ptr, i32 } %lp1, 0
  %address1 = call ptr @__cxa_begin_catch(ptr %object1)
  %caught1 = load i32, ptr %address1
  call void @__cxa_end_catch()
  br label %checked1
checked1:
  %thrown1 = phi i32 [ 0, %case1 ], [ %caught1, %pad1 ]
  %ok1 = icmp eq i32 %thrown1, 100
  call void @check(i1 %ok1, ptr @name1)
  br label %case2
case2:
  invoke void @two_temporaries(i1 false, i1 true) to label %checked2 unwind label %pad2
pad2:
  %lp2 = landingpad { ptr, i32 } catch ptr null
  %object2 = extractvalue { ptr, i32 } %lp2, 0
  %address2 = call ptr @__cxa_begin_catch(ptr %object2)
  %caught2 = load i32, ptr %address2
  call void @__cxa_end_catch()
  br label %checked2
checked2:
  %thrown2 = phi i32 [ 0, %case2 ], [ %caught2, %pad2 ]
  %ok2 = icmp eq i32 %thrown2, 200
  call void @check(i1 %ok2, ptr @name2)
  br label %case3
case3:
  invoke void @nested(i32 0) to label %checked3 unwind label %pad3
pad3:
  %lp3 = landingpad { ptr, i32 } catch ptr null
  %object3 = extractvalue { ptr, i32 } %lp3, 0
  %address3 = call ptr @__cxa_begin_catch(ptr %object3)
  %caught3 = load i32, ptr %address3
  call void @__cxa_end_catch()
  br label %checked3
checked3:
  %thrown3 = phi i32 [ 0, %case3 ], [ %caught3, %pad3 ]
  %ok3 = icmp eq i32 %thrown3, 0
  call void @check(i1 %ok3, ptr @name3)
  br label %case4
case4:
  invoke void @nested(i32 1) to label %checked4 unwind label %pad4
pad4:
  %lp4 = landingpad { ptr, i32 } catch ptr null
  %object4 = extractvalue { ptr, i32 } %lp4, 0
  %address4 = call ptr @__cxa_begin_catch(ptr %object4)
  %caught4 = load i32, ptr %address4
  call void @__cxa_end_catch()
  br label %checked4
checked4:
  %thrown4 = phi i32 [ 0, %case4 ], [ %caught4, %pad4 ]
  %ok4 = icmp eq i32 %thrown4, 400
  call void @check(i1 %ok4, ptr @name4)
  br label %case5
case5:
  invoke void @nested(i32 2) to label %checked5 unwind label %pad5
pad5:
  %lp5 = landingpad { ptr, i32 } catch ptr null
  %object5 = extractvalue { ptr, i32 } %lp5, 0
  %address5 = call ptr @__cxa_begin_catch(ptr %object5)
  %caught5 = load i32, ptr %address5
  call void @__cxa_end_catch()
  br label %checked5
checked5:
  %thrown5 = phi i32 [ 0, %case5 ], [ %caught5, %pad5 ]
  %ok5 = icmp eq i32 %thrown5, 500
  call void @check(i1 %ok5, ptr @name5)
  br label %case6
case6:
  invoke void @rethrow(i1 false) to label %checked6 unwind label %pad6
pad6:
  %lp6 = landingpad { ptr, i32 } catch ptr null
  %object6 = extractvalue { ptr, i32 } %lp6, 0
  %address6 = call ptr @__cxa_begin_catch(ptr %object6)
  %caught6 = load i32, ptr %address6
  call void @__cxa_end_catch()
  br label %checked6
checked6:
  %thrown6 = phi i32 [ 0, %case6 ], [ %caught6, %pad6 ]
  %ok6 = icmp eq i32 %thrown6, 0
  call void @check(i1 %ok6, ptr @name6)
  br label %case7
case7:
  invoke void @rethrow(i1 true) to label %checked7 unwind label %pad7
pad7:
  %lp7 = landingpad { ptr, i32 } catch ptr null
  %object7 = extractvalue { ptr, i32 } %lp7, 0
  %address7 = call ptr @__cxa_begin_catch(ptr %object7)
  %caught7 = load i32, ptr %address7
  call void @__cxa_end_catch()
  br label %checked7
checked7:
  %thrown7 = phi i32 [ 0, %case7 ], [ %caught7, %pad7 ]
  %ok7 = icmp eq i32 %thrown7, 600
  call void @check(i1 %ok7, ptr @name7)
  br label %case8
case8:
  invoke void @catch_then_reuse(i1 false) to label %checked8 unwind label %pad8
pad8:
  %lp8 = landingpad { ptr, i32 } catch ptr null
  %object8 = extractvalue { ptr, i32 } %lp8, 0
  %address8 = call ptr @__cxa_begin_catch(ptr %object8)
  %caught8 = load i32, ptr %address8
  call void @__cxa_end_catch()
  br label %checked8
checked8:
  %thrown8 = phi i32 [ 0, %case8 ], [ %caught8, %pad8 ]
  %ok8 = icmp eq i32 %thrown8, 0
  call void @check(i1 %ok8, ptr @name8)
  br label %case9
case9:
  invoke void @catch_then_reuse(i1 true) to label %checked9 unwind label %pad9
pad9:
  %lp9 = landingpad { ptr, i32 } catch ptr null
  %object9 = extractvalue { ptr, i32 } %lp9, 0
  %address9 = call ptr @__cxa_begin_catch(ptr %object9)
  %caught9 = load i32, ptr %address9
  call void @__cxa_end_catch()
  br label %checked9
checked9:
  %thrown9 = phi i32 [ 0, %case9 ], [ %caught9, %pad9 ]
  %ok9 = icmp eq i32 %thrown9, 0
  call void @check(i1 %ok9, ptr @name9)
  br label %case10
case10:
  invoke void @throwing_loop(i64 6) to label %checked10 unwind label %pad10
pad10:
  %lp10 = landingpad { ptr, i32 } catch ptr null
  %object10 = extractvalue { ptr, i32 } %lp10, 0
  %address10 = call ptr @__cxa_begin_catch(ptr %object10)
  %caught10 = load i32, ptr %address10
  call void @__cxa_end_catch()
  br label %checked10
checked10:
  %thrown10 = phi i32 [ 0, %case10 ], [ %caught10, %pad10 ]
  %ok10 = icmp eq i32 %thrown10, 0
  call void @check(i1 %ok10, ptr @name10)
  br label %case11
case11:
  invoke void @throwing_loop(i64 9) to label %checked11 unwind label %pad11
pad11:
  %lp11 = landingpad { ptr, i32 } catch ptr null
  %object11 = extractvalue { ptr, i32 } %lp11, 0
  %address11 = call ptr @__cxa_begin_catch(ptr %object11)
  %caught11 = load i32, ptr %address11
  call void @__cxa_end_catch()
  br label %checked11
checked11:
  %thrown11 = phi i32 [ 0, %case11 ], [ %caught11, %pad11 ]
  %ok11 = icmp eq i32 %thrown11, 1400
  call void @check(i1 %ok11, ptr @name11)
  br label %case12
case12:
  invoke void @escaped(i32 0) to label %checked12 unwind label %pad12
pad12:
  %lp12 = landingpad { ptr, i32 } catch ptr null
  %object12 = extractvalue { ptr, i32 } %lp12, 0
  %address12 = call ptr @__cxa_begin_catch(ptr %object12)
  %caught12 = load i32, ptr %address12
  call void @__cxa_end_catch()
  br label %checked12
checked12:
  %thrown12 = phi i32 [ 0, %case12 ], [ %caught12, %pad12 ]
  %ok12 = icmp eq i32 %thrown12, 0
  call void @check(i1 %ok12, ptr @name12)
  br label %case13
case13:
  invoke void @escaped(i32 1) to label %checked13 unwind label %pad13
pad13:
  %lp13 = landingpad { ptr, i32 } catch ptr null
  %object13 = extractvalue { ptr, i32 } %lp13, 0
  %address13 = call ptr @__cxa_begin_catch(ptr %object13)
  %caught13 = load i32, ptr %address13
  call void @__cxa_end_catch()
  br label %checked13
checked13:
  %thrown13 = phi i32 [ 0, %case13 ], [ %caught13, %pad13 ]
  %ok13 = icmp eq i32 %thrown13, 1500
  call void @check(i1 %ok13, ptr @name13)
  br label %case14
case14:
  invoke void @escaped(i32 2) to label %checked14 unwind label %pad14
pad14:
  %lp14 = landingpad { ptr, i32 } catch ptr null
  %object14 = extractvalue { ptr, i32 } %lp14, 0
  %address14 = call ptr @__cxa_begin_catch(ptr %object14)
  %caught14 = load i32, ptr %address14
  call void @__cxa_end_catch()
  br label %checked14
checked14:
  %thrown14 = phi i32 [ 0, %case14 ], [ %caught14, %pad14 ]
  %ok14 = icmp eq i32 %thrown14, 1600
  call void @check(i1 %ok14, ptr @name14)
  br label %jumps
jumps:
  %stayed = call i32 @jump_back(i1 false)
  %no_jump = icmp eq i32 %stayed, 0
  call void @check(i1 %no_jump, ptr @name15)
  %jumped = call i32 @jump_back(i1 true)
  %jump = icmp eq i32 %jumped, 7
  call void @check(i1 %jump, ptr @name16)
  %failures = load i32, ptr @failures
  ret i32 %failures
}
