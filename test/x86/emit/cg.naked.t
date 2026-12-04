Naked functions can leave the return register and the stack entirely to
inline asm. An empty naked function still defines its symbol and section.

  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ cg_test.py "${TESTDIR}/naked.ll" -o naked.s
  $ cg_test.py "${TESTDIR}/naked_check.ll" -o check.s
  $ cc -w -o naked naked.s check.s
  $ ./naked

Check the attribute before running any passes that could drop a forbidden
instruction. LLVM also rejects direct uses of a naked function's arguments.

  $ printf 'define i32 @bad() naked { %%i = add i32 1, 2\n ret i32 %%i\n}\n' > invalid.ll
  $ cg_test.py invalid.ll > diagnostic 2>&1; status=$?; tail -1 diagnostic; echo "$status"
  x86.inline_asm.InlineAsmError: @bad: naked body requires inline asm, ret, or unreachable
  1
  $ printf 'define void @bad(i64 %%x) naked {\n call void asm sideeffect "", "r"(i64 %%x)\n ret void\n}\n' > invalid.ll
  $ cg_test.py invalid.ll > diagnostic 2>&1; status=$?; tail -1 diagnostic; echo "$status"
  x86.inline_asm.InlineAsmError: @bad: cannot use an argument of a naked function
  1
