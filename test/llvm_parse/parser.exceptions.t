  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/exceptions.ll
  declare i32 @__gxx_personality_v0(...)
  declare i32 @__CxxFrameHandler3(...)
  declare void @may_throw()
  declare i32 @returns(i32)
  @typeinfo = external constant ptr
  define i32 @itanium(i32 %x) personality ptr @__gxx_personality_v0 {
  entry:
    invoke void @may_throw()
            to label %next unwind label %cleanup
  
  next:
    %value = invoke fastcc i32 @returns(i32 %x) #0 [ "deopt"(i32 %x) ]
            to label %done unwind label %catch
  
  done:
    ret i32 %value
  
  cleanup:
    %exception = landingpad { ptr, i32 }
            cleanup
    resume { ptr, i32 } %exception
  
  catch:
    %caught = landingpad { ptr, i32 }
            cleanup
            catch ptr @typeinfo
            catch ptr null
            filter [1 x ptr] [ptr @typeinfo]
            filter [0 x ptr] zeroinitializer
    %selector = extractvalue { ptr, i32 } %caught, 1
    ret i32 %selector
  }
  define void @funclets() personality ptr @__CxxFrameHandler3 {
  entry:
    invoke void @may_throw()
            to label %done unwind label %dispatch
  
  dispatch:
    %switch = catchswitch within none [label %handler, label %other] unwind label %cleanup
  
  handler:
    %pad = catchpad within %switch [ptr null, i32 64, ptr null]
    call void @may_throw() [ "funclet"(token %pad) ]
    catchret from %pad to label %done
  
  other:
    %second = catchpad within %switch []
    invoke void @may_throw() [ "funclet"(token %second) ]
            to label %other_done unwind label %nested_dispatch
  
  other_done:
    catchret from %second to label %done
  
  nested_dispatch:
    %nested = catchswitch within %second [label %inner] unwind to caller
  
  inner:
    %inner_pad = catchpad within %nested [ptr null]
    unreachable
  
  cleanup:
    %clean = cleanuppad within none []
    cleanupret from %clean unwind to caller
  
  done:
    ret void
  }
  define i32 @computed_goto(i32 %which) {
  entry:
    %second = icmp eq i32 %which, 1
    %address = select i1 %second, ptr blockaddress(@computed_goto, %one), ptr blockaddress(@computed_goto, %zero)
    indirectbr ptr %address, [label %zero, label %one]
  
  zero:
    ret i32 0
  
  one:
    ret i32 1
  }
  @table = constant [1 x ptr] [ptr blockaddress(@unnamed_blocks, %2)]
  define ptr @unnamed_blocks(i32 %0) {
  1:
    br label %2
  
  2:
    ret ptr blockaddress(@unnamed_blocks, %2)
  }
  define i32 @ret_function_pointer_type_and_empty_phi() {
  entry:
    ret i32 0
  
  unreachable_block:
    %nothing = phi i32 
    ret i32 %nothing
  }
  define void @nowhere(ptr %address) {
  0:
    indirectbr ptr %address, []
  }
  define i32 @asm_goto(i32 %x) {
  entry:
    callbr void asm "jmp ${1:l}", "r,!i"(i32 %x)
            to label %fallthrough [label %indirect]
  
  fallthrough:
    %value = callbr i32 asm "", "={ax},!i,!i"()
            to label %done [label %indirect, label %fallthrough]
  
  indirect:
    ret i32 1
  
  done:
    ret i32 %value
  }
  attributes #0 = { nounwind }

  $ check() { printf '%s\n' "declare void @g()" "define void @f(ptr %p) personality ptr @g {" "$@" "}" | python -m llvm_parse.parser; }
  $ check '  invoke void @g() to label %a' 'a:' '  ret void'
  line 4: Expected 'unwind', got 'a:'
  line 5: Expected 'label', got 'ret'
  line 5: Expected value, got 'void'
  line 7: No definition for value %a
  [1]
  $ check '  %l = landingpad { ptr, i32 }' '  ret void'
  line 4: Landingpad needs a cleanup or at least one clause
  [1]
  $ check '  %l = landingpad { ptr, i32 } catch [1 x ptr] zeroinitializer' '  ret void'
  line 4: A filter clause takes an array, a catch clause anything else
  [1]
  $ check '  indirectbr i32 1, [label %a]' 'a:' '  ret void'
  line 3: Indirectbr address must have pointer type
  [1]
  $ check '  %s = catchswitch within none [] unwind to caller'
  line 3: Catchswitch needs at least one handler
  [1]
