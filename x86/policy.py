"""Per-function x86 choices shared by passes, kept separate from MIR.

Build a policy from LLVM attributes for instruction selection. At its end,
selection decides what depends on the function, whether it keeps a frame
pointer, and stores the decided policy on the MIFunction
(function_policy()); allocation, late combining, frame layout and
prologue/epilogue lowering use that immutable object. Other computed facts,
such as the frame size, belong to the IR and analyses.
"""

from __future__ import annotations

from collections.abc import Iterable
from dataclasses import dataclass, replace
from enum import Enum

from isel import generic_ops as ops
from isel import matchers as g
from isel.memory_disambiguate import DEFAULT_DISAMBIGUATION, DisambiguationPolicy
from llvm_analysis.branch_probability import function_entry_count
from llvm_ir.attributes import Attribute
from llvm_ir.calling_convention import FAST, C
from llvm_ir.function import Function
from llvm_ir.instructions import CallBase
from llvm_ir.module import Module
from llvm_ir.target import ObjectFormat, recommended_object_format
from llvm_ir.types import (
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    VectorType,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_half,
    typ_x86_fp80,
)
from mir.mifunction import (
    COLD,
    DYNAMIC_STACK,
    FRAME_ADDRESS_TAKEN,
    NEVER_ENTERED,
    PROFILED,
    MIFunction,
)
from mir.mioperation import IS_CALL
from passes.refusal import RefusedInputError
from scheduler.block_layout import LayoutTies
from x86.gen.features import (
    CPUS,
    FEATURE_NAMES,
    FLOAT_LATENCIES,
    FLOAT_PORTS,
    IMPLIES,
    X86Feature,
)


class FramePointerKind(Enum):
    """The `"frame-pointer"` attribute, as LLVM's TargetOptions reads it."""

    NONE = "none"
    # No frame record, but RBP stays the caller's.
    RESERVED = "reserved"
    # A frame record in functions that call out; RBP reserved everywhere.
    NON_LEAF = "non-leaf"
    # A frame record in functions that call out; RBP reserved only there.
    NON_LEAF_NO_RESERVE = "non-leaf-no-reserve"
    ALL = "all"
    # Not decided yet: no attribute spells it. Instruction selection turns
    # the attribute into NONE, RESERVED or ALL for the function at hand.
    UNDECIDED = None


NO_FEATURES = X86Feature(0)
# This backend emits 64-bit code. The table's generic CPU describes tuning,
# while the architectural default ISA is x86-64, including SSE and SSE2.
BASELINE_FEATURES = CPUS["x86-64"][0]


@dataclass(slots=True, frozen=True)
class X86Policy:
    # Naked bodies go from generic MIR directly to assembly, without ABI
    # materialization, frame construction, or compiler-generated CFI.
    naked: bool = False
    # The `"frame-pointer"` attribute as the IR spells it.
    frame_pointer_attribute: FramePointerKind = FramePointerKind.NONE
    # What the function does: UNDECIDED until the end of instruction
    # selection (decide_frame_pointer()), then NONE, RESERVED or ALL.
    frame_pointer: FramePointerKind = FramePointerKind.UNDECIDED
    # Unwind tables in .eh_frame (doc/x86_unwind.md): as LLVM's
    # needsUnwindTableEntry(), for a function with `uwtable`, without
    # `nounwind`, or with a personality.
    unwind_table: bool = False
    # Late combining may form INC/DEC; not on CPUs where they are slower than
    # ADD/SUB (TuningSlowIncDec), unless the function is optimized for size.
    use_inc_dec: bool = True
    # A 64-bit divide of operands not known to fit 32 bits tests at run time
    # whether they do and divides with DIV32 then (x86/division.py), as
    # LLVM's BypassSlowDivision does on CPUs with TuningSlowDivide64, unless
    # the function is optimized for size.
    guard_wide_divisions: bool = False
    # The `target-cpu` the function is compiled for and the `tune-cpu` it is
    # tuned for, and the subtarget features that result, as LLVM computes them
    # (subtarget_features()): ISA features and tuning flags in one set.
    target_cpu: str = "generic"
    tune_cpu: str = "generic"
    features: X86Feature = BASELINE_FEATURES
    min_legal_vector_width: int = 0
    prefer_vector_width: int = 0
    warn_stack_size: int | None = None
    stack_probe_size: int | None = None
    # Bytes to align the function to, and its hot loop blocks (block layout
    # decides which ones); 1 aligns nothing.
    function_alignment: int = 16
    loop_alignment: int = 16
    # The alignment of an innermost loop of a few instructions, so that it
    # does not straddle a 64-byte line (doc/block_layout.md); 1: as others.
    small_loop_alignment: int = 32
    # Keep hot innermost loops within as few 64-byte lines as their bytes
    # need, padding only where one would cross one more (block layout marks
    # them, emission pads; doc/block_layout.md, "Line runs").
    line_runs: bool = True
    # The rounds a line run must take per fall-through into it
    # (`_mark_line_runs()` of scheduler/block_layout.py).
    line_run_rounds: int = 5
    # Where emission jumps over a line run's padding on a fall-through
    # (`_emit_line_run()` of x86/emit.py): 0 wherever it pads, otherwise
    # only where the fetch-line directive may add at least that many bytes
    # beyond the block's own alignment; a directive that can add none goes.
    # -1, the default: a row entered by falling through gets no directive
    # and no jump, only its own alignment, as llc aligns loops.
    line_run_entry_jump: int = -1
    # End every block that LLVM ends in `unreachable` with `ud2`, as llc does
    # with -trap-unreachable. Otherwise only `llvm.trap` emits one, and on
    # Mach-O an `unreachable` not behind a noreturn call (x86/trap.py).
    trap_unreachable: bool = False
    # Inline ordinary constant-size memory intrinsics before MIR legalization.
    # Zero keeps the libcall path for every size. The store budgets below are
    # LLVM's for x86 (a copy also needs one load per store), and decide
    # alone, as LLVM has no byte limit: with 64-byte vector accesses they
    # cover a 512-byte copy and a 1024-byte set, which this limit admits.
    memory_inline_max_bytes: int = 1024
    memory_inline_max_stores: int = 8
    memset_inline_max_stores: int = 16
    # Expand constant-size memcmp/bcmp calls (isel/memcmp.py); off with
    # `minsize`, as LLVM's ExpandMemCmp.
    expand_memcmp: bool = True
    # Multiply out `llvm.powi` of every constant exponent; else of those that
    # take a few products only, as with `optsize`, and call for the others.
    long_powi_products: bool = True
    # Compare 16-bit values with an immediate beyond a byte as extended 32-bit
    # ones, avoiding the length-changing prefix of the 16-bit immediate; off
    # with `minsize` or where 16-bit immediates are fast, as LLVM's EmitCmp.
    promote_imm16_compares: bool = True
    # Turn expensive integer-conditioned FP selects into conditional work.
    select_diamonds: bool = True
    # Whether several branches may each name the callee of one tail jump they
    # share (x86/conditional_tails.py): longer code, fewer jumps.
    shared_conditional_tails: bool = True
    # Divide 32-bit values by a constant whose magic number needs 33 bits,
    # or a shift in front, as the high half of a 64-bit `mulx` by that
    # magic number at the top of a register, rather than `x + 1` (or
    # `x >> k`), a 64-bit `imul` and a shift (doc/x86_isel.md, "Division by
    # a constant"): where the high half is as quick as `imul` (tuning CPUs
    # in _HIGH_MULTIPLY_DIVISION_CPUS) and BMI2 is there; not for size.
    high_multiply_division: bool = False
    # Lower shift/add factors on serial multiply/xorshift loop chains.
    split_serial_multiply: bool = False
    # A compressing store as `vpcompress*` into a register and a masked store
    # of the lanes it filled, where the form with a memory destination is
    # microcoded (tuning CPUs in _COMPRESS_THROUGH_REGISTER_CPUS) and BMI2
    # makes the second mask with one `pext`; not for size.
    compress_through_register: bool = False
    # Extend a ZMM register's lanes to four or eight times their width from
    # an XMM register in two steps, the first into a YMM register (`vpmovzxbw`
    # and `vpmovzxwd` for `vpmovzxbd`), where the one 512-bit extension from
    # an XMM register holds a loop up whose loads miss the cache (tuning
    # CPUs in _WIDEN_THROUGH_YMM_CPUS; doc/x86_vectors.md, "ZMM registers").
    widen_through_ymm: bool = False
    # Scalar loads into xmm16 to xmm31 as `vmovq` or `vmovd`.
    integer_scalar_evex_loads: bool = False
    # Order the bodies of innermost one-block loops by earliest start after
    # allocation (x86/loop_order.py), for CPUs in _LOOP_LATENCY_ORDER_CPUS.
    loop_latency_order: bool = False
    # The cycles of a floating-point addition, multiplication and fused
    # multiply-add of the tuning CPU, from its scheduling model; None when
    # optimizing for size. They decide which sums of products a loop carries
    # are fused (isel/contraction.py).
    float_latencies: tuple[int, int, int] | None = None
    # The pipes the same three hold, as FLOAT_PORTS of x86/gen/features.py
    # has them: how many cycles the sums of a block take at least
    # (isel/sum_trees.py).
    float_ports: tuple[tuple[tuple[int, int], ...], ...] = ()
    # Call through a loaded pointer with the load folded in, `call *mem`;
    # off where that slows the loads and stores of stack slots around it
    # (tuning CPUs in _REGISTER_CALL_TARGET_CPUS), unless for size.
    fold_call_target_loads: bool = True
    # Protect pointer computations needed as values from address-mode folding.
    isel_am_protect: bool = True
    # Fold shared pointer sums into latency-critical loads of their block in
    # loops (`latency_address_folds()`); off when optimizing for size.
    isel_am_latency_folds: bool = True
    # Load an argument from its incoming stack slot wherever it is needed,
    # rather than once in the entry in the order of its memory state: the
    # allocator then recreates the value from that slot and stores it nowhere.
    stack_argument_homes: bool = False
    # Turn CMOV groups of innermost loops into branches where that shortens
    # the loop's critical path (x86/cmov_conversion.py).
    cmov_conversion: bool = True
    # Copy blocks that leave the function into the predecessors that jump
    # there (scheduler/tail_duplication.py), counting the terminator: before
    # register allocation one with several such predecessors, after it any,
    # where the count includes the epilogue. 0 copies nothing, as in a
    # function compiled for size.
    early_tail_duplication: int = 3
    tail_duplication: int = 2
    # After layout, copy a block of a lone `ret` in place of each jump to
    # it that layout left taken (`duplicate_return_targets()`): with the
    # limits above at 0, a function compiled for size would otherwise
    # trade one-byte returns for jumps of two or five.
    bare_return_copies: bool = False
    # After layout, copy a block in a loop that ends in a conditional
    # branch, of at most this many instructions with the branch, into the
    # predecessors that jump to it and run at least `branch_tail_share`
    # times as often (scheduler/tail_duplication.py). 0 copies nothing.
    branch_tail_duplication: int = 6
    branch_tail_share: float = 0.25
    # Keep one copy of blocks that emit the same instructions and lead to
    # the same blocks (scheduler/block_merging.py).
    merge_blocks: bool = True
    # Which edge of a branch block layout lets fall through on a frequency
    # tie (scheduler/block_layout.py): the not-taken one, except for the
    # next test of an else-if ladder on one value.
    layout_ties: LayoutTies = LayoutTies.LADDERS
    # Share the instructions that blocks end in, when there are at least
    # this many, the terminator included: the blocks that run at most
    # `common_tail_frequency` times per call of the function jump to the
    # one copy (doc/block_merging.md). 0 shares nothing.
    common_tails: int = 3
    common_tail_frequency: float = 0.05
    # Push spill stores that come before anything else uses the frame in
    # the block setting it up, moving the frame's SUB below them
    # (x86/frame.py, `setup_stores()`).
    prologue_spill_pushes: bool = True
    # In a function compiled for size, frame layout pushes a callee-saved
    # register the allocator saves wherever at most this share of the frame
    # setup block's weight returns without passing one of its stores, rather
    # than only where the stores run as often as that block (`_pushes()` of
    # x86/frame.py): bytes count there, not executed instructions. 1.0
    # pushes every one; None, for a function compiled for speed, keeps the
    # frequency test. See doc/x86_isel.md, "Pushing callee-saved registers".
    size_push_share: float | None = None
    # Push only those stores that keep the frame its size: none whose slot
    # shares its offset with other objects through stack coloring, and none
    # if alignment would grow the frame. Off: pushes are worth some stack.
    compact_frame: bool = False
    # Unfactor computed-goto dispatches after allocation, when calls and
    # shared landing-register assignments are fixed. Count the terminator.
    indirect_tail_duplication: int = 10
    # Before allocation, in a function with calls, where each copy gets an
    # epilogue: copy a return only when every predecessor jumping to it runs at
    # least this often per call of the function. 0 copies regardless, which
    # measured fastest; a threshold trades some of that for code size.
    early_tail_duplication_frame_frequency: float = 0.0
    jump_tables: bool = True
    # The registers zeroed in front of returns and tail calls,
    # `"zero-call-used-regs"` (x86/zero_call_used_regs.py): "skip" for none.
    zero_call_used_regs: str = "skip"
    # Calls in tail position may become tail jumps; `"disable-tail-calls"`
    # turns that off for all but `musttail` calls, as in LLVM's LowerCall.
    tail_calls: bool = True
    # The share of a jump table's range that must be cases, as LLVM's
    # getMinimumJumpTableDensity(): 10%, or 40% when optimizing for size.
    jump_table_density: float = 0.1
    # The object format, from the target triple unless a command line says
    # otherwise; Mach-O implies Darwin's thread-local variables.
    object_format: ObjectFormat = ObjectFormat.ELF
    # Explicit ELF static relocation with the small code model.
    static_relocation: bool = False
    # The proofs and work limits of the memory queries: which stores a load
    # may be moved past or forwarded across (isel/memory_disambiguate.py).
    disambiguation: DisambiguationPolicy = DEFAULT_DISAMBIGUATION
    # Position-independent code that is not for an executable: the module has
    # a "PIC Level" flag and no "PIE Level". It decides the default TLS
    # models, as LLVM's TargetMachine::getTLSModel() (x86/isel/thread_local.py).
    shared_library: bool = False
    # %fs:0 holds the thread pointer itself, so an address relative to it
    # can use the %fs segment instead of loading it: LLVM relies on this for
    # glibc, Android and Fuchsia only (X86DAGToDAGISel::matchLoadInAddress).
    thread_pointer_segment: bool = True
    # General and local dynamic call through TLS descriptors (`-mtls-dialect=
    # gnu2`, llc's -enable-tlsdesc) instead of __tls_get_addr: by default on
    # Fuchsia only, as LLVM's Triple::hasDefaultTLSDESC().
    tls_descriptors: bool = False
    # The module flag "RtLibUseGOT" (clang's -fno-plt): calls of runtime
    # functions introduced by lowering go through the GOT, not the PLT.
    rtlib_use_got: bool = False

    @property
    def has_frame_pointer(self) -> bool:
        """Whether the function keeps a frame record, RBP pointing at it
        (TargetOptions::DisableFramePointerElim())."""
        assert self.frame_pointer is not FramePointerKind.UNDECIDED, (
            "the frame pointer is decided by instruction selection"
        )
        return self.frame_pointer is FramePointerKind.ALL

    @property
    def reserve_frame_pointer(self) -> bool:
        """Whether RBP must keep the caller's value or the frame record and so
        stays out of allocation (TargetOptions::FramePointerIsReserved())."""
        assert self.frame_pointer is not FramePointerKind.UNDECIDED, (
            "the frame pointer is decided by instruction selection"
        )
        return self.frame_pointer is not FramePointerKind.NONE


# The kinds clang and LLVM know (llvm::ZeroCallUsedRegs).
ZERO_CALL_USED_REGS_KINDS = frozenset(
    (
        "skip",
        "used-gpr-arg",
        "used-gpr",
        "used-arg",
        "used",
        "all-gpr-arg",
        "all-gpr",
        "all-arg",
        "all",
    )
)


class UnsupportedAttributeError(RefusedInputError):
    """A function attribute that asks for code we do not generate."""


# Function attributes the policy acts on.
_HANDLED = frozenset(
    (
        "frame-pointer",
        "target-cpu",
        "tune-cpu",
        "target-features",
        "min-legal-vector-width",
        "prefer-vector-width",
        "warn-stack-size",
        "probe-stack",
        "stack-probe-size",
        "no-stack-arg-probe",
        "optsize",
        "minsize",
        # Without a profile, frame layout pushes every callee-saved register
        # the allocator saves (`size_push_share`).
        "cold",
        "no-jump-tables",
        # Unwind tables (doc/x86_unwind.md), whichever kind it asks for.
        "uwtable",
        "nounwind",
        "naked",
        # The floating-point environment may change: llvm.set.rounding is
        # selected, and llvm2mir refuses the operations that assume the
        # default environment in such a function (doc/x86_isel.md).
        "strictfp",
        # No call but a `musttail` one becomes a tail jump, and no return is
        # copied to make one (`tail_calls`, isel/tail_returns.py).
        "disable-tail-calls",
        # Calls of the C library's functions stay calls: clang's
        # -fno-builtin, `no-builtin-NAME` for one function
        # (`builtin_disabled()` in isel/calls.py).
        "no-builtins",
        # Callee attributes consumed at call sites by builtin recognition,
        # GOT call selection and the abnormal-edge model, respectively.
        "nobuiltin",
        "nonlazybind",
        "returns_twice",
        # Frames already leave the red zone unused.
        "noredzone",
        # Registers zeroed before returning (x86/zero_call_used_regs.py).
        "zero-call-used-regs",
    )
)
# `no-builtin-NAME`, clang's -fno-builtin-NAME, as "no-builtins" for NAME.
_HANDLED_PREFIXES = ("no-builtin-",)
# Function attributes that are facts about the function or permissions to
# optimize more: code that ignores them is still correct.
_NO_EFFECT = frozenset(
    (
        # Facts the optimizer established or the frontend promises.
        "memory",
        "mustprogress",
        "nofree",
        "nosync",
        "willreturn",
        "norecurse",
        "noreturn",
        "nocallback",
        "speculatable",
        "hot",
        "noinline",
        "alwaysinline",
        "inlinehint",
        "local_unnamed_addr",
        "null_pointer_is_valid",
        "nocreateundeforpoison",
        "nodivergencesource",
        # Inlining, outlining and interprocedural contracts. Lindwurm does
        # not run an inliner or outliner or rename functions.
        "flatten",
        "builtin",
        "noduplicate",
        "noipa",
        "nooutline",
        "inline-max-stacksize",
        "no-inline-line-tables",
        "sample-profile-suffix-elision-policy",
        "profile-checksum-mismatch",
        "profile-sample-accurate",
        "use-sample-profile",
        "thinlto-internalize",
        "fmv-features",
        "optdebug",
        "optforfuzzing",
        "noprofile",
        "skipprofile",
        # Coroutines, diagnostics, profiling and frontend annotations that
        # are handled in IR before the x86 backend runs.
        "coro_elide_safe",
        "coro_only_destroy_when_complete",
        "presplitcoroutine",
        "cfi-canonical-jump-table",
        "device-init",
        "instcombine-no-verify-fixpoint",
        # PassBuilder inserts the pre-inlining hooks while optimizing IR.
        # TargetPassConfig owns the distinct *-inlined spellings.
        "instrument-function-entry",
        "instrument-function-exit",
        "memprof",
        "modular-format",
        "kernel",
        "no_openmp",
        "no_openmp_constructs",
        "no_openmp_routines",
        "objc_arc_inert",
        "sycl-module-id",
        "thunk",
        # Interface for GC rewriting and section names for global variables.
        "gc-leaf-function",
        "guard_nocf",
        "instrument",
        "jumptable",
        "bss-section",
        "data-section",
        "relro-section",
        "rodata-section",
        # Sanitizer passes run before the backend, which introduces no
        # sanitizer instrumentation of its own. Attributes that also
        # affect native frames are refused (see doc/x86_attributes.md).
        "disable_sanitizer_instrumentation",
        "no_sanitize_thread",
        "nosanitize_bounds",
        "nosanitize_coverage",
        "sanitize_alloc_token",
        "sanitize_memtag",
        "sanitize_numerical_stability",
        "sanitize_realtime",
        "sanitize_realtime_blocking",
        "sanitize_thread_no_checking_at_run_time",
        # What an allocator is and returns, for the optimizer
        # (doc/memory_disambiguation.md, "Allocation attributes"): the
        # size of the block, from C's alloc_size (jemalloc's je_malloc);
        # alloc, realloc or free and how the block starts out; the family
        # whose free releases it. Clang writes them on the C library's
        # allocators by name, on a definition only from alloc_size or
        # after linking. A fresh block is a separate object only through
        # `noalias` on the return, which is read where calls are.
        "allocsize",
        "allockind",
        "alloc-family",
        "alloc-variant-zeroed",
        # Permissions about floating point.
        "no-trapping-math",
        "no-infs-fp-math",
        "no-nans-fp-math",
        "no-signed-zeros-fp-math",
        "approx-func-fp-math",
        "unsafe-fp-math",
        "less-precise-fpmad",
        # The stack protector (llvm_transform/stack_protector.py) and the
        # size from which `ssp` protects a character array.
        "ssp",
        "sspstrong",
        "sspreq",
        "nossp",
        "stack-protector-buffer-size",
        # Specific to other targets. These do not request x86 code.
        "aarch64-jump-table-hardening",
        "aarch64_in_za",
        "aarch64_in_zt0",
        "aarch64_inout_za",
        "aarch64_inout_zt0",
        "aarch64_new_za",
        "aarch64_new_zt0",
        "aarch64_out_za",
        "aarch64_out_zt0",
        "aarch64_preserves_za",
        "aarch64_preserves_zt0",
        "aarch64_pstate_sm_body",
        "aarch64_pstate_sm_compatible",
        "aarch64_pstate_sm_enabled",
        "aarch64_za_state_agnostic",
        "amdgpu-cluster-dims",
        "amdgpu-expand-waitcnt-profiling",
        "amdgpu-flat-work-group-size",
        "amdgpu-ieee",
        "amdgpu-max-num-workgroups",
        "amdgpu-num-sgpr",
        "amdgpu-num-vgpr",
        "amdgpu-waves-per-eu",
        "backchain",
        "bpf_fastcall",
        "branch-protection-pauth-lr",
        "branch-target-enforcement",
        "cmse_nonsecure_call",
        "cmse_nonsecure_entry",
        "enable-maximal-reconvergence",
        "guarded-control-stack",
        "hlsl.shader",
        "hw-shadow-stack",
        "hybrid_patchable",
        # X86 interrupt handlers are denoted by a calling convention.
        "interrupt",
        "long-call",
        "micromips",
        "mips16",
        "mnop-mcount",
        "mrecord-mcount",
        "no-prototype",
        "nomicromips",
        "nomips16",
        "nvvm.maxclusterrank",
        "nvvm.maxntid",
        "nvvm.minctasm",
        "packed-stack",
        "ptrauth-auth-traps",
        "ptrauth-calls",
        "ptrauth-indirect-gotos",
        "ptrauth-returns",
        "save-fp",
        "save-reg-params",
        "shadowcallstack",
        "short-call",
        "sign-return-address",
        "sign-return-address-key",
        "signal",
        "toc-data",
        "uniform-work-group-size",
        "vscale_range",
        "wasm-export-name",
        "wasm-import-module",
        "wasm-import-name",
        "zos-ppa1-name",
    )
)
# Historically accepted. The machine passes do not yet preserve the source
# call sites for nomerge or honor optnone's request to skip optimization.
_KNOWN_GAPS = frozenset(("nomerge", "optnone"))


