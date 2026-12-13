The steps of shuffle plans (x86/isel/shuffle_plan.py) in XMM, YMM and ZMM
registers, with and without the features they need: each function of
shuffle_steps.ll on vectors of labelled bytes against the bytes its mask
names. The assembly is shuffle_steps_asm.mi. Runs where the CPU has AVX-512
with BW, VL and VBMI.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --check-regalloc ${TESTDIR}/shuffle_steps.ll -o steps.s
  $ cg_test.py --check-regalloc ${TESTDIR}/shuffle_steps_check.ll -o check.s
  $ cc -w steps.s check.s -o steps
  $ if grep -qw avx512_vbmi /proc/cpuinfo && grep -qw avx512vl /proc/cpuinfo && grep -qw avx512bw /proc/cpuinfo; then ./steps; fi

A shuffle that reads one vector twice loads it once.

  $ sed -n '/^dwords_twice_256_v3:/,/retq/p' steps.s | grep -c '(%rsi)'
  1
