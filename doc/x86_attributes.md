# Function attributes at the x86 boundary

`x86/policy.py` checks definition attributes before selection. It uses an
explicit allowlist for LLVM 21 and 23. Unknown spellings and attributes
that require unsupported lowering produce a diagnostic. Declarations,
call-site attributes, return attributes and argument attributes have their
own consumers, independent of this check.

The inventory covers function entries in LLVM's `Attributes.td` and string
attributes from Clang CodeGen, the LLVM IR passes, and the shared and x86
backend readers. The groups in `_NO_EFFECT` say why the native code can
ignore each accepted spelling. For example, suffix elision is part of
sample-profile name matching before code generation. `nobuiltin` on a
definition matters to builtin recognition at calls of that definition,
just as `nonlazybind` and `returns_twice` are read at calls. Code
generation already avoids using the red zone.

The vector legalizer uses `prefer-vector-width` to override the tuning
preference for ZMM registers. With AVX-512F and VL, a preferred width
below 512 disables ZMMs unless the required width exceeds 256. Without
VL the full-width forms remain available. Without `min-legal-vector-width`
the required width is 512, whatever the function prefers: like LLVM, we
cannot assume that such IR lacks 512-bit values. Clang writes the attribute
on every function. The preference survives MIR capture. It also
controls the use of YMM in memory intrinsic expansion. Other
narrower-vector profitability heuristics retain their existing tuning.

`"probe-stack"="inline-asm"` enables inline stack probes.
`"stack-probe-size"` sets the step in bytes (4096 by default, a positive
multiple of 16 that fits a signed immediate). `no-stack-arg-probe` disables
probing. Named probe helpers still require their own calling convention
and are refused. See [stack probes](x86_isel.md#stack-probes).

## Refused attributes

| Area | Attributes and the required support |
| --- | --- |
| Frame and calling convention | `alignstack`, `stackrealign`, `no-realign-stack`, `split-stack`, named `probe-stack` helpers, `no_callee_saved_registers`, `no_caller_saved_registers`, `preallocated`, `safestack`. These describe frame, probing, ABI or stack-diagnostic contracts. |
| Floating-point environment | `denormal-fp-math`, `denormal-fp-math-f32`, `denormal_fpenv`, `noimplicitfloat`, `use-soft-float`, `reciprocal-estimates`. These affect FP assumptions, available instructions or treatment of denormals and estimates. |
| Security and unwind | `nocf_check`, `fn_ret_thunk_extern`, `speculative_load_hardening`, `safeseh`. These require the corresponding CET, thunk, hardening or Windows exception support. |
| Sanitizer-aware frames | `sanitize_address`, `sanitize_hwaddress`, `sanitize_memory`, `sanitize_thread`, `sanitize_type`. LLVM also uses these to suppress shrink wrapping, beyond the IR-level instrumentation. |
| Layout and instrumentation | `allow_direct_access_in_hot_patch_function`, `marked_for_windows_hot_patching`, `patchable-function`, `patchable-function-entry`, `patchable-function-entry-section`, `patchable-function-prefix`, `loader-replaceable`, `tail-pad-to-size`, `tail-pad-value`, `fentry-call`, `instrument-function-entry-inlined`, `instrument-function-exit-inlined`, `function-instrument`, `xray-ignore-loops`, `xray-instruction-threshold`, `xray-log-args`, `xray-skip-entry`, `xray-skip-exit`. These require patch sites, hooks or object records. The two `-inlined` attributes (`-pg`) are consumed by LLVM's code generator, which inserts the calls after inlining; without the suffix the middle end has inserted them already. |
| Call diagnostics | `dontcall-error`, `dontcall-warn`. LLVM diagnoses the surviving call during instruction selection. |
| Selection constraints | `convergent` requires preserving call convergence through machine transforms. `indirect-tls-seg-refs` selects a different TLS addressing form. `trap-func-name` changes trap lowering. |

`nomerge` and `optnone` remain accepted for existing inputs. Preserving
source call sites and skipping all relevant machine optimizations remain
open.

## Pass placement at the external backend boundary

A pass's directory does not determine when its attributes take effect.
The normal Clang IR optimization pipelines, including `-O0`, run
`EntryExitInstrumenterPass(PostInlining=false)` from
`PassBuilderPipelines.cpp`. This consumes `instrument-function-entry`
and `instrument-function-exit` before LLVM sends the optimized module
to the external backend. `TargetPassConfig` runs the separate
`post-inline-ee-instrument` during code generation, so the two
`*-inlined` spellings are refused until Lindwurm can insert the calls.

LLVM's inliner propagates diagnostic locations for `dontcall-error`
and `dontcall-warn`. The diagnostic itself comes later, from
`diagnoseDontCall` in SelectionDAG, FastISel or GlobalISel. These
spellings are refused on definitions. Diagnosing calls to declarations
with these attributes still needs a call-site check.

Sample-profile suffix elision is consumed by sample-profile name
matching. `use-sample-profile` and `profile-sample-accurate` are used
by the profile loader, and `profile-checksum-mismatch` is set by the
sample profile matcher. `no-inline-line-tables` affects the inliner's
debug-location handling, and `instrument` is used by the IR
`InstrumentorPass` in the optimization pipeline. `gc-leaf-function`
is read by statepoint rewriting, and `cfi-canonical-jump-table` by
type-test lowering. None requires an x86 instruction here.

LLVM also reads `nooutline` in MachineOutliner. Lindwurm has no
outliner, so it already meets that constraint. `noredzone` is read by
X86FrameLowering, and Lindwurm already avoids the red zone. The
sanitizer flags that LLVM's machine shrink wrapping checks are listed
under refusals above.
