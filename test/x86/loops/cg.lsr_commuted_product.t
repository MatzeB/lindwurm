The loop's start reuses the program's product and negation: nothing is
added to the entry block.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_commuted_product.ll | sed -n '/^entry:/,/^trial:/p'
  entry:
    %a = load i64, ptr %sizes
    %np = getelementptr i8, ptr %sizes, i64 8
    %n = load i64, ptr %np
    %bytes = mul i64 %a, %n
    %start = sub i64 0, %bytes
    %base = getelementptr i8, ptr %end, i64 %start
    br label %trial
  
  trial:
