An incoming D in another D register requires DWARF mode even in a
synchronous leaf. Stack pairs D10/D11 and D14/D15 fit compact unwind.

  $ PATH="${TESTDIR}/../..:$PATH"
  $ cg_test.py --asm=full --start-after=isel.llvm2mir.llvm2mir "$TESTDIR/fp_saves_darwin_asm.mi" -o saves.s
  $ llvm-mc -triple=arm64-apple-macosx14 -filetype=obj saves.s -o saves.o
  $ llvm-objdump --macho --unwind-info saves.o | awk '/compact encoding/ && (++n == 1 || n == 3) { print $NF }'
  0x03000000
  0x04000a00
  $ llvm-dwarfdump --eh-frame saves.o | grep 'DW_CFA_register: B8'
    DW_CFA_register: B8 B0
