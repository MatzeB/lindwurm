set(DIR "${MODIFIED}/456.hmmer")
if(SPEC2006_PROGRAMS)
  file(GLOB sources "${DIR}/src/*.c")
  add_executable(456.hmmer ${sources})
  target_include_directories(456.hmmer PRIVATE "${DIR}/src")
  target_link_libraries(456.hmmer PRIVATE m)
endif()

# SPEC's inputs are in Docs/datasets, renamed to .hmX and .hmY. Each
# calibrates an HMM on random sequences (hmmcalibrate). The first ref input,
# nph3.hmm searched in the swiss41 database (hmmsearch), is missing: the
# database is not part of the redistributable sources.
macro(hmmer_input run_type input dataset)
  spec_run(456.hmmer ${run_type} ${input}
    FILES "${input}.hmm=${DIR}/Docs/datasets/${dataset}"
    ARGS --fixed 0 ${ARGN} --seed 0 ${input}.hmm)
endmacro()
hmmer_input(test bombesin bombesin.hmX --mean 325 --num 45000 --sd 200)
hmmer_input(train leng100 leng100.hmX --mean 425 --num 85000 --sd 300)
hmmer_input(ref retro retro.hmY --mean 500 --num 500000 --sd 350)
