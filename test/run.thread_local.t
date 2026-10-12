A shared library reaches its thread-local variables with general and local
dynamic and initial exec, the executable its own with local exec and the
library's with initial exec. A second thread starts with the initial values
and keeps its changes to itself.

  $ [ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] && command -v cc > /dev/null || exit 80
  $ PATH=${TESTDIR}/..:$PATH
  $ cg_test.py -o lib.s ${TESTDIR}/thread_local_lib.ll
  $ cg_test.py -o check.s ${TESTDIR}/thread_local_check.ll
  $ cc -w -shared -o libthread_local.so lib.s 2> /dev/null
  $ cc -w -o thread_local check.s ./libthread_local.so 2> /dev/null
  $ ./thread_local
  thread-local: OK
