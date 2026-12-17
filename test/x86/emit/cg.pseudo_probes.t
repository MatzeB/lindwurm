  $ export PATH="${TESTDIR}/../../..:${PATH}"

Probes change no code, and a function's descriptor goes with its section:

  $ python "${TESTDIR}/../../../scripts/probe_check.py" "${TESTDIR}/pseudo_probes.ll"
  1 of 1 inputs pass
  $ cg_test.py -function-sections "${TESTDIR}/pseudo_probes.ll" | grep 'section.*probe'
  \t.section\t.pseudo_probe_desc,"G",@progbits,.pseudo_probe_desc_diamond.ffffffff,comdat (esc)
  \t.section\t.pseudo_probe_desc,"G",@progbits,.pseudo_probe_desc_inlined.ffffffff,comdat (esc)
  \t.section\t.pseudo_probe_desc,"G",@progbits,.pseudo_probe_desc_conditional_tail.ffffffff,comdat (esc)
  \t.section\t.pseudo_probe_desc,"G",@progbits,.pseudo_probe_desc_indirect_tail.ffffffff,comdat (esc)
  \t.section\t.pseudo_probe_desc,"G",@progbits,.pseudo_probe_desc_merged.ffffffff,comdat (esc)
  \t.section\t.pseudo_probe_desc,"G",@progbits,.pseudo_probe_desc_forwarded.ffffffff,comdat (esc)
