The fixed probe touches each step, leaves the tail to ordinary frame
accesses and describes the probe loop's CFA. Dynamic probes retain an
RBP-based CFA and cover alignment and outgoing argument adjustments.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/stack_probe.ll"
  $ cg_test.py --check-regalloc "$input" -o probe.s
  $ cg_test.py --reparse-after=all "$input" -o reparsed.s
  $ cmp probe.s reparsed.s
  $ grep -oE 'cfi_def_cfa %(r11|rsp), 36[0-9]+' probe.s
  cfi_def_cfa %r11, 36872
  cfi_def_cfa %rsp, 36912
  $ grep -c 'subq.*\$1024, %rsp' probe.s
  2
  $ sed 's/ "probe-stack"="inline-asm"//' "$input" > plain.ll
  $ cg_test.py plain.ll -o plain.s
  $ for symbol in small disabled; do
  >   sed -n "/^${symbol}:/,/^\.size/p" probe.s > probe.fn
  >   sed -n "/^${symbol}:/,/^\.size/p" plain.s > plain.fn
  >   cmp probe.fn plain.fn || exit 1
  > done

Run on a fresh protected stack each time. The signal handler unprotects
only the next page, checks first-touch order, and counts the faults.

  $ if [ "$(uname -s)" = Linux ]; then
  >   cg_test.py "${TESTDIR}/stack_probe_check.ll" -o check.s &&
  >   cc -w probe.s check.s -o check &&
  >   ./check
  > fi
