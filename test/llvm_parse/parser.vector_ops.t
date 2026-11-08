  $ export PYTHONPATH=${TESTDIR}/../..

  $ python -m llvm_parse.parser ${TESTDIR}/vector_ops.ll
  define i32 @extract(<4 x i32> %v, i64 %i) {
  0:
    %first = extractelement <4 x i32> %v, i32 0
    %variable = extractelement <4 x i32> %v, i64 %i
    %sum = add i32 %first, %variable
    ret i32 %sum
  }
  define <4 x float> @insert(<4 x float> %v, float %f, i8 %i) {
  0:
    %a = insertelement <4 x float> %v, float %f, i32 3
    %b = insertelement <4 x float> %a, float 1.000000e+00, i8 %i
    %c = insertelement <4 x float> poison, float %f, i64 0
    %sum = fadd <4 x float> %b, %c
    ret <4 x float> %sum
  }
  define <2 x ptr> @pointers(<2 x ptr> %v, ptr %p) {
  0:
    %res = insertelement <2 x ptr> %v, ptr %p, i32 1
    ret <2 x ptr> %res
  }
  define <8 x i32> @shuffle(<4 x i32> %a, <4 x i32> %b) {
  0:
    %reversed = shufflevector <4 x i32> %a, <4 x i32> poison, <4 x i32> <i32 3, i32 2, i32 1, i32 0>
    %mixed = shufflevector <4 x i32> %reversed, <4 x i32> %b, <4 x i32> <i32 0, i32 5, i32 poison, i32 7>
    %narrow = shufflevector <4 x i32> %mixed, <4 x i32> %b, <2 x i32> <i32 1, i32 6>
    %splat = shufflevector <4 x i32> %mixed, <4 x i32> poison, <4 x i32> zeroinitializer
    %anything = shufflevector <4 x i32> %a, <4 x i32> %b, <4 x i32> poison
    %wide = shufflevector <4 x i32> %splat, <4 x i32> %anything, <8 x i32> <i32 0, i32 1, i32 2, i32 3, i32 4, i32 5, i32 6, i32 7>
    ret <8 x i32> %wide
  }
  define <vscale x 4 x i32> @scalable(<vscale x 4 x i32> %v, i32 %x) {
  0:
    %first = insertelement <vscale x 4 x i32> poison, i32 %x, i64 0
    %splat = shufflevector <vscale x 4 x i32> %first, <vscale x 4 x i32> poison, <vscale x 4 x i32> zeroinitializer
    %element = extractelement <vscale x 4 x i32> %splat, i32 1
    %res = insertelement <vscale x 4 x i32> %v, i32 %element, i32 0
    ret <vscale x 4 x i32> %res
  }
  define i32 @with_metadata(<4 x i32> %v) {
  0:
    %res = extractelement <4 x i32> %v, i32 2, !note !0
    ret i32 %res
  }
  !0 = !{}

The operands have to fit each other, and a mask has to be a constant that picks
elements the two inputs have.

  $ check() { printf '%s\n' "define void @f(<4 x i32> %v, <2 x i32> %w, i32 %a, float %f) {" "  %x = $1" "  ret void" "}" | python -m llvm_parse.parser; }
  $ check 'extractelement i32 %a, i32 0'
  line 2: Invalid extractelement operands
  [1]
  $ check 'extractelement <4 x i32> %v, float %f'
  line 2: Invalid extractelement operands
  [1]
  $ check 'extractelement <4 x i32> %v'
  line 3: Expected 2 operands to extractelement
  [1]
  $ check 'insertelement <4 x i32> %v, float %f, i32 0'
  line 2: Invalid insertelement operands
  [1]
  $ check 'insertelement <4 x i32> %v, i32 %a, float %f'
  line 2: Invalid insertelement operands
  [1]
  $ check 'shufflevector <4 x i32> %v, <2 x i32> %w, <4 x i32> zeroinitializer'
  line 2: Invalid shufflevector operands
  [1]
  $ check 'shufflevector <4 x i32> %v, <4 x i32> %v, <4 x i32> %v'
  line 2: Invalid shufflevector operands
  [1]
  $ check 'shufflevector <4 x i32> %v, <4 x i32> %v, <2 x i32> <i32 0, i32 8>'
  line 2: Invalid shufflevector operands
  [1]
  $ check 'shufflevector <4 x i32> %v, <4 x i32> %v, <2 x i64> zeroinitializer'
  line 2: Invalid shufflevector operands
  [1]
