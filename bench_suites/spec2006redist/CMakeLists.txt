# The SPEC CPU2006 programs that build from the redistributable sources
# (https://github.com/miyuki/spec-cpu2006-redist), without llvm-test-suite.
# flake.nix builds this into the build directory scripts/bench.py takes
# (`--external-flake`); by hand, in its `nix develop` shell:
#
#   cmake -G Ninja -DCMAKE_C_COMPILER=clang -DCMAKE_EXPORT_COMPILE_COMMANDS=ON \
#     -DSPEC2006_REDIST_ROOT=$SPEC2006_REDIST_ROOT -S . -B BUILD
#
# Each program is built natively, and for every input of every run type a
# lit-style test BENCHMARK/RUNTYPE.INPUT.test is written next to it:
#
#   RUN: cd %S/RUNTYPE.INPUT ; %S/BENCHMARK ARGS [< %S/RUNTYPE.INPUT/STDIN]
#   [VERIFY: zstd -d -f -q -o %t REFERENCE.zst]
#   VERIFY: diff [--strip-trailing-cr] REFERENCE|%t OUTPUT
#
# %S is the test's directory, OUTPUT `%o` (what the program prints, stdout
# then stderr, without its exit status, which has to be 0) or a file the
# program writes into its run directory, and REFERENCE a file below
# SPEC2006_REFERENCE_DIR. The run directory holds links to the input files;
# a runner copies it first, as the programs write next to them.
# BENCH metadata in each test says which inputs bench.py runs and times
# by default. check.py runs the tests natively to check or regenerate the
# references (README.md).
cmake_minimum_required(VERSION 3.20)
project(spec2006redist NONE)

# The programs (for their compilation database) and the tests (with their
# data and references) are separate: the tests need no compiler.
option(SPEC2006_PROGRAMS "build the programs" ON)
option(SPEC2006_TESTS "write the tests" ON)

set(SPEC2006_REDIST_ROOT "" CACHE PATH
    "checkout of https://github.com/miyuki/spec-cpu2006-redist")
if(NOT IS_DIRECTORY "${SPEC2006_REDIST_ROOT}/modified")
  message(FATAL_ERROR
    "SPEC2006_REDIST_ROOT='${SPEC2006_REDIST_ROOT}' has no modified/ directory")
endif()
set(MODIFIED "${SPEC2006_REDIST_ROOT}/modified")
# Where the tests find the references: this directory's, which check.py
# --update writes, or a copy that is installed with the tests.
set(SPEC2006_REFERENCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/reference" CACHE PATH
    "the reference outputs the tests name")
set(REFERENCE "${SPEC2006_REFERENCE_DIR}")

if(SPEC2006_PROGRAMS)
  enable_language(C)
  if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
  endif()
  set(CMAKE_C_FLAGS_RELEASE "-O2")
  # The defines SPEC's tools pass on 64-bit little-endian Linux, as
  # llvm-test-suite's External/SPEC/SpecCPU2006.cmake does. The sources are
  # K&R C from before C23, and redeclare C library functions that
  # _FORTIFY_SOURCE, on by default in some toolchains, defines inline.
  add_compile_definitions(
    SPEC_CPU SPEC_CPU_LINUX SPEC_CPU_X64 SPEC_CPU_LP64
    SPEC_CPU_LITTLEENDIAN SPEC_CPU_LITTLE_ENDIAN)
  add_compile_options(-std=gnu17 -w -U_FORTIFY_SOURCE
                      -Wno-error=implicit-function-declaration
                      -Wno-error=incompatible-pointer-types
                      -Wno-error=int-conversion)
endif()

# spec_run(BENCHMARK RUN_TYPE INPUT [FILES file...] [STDIN file]
#          [OUTPUT file] [COMPRESSED] [STRIP_CR] ARGS arg...)
#
# A test of BENCHMARK with the input named INPUT of RUN_TYPE. FILES, each
# PATH or NAME=PATH, are linked into its run directory, STDIN (a file
# there) is its input, and OUTPUT the file it writes there that is compared
# to REFERENCE/BENCHMARK/RUN_TYPE/OUTPUT; without OUTPUT, what it prints is
# compared to REFERENCE/BENCHMARK/RUN_TYPE/INPUT.out. COMPRESSED adds `.zst` to the
# reference. STRIP_CR ignores carriage returns at the end of lines.
function(spec_run benchmark run_type input)
  if(NOT SPEC2006_TESTS)
    return()
  endif()
  cmake_parse_arguments(PARSE_ARGV 3 RUN "COMPRESSED;STRIP_CR" "STDIN;OUTPUT"
                        "FILES;ARGS")
  set(directory "${CMAKE_CURRENT_BINARY_DIR}/${run_type}.${input}")
  file(MAKE_DIRECTORY "${directory}")
  foreach(file IN LISTS RUN_FILES)
    if(file MATCHES "^([^=/]+)=(.*)$")
      set(name "${CMAKE_MATCH_1}")
      set(file "${CMAKE_MATCH_2}")
    else()
      get_filename_component(name "${file}" NAME)
    endif()
    file(CREATE_LINK "${file}" "${directory}/${name}" SYMBOLIC)
  endforeach()
  set(command "cd %S/${run_type}.${input} ; %S/${benchmark}")
  foreach(arg IN LISTS RUN_ARGS)
    string(APPEND command " ${arg}")
  endforeach()
  if(RUN_STDIN)
    string(APPEND command " < %S/${run_type}.${input}/${RUN_STDIN}")
  endif()
  if(RUN_OUTPUT)
    set(output "%S/${run_type}.${input}/${RUN_OUTPUT}")
    set(reference "${REFERENCE}/${benchmark}/${run_type}/${RUN_OUTPUT}")
  else()
    set(output "%o")
    set(reference "${REFERENCE}/${benchmark}/${run_type}/${input}.out")
  endif()
  set(test "RUN: ${command}\n")
  if(run_type STREQUAL "test")
    string(APPEND test "BENCH: timed = false\n")
  elseif(run_type STREQUAL "ref")
    string(APPEND test "BENCH: skipped = \"ref input: run explicitly\"\n")
  endif()
  if(RUN_COMPRESSED)
    string(APPEND test "VERIFY: zstd -d -f -q -o %t ${reference}.zst\n")
    set(reference "%t")
  endif()
  set(diff "diff")
  if(RUN_STRIP_CR)
    set(diff "diff --strip-trailing-cr")
  endif()
  string(APPEND test "VERIFY: ${diff} ${reference} ${output}\n")
  file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/${run_type}.${input}.test" "${test}")
endfunction()

add_subdirectory(403.gcc)
add_subdirectory(445.gobmk)
add_subdirectory(456.hmmer)
add_subdirectory(462.libquantum)
