The ELF footer emits frontend identities once in metadata order. Their
quoted bytes match LLVM's assembly and survive a standalone MIR capture.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ ir="${TESTDIR}/module_ident.ll"
  $ cg_test.py "$ir" -o direct.s
  $ cg_test.py --reparse-after=all "$ir" -o reparsed.s
  $ cg_test.py "${TESTDIR}/module_ident_asm.mi" -o resumed.s
  $ cg_test.py --start-after=isel.llvm2mir.llvm2mir "${TESTDIR}/module_ident_asm.mi" -o after.s
  $ cmp direct.s reparsed.s
  $ cmp direct.s resumed.s
  $ cmp direct.s after.s
  $ llc -O3 "$ir" -o llvm.s
  $ grep -E '^[[:space:]]+\.ident' direct.s > actual.ident
  $ grep -E '^[[:space:]]+\.ident' llvm.s | awk '!seen[$0]++' > llvm.ident
  $ cmp llvm.ident actual.ident
  $ grep -E '^[[:space:]]*\.ident' direct.s | tail -1 | sed 's/[[:space:]]\+/ /g; s/lindwurm [^"]*/lindwurm VERSION/'
  .ident "lindwurm VERSION"

  $ llvm-mc -triple=x86_64-unknown-linux-gnu -filetype=obj direct.s -o direct.o

Data-only modules emit the same identities. Mach-O assembly is identical
with or without the metadata.

  $ { sed -n '/^target /p' "$ir"; printf '@data = global i8 1\n'; sed -n '/^!/p' "$ir"; } > data.ll
  $ cg_test.py data.ll -o data.s
  $ grep -E '^[[:space:]]+\.ident' data.s > data.ident
  $ cmp actual.ident data.ident
  $ sed '/^!/d' "$ir" > no-ident.ll
  $ cg_test.py --object-format=macho "$ir" -o macho.s
  $ cg_test.py --object-format=macho no-ident.ll -o macho-no-ident.s
  $ cmp macho.s macho-no-ident.s
