Exceptions thrown from calls that share entries of the call-site table, from
a call between two such calls that has no landing pad, and through landing
pads that only jump on (doc/x86_unwind.md, "Call sites"). It needs a C++
runtime to link with and runs on x86-64 Linux only. A failed check prints
its name.

  $ PATH=${TESTDIR}/../../..:$PATH

  $ if [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v clang++ > /dev/null; then
  >   cg_test.py -o sites.s ${TESTDIR}/call_sites.ll &&
  >   cg_test.py -o check.s ${TESTDIR}/call_sites_check.ll &&
  >   clang++ -w -o sites sites.s check.s 2> /dev/null &&
  >   ./sites
  > fi
