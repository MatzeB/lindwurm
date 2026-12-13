ABI-changing parameters are diagnosed on definitions, call sites and
called declarations, even when the call itself has no parameter attribute.

  $ PATH=${TESTDIR}/../../..:$PATH
  $ for f in define_swiftself decl_swiftself call_swiftself \
  >     define_swiftasync decl_swiftasync call_swiftasync \
  >     define_swifterror call_swifterror \
  >     define_inalloca decl_inalloca call_inalloca \
  >     define_preallocated decl_preallocated call_preallocated \
  >     define_inreg decl_inreg call_result_inreg aggregate_inreg; do
  >   if cg_test.py --function="$f" "${TESTDIR}/parameter_attributes_reject.ll" \
  >       -o /dev/null > diagnostic 2>&1; then
  >     echo "unexpected success for $f"
  >   else
  >     sed -n 's/^x86\.policy\.UnsupportedAttributeError: //p' diagnostic
  >   fi
  > done
  @define_swiftself: unsupported parameter attribute swiftself
  @callee_swiftself: unsupported parameter attribute swiftself
  @call_swiftself: unsupported parameter attribute swiftself
  @define_swiftasync: unsupported parameter attribute swiftasync
  @callee_swiftasync: unsupported parameter attribute swiftasync
  @call_swiftasync: unsupported parameter attribute swiftasync
  @define_swifterror: unsupported parameter attribute swifterror
  @call_swifterror: unsupported parameter attribute swifterror
  @define_inalloca: unsupported parameter attribute inalloca
  @callee_inalloca: unsupported parameter attribute inalloca
  @call_inalloca: unsupported parameter attribute inalloca
  @define_preallocated: unsupported parameter attribute preallocated
  @callee_preallocated: unsupported parameter attribute preallocated
  @call_preallocated: unsupported parameter attribute preallocated
  @define_inreg: unsupported parameter attribute inreg
  @callee_inreg: unsupported parameter attribute inreg
  @call_result_inreg: unsupported return attribute inreg
  @aggregate_inreg: unsupported return attribute inreg

An inreg marker leaves the SysV C and fastcc boundaries in their ordinary
locations for scalars, vectors, sret and returns.

  $ sed 's/inreg //g' "${TESTDIR}/inreg_abi.ll" > plain.ll
  $ cg_test.py --check-regalloc "${TESTDIR}/inreg_abi.ll" -o marked.s
  $ cg_test.py --check-regalloc plain.ll -o plain.s
  $ cmp marked.s plain.s
  $ if command -v llc > /dev/null; then
  >   llc -O3 -o llvm-marked.s < "${TESTDIR}/inreg_abi.ll" &&
  >   llc -O3 -o llvm-plain.s < plain.ll &&
  >   cmp llvm-marked.s llvm-plain.s
  > fi
