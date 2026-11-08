  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/address_spaces.ll
  target datalayout = "e-P1-G2-A3"
  @variable = global i32 0
  @symbolic = addrspace(2) global ptr addrspace(1) @callee
  @elsewhere = addrspace(4) global i32 0
  @function_pointer = global ptr addrspace(1) @callee
  declare void @callee()
  define ptr addrspace(3) @caller(ptr addrspace(1) %fp) {
  0:
    %local = alloca i32, addrspace(3)
    %explicit = alloca i32, addrspace(3)
    %plain = alloca i32
    call void @callee()
    call void %fp()
    store ptr @variable, ptr addrspace(3) %local
    store ptr addrspace(2) @symbolic, ptr %plain
    %sum = call i32 @llvm.umax.i32(i32 1, i32 2)
    ret ptr addrspace(3) %local
  }
  define void @in_data_space() addrspace(0) {
  0:
    call addrspace(0) void @in_data_space()
    ret void
  }
  declare i32 @llvm.umax.i32(i32, i32)

  $ check() { printf '%s\n' 'target datalayout = "P1"' "$@" | python -m llvm_parse.parser; }
  $ check 'declare void @f()' '@p = global ptr @f'
  line 3: '@f' is not in the address space of the expected type
  [1]
  $ check 'declare void @f()' 'define void @g() {' '  call addrspace(0) void @f()' '  ret void' '}'
  line 4: '@f' is not in the address space of the expected type
  [1]