_UNSUPPORTED_PARAMETER_ATTRIBUTES = frozenset(
    {"swiftself", "swiftasync", "swifterror", "inalloca", "preallocated"}
)


def _is_sysv_inreg_target(triple: bytes) -> bool:
    triple = triple.lower()
    arch, _, _ = triple.partition(b"-")
    return (
        arch in (b"", b"x86_64", b"amd64")
        and recommended_object_format(triple) is not ObjectFormat.COFF
        and b"uefi" not in triple
        and b"x32" not in triple
    )


def _is_inreg_type(typ: Type) -> bool:
    if isinstance(typ, VectorType):
        if typ.scalable:
            return False
        typ = typ.element_type
    return isinstance(typ, (IntegerType, PointerType)) or typ in (
        typ_half,
        typ_bfloat,
        typ_float,
        typ_double,
        typ_x86_fp80,
    )


def _check_abi_attributes(
    name: str,
    typ: Type,
    attributes: tuple[Attribute, ...],
    *,
    sysv_inreg: bool,
    kind: str = "parameter",
) -> None:
    for attribute in attributes:
        if attribute.is_string:
            continue
        if attribute.name in _UNSUPPORTED_PARAMETER_ATTRIBUTES or (
            attribute.name == "inreg" and not (sysv_inreg and _is_inreg_type(typ))
        ):
            raise UnsupportedAttributeError(
                f"@{name}: unsupported {kind} attribute {attribute.name}"
            )


