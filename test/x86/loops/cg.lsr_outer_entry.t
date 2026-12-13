A loop around a reduced one gets a preheader where the block that enters it
cannot take the code that does not vary in it: an invoke that defines what the
code reads, or two blocks. A callbr's edges cannot be moved, and its loops
stay as they are.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ cg_test.py --stop-after x86_strength_reduce ${TESTDIR}/lsr_outer_entry.ll | grep -E '^define|^[a-z.]*:|invoke|lsr|scevgep'
  define void @invoke_result(i64 %n, i64 %m) personality ptr @__gxx_personality_v0 {
  entry:
    %p = invoke ptr @get()
  outer.preheader:
    %lsr.shl = shl i64 %n, 1
    %scevgep = getelementptr i8, ptr %p, i64 %lsr.shl
  outer:
  inner:
    %lsr.shl1 = shl i64 %i, 1
    %scevgep1 = getelementptr i8, ptr %scevgep, i64 %lsr.shl1
    store volatile i16 0, ptr %scevgep1
  outer.latch:
  exit:
  lpad:
  define void @invoke_start(i64 %n, i64 %m) personality ptr @__gxx_personality_v0 {
  entry:
    %p = invoke ptr @get()
  outer.preheader:
    %lsr.shl = shl i64 %n, 1
    %scevgep = getelementptr i8, ptr %p, i64 %lsr.shl
  outer:
    %lsr.iv = phi ptr [%scevgep1, %outer.latch], [%scevgep, %outer.preheader]
  inner:
    %lsr.shl1 = shl i64 %i, 1
    %scevgep2 = getelementptr i8, ptr %lsr.iv, i64 %lsr.shl1
    store volatile i16 0, ptr %scevgep2
  outer.latch:
    %scevgep1 = getelementptr i8, ptr %lsr.iv, i64 96
  exit:
  lpad:
  define void @two_entries(i64 %n, i64 %m, ptr %p, i1 %w) {
  entry:
  x:
  y:
  outer.preheader:
    %lsr.shl = shl i64 %n, 1
    %scevgep = getelementptr i8, ptr %p, i64 %lsr.shl
  outer:
  inner:
    %lsr.shl1 = shl i64 %i, 1
    %scevgep1 = getelementptr i8, ptr %scevgep, i64 %lsr.shl1
    store volatile i16 0, ptr %scevgep1
  outer.latch:
  exit:
  define void @asm_goto(i64 %n, i64 %m) {
  entry:
  outer:
  inner:
  outer.latch:
  exit:
