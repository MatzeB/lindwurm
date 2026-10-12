  $ PATH=${TESTDIR}/../..:$PATH

Every LLVM module among the tests prints the same after parsing it again. The
list guards against a glob that silently finds (almost) nothing; the loop
prints only what fails.

  $ find ${TESTDIR}/.. -path '*/unit' -prune -o -name '*.ll' -print | sort > modules
  $ test "$(wc -l < modules)" -ge 20 && echo enough modules
  enough modules

  $ while read -r module; do
  >     name="$(basename "$module" .ll)"
  >     parser_test.py "$module" > "${name}_parse1.ll" || echo "$name: parse failed"
  >     parser_test.py "${name}_parse1.ll" > "${name}_parse2.ll" ||
  >         echo "$name: reparse failed"
  >     diff -u "${name}_parse1.ll" "${name}_parse2.ll" || echo "$name: differs"
  > done < modules
