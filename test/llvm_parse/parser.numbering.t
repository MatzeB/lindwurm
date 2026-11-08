  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/numbering.ll
  declare i32 @callee(i32)
  define i32 @named_arguments(i32 %a, ptr %p) {
  0:
    %1 = add i32 %a, 1
    %2 = load i32, ptr %p
    %3 = mul i32 %1, %2
    ret i32 %3
  }
  define i32 @unnamed_arguments(i32 %0, i32 %1) {
  2:
    %3 = add i32 %0, %1
    br label %4
  
  4:
    %5 = phi i32 [%3, %2], [%6, %4]
    %6 = add i32 %5, 1
    %done = icmp eq i32 %6, 10
    br i1 %done, label %7, label %4
  
  7:
    ret i32 %6
  }
  define i32 @implicit(ptr %p) {
  0:
    %1 = call i32 @callee(i32 1)
    %2 = load i32, ptr %p
    %3 = add i32 %1, %2
    ret i32 %3
  }
  define i32 @gaps(i32 %a) {
  0:
    %1 = add i32 %a, 1
    br label %2
  
  2:
    %3 = mul i32 %1, %1
    ret i32 %3
  }
  define void @mixed(i32 %x, i32 %0) {
  entry:
    %y = add i32 %x, %0
    %1 = sub i32 %y, %0
    store i32 %1, ptr null
    ret void
  }

A number has to be at least the next one, and only results have names.

  $ check() { printf '%s\n' "declare void @g()" "define void @f(i32 %a) {" "$@" "  ret void" "}" | python -m llvm_parse.parser; }
  $ check '  %0 = add i32 %a, 1'
  line 4: Bad value number. Expected %1 or greater, got 0
  [1]
  $ check '  %1 = add i32 %a, 1' '  %1 = add i32 %a, 2'
  line 5: Bad value number. Expected %2 or greater, got 1
  [1]
  $ check '  %x = call void @g()'
  line 4: Instructions returning void cannot have a name
  [1]
  $ check '  %1 = add i32 %a, %7'
  line 6: No definition for value %7
  [1]