def _check_declaration(function: Function, sysv_target: bool) -> None:
    accepts_inreg = sysv_target and function.calling_convention in (C, FAST)
    for parameter in function.arguments:
        _check_abi_attributes(
            function.name,
            parameter.type,
            parameter.attributes,
            sysv_inreg=accepts_inreg,
        )
    if function.return_attributes:
        signature = function.value_type
        assert isinstance(signature, FunctionType)
        _check_abi_attributes(
            function.name,
            signature.return_type,
            function.return_attributes,
            sysv_inreg=accepts_inreg,
            kind="return",
        )


def _check_llvm_parameters(function: Function) -> None:
    """Check every call before generic lowering can discard its attributes."""
    triple = function._parent.target_triple if function._parent is not None else b""
    sysv_target = _is_sysv_inreg_target(triple)
    _check_declaration(function, sysv_target)
    for block in function:
        for instruction in block:
            if not isinstance(instruction, CallBase):
                continue
            if any(instruction.argument_attributes) or instruction.return_attributes:
                accepts_inreg = sysv_target and instruction.calling_convention in (
                    C,
                    FAST,
                )
                for argument, attributes in zip(
                    instruction.arguments, instruction.argument_attributes, strict=False
                ):
                    _check_abi_attributes(
                        function.name,
                        argument.type,
                        attributes,
                        sysv_inreg=accepts_inreg,
                    )
                _check_abi_attributes(
                    function.name,
                    instruction.type,
                    instruction.return_attributes,
                    sysv_inreg=accepts_inreg,
                    kind="return",
                )
            callee = instruction.operands[CallBase.OP_target]
            if isinstance(callee, Function):
                _check_declaration(callee, sysv_target)


def check_attributes(function: Function) -> None:
    """Refuse function attributes that ask for code we do not generate."""
    for attribute in (
        *(a for group in function.attribute_groups for a in group.attributes),
        *function.attributes,
    ):
        name = attribute.name
        if (
            name not in _HANDLED
            and name not in _NO_EFFECT
            and name not in _KNOWN_GAPS
            and not name.startswith(_HANDLED_PREFIXES)
        ):
            spelling = f'"{name}"' if attribute.is_string else name
            raise UnsupportedAttributeError(
                f"@{function.name}: unsupported function attribute {spelling}"
            )


# Alignment by tuning CPU, as (function, loop) bytes. LLVM's x86 backend uses
# 16 and 16 for every CPU (X86TargetLowering sets them unconditionally, and
# X86.td has no alignment tuning); GCC keeps per-CPU values. An entry here
# overrides the default for one CPU.
_ALIGNMENT_BY_CPU: dict[str, tuple[int, int]] = {}
_DEFAULT_ALIGNMENT = (16, 16)

# Tuning CPUs whose 64-bit `mulx` delivers the high half as quickly as
# `imul r64, imm` its product, so that dropping the increment and shift
# around the `imul` shortens a division (`high_multiply_division`). Zen 3
# on; Skylake's `mulx` is a cycle slower and two micro-ops, where the
# `imul` form is as quick and takes fewer. LLVM uses the `mulx` form for
# every CPU.
_HIGH_MULTIPLY_DIVISION_CPUS = frozenset({"znver3", "znver4", "znver5", "znver6"})

# Tuning CPUs on which an indirect call with a memory operand, `call *mem`,
# costs a loop that keeps a value in a stack slot across the call up to
# three cycles that `mov mem, %reg; call *%reg` does not, as if it took the
# slot accesses out of Zen's memory renaming: Zen 2 on, which have it
# (`fold_call_target_loads`; doc/x86_isel.md, "Folding loads"). LLVM folds the
# load for every CPU but the Atom line (`slow-two-mem-ops`).
_REGISTER_CALL_TARGET_CPUS = frozenset(
    {"znver2", "znver3", "znver4", "znver5", "znver6"}
)

# Tuning CPUs on which a 512-bit `vpmovzxbd` (or `vpmovzxbq`, `vpmovzxwq`,
# and the sign-extending forms) of an XMM register, in a loop that waits on
# loads missing the cache, slows it by a quarter, though by itself it is as
# quick as the 512-bit extension of a YMM register: Zen 5. Two steps through
# a YMM register take an instruction more and none of that
# (`widen_through_ymm`). LLVM uses the one instruction.
_WIDEN_THROUGH_YMM_CPUS = frozenset({"znver5"})

# Tuning CPUs on which `vpcompress*` and `vcompressp*` with a memory
# destination are microcoded and take well over a hundred cycles, where the
# register forms take a few: Zen 4 (`compress_through_register`). Zen 5's
# memory form is quicker than the register form and a masked store. LLVM
# uses the memory form for every CPU.
_COMPRESS_THROUGH_REGISTER_CPUS = frozenset({"znver4"})


# Tuning CPUs on which `vmovsd`, `vmovss` and `vmovddup` from memory take two
# cycles more in their EVEX form, the one that reaches xmm16 to xmm31, than
# in their VEX form, whatever reads the value: Zen 5. `vmovq`, `vmovd` and
# `vpbroadcastq` do not (`integer_scalar_evex_loads`). LLVM uses the
# floating-point forms.
_SLOW_SCALAR_EVEX_LOAD_CPUS = frozenset({"znver5"})

# Tuning CPUs whose loops gain from an order by earliest start after
# allocation (x86/loop_order.py): Zen 5, where loads that feed long chains
# otherwise fill the floating-point scheduler. Measured there only.
_LOOP_LATENCY_ORDER_CPUS = frozenset({"znver5"})


DEFAULT_POLICY = X86Policy()


def _cpu(name: str) -> tuple[X86Feature, X86Feature]:
    entry = CPUS.get(name)
    if entry is None:
        raise UnsupportedAttributeError(
            f"unknown CPU '{name}'; x86/gen/features.py may be older than the IR"
        )
    return entry


def subtarget_features(
    target_cpu: str, tune_cpu: str, feature_string: str
) -> X86Feature:
    """The features a function compiles with, as LLVM's MCSubtargetInfo sets
    them: the target CPU's features and the tuning CPU's tuning flags, then
    each `+name` or `-name` of `"target-features"` in order. Enabling a
    feature enables what it implies; disabling one disables what implies it.
    """
    features = _cpu(target_cpu)[0] | _cpu(tune_cpu)[1]
    if target_cpu == "generic":
        features |= BASELINE_FEATURES
    for flag in filter(None, feature_string.split(",")):
        sign, name = flag[0], flag[1:]
        member = FEATURE_NAMES.get(name)
        if sign == "-" and member is None:
            # Newer than our tables, and turned off: nothing we know implies
            # it, and turning it off enables nothing. Clang lists every
            # feature it knows this way.
            continue
        if sign not in "+-" or member is None:
            raise UnsupportedAttributeError(
                f"unknown target feature '{flag}'; x86/gen/features.py may be older "
                "than the IR"
            )
        if sign == "+":
            features |= member | IMPLIES.get(member, NO_FEATURES)
        else:
            features &= ~member
            for other, implied in IMPLIES.items():
                if member in implied:
                    features &= ~other
    return features


