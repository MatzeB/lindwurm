  $ PATH=${TESTDIR}/../..:$PATH

  $ parser_test.py ${TESTDIR}/instruction_flags.ll
  define i32 @arithmetic(i32 %a, i32 %b) {
  0:
    %add = add nuw nsw i32 %a, %b
    %sub = sub nuw nsw i32 %add, %b
    %mul = mul nsw i32 %sub, %a
    %shl = shl nuw i32 %mul, 3
    %plain = add i32 %shl, 1
    ret i32 %plain
  }
  define i32 @truncate(i64 %a) {
  0:
    %both = trunc nuw nsw i64 %a to i32
    %signed = trunc nsw i64 %a to i32
    %unsigned = trunc nuw i64 %a to i32
    %plain = trunc i64 %a to i32
    %x = add i32 %both, %signed
    %y = add i32 %unsigned, %plain
    %z = add i32 %x, %y
    ret i32 %z
  }
  define ptr @address(ptr %p) {
  0:
    %a = getelementptr inbounds nuw i8, ptr %p, i64 1
    %b = getelementptr nusw nuw i8, ptr %a, i64 1
    %c = getelementptr nuw i8, ptr %b, i64 1
    %d = getelementptr nusw i8, ptr %c, i64 1
    %e = getelementptr inbounds i8, ptr %d, i64 1
    ret ptr %e
  }
  define i32 @exact(i32 %a, i32 %b) {
  0:
    %udiv = udiv exact i32 %a, %b
    %sdiv = sdiv exact i32 %udiv, %b
    %lshr = lshr exact i32 %sdiv, 2
    %ashr = ashr exact i32 %lshr, 1
    %plain = udiv i32 %ashr, %b
    ret i32 %plain
  }
  define i32 @disjoint(i32 %a, i32 %b) {
  0:
    %or = or disjoint i32 %a, %b
    %plain = or i32 %or, 1
    ret i32 %plain
  }
  define float @nonnegative(i32 %a) {
  0:
    %wide = zext nneg i32 %a to i64
    %plain = zext i32 %a to i64
    %sum = add i64 %wide, %plain
    %float = uitofp nneg i64 %sum to float
    ret float %float
  }
  define ptr addrspace(1) @nonnull(ptr %p) {
  0:
    %cast = addrspacecast nonnull ptr %p to ptr addrspace(1)
    ret ptr addrspace(1) %cast
  }
  define i1 @samesign(i32 %a, i32 %b) {
  0:
    %less = icmp samesign ult i32 %a, %b
    %equal = icmp eq i32 %a, %b
    %both = or i1 %less, %equal
    ret i1 %both
  }
  declare float @sqrtf(float)
  declare { float, float } @pair(float)
  declare <2 x double> @vector(<2 x double>)
  define float @fast_math(float %a, float %b, i32 %i, i1 %c) {
  entry:
    %neg = fneg float %a
    %neg_fast = fneg fast float %a
    %add = fadd nnan ninf float %neg, %neg_fast
    %sub = fsub nsz float %add, %b
    %mul = fmul arcp contract float %sub, %b
    %div = fdiv reassoc afn float %mul, %b
    %rem = frem fast float %div, %b
    %cmp = fcmp nnan olt float %rem, %b
    %plain_cmp = fcmp oeq float %rem, %b
    %signed = sitofp nnan i32 %i to float
    %unsigned = uitofp ninf nneg i32 %i to float
    %wide = fpext nsz float %signed to double
    %narrow = fptrunc fast double %wide to float
    %sel = select nnan i1 %cmp, float %narrow, float %unsigned
    %plain_sel = select i1 %plain_cmp, float %sel, float %a
    %root = call fast float @sqrtf(float %plain_sel)
    %tail = tail call nnan nsz float @sqrtf(float %root)
    %two = call ninf { float, float } @pair(float %tail)
    %vec = call contract <2 x double> @vector(<2 x double> zeroinitializer)
    br i1 %c, label %join, label %other
  
  other:
    br label %join
  
  join:
    %phi = phi fast float [%tail, %entry], [%a, %other]
    %plain_phi = phi i32 [%i, %entry], [0, %other]
    ret float %phi
  }

Each flag belongs to a few instructions only.

  $ check() { printf '%s\n' "define void @f(i32 %a, i64 %b) {" "  %x = $1" "  ret void" "}" | parser_test.py; }
  $ check 'xor nsw i32 %a, 1'
  line 2: nsw does not apply to xor
  [1]
  $ check 'udiv nuw i32 %a, 1'
  line 2: nuw does not apply to udiv
  [1]
  $ check 'zext nuw i32 %a to i64'
  line 2: nuw does not apply to zext
  [1]
  $ check 'add exact i32 %a, 1'
  line 2: exact does not apply to add
  [1]
  $ check 'and disjoint i32 %a, 1'
  line 2: disjoint does not apply to and
  [1]
  $ check 'sext nneg i32 %a to i64'
  line 2: nneg does not apply to sext
  [1]
  $ check 'trunc nneg i64 %b to i32'
  line 2: nneg does not apply to trunc
  [1]
  $ check 'fcmp samesign oeq float 1.0, 2.0'
  line 2: samesign does not apply to fcmp
  [1]
  $ check 'add nuw samesign nsw i32 %a, 1'
  line 2: samesign does not apply to add
  [1]
  $ check 'add fast i32 %a, 1'
  line 2: fast does not apply to add
  [1]
  $ check 'fadd nsw float 1.0, 2.0'
  line 2: nsw does not apply to fadd
  [1]
  $ check 'fptosi nnan float 1.0 to i32'
  line 2: nnan does not apply to fptosi
  [1]

A phi, select or call takes fast-math flags only if its result is made of
floating point values.

  $ check 'select fast i1 true, i32 %a, i32 1'
  line 2: Fast-math-flags specified for select without floating-point scalar or vector return type
  [1]
  $ check 'call nnan i32 @g()' 2>&1 | head -1
  line 2: Fast-math-flags specified for call without floating-point scalar or vector return type
  $ check 'phi fast i32 [ %a, %0 ], [ 1, %0 ]' 2>&1 | head -1
  line 2: Fast-math-flags specified for phi without floating-point scalar or vector return type
