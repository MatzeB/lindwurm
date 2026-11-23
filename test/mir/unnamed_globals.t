Unnamed globals keep their declarations through the MIR text
(unnamed_globals.ll): the data block declares them by the names emission
gives them, so compiling on from the text read back gives the same assembly,
with the internal ones still local.

  $ PATH=${TESTDIR}/../..:$PATH
  $ cg_test.py --stop-after=isel.llvm2mir.llvm2mir ${TESTDIR}/unnamed_globals.ll > generic.mi
  $ sed -n '/^data {/,/^}/p' generic.mi
  data {
  @__unnamed_1 = internal global i32 7
  @__unnamed_2 = private constant [3 x i8] c"hi\00"
  @__unnamed_3 = internal alias i32, ptr @__unnamed_1
  @__unnamed_4 = internal ifunc i32 (), ptr @resolve
  declare internal i32 @__unnamed_5()
  declare internal ptr @resolve()
  declare ptr @calls_unnamed()
  declare ptr @address_of_unnamed()
  }
  $ cg_test.py --asm=full ${TESTDIR}/unnamed_globals.ll > direct.s
  $ cg_test.py --start-after=isel.llvm2mir.llvm2mir --asm=full generic.mi > reparsed.s
  $ diff direct.s reparsed.s
  $ grep -c globl direct.s
  2