# Target features that ask for a mitigation we do not generate: thunks for
# indirect branches, fences after loads and before returns, traps after
# returns and indirect jumps, and addresses of globals with a tag.
_UNSUPPORTED_FEATURES = (
    "retpoline",
    "retpoline-indirect-calls",
    "retpoline-indirect-branches",
    "retpoline-external-thunk",
    "lvi-cfi",
    "lvi-load-hardening",
    "seses",
    "harden-sls-ijmp",
    "harden-sls-ret",
    "tagged-globals",
)

# Module flags that do: `-fsanitize=kcfi`. `-fcf-protection` sets
# `cf-protection-branch` and `cf-protection-return`, which are ignored: we
# emit no ENDBR64, but no `.note.gnu.property` either that would claim IBT or
# SHSTK for the object. The linker then leaves the marking off the program and
# the CPU does not enforce them, so the code runs as without the option. Many
# distributions set it by default; a refusal would refuse whole builds.
_UNSUPPORTED_MODULE_FLAGS = ("kcfi",)


def check_hardening(name: str, features: X86Feature, module: Module | None) -> None:
    """Refuse function `name` where `features` or a flag of `module` asks for
    a mitigation we do not generate: code without it would pass for hardened."""
    for feature in _UNSUPPORTED_FEATURES:
        if FEATURE_NAMES[feature] in features:
            raise UnsupportedAttributeError(
                f"@{name}: unsupported hardening: target feature '+{feature}'"
            )
    for flag in _UNSUPPORTED_MODULE_FLAGS:
        if module is not None and module.module_flag(flag):
            raise UnsupportedAttributeError(
                f"@{name}: unsupported hardening: module flag '{flag}'"
            )


def _is_fuchsia(triple: bytes) -> bool:
    return any(c.startswith(b"fuchsia") for c in triple.lower().split(b"-"))


def _thread_pointer_segment(triple: bytes) -> bool:
    """Whether %fs:0 holds the thread pointer, as LLVM assumes for glibc
    (Linux without musl, also an empty triple, which means the host's),
    Android and Fuchsia."""
    if not triple:
        return True
    if _is_fuchsia(triple):
        return True
    components = triple.lower().split(b"-")
    linux = any(component.startswith(b"linux") for component in components[1:])
    return linux and not any(
        component.startswith(b"musl") for component in components[2:]
    )


# The function attributes the policy and the generic passes depend on: what
# MIR keeps of them (`policy_attribute()`), with `no-builtin-NAME`.
POLICY_ATTRIBUTES = frozenset(
    {
        "frame-pointer",
        "target-cpu",
        "tune-cpu",
        "target-features",
        "min-legal-vector-width",
        "prefer-vector-width",
        "warn-stack-size",
        "probe-stack",
        "stack-probe-size",
        "no-stack-arg-probe",
        "optsize",
        "minsize",
        "cold",
        "uwtable",
        "naked",
        "nounwind",
        "no-jump-tables",
        "disable-tail-calls",
        "no-builtins",
        "zero-call-used-regs",
    }
)


def policy_attribute(name: str) -> bool:
    """Whether MIR keeps the function attribute `name`."""
    return name in POLICY_ATTRIBUTES or name.startswith(_HANDLED_PREFIXES)


def policy_attributes(function: Function) -> tuple[Attribute, ...]:
    """The attributes of `function` that its policy depends on, from its
    groups followed by those directly on it."""
    return tuple(
        attribute
        for attribute in (
            *(a for group in function.attribute_groups for a in group.attributes),
            *function.attributes,
        )
        if policy_attribute(attribute.name)
    )


def x86_policy(function: Function) -> X86Policy:
    """Resolve group attributes followed by attributes directly on the function.

    Raises UnsupportedAttributeError for a definition or call attribute
    that requires unsupported lowering.
    """
    check_attributes(function)
    _check_llvm_parameters(function)
    return policy_from_attributes(
        policy_attributes(function),
        name=function.name,
        personality=function.personality is not None,
        module=function._parent,
        profiled=function_entry_count(function.metadata) is not None,
    )


# `size_push_share` of a function compiled for size that has a profile.
# A push runs on the paths that return without the store too; where those
# carry at most half of frame setup's weight, the bytes saved outweigh
# them. Not all of them: the paths training missed are exactly the ones a
# function cold by its profile runs when it does run.
_PROFILED_SIZE_PUSH_SHARE = 0.5


def _size_push_share(
    optimize_for_size: bool, cold_attribute: bool, profiled: bool
) -> float | None:
    """`size_push_share` of a function by its attributes: with a profile,
    `optsize` or `minsize` take the half rule; without one, they and the
    `cold` attribute push every save. A profile adds `cold` to the functions
    it saw entered rarely or never, so with one the attribute alone says
    nothing the blocks' frequencies do not."""
    if optimize_for_size:
        return _PROFILED_SIZE_PUSH_SHARE if profiled else 1.0
    if cold_attribute and not profiled:
        return 1.0
    return None


def cold_policy(policy: X86Policy) -> X86Policy:
    """`policy` for a function whose every block the profile calls cold
    (`COLD`): no padding, and of the choices `optsize` makes those that
    were seen to save bytes there (doc/cold_code.md)."""
    return replace(
        policy,
        function_alignment=1,
        loop_alignment=1,
        small_loop_alignment=1,
        line_runs=False,
        guard_wide_divisions=False,
        memory_inline_max_stores=4,
        memset_inline_max_stores=8,
        select_diamonds=False,
        fold_call_target_loads=True,
        jump_table_density=0.4,
        # Only a profile makes a function cold as a whole.
        size_push_share=_PROFILED_SIZE_PUSH_SHARE,
        early_tail_duplication=0,
        tail_duplication=0,
        bare_return_copies=True,
    )


