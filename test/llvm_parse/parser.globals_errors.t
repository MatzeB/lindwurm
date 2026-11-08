Everything the parser rejects about a global variable.

  $ export PYTHONPATH=${TESTDIR}/../..
  $ check() { printf '%s\n' "$@" | python -m llvm_parse.parser; }

Initializers are checked against the type of the global.

  $ check '@g = global ptr 0'
  line 1: Integer constant must have integer type
  [1]

  $ check '@g = global i32 null'
  line 1: Null must be a pointer type
  [1]

  $ check '@g = global i32 true'
  line 1: Constant expression type mismatch
  [1]

  $ check '@g = global i32 1.0'
  line 1: Floating-point constant invalid for type
  [1]

  $ check '@g = global float 1'
  line 1: Integer constant must have integer type
  [1]

  $ check '@g = global i32 none'
  line 1: Invalid type for none constant
  [1]

  $ check '@g = global [2 x i8] c"abcd"'
  line 1: Constant expression type mismatch
  [1]

  $ check '@g = global [2 x i32] [i32 1]'
  line 1: Constant expression type mismatch
  [1]

  $ check '@g = global [2 x i32] [i32 1, i64 2]'
  line 1: Array element #1 differs in type from the first
  [1]

  $ check '@g = global [1 x i32] []'
  line 1: Invalid empty array initializer
  [1]

  $ check '@g = global { i32 } { i64 1 }'
  line 1: Element 0 of struct initializer doesn't match
  [1]

  $ check '@g = global { i32 } { i32 1, i32 2 }'
  line 1: Initializer with struct type has wrong # elements
  [1]

  $ check '@g = global { i32 } <{ i32 1 }>'
  line 1: Packed'ness of initializer and type don't match
  [1]

  $ check '@g = global i32 { i32 1 }'
  line 1: Constant expression type mismatch
  [1]

  $ check '@g = global <2 x i32> <i32 1>'
  line 1: Constant expression type mismatch
  [1]

  $ check '@g = global <2 x i32> <>'
  line 1: Constant vector must not be empty
  [1]

  $ check '@g = global i32 splat (i32 1)'
  line 1: Vector constant must have vector type
  [1]

  $ check '@g = global void () undef'
  line 1: Invalid type for undef constant
  line 1: Invalid type for global variable
  [1]

  $ check '@g = global i32 %local'
  line 1: Invalid use of function-local name '%local'
  [1]

Floating point literals have to fit the type, and its spelling.

  $ check '@g = global float 1.0e+100'
  line 1: Floating-point constant overflowed type
  [1]

  $ check '@g = global float 0x3FB999999999999A'
  line 1: Floating-point constant invalid for type
  [1]

  $ check '@g = global x86_fp80 0x3FF0000000000000'
  line 1: Floating-point constant invalid for type
  [1]

  $ check '@g = global double 0xK3FFF8000000000000000'
  line 1: Floating-point constant '0xK3FFF8000000000000000' does not have this type
  [1]

  $ check '@g = global double f0x3F800000'
  line 1: Float hex literal has incorrect number of bits
  [1]

  $ check '@g = global ppc_fp128 0x3FF0000000000000'
  line 1: Floating-point constant invalid for type
  [1]

Constant expressions: only a few operations are left, and their operands
are checked.

  $ check '@a = global i32 0' '@g = global i64 mul (i64 ptrtoint (ptr @a to i64), i64 2)'
  line 2: mul constexprs are no longer supported
  [1]

  $ check '@a = global i32 0' '@g = global i32 ptrtoint (ptr @a to i64)'
  line 2: Constant expression type mismatch
  [1]

  $ check '@g = global i64 trunc (i32 1 to i64)'
  line 1: Invalid trunc between these types
  [1]

  $ check '@g = global i64 add (i64 1, i32 2)'
  line 1: Operands of constexpr must have same type
  [1]

  $ check '@g = global float add (float 1.0, float 2.0)'
  line 1: Constexpr requires integer or integer vector operands
  [1]

  $ check '@a = global i32 0' '@g = global ptr getelementptr (i32, i32 1, i64 0)'
  line 2: Base of getelementptr must be a pointer
  [1]

  $ check '@a = global { i32 } zeroinitializer' '@g = global ptr getelementptr ({ i32 }, ptr @a, i32 0, i32 1)'
  line 2: Invalid getelementptr indices
  [1]

  $ check '@a = global i32 0' '@g = global ptr getelementptr inrange(4, 4) (i32, ptr @a, i64 0)'
  line 2: Expected end to be larger than start
  [1]

  $ check '@g = global i32 extractelement (<2 x i32> zeroinitializer, float 0.0)'
  line 1: Invalid extractelement operands
  [1]

  $ check '@g = global ptr ptrauth (ptr null, i64 1)'
  line 1: Constant ptrauth key must be i32 constant
  [1]

