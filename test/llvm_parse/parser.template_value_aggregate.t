  $ export PYTHONPATH=${TESTDIR}/../..
  $ llvm-as ${TESTDIR}/template_value_aggregate.ll -o /dev/null
  $ python -m llvm_parse.parser ${TESTDIR}/template_value_aggregate.ll
  !example = !{!0, !1}
  !0 = !DITemplateValueParameter(name: "member", value: { i64, i64 } poison)
  !1 = !GenericDINode(tag: 3, operands: {!0, null})
