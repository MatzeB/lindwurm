  $ export PATH="${TESTDIR}/../../..:$PATH"
  $ sed 's/+rdpid/-rdpid/; s/+rdpru/-rdpru/' "$TESTDIR/x86_counters.ll" > unsupported.ll
  $ if cg_test.py --function=pid unsupported.ll > /dev/null 2> error; then exit 1; fi
  $ grep '^ValueError: llvm.x86.rdpid requires the rdpid target feature' error
  ValueError: llvm.x86.rdpid requires the rdpid target feature
  $ if cg_test.py --function=pru unsupported.ll > /dev/null 2> error; then exit 1; fi
  $ grep '^ValueError: llvm.x86.rdpru requires the rdpru target feature' error
  ValueError: llvm.x86.rdpru requires the rdpru target feature
