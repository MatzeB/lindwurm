The external backend accepts LLVM's argv and emits an ELF address-significance
table, frame records, the stack-usage report, and the requested sections.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/clang_argv.ll"
  $ flags="-addrsig -stack-size-section -function-sections -data-sections -unique-section-names=false -separate-named-sections -nozero-initialized-in-bss -use-ctors -align-loops=64"
  $ llpc_backend.py $flags -function-splitting=none -stack-usage-file=candidate.su "$input" -o candidate.s
  $ llc -O3 -relocation-model=pic $flags -stack-usage-file=llvm.su "$input" -o llvm.s
  $ cmp candidate.su llvm.su
  $ grep -E '^[[:space:]]*\.addrsig' candidate.s > candidate.sig
  $ grep -E '^[[:space:]]*\.addrsig' llvm.s > llvm.sig
  $ cmp candidate.sig llvm.sig
  $ cat candidate.sig | sed 's/^[[:space:]]*//'
  .addrsig
  .addrsig_sym ext
  .addrsig_sym f
  .addrsig_sym x
  .addrsig_sym .Ly
  .addrsig_sym fa
  $ for mode in candidate llvm; do
  >   llvm-mc -triple=x86_64-linux-gnu -filetype=obj "$mode.s" -o "$mode.o" &&
  >   llvm-readelf --stack-sizes "$mode.o" > "$mode.sizes" 2> "$mode.stack-diagnostics" &&
  >   grep -E '\.section[[:space:]]+\.text\.mine,.*unique,' "$mode.s" | sort -u | wc -l
  > done
  2
  2
  $ test ! -s candidate.stack-diagnostics
  $ cmp candidate.sizes llvm.sizes
  $ grep -E '^\.section[[:space:]]+\.(ctors|dtors|bss|tdata)' candidate.s | sed 's/^\.section[[:space:]]*//'
  .tdata,"awT",@progbits,unique,12
  .ctors,"aw",@progbits
  .ctors.65513,"aw",@progbits
  .bss.explicit,"aw",@nobits,unique,15
  .dtors.65434,"aw",@progbits
  $ grep -Ec '\.p2align[[:space:]]+6(,|$)' candidate.s
  1
  $ grep -Ec '\.p2align[[:space:]]+6(,|$)' llvm.s
  1

The assembly and use-list snapshot survive a standalone MIR capture. A
successful module with no function still creates the stack-usage file.

  $ cg_test.py $flags --capture --capture-to-end --stop-after=isel.llvm2mir.llvm2mir --capture-data=all "$input" -o resume.mi
  $ cg_test.py --asm=full resume.mi -o resume.s
  $ cmp candidate.s resume.s
  $ printf 'source_filename = "empty"\n' > empty.ll
  $ llpc_backend.py -addrsig -stack-usage-file=empty.su empty.ll -o empty.s
  $ wc -c < empty.su
  0
  $ grep -c '\.addrsig$' empty.s
  1

`-trap-unreachable` is taken from the argument list, with one dash or two,
and stays with a capture.

  $ printf 'target triple = "x86_64-unknown-linux-gnu"\ndefine void @f() {\n  unreachable\n}\n' > unreachable.ll
  $ for flag in "" -trap-unreachable --trap-unreachable; do
  >   llpc_backend.py $flag unreachable.ll -o unreachable.s && grep -c ud2 unreachable.s
  > done
  0
  1
  1
  $ cg_test.py -trap-unreachable --capture --capture-to-end --stop-after=isel.llvm2mir.llvm2mir --capture-data=all unreachable.ll -o unreachable.mi
  $ cg_test.py --asm=full unreachable.mi | grep -c ud2
  1

Both drivers reject the unsupported options before trying to compile.

  $ for tool in llpc_backend.py cg_test.py; do
  >   for flag in -basic-block-sections=all -basic-block-sections=bb.list -basic-block-address-map -unique-basic-block-section-names -partition-static-data-sections -function-splitting=all -call-graph-section -x86-asm-syntax=unsupported; do
  >     "$tool" "$flag" "$input" -o rejected.s 2> diagnostic
  >     [ "$?" -eq 1 ] && grep -qF "unsupported option $flag" diagnostic || exit 1
  >   done
  > done
