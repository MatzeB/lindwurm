  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/../inputs/unreachable.ll
  declare void @abort()
  define i32 @checked(i32 %a) {
  entry:
    %bad = icmp slt i32 %a, 0
    br i1 %bad, label %dead, label %live
  
  dead:
    call void @abort()
    unreachable
  
  live:
    ret i32 %a
  }
  define void @never() {
  0:
    unreachable
  }
  declare i32 @next(i32)
  define i32 @pressure(i32 %a, i32 %b, i32 %c) {
  entry:
    %x = call i32 @next(i32 %a)
    %bad = icmp eq i32 %x, 0
    br i1 %bad, label %dead, label %loop
  
  dead:
    call void @abort()
    unreachable
  
  loop:
    %i = phi i32 [%x, %entry], [%n, %loop]
    %n = call i32 @next(i32 %i)
    %sum = add i32 %n, %b
    %done = icmp eq i32 %sum, %c
    br i1 %done, label %exit, label %loop
  
  exit:
    ret i32 %sum
  }

It is a terminator: whatever follows starts a new block.

  $ printf '%s\n' 'define void @f() {' '  unreachable' '  ret void' '}' | python -m llvm_parse.parser
  define void @f() {
  0:
    unreachable
  
  1:
    ret void
  }

It takes no operands.

  $ printf '%s\n' 'define void @f() {' '  unreachable void' '}' | python -m llvm_parse.parser
  line 2: Expected instruction, got 'void'
  [1]
