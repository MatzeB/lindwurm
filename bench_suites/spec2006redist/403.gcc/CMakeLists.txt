set(DIR "${MODIFIED}/403.gcc")
if(SPEC2006_PROGRAMS)
  file(GLOB sources "${DIR}/src/*.c")
  add_executable(403.gcc ${sources})
  target_include_directories(403.gcc PRIVATE "${DIR}/src")
  target_compile_definitions(403.gcc PRIVATE POSIX SPEC_CPU_HAVE_BOOL)
endif()

# Each input is a preprocessed C file, compiled to assembly.
macro(gcc_input run_type input)
  spec_run(403.gcc ${run_type} ${input}
    FILES "${DIR}/data/${run_type}/input/${input}.in"
    OUTPUT ${input}.s COMPRESSED
    ARGS ${input}.in -o ${input}.s)
endmacro()
gcc_input(test cccp)
gcc_input(train integrate)
foreach(input 166 200 c-typeck cp-decl expr expr2 g23 s04 scilab)
  gcc_input(ref ${input})
endforeach()