Types

  $ check '@g = global [2 x void] zeroinitializer'
  line 1: Invalid array element type
  [1]

  $ check '@g = global <0 x i32> zeroinitializer'
  line 1: Zero element vector is illegal
  [1]

  $ check '@g = global <2 x [2 x i8]> zeroinitializer'
  line 1: Invalid vector element type
  [1]

  $ check '@g = global <vscale x 2 x i32> zeroinitializer'
  line 1: Global variable definition must have a sized type
  [1]

  $ check '@g = global label undef'
  line 1: Invalid type for undef constant
  line 1: Invalid type for global variable
  [1]

  $ check '@g = global %missing zeroinitializer'
  line 1: Invalid type for null constant
  line 1: Global variable definition must have a sized type
  line 1: Use of undefined type named '%missing'
  [1]

  $ check '%T = type opaque' '@g = global %T zeroinitializer'
  line 2: Invalid type for null constant
  line 2: Global variable definition must have a sized type
  [1]

Target extension types have a zero value or may be the type of a global only
where LLVM's table of them says so; an unknown one has neither.

  $ check '@g = global target("spirv.Image") zeroinitializer'
  line 1: Invalid type for null constant
  [1]

  $ check '@g = external global target("unknown")'
  line 1: Global variable has illegal target extension type
  [1]

  $ check '@g = external global [2 x { i32, target("aarch64.svcount") }]'
  line 1: Global variable has illegal target extension type
  [1]

  $ check '%T = type { i32 }' '%T = type { i64 }'
  line 2: Redefinition of type '%T'
  [1]

  $ check '@g = external global %T' '%T = type i32'
  line 2: Forward references to non-struct type '%T'
  [1]

Global properties

  $ check '@g = global i32 0, align 3'
  line 1: Alignment is not a power of two
  [1]

  $ check '@g = global i32 0, code_model "huge"'
  line 1: Invalid code model "huge"
  [1]

  $ check '@g = global i32 0, comdat($nowhere)'
  Use of undefined comdat '$nowhere'
  [1]

  $ check '@0 = global i32 0, comdat'
  line 1: Comdat cannot be unnamed
  [1]

  $ check '@g = global i32 0, frobnicate'
  line 1: Unknown global variable property 'frobnicate'
  [1]

  $ check '@g = global i32 0, !dbg !9'
  line 2: Use of undefined metadata '!9'
  [1]

  $ check '@g = private hidden global i32 0'
  line 1: Symbol with local linkage must have default visibility
  [1]

  $ check '@g = thread_local(bogus) global i32 0'
  line 1: Expected localdynamic, initialexec or localexec, got 'bogus'
  [1]

  $ check '$c = comdat any' '$c = comdat any'
  line 2: Redefinition of comdat '$c'
  [1]

  $ check '$c = comdat sometimes'
  line 1: Expected comdat selection kind, got 'sometimes'
  [1]

  $ check 'attributes #0 = { }'
  line 1: Attribute group has no attributes
  [1]

References between globals

  $ check '@g = global i32 0' '@g = global i32 1'
  line 2: Redefinition of global '@g'
  [1]

  $ check '@g = global ptr @missing'
  Referenced globals without definition: @missing
  [1]

  $ check '@g = global ptr @7'
  Referenced globals without definition: @7
  [1]

  $ check '@1 = global i32 0' '@0 = global i32 1'
  line 2: Variable expected to be numbered '@2' or greater
  [1]

  $ check '@a = addrspace(1) global i32 0' '@g = global ptr @a'
  line 2: '@a' is not in the address space of the expected type
  [1]

  $ check '@g = global ptr @a' '@a = addrspace(1) global i32 0'
  line 2: Forward reference and definition of global have different types
  [1]

  $ check '@g = global ptr blockaddress(@f, %nowhere)' 'define void @f() {' '  ret void' '}'
  line 1: Referenced value %nowhere is not a basic block
  [1]

  $ check '@g = global ptr blockaddress(@missing, %bb)' 'declare void @missing()'
  line 1: Expected function name in blockaddress
  [1]

  $ check '@a = global i32 0' '@g = global ptr dso_local_equivalent @a'
  line 2: Expected a function, alias to function, or ifunc in dso_local_equivalent
  [1]

Aliases and ifuncs

  $ check '@a = global i32 0' '@g = common alias i32, ptr @a'
  line 2: Invalid linkage type for alias
  [1]

  $ check '@g = alias i32, i32 0'
  line 1: An alias or ifunc must have pointer type
  [1]

  $ check '@r = global i32 0' '@g = thread_local ifunc void (), ptr @r'
  line 2: An ifunc cannot be thread_local
  [1]