def _check_mir_parameters(function: MIFunction, triple: bytes) -> None:
    sysv_target = _is_sysv_inreg_target(triple)
    declaration = function.declaration
    if declaration is not None:
        _check_declaration(declaration, sysv_target)
    for block in function:
        for operation in block:
            properties = operation.properties
            if not isinstance(properties, ops.CallProperties):
                continue
            accepts_inreg = sysv_target and properties.calling_convention in (C, FAST)
            for groups in (
                properties.argument_attributes,
                properties.callee_argument_attributes,
            ):
                if any(groups):
                    for argument, attributes in zip(
                        g.call_arguments(operation), groups, strict=False
                    ):
                        if attributes:
                            _check_abi_attributes(
                                function.name,
                                g.value_type(argument),
                                attributes,
                                sysv_inreg=accepts_inreg,
                            )
            _check_abi_attributes(
                function.name,
                properties.function_type.return_type,
                properties.return_attributes + properties.callee_return_attributes,
                sysv_inreg=accepts_inreg,
                kind="return",
            )
            if (
                operation.name in (ops.I_Call, ops.I_Invoke)
                and operation.operands
                and isinstance(
                    callee := g.payload(operation.operands[0].value), Function
                )
            ):
                _check_declaration(callee, sysv_target)


def mir_policy(function: MIFunction) -> X86Policy:
    """The policy of a MIR function, from what MIR holds: its attributes and
    personality, whether a profile calls it cold, the triple and the module
    flags of the module's data."""
    module = function.module
    data = module.data if module is not None else None
    if data is None:
        target = function.target
        data = Module("mir", target_triple=target.triple.encode() if target else b"")
    _check_mir_parameters(function, data.target_triple)
    policy = policy_from_attributes(
        function.attributes,
        name=function.name,
        personality=function.personality is not None,
        module=data,
        profiled=function.profile_counts is not None
        or function.has_property(PROFILED)
        or function.has_property(NEVER_ENTERED),
    )
    return cold_policy(policy) if function.has_property(COLD) else policy


