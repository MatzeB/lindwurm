  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/misc_instructions.ll
  %pair = type { i32, [2 x i8] }
  define i8 @extract(%pair %agg, [3 x { i16, ptr }] %array) {
  0:
    %first = extractvalue %pair %agg, 0
    %byte = extractvalue %pair %agg, 1, 1
    %whole = extractvalue %pair %agg, 1
    %pointer = extractvalue [3 x { i16, ptr }] %array, 2, 1
    %noted = extractvalue %pair %agg, 0, !note !0
    ret i8 %byte
  }
  define %pair @insert(%pair %agg, i32 %x, i8 %b) {
  0:
    %a = insertvalue %pair %agg, i32 %x, 0
    %c = insertvalue %pair %a, i8 %b, 1, 0
    %d = insertvalue %pair %c, [2 x i8] zeroinitializer, 1, !note !0
    %built = insertvalue { i32, ptr } poison, i32 %x, 0
    ret %pair %d
  }
  define i32 @frozen(i32 %x, ptr %p, <2 x i1> %mask) {
  0:
    %a = freeze i32 %x
    %b = freeze ptr %p
    %c = freeze <2 x i1> %mask
    %d = freeze i32 poison
    %sum = add i32 %a, %d
    ret i32 %sum
  }
  define i32 @variadic(ptr %list, ...) {
  0:
    %int = va_arg ptr %list, i32
    %pointer = va_arg ptr %list, ptr
    %double = va_arg ptr %list, double
    ret i32 %int
  }
  define i64 @address(ptr %p, <2 x ptr> %ps) {
  0:
    %address = ptrtoaddr ptr %p to i64
    %addresses = ptrtoaddr <2 x ptr> %ps to <2 x i64>
    ret i64 %address
  }
  declare void @references_undefined_group()
  !0 = !{}

Indices have to lead to a member, of the type that is inserted.

  $ check() { printf '%s\n' "define void @f({ i32, [2 x i8] } %agg, i32 %x) {" "  %r = $1" "  ret void" "}" | python -m llvm_parse.parser; }
  $ check 'extractvalue { i32, [2 x i8] } %agg'
  line 2: extractvalue needs an aggregate and an index
  [1]
  $ check 'extractvalue { i32, [2 x i8] } %agg, 2'
  line 2: extractvalue needs an aggregate and valid indices
  [1]
  $ check 'extractvalue { i32, [2 x i8] } %agg, 1, 2'
  line 2: extractvalue needs an aggregate and valid indices
  [1]
  $ check 'extractvalue { i32, [2 x i8] } %agg, 0, 0'
  line 2: extractvalue needs an aggregate and valid indices
  [1]
  $ check 'extractvalue i32 %x, 0'
  line 2: extractvalue needs an aggregate and valid indices
  [1]
  $ check 'insertvalue { i32, [2 x i8] } %agg, i32 %x, 1'
  line 2: Inserted value is a 'i32', the member a '[2 x i8]'
  [1]
  $ check 'va_arg ptr null, void'
  line 3: Invalid argument type for va_arg
  line 3: Instructions returning void cannot have a name
  [1]
