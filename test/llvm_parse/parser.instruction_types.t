  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/instruction_types.ll
  define <4 x i1> @vector_compare(<4 x i32> %a, <4 x i32> %b, <4 x float> %f) {
  0:
    %less = icmp slt <4 x i32> %a, %b
    %ordered = fcmp ord <4 x float> %f, %f
    %both = and <4 x i1> %less, %ordered
    %picked = select <4 x i1> %both, <4 x i32> %a, <4 x i32> %b
    %again = icmp eq <4 x i32> %picked, %b
    ret <4 x i1> %again
  }
  define <2 x ptr> @vector_gep(ptr %p, <2 x ptr> %ps, <2 x i64> %is) {
  0:
    %from_indices = getelementptr i32, ptr %p, <2 x i64> %is
    %from_base = getelementptr i8, <2 x ptr> %from_indices, i64 1
    %both = getelementptr inbounds i16, <2 x ptr> %ps, <2 x i64> <i64 1, i64 2>
    %first = extractelement <2 x ptr> %both, i32 0
    %res = insertelement <2 x ptr> %from_base, ptr %first, i32 1
    ret <2 x ptr> %res
  }
  define ptr @scalable_element(ptr %p) {
  0:
    %q = getelementptr <vscale x 2 x i32>, ptr %p, i64 1
    ret ptr %q
  }
  define i1 @fcmp_constants(float %f) {
  0:
    %always = fcmp true float %f, 1.000000e+00
    %never = fcmp false float %f, 1.000000e+00
    %unordered_less = fcmp ult float %f, 2.000000e+00
    %a = and i1 %always, %never
    %res = or i1 %a, %unordered_less
    ret i1 %res
  }
  define void @negative_label() {
  0:
    br label %-3
  
  -3:
    br label %-N-
  
  -N-:
    br label %"1st"
  
  "1st":
    ret void
  }
  @scalar = global i128 bitcast (<2 x i64> <i64 1, i64 2> to i128)
  @vector = global <4 x i32> bitcast (i128 5 to <4 x i32>)

A value has the type of its definition, whatever is written in front of a use,
and a forward reference is checked once the definition is known.

  $ check() { printf '%s\n' "define void @f(i32 %a, <2 x i32> %v, float %x) {" "$@" "  ret void" "}" | python -m llvm_parse.parser; }
  $ check '  %b = add i64 %a, 1'
  line 2: '%a' defined with type 'i32' but expected 'i64'
  [1]
  $ check '  %c = icmp eq <2 x i32> %v, %v' '  %d = and i1 %c, true'
  line 3: '%c' defined with type '<2 x i1>' but expected 'i1'
  [1]
  $ check '  %b = add i32 %later, 1' '  %later = add i64 1, 2'
  line 6: '%later' defined with type 'i64' but expected 'i32'
  [1]
  $ check '  %c = icmp true i32 %a, %a'
  line 2: Expected an integer predicate, got 'true'
  [1]
  $ check '  %c = icmp oeq i32 %a, %a'
  line 2: Expected an integer predicate, got 'oeq'
  [1]
  $ check '  %c = fcmp slt float %x, %x'
  line 2: Expected a floating point predicate, got 'slt'
  [1]
  $ check '  %g = getelementptr i8, ptr null, <2 x i64> zeroinitializer' '  %h = getelementptr i8, ptr %g, i64 1'
  line 3: '%g' defined with type '<2 x ptr>' but expected 'ptr'
  [1]
