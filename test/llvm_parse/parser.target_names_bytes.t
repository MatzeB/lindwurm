Target extension names with distinct bytes print distinctly.

  $ export PYTHONPATH="${TESTDIR}/../.."
  $ python -m llvm_parse.parser "${TESTDIR}/target_names_bytes.ll"
  %first = type { target("unknown\FE") }
  %second = type { target("unknown\FF") }
  declare void @f(ptr)
