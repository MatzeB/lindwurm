A boolean truncated from a wider integer has only bit 0 defined: a branch
or select on it tests that bit (`_zero_or_one()` in x86/isel/__init__.py);
a compare's boolean is 0 or 1 and needs nothing.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ cg_test.py ${TESTDIR}/truncated_boolean.ll | grep -E 'test|cmp'
  \ttestb\t$1, %dil (esc)
  \ttestb\t$1, %dil (esc)
  \tcmpl\t%esi, %edi (esc)
