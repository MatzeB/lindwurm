The ELF section layout is opt-in and gives the linker independently
discardable sections, even when the section names repeat.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/elf_sections.ll"
  $ cg_test.py "$input" -o default.s
  $ cg_test.py -function-sections "$input" -o functions.s
  $ cg_test.py -data-sections "$input" -o data.s
  $ grep -cF .text.main default.s
  0
  [1]
  $ grep -cF .text.main functions.s
  1
  $ grep -cF .data.live_data functions.s
  0
  [1]
  $ grep -cF .text.main data.s
  0
  [1]
  $ grep -cF .data.live_data data.s
  1

  $ cg_test.py -function-sections -data-sections "$input" -o named.s
  $ llpc_backend.py -function-sections -data-sections -S "$input" -o external.s
  $ cmp named.s external.s
  $ llc -O3 -relocation-model=pic -function-sections -data-sections "$input" -o llvm.s
  $ grep -E '^[[:space:]]*\.section' named.s | tr -d '[:blank:]"' | sort > named.sections
  $ grep -E '^[[:space:]]*\.section' llvm.s | tr -d '[:blank:]"' | sort > llvm.sections
  $ cmp named.sections llvm.sections
  $ sed 's/InstrProf/SampleProfile/' "$input" > sample.ll
  $ cg_test.py -function-sections sample.ll -o sample.s
  $ llc -O3 -relocation-model=pic -function-sections sample.ll -o llvm-sample.s
  $ grep -F '.text.hot.sample_caller' sample.s llvm-sample.s | wc -l
  2
  $ cg_test.py -function-sections -data-sections -unique-section-names=false "$input" -o anonymous.s
  $ llpc_backend.py -function-sections -data-sections -unique-section-names=false "$input" -o external-anonymous.s
  $ cmp anonymous.s external-anonymous.s
  $ cg_test.py -function-sections -data-sections -unique-section-names=false --reparse-after=all "$input" -o reparsed.s
  $ cmp anonymous.s reparsed.s
  $ grep -Ec '\.text,.*unique,[0-9]+' anonymous.s
  6
  $ grep -Ec '\.text\.(hot|unlikely|startup)\.,.*unique,[0-9]+' anonymous.s
  6
  $ for mode in named anonymous; do
  >   cc -w -Wl,--gc-sections "$mode.s" -o "$mode" &&
  >   "./$mode" &&
  >   nm "$mode" | grep -E ' (main|discarded|live_data|dead_data|dead_bss|retained|retained_data)$' |
  >     awk '{print $NF}' | sort
  > done
  live_data
  main
  retained
  retained_data
  live_data
  main
  retained
  retained_data

Jump tables and LSDAs of a COMDAT follow their owning function. The
link-order section records the function association in the object.

  $ cg_test.py -function-sections -data-sections "${TESTDIR}/comdat_function.ll" -o except.s
  $ llc -O3 -relocation-model=pic -binutils-version=2.36 -function-sections -data-sections "${TESTDIR}/comdat_function.ll" -o llvm-except.s
  $ grep -E '^[[:space:]]*\.section' except.s | tr -d '[:blank:]"' | sort > except.sections
  $ grep -E '^[[:space:]]*\.section' llvm-except.s | tr -d '[:blank:]"' | sort > llvm-except.sections
  $ cmp except.sections llvm-except.sections
  $ cc -w -c except.s -o except.o
  $ readelf --section-groups except.o | grep -Ec '\.(text|rodata|gcc_except_table)\.inline'
  5
  $ readelf -SW except.o | grep -Ec '\.gcc_except_table\.inline .* ALG '
  1
