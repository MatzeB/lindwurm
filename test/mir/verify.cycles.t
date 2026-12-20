Before scheduling, the order of a block means nothing, and no operation may
depend on itself through its operands, by data, by state or both
(doc/mir_verify.md, "Dependency cycles"). Block arguments take what comes
over an edge, so a loop's back edge and the values it carries are none.

  $ PATH=${TESTDIR}/../..:$PATH
  $ cg_test.py -o checked.mi ${TESTDIR}/verify_cycles.mi

A sum that reads what is added to it:

  $ sed 's/g.add %a, %b$/g.add %a, %next/' ${TESTDIR}/verify_cycles.mi > data.mi
  $ cg_test.py -o out.mi data.mi
  Function check failed:
    after parsing: Block ^loop: Operation g.add: Dependency cycle: g.add (%sum) reads g.add (%next) reads g.add (%sum)
  [1]

A join of the state the store after it writes:

  $ sed 's/g.state_join %s1:state, %s2:state$/g.state_join %s1:state, %s3:state/' ${TESTDIR}/verify_cycles.mi > state.mi
  $ cg_test.py -o out.mi state.mi
  Function check failed:
    after parsing: Block ^loop: Operation g.state_join: Dependency cycle: g.state_join (%joined) reads g.store (%s3) reads g.state_join (%joined)
  [1]

A load ordered after the store of a sum it feeds, state and data mixed:

  $ sed 's/g.load \[align=4\] %q, %s$/g.load [align=4] %q, %s3/' ${TESTDIR}/verify_cycles.mi > mixed.mi
  $ cg_test.py -o out.mi mixed.mi
  Function check failed:
    after parsing: Block ^loop: Operation g.load: Dependency cycle: g.load (%b, %s2) reads g.store (%s3) reads g.add (%next) reads g.add (%sum) reads g.load (%b, %s2)
  [1]
