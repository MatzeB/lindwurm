  $ PATH=${TESTDIR}/..:$PATH

  $ parser_test.py ${TESTDIR}/wrap_flags.ll
  define i32 @arithmetic(i32 %a, i32 %b) {
  v0:
    %add = add nuw nsw i32 %a, %b
    %sub = sub nuw nsw i32 %add, %b
    %mul = mul nsw i32 %sub, %a
    %shl = shl nuw i32 %mul, 3
    %plain = add i32 %shl, 1
    ret i32 %plain
  }
  define i32 @truncate(i64 %a) {
  v0:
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
  v0:
    %a = getelementptr inbounds nuw i8, ptr %p, i64 1
    %b = getelementptr nusw nuw i8, ptr %a, i64 1
    %c = getelementptr nuw i8, ptr %b, i64 1
    %d = getelementptr nusw i8, ptr %c, i64 1
    %e = getelementptr inbounds i8, ptr %d, i64 1
    ret ptr %e
  }

The flags belong to add, sub, mul, shl and trunc only.

  $ check() { printf '%s\n' "define i32 @f(i32 %a, i64 %b) {" "  %x = $1" "  ret i32 %x" "}" | parser_test.py; }
  $ check 'xor nsw i32 %a, 1'
  line 2: nuw and nsw do not apply to xor
  [1]
  $ check 'udiv nuw i32 %a, 1'
  line 2: nuw and nsw do not apply to udiv
  [1]
  $ check 'zext nuw i32 %a to i64'
  line 2: nuw and nsw do not apply to zext
  [1]
