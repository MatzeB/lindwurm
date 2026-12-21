Keep: the output does not depend on hash order (doc/determinism.md).
LLPARSE_HASH_SEED gives every identity hash another seeded order, and
PYTHONHASHSEED that of strings; each seed must print what the plain run
prints. lsr_exit_order.ll exits a loop from two blocks, whose order ranked
the terms of strength reduction's formulas.

  $ PATH=${TESTDIR}/../..:${TESTDIR}/../../scripts:$PATH
  $ lsr() { cg_test.py -d llvm_transform.strength_reduction --stop-after x86.strength_reduction.x86_strength_reduce ${TESTDIR}/lsr_exit_order.ll; }
  $ PYTHONHASHSEED=0 lsr > plain.out
  $ for seed in 1 2 3 4 5 6; do LLPARSE_HASH_SEED=$seed PYTHONHASHSEED=$seed lsr | cmp plain.out - || echo "seed $seed differs"; done
  $ grep -A3 '^LSR two_exits' plain.out
  LSR two_exits %loop:
  cost 1 instruction 2 regs, with addrec cost 1, plus 5 setup cost
  icmp_zero (last): reg({((-1 * %m + %n) umin %n),+,-1})
  basic (empty): reg(%m)

The whole pipeline, to assembly:

  $ for seed in 0 1 2; do LLPARSE_HASH_SEED=$seed PYTHONHASHSEED=$seed cg_test.py ${TESTDIR}/lsr_exit_order.ll > seed$seed.s; done
  $ cmp seed0.s seed1.s && cmp seed0.s seed2.s

scripts/determinism_check.py does the same for many inputs. It compares bytes:
the assembly of this one is not UTF-8.

  $ determinism_check.py --seeds 1 ${TESTDIR}/../x86/emit/assembly_bytes.ll
  0 of 1 inputs differ under 1 seeds
