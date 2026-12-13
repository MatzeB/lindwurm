The required vector width can override the preference for 256-bit registers.

  $ PATH="${TESTDIR}/../../..:$PATH"
  $ input="${TESTDIR}/prefer_vector_width.ll"
  $ cg_test.py "$input" -o direct.s
  $ cg_test.py --reparse-after=all "$input" -o reparsed.s
  $ cmp direct.s reparsed.s
  $ llc -O3 "$input" -o llvm.s
  $ for file in direct.s llvm.s; do
  >   sed -n '/^narrow:/,/^[[:space:]]*\.size/p' "$file" | grep -c 'vpaddd.*%ymm'
  >   sed -n '/^wide:/,/^[[:space:]]*\.size/p' "$file" | grep -c 'vpaddd.*%zmm'
  > done
  2
  1
  2
  1