def policy_from_attributes(
    attributes: Iterable[Attribute],
    *,
    name: str,
    personality: bool,
    module: Module | None,
    profiled: bool = False,
) -> X86Policy:
    """The policy of function `name` with `attributes`, a personality or not,
    in `module`, whose triple and module flags count.

    Alignment follows LLVM: the tuning CPU's preference, and none at all in a
    function optimized for size (MachineFunction::getPreferredAlignment(),
    MachineBlockPlacement::alignBlocks()).
    """
    frame_pointer = FramePointerKind.NONE
    target_cpu = "generic"
    tune_cpu: str | None = None
    feature_string = ""
    # Without the attribute LLVM assumes that 512-bit values may be present,
    # whatever width the function prefers (X86TargetMachine::getSubtargetImpl()).
    min_legal_vector_width = 512
    prefer_vector_width = 0
    warn_stack_size: int | None = None
    probe_stack = False
    probe_size = 4096
    no_stack_arg_probe = False
    optimize_for_size = False
    minimum_size = False
    cold_attribute = False
    jump_tables = True
    tail_calls = True
    uwtable = False
    naked = False
    nounwind = False
    zero_call_used_regs = "skip"
    for attribute in attributes:
        if attribute.name == "frame-pointer":
            try:
                frame_pointer = FramePointerKind(attribute.argument)
                if frame_pointer is FramePointerKind.UNDECIDED:
                    raise ValueError
            except ValueError:
                raise UnsupportedAttributeError(
                    f'@{name}: unsupported "frame-pointer"="{attribute.argument}"'
                ) from None
        elif attribute.name == "target-cpu" and isinstance(attribute.argument, str):
            target_cpu = attribute.argument
        elif attribute.name == "tune-cpu" and isinstance(attribute.argument, str):
            tune_cpu = attribute.argument
        elif attribute.name == "target-features" and isinstance(
            attribute.argument, str
        ):
            feature_string = attribute.argument
        elif attribute.name == "min-legal-vector-width" and isinstance(
            attribute.argument, str
        ):
            if attribute.argument.isascii() and attribute.argument.isdecimal():
                min_legal_vector_width = int(attribute.argument)
        elif attribute.name == "prefer-vector-width" and isinstance(
            attribute.argument, str
        ):
            if attribute.argument.isascii() and attribute.argument.isdecimal():
                prefer_vector_width = int(attribute.argument)
        elif attribute.name == "cold" and not attribute.is_string:
            cold_attribute = True
        elif attribute.name in ("optsize", "minsize"):
            optimize_for_size = True
            minimum_size = minimum_size or attribute.name == "minsize"
        elif attribute.name == "uwtable" and not attribute.is_string:
            uwtable = True
        elif attribute.name == "naked" and not attribute.is_string:
            naked = True
        elif attribute.name == "nounwind" and not attribute.is_string:
            nounwind = True
        elif attribute.name == "no-jump-tables":
            if attribute.argument not in ("true", "false"):
                raise UnsupportedAttributeError("no-jump-tables requires true or false")
            jump_tables = attribute.argument == "false"
        elif attribute.name == "disable-tail-calls":
            if attribute.argument not in ("true", "false"):
                raise UnsupportedAttributeError(
                    "disable-tail-calls requires true or false"
                )
            tail_calls = attribute.argument == "false"
        elif attribute.name == "warn-stack-size":
            limit = attribute.argument
            if (
                not isinstance(limit, str)
                or not limit.isascii()
                or not limit.isdecimal()
                or int(limit) >= 1 << 64
            ):
                raise UnsupportedAttributeError(
                    f'@{name}: invalid "warn-stack-size"="{limit}"'
                )
            warn_stack_size = int(limit)
        elif attribute.name == "probe-stack":
            if attribute.argument != "inline-asm":
                raise UnsupportedAttributeError(
                    f'@{name}: unsupported "probe-stack"="{attribute.argument}"'
                )
            probe_stack = True
        elif attribute.name == "stack-probe-size":
            size = attribute.argument
            if not isinstance(size, str) or not size.isascii() or not size.isdecimal():
                raise UnsupportedAttributeError(
                    f'@{name}: invalid "stack-probe-size"="{size}"'
                )
            probe_size = int(size)
            if not 16 <= probe_size < 1 << 31 or probe_size % 16:
                raise UnsupportedAttributeError(
                    f'@{name}: unsupported "stack-probe-size"="{size}"'
                )
        elif attribute.name == "no-stack-arg-probe":
            no_stack_arg_probe = True
        elif attribute.name == "zero-call-used-regs":
            if attribute.argument not in ZERO_CALL_USED_REGS_KINDS:
                raise UnsupportedAttributeError(
                    f'@{name}: unsupported "zero-call-used-regs"="{attribute.argument}"'
                )
            zero_call_used_regs = str(attribute.argument)
    # As X86TargetMachine: "x86-64", the default of many front ends, asks for
    # generic tuning unless a tune-cpu says otherwise.
    if tune_cpu is None:
        tune_cpu = "generic" if target_cpu == "x86-64" else target_cpu
    features = subtarget_features(target_cpu, tune_cpu, feature_string)
    check_hardening(name, features, module)
    function_alignment, loop_alignment = _ALIGNMENT_BY_CPU.get(
        tune_cpu, _DEFAULT_ALIGNMENT
    )
    small_loop_alignment = 32 if loop_alignment > 1 else 1
    if optimize_for_size:
        function_alignment = loop_alignment = small_loop_alignment = 1
    size_push_share = _size_push_share(optimize_for_size, cold_attribute, profiled)
    # A function made on its own, as by some unit tests, has no module.
    triple = module.target_triple if module is not None else b""
    policy = X86Policy(
        naked=naked,
        size_push_share=size_push_share,
        object_format=recommended_object_format(triple),
        shared_library=module is not None
        and bool(module.module_flag("PIC Level"))
        and not module.module_flag("PIE Level"),
        thread_pointer_segment=_thread_pointer_segment(triple),
        tls_descriptors=_is_fuchsia(triple),
        rtlib_use_got=module is not None and bool(module.module_flag("RtLibUseGOT")),
        frame_pointer_attribute=frame_pointer,
        unwind_table=not naked and (uwtable or not nounwind or personality),
        # As X86ISelDAGToDAG and X86FixupLEAs: size wins over speed here.
        use_inc_dec=optimize_for_size or X86Feature.TuningSlowIncDec not in features,
        guard_wide_divisions=not optimize_for_size
        and X86Feature.TuningSlowDivide64 in features,
        target_cpu=target_cpu,
        tune_cpu=tune_cpu,
        features=features,
        min_legal_vector_width=min_legal_vector_width,
        prefer_vector_width=prefer_vector_width,
        warn_stack_size=warn_stack_size,
        stack_probe_size=probe_size if probe_stack and not no_stack_arg_probe else None,
        function_alignment=function_alignment,
        loop_alignment=loop_alignment,
        small_loop_alignment=small_loop_alignment,
        line_runs=small_loop_alignment > 1,
        memory_inline_max_stores=4 if optimize_for_size else 8,
        memset_inline_max_stores=8 if optimize_for_size else 16,
        expand_memcmp=not minimum_size,
        long_powi_products=not optimize_for_size,
        promote_imm16_compares=not minimum_size
        and X86Feature.TuningFastImm16 not in features,
        select_diamonds=not optimize_for_size,
        shared_conditional_tails=not optimize_for_size,
        high_multiply_division=not optimize_for_size
        and tune_cpu in _HIGH_MULTIPLY_DIVISION_CPUS
        and X86Feature.FeatureBMI2 in features,
        split_serial_multiply=not optimize_for_size and tune_cpu == "znver5",
        compress_through_register=not optimize_for_size
        and tune_cpu in _COMPRESS_THROUGH_REGISTER_CPUS
        and X86Feature.FeatureBMI2 in features,
        widen_through_ymm=not optimize_for_size and tune_cpu in _WIDEN_THROUGH_YMM_CPUS,
        integer_scalar_evex_loads=tune_cpu in _SLOW_SCALAR_EVEX_LOAD_CPUS,
        float_latencies=None
        if optimize_for_size
        else FLOAT_LATENCIES.get(tune_cpu, FLOAT_LATENCIES["generic"]),
        float_ports=FLOAT_PORTS.get(tune_cpu, FLOAT_PORTS["generic"]),
        loop_latency_order=tune_cpu in _LOOP_LATENCY_ORDER_CPUS,
        fold_call_target_loads=optimize_for_size
        or tune_cpu not in _REGISTER_CALL_TARGET_CPUS,
        isel_am_latency_folds=not optimize_for_size,
        jump_tables=jump_tables,
        tail_calls=tail_calls,
        zero_call_used_regs=zero_call_used_regs,
        jump_table_density=0.4 if optimize_for_size else 0.1,
    )
    if optimize_for_size:
        # No copies of returns, as each repeats the epilogue and its
        # unwind rows, where a jump to the one return is two bytes; only a
        # lone `ret`, shorter than any jump, is copied after layout
        # (doc/tail_duplication.md, "Limits").
        policy = replace(
            policy,
            early_tail_duplication=0,
            tail_duplication=0,
            bare_return_copies=True,
        )
    return policy


def has_calls(function: MIFunction) -> bool:
    """Ordinary selected calls; tail jumps do not require a caller's frame,
    nor does inline assembly, which only clobbers registers."""
    return any(
        operation.has_trait(IS_CALL)
        for block in function.blocks
        for operation in block.operations
    )


def decide_frame_pointer(function: MIFunction, policy: X86Policy) -> X86Policy:
    """The policy with the frame pointer decided for the selected `function`.

    A dynamic stack keeps a frame record, since the stack pointer moves in the
    body and only RBP stays put, and so does a function that reads its frame
    address, which is RBP. NON_LEAF keeps one in a function that calls
    out and reserves RBP everywhere; NON_LEAF_NO_RESERVE reserves it only
    where it keeps the record. Tail calls do not count as calls.
    """
    assert policy.frame_pointer is FramePointerKind.UNDECIDED, (
        "the frame pointer is decided once"
    )
    kind = policy.frame_pointer_attribute
    if function.has_property(DYNAMIC_STACK) or function.has_property(
        FRAME_ADDRESS_TAKEN
    ):
        kind = FramePointerKind.ALL
    elif kind in (FramePointerKind.NON_LEAF, FramePointerKind.NON_LEAF_NO_RESERVE):
        if has_calls(function):
            kind = FramePointerKind.ALL
        elif kind is FramePointerKind.NON_LEAF:
            kind = FramePointerKind.RESERVED
        else:
            kind = FramePointerKind.NONE
    return replace(policy, frame_pointer=kind)


def function_policy(function: MIFunction) -> X86Policy:
    """The decided policy instruction selection, or parsing MIR, stored."""
    policy = function.policy
    assert isinstance(policy, X86Policy), f"{function.name} has no x86 policy"
    return policy
