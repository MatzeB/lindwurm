set(DIR "${MODIFIED}/462.libquantum")
if(SPEC2006_PROGRAMS)
  file(GLOB sources "${DIR}/src/*.c")
  add_executable(462.libquantum ${sources})
  target_include_directories(462.libquantum PRIVATE "${DIR}/src")
  target_link_libraries(462.libquantum PRIVATE m)
endif()

# Shor's algorithm factoring N with the random seed's base: no input files.
spec_run(462.libquantum test 33_5 ARGS 33 5)
spec_run(462.libquantum train 143_25 ARGS 143 25)
spec_run(462.libquantum ref 1397_8 ARGS 1397 8)
