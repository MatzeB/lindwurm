set(DIR "${MODIFIED}/445.gobmk")
if(SPEC2006_PROGRAMS)
  set(sources)
  foreach(dir sgf engine interface patterns utils .)
    file(GLOB more "${DIR}/src/${dir}/*.c")
    list(APPEND sources ${more})
  endforeach()
  add_executable(445.gobmk ${sources})
  target_include_directories(445.gobmk PRIVATE
    "${DIR}/src" "${DIR}/src/include" "${DIR}/src/sgf" "${DIR}/src/engine"
    "${DIR}/src/interface" "${DIR}/src/patterns" "${DIR}/src/utils")
  target_compile_definitions(445.gobmk PRIVATE HAVE_CONFIG_H WANT_STDC_PROTO)
  # Pointer arithmetic in the engine overflows; llvm-test-suite passes this too.
  target_compile_options(445.gobmk PRIVATE -fwrapv-pointer)
  target_link_libraries(445.gobmk PRIVATE m)
endif()

# GTP commands on stdin, run where the games they load are.
macro(gobmk_input run_type input)
  spec_run(445.gobmk ${run_type} ${input}
    FILES "${DIR}/data/all/input/games" "${DIR}/data/all/input/golois"
          "${DIR}/data/${run_type}/input/${input}.tst"
    STDIN ${input}.tst
    ARGS --quiet --mode gtp)
endmacro()
foreach(input capture connect connect_rot connection connection_rot cutstone
        dniwog)
  gobmk_input(test ${input})
endforeach()
foreach(input arb arend arion atari_atari blunder buzco nicklas2 nicklas4)
  gobmk_input(train ${input})
endforeach()
foreach(input 13x13 nngs score2 trevorc trevord)
  gobmk_input(ref ${input})
endforeach()
