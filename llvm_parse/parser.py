from __future__ import annotations

import sys
from collections.abc import Callable
from dataclasses import dataclass
from io import StringIO
from typing import TextIO, TypeVar, cast

from llvm_ir.attributes import Attribute, AttributeGroup
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.calling_convention import (
    CALLING_CONVENTION_KEYWORDS,
    RISCV_VLS_CALLING_CONVENTIONS,
    RISCV_VLS_KEYWORD,
)
from llvm_ir.calling_convention import C as CALLING_CONVENTION_C
from llvm_ir.constants import (
    BlockAddress,
    BlockLabel,
    ConstantAggregateZero,
    ConstantArray,
    ConstantExprOpcode,
    ConstantInt,
    ConstantPtrAuth,
    ConstantSplat,
    ConstantStruct,
    ConstantVector,
    DSOLocalEquivalent,
    NoCFIValue,
)
from llvm_ir.data_layout import DataLayout, LayoutError
from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.float_format import (
    DOUBLE,
    FORMATS,
    FloatLiteralError,
    convert,
    float_type_bits,
    parse_double_double_literal,
    parse_float_literal,
)
from llvm_ir.function import Argument, Function
from llvm_ir.globals import (
    Comdat,
    ComdatSelectionKind,
    GlobalAlias,
    GlobalIFunc,
    GlobalValue,
    GlobalVariable,
    SanitizerFlag,
    is_local_linkage,
    is_valid_declaration_linkage,
)
from llvm_ir.instructions import (
    ALLOWED_FLAGS,
    ATOMIC_RMW_OPERATIONS,
    FAST_MATH_FLAGS,
    FCMP_PREDICATES,
    FLAG_AFN,
    FLAG_ARCP,
    FLAG_CONTRACT,
    FLAG_DISJOINT,
    FLAG_EXACT,
    FLAG_NINF,
    FLAG_NNAN,
    FLAG_NNEG,
    FLAG_NONNULL,
    FLAG_NSW,
    FLAG_NSZ,
    FLAG_NUW,
    FLAG_REASSOC,
    FLAG_SAMESIGN,
    ICMP_PREDICATES,
    Add,
    AddrSpaceCast,
    Alloca,
    And,
    AShr,
    AtomicCmpXchg,
    AtomicOrdering,
    AtomicRMW,
    BinOp,
    BitCast,
    Br,
    Call,
    CallBase,
    CallBr,
    CastInst,
    CatchPad,
    CatchRet,
    CatchSwitch,
    CleanupPad,
    CleanupRet,
    DbgRecord,
    ExtractElement,
    ExtractValue,
    FAdd,
    FCmp,
    FDiv,
    Fence,
    FMul,
    FNeg,
    FPExt,
    FPToSI,
    FPToUI,
    FPTrunc,
    Freeze,
    FRem,
    FSub,
    FuncletPad,
    GetElementPtr,
    ICmp,
    IndirectBr,
    InlineAsm,
    InsertElement,
    InsertValue,
    IntToPtr,
    Invoke,
    LandingPad,
    LandingPadClause,
    Load,
    LShr,
    MetadataAsValue,
    Mul,
    Or,
    Phi,
    Predicate,
    PtrToAddr,
    PtrToInt,
    Resume,
    Return,
    SDiv,
    Select,
    SExt,
    Shl,
    ShuffleVector,
    SIToFP,
    SRem,
    Store,
    Sub,
    Switch,
    TailCallKind,
    Trunc,
    UDiv,
    UIToFP,
    Unreachable,
    URem,
    VAArg,
    Xor,
    ZExt,
    indexed_member_type,
    shuffle_mask,
)
from llvm_ir.intrinsics import (
    assign_intrinsic_attributes,
    lookup_intrinsic,
    upgrade_deposit_extract_intrinsics,
)
from llvm_ir.keywords import InvalidKeywordError
from llvm_ir.linkage import Linkage
from llvm_ir.metadata import (
    MDFieldString,
    MDForwardReference,
    MDInteger,
    MDKeyword,
    MDNode,
    MDSpecializedNode,
    MDString,
    MDTuple,
    Metadata,
    MetadataAttachment,
    NamedMetadata,
    ValueAsMetadata,
)
from llvm_ir.module import Module, default_address_spaces
from llvm_ir.names import format_name
from llvm_ir.target import UnsupportedTargetError
from llvm_ir.thread_local import ThreadLocalMode
from llvm_ir.transform import replace_all_uses_with
from llvm_ir.types import (
    TARGET_HAS_ZERO_INIT,
    ArrayType,
    ByteType,
    FunctionType,
    IdentifiedStructType,
    IntegerType,
    PointerType,
    StructType,
    TargetExtType,
    Type,
    VectorType,
    contains_non_global_target_type,
    is_first_class_type,
    is_floating_point_type,
    is_scalable_type,
    is_sized_type,
    is_valid_element_type,
    make_basic_type,
    supports_fast_math_flags,
    target_type_properties,
    typ_bfloat,
    typ_double,
    typ_float,
    typ_fp128,
    typ_half,
    typ_label,
    typ_metadata,
    typ_ppc_fp128,
    typ_token,
    typ_void,
    typ_x86_amx,
    typ_x86_fp80,
)
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.values import Use, Value
from llvm_ir.visibility import Visibility
from llvm_print.print import print_context, print_module, print_type

from .identifiers import (
    IDENTIFIERS,
    id_acq_rel,
    id_acquire,
    id_add,
    id_addrspace,
    id_addrspacecast,
    id_afn,
    id_alias,
    id_align,
    id_alignstack,
    id_alloca,
    id_allocalign,
    id_allockind,
    id_allocptr,
    id_allocsize,
    id_alwaysinline,
    id_and,
    id_any,
    id_appending,
    id_arcp,
    id_ashr,
    id_asm,
    id_atomic,
    id_atomicrmw,
    id_attributes,
    id_available_externally,
    id_bfloat,
    id_bitcast,
    id_blockaddress,
    id_br,
    id_builtin,
    id_byref,
    id_byval,
    id_c,
    id_call,
    id_callbr,
    id_caller,
    id_captures,
    id_catch,
    id_catchpad,
    id_catchret,
    id_catchswitch,
    id_cleanup,
    id_cleanuppad,
    id_cleanupret,
    id_cmpxchg,
    id_code_model,
    id_cold,
    id_comdat,
    id_common,
    id_constant,
    id_contract,
    id_convergent,
    id_coro_only_destroy_when_complete,
    id_datalayout,
    id_dead_on_unwind,
    id_declare,
    id_default,
    id_define,
    id_dereferenceable,
    id_dereferenceable_or_null,
    id_disable_sanitizer_instrumentation,
    id_disjoint,
    id_distinct,
    id_dllexport,
    id_dllimport,
    id_double,
    id_dso_local,
    id_dso_local_equivalent,
    id_dso_preemptable,
    id_elementtype,
    id_eq,
    id_exact,
    id_exactmatch,
    id_extern_weak,
    id_external,
    id_externally_initialized,
    id_extractelement,
    id_extractvalue,
    id_fadd,
    id_false,
    id_fast,
    id_fcmp,
    id_fdiv,
    id_fence,
    id_filter,
    id_float,
    id_fmul,
    id_fn_ret_thunk_extern,
    id_fneg,
    id_fp128,
    id_fpext,
    id_fptosi,
    id_fptoui,
    id_fptrunc,
    id_freeze,
    id_frem,
    id_from,
    id_fsub,
    id_gc,
    id_getelementptr,
    id_global,
    id_half,
    id_hidden,
    id_hot,
    id_icmp,
    id_ifunc,
    id_immarg,
    id_inalloca,
    id_inbounds,
    id_indirectbr,
    id_initialexec,
    id_inlinehint,
    id_inrange,
    id_inreg,
    id_insertelement,
    id_insertvalue,
    id_inteldialect,
    id_internal,
    id_inttoptr,
    id_invoke,
    id_jumptable,
    id_label,
    id_landingpad,
    id_largest,
    id_linkonce,
    id_linkonce_odr,
    id_load,
    id_local_unnamed_addr,
    id_localdynamic,
    id_localexec,
    id_lshr,
    id_memory,
    id_metadata,
    id_minsize,
    id_module,
    id_monotonic,
    id_mul,
    id_mustprogress,
    id_musttail,
    id_naked,
    id_ne,
    id_nest,
    id_ninf,
    id_nnan,
    id_nneg,
    id_no_cfi,
    id_no_sanitize_address,
    id_no_sanitize_hwaddress,
    id_noalias,
    id_nobuiltin,
    id_nocallback,
    id_nocapture,
    id_nocf_check,
    id_nodeduplicate,
    id_noduplicate,
    id_nofpclass,
    id_nofree,
    id_noimplicitfloat,
    id_noinline,
    id_nomerge,
    id_none,
    id_nonlazybind,
    id_nonnull,
    id_noprofile,
    id_norecurse,
    id_noredzone,
    id_noreturn,
    id_nosanitize_bounds,
    id_nosanitize_coverage,
    id_nosync,
    id_notail,
    id_noundef,
    id_nounwind,
    id_nsw,
    id_nsz,
    id_null,
    id_null_pointer_is_valid,
    id_nusw,
    id_nuw,
    id_oeq,
    id_oge,
    id_ogt,
    id_ole,
    id_olt,
    id_one,
    id_opaque,
    id_optdebug,
    id_optforfuzzing,
    id_optnone,
    id_optsize,
    id_or,
    id_ord,
    id_partition,
    id_personality,
    id_phi,
    id_poison,
    id_ppc_fp128,
    id_preallocated,
    id_prefalign,
    id_prefix,
    id_presplitcoroutine,
    id_private,
    id_prologue,
    id_protected,
    id_ptr,
    id_ptrauth,
    id_ptrtoaddr,
    id_ptrtoint,
    id_range,
    id_readnone,
    id_readonly,
    id_reassoc,
    id_release,
    id_resume,
    id_ret,
    id_returned,
    id_returns_twice,
    id_safestack,
    id_samesign,
    id_samesize,
    id_sanitize_address,
    id_sanitize_address_dyninit,
    id_sanitize_hwaddress,
    id_sanitize_memory,
    id_sanitize_memtag,
    id_sanitize_thread,
    id_sdiv,
    id_section,
    id_select,
    id_seq_cst,
    id_sext,
    id_sge,
    id_sgt,
    id_shadowcallstack,
    id_shl,
    id_shufflevector,
    id_sideeffect,
    id_signext,
    id_sitofp,
    id_skipprofile,
    id_sle,
    id_slt,
    id_source_filename,
    id_speculatable,
    id_speculative_load_hardening,
    id_splat,
    id_srem,
    id_sret,
    id_ssp,
    id_sspreq,
    id_sspstrong,
    id_store,
    id_strictfp,
    id_sub,
    id_swiftasync,
    id_swifterror,
    id_swiftself,
    id_switch,
    id_syncscope,
    id_tail,
    id_target,
    id_thread_local,
    id_to,
    id_token,
    id_triple,
    id_true,
    id_trunc,
    id_type,
    id_udiv,
    id_ueq,
    id_uge,
    id_ugt,
    id_uitofp,
    id_ule,
    id_ult,
    id_undef,
    id_une,
    id_unnamed_addr,
    id_uno,
    id_unordered,
    id_unreachable,
    id_unwind,
    id_urem,
    id_uselistorder,
    id_uwtable,
    id_va_arg,
    id_void,
    id_volatile,
    id_vscale,
    id_vscale_range,
    id_weak,
    id_weak_odr,
    id_willreturn,
    id_within,
    id_writable,
    id_writeonly,
    id_x,
    id_x86_amx,
    id_x86_fp80,
    id_xor,
    id_zeroext,
    id_zeroinitializer,
    id_zext,
)
from .scanner import Scanner
from .tokens import (
    AttrGroupID,
    BNumber,
    ComdatName,
    DbgRecordName,
    FloatBitsLiteral,
    FloatLiteral,
    HexDoubleLiteral,
    Identifier,
    IntegerLiteral,
    INumber,
    Label,
    LabelID,
    MetadataName,
    SimpleToken,
    StringLiteral,
    SummaryID,
    Symbol,
    SymbolID,
    Token,
    ValueID,
    ValueName,
    bar,
    comma,
    dotdotdot,
    eos,
    equal,
    error,
    exclaim,
    greater,
    lbracket,
    lcurly,
    less,
    lparen,
    rbracket,
    rcurly,
    rparen,
    star,
)

_TT = TypeVar("_TT", bound=Token, covariant=True)

BASIC_TYPES = {
    id_bfloat: typ_bfloat,
    id_double: typ_double,
    id_float: typ_float,
    id_fp128: typ_fp128,
    id_half: typ_half,
    id_label: typ_label,
    id_metadata: typ_metadata,
    id_ppc_fp128: typ_ppc_fp128,
    id_ptr: PointerType(address_space_id=0),
    id_token: typ_token,
    id_void: typ_void,
    id_x86_amx: typ_x86_amx,
    id_x86_fp80: typ_x86_fp80,
}

# The spellings that give the bits of one particular floating point type.
FLOAT_BITS_PREFIX_TYPES = {
    "0xK": typ_x86_fp80,
    "0xL": typ_fp128,
    "0xM": typ_ppc_fp128,
    "0xH": typ_half,
    "0xR": typ_bfloat,
}

COMDAT_SELECTION_KINDS = {
    id_any: ComdatSelectionKind.ANY,
    id_exactmatch: ComdatSelectionKind.EXACT_MATCH,
    id_largest: ComdatSelectionKind.LARGEST,
    id_nodeduplicate: ComdatSelectionKind.NO_DEDUPLICATE,
    id_samesize: ComdatSelectionKind.SAME_SIZE,
}

SANITIZER_FLAGS = {
    id_no_sanitize_address: SanitizerFlag.NO_SANITIZE_ADDRESS,
    id_no_sanitize_hwaddress: SanitizerFlag.NO_SANITIZE_HWADDRESS,
    id_sanitize_memtag: SanitizerFlag.SANITIZE_MEMTAG,
    id_sanitize_address_dyninit: SanitizerFlag.SANITIZE_ADDRESS_DYNINIT,
}

CODE_MODELS = (b"tiny", b"small", b"kernel", b"medium", b"large")
MAX_ALIGNMENT = 1 << 32

CONSTANT_EXPR_CASTS = {
    id_trunc: ConstantExprOpcode.TRUNC,
    id_bitcast: ConstantExprOpcode.BITCAST,
    id_addrspacecast: ConstantExprOpcode.ADDRSPACECAST,
    id_inttoptr: ConstantExprOpcode.INTTOPTR,
    id_ptrtoint: ConstantExprOpcode.PTRTOINT,
    id_ptrtoaddr: ConstantExprOpcode.PTRTOADDR,
}
CONSTANT_EXPR_BINOPS = {
    id_add: ConstantExprOpcode.ADD,
    id_sub: ConstantExprOpcode.SUB,
    id_xor: ConstantExprOpcode.XOR,
}
CONSTANT_EXPR_VECTOR_OPS = {
    id_extractelement: ConstantExprOpcode.EXTRACTELEMENT,
    id_insertelement: ConstantExprOpcode.INSERTELEMENT,
    id_shufflevector: ConstantExprOpcode.SHUFFLEVECTOR,
}

# What follows the attributes of a function header, in this order.
FUNCTION_HEADER_PROPERTIES = frozenset(
    (
        id_section,
        id_partition,
        id_comdat,
        id_prefalign,
        id_gc,
        id_prefix,
        id_prologue,
        id_personality,
    )
)

# The constant expressions an alias may name without a type in front.
UNTYPED_ALIASEE_STARTS = frozenset(
    (id_bitcast, id_getelementptr, id_addrspacecast, id_inttoptr)
)

# Linkages an alias or ifunc may have.
ALIAS_LINKAGES = frozenset(
    (
        Linkage.EXTERNAL,
        Linkage.PRIVATE,
        Linkage.INTERNAL,
        Linkage.WEAK_ANY,
        Linkage.WEAK_ODR,
        Linkage.LINKONCE_ANY,
        Linkage.LINKONCE_ODR,
        Linkage.AVAILABLE_EXTERNALLY,
    )
)

LINKAGE_KINDS = {
    id_private: Linkage.PRIVATE,
    id_internal: Linkage.INTERNAL,
    id_weak: Linkage.WEAK_ANY,
    id_weak_odr: Linkage.WEAK_ODR,
    id_linkonce: Linkage.LINKONCE_ANY,
    id_linkonce_odr: Linkage.LINKONCE_ODR,
    id_available_externally: Linkage.AVAILABLE_EXTERNALLY,
    id_appending: Linkage.APPENDING,
    id_common: Linkage.COMMON,
    id_extern_weak: Linkage.EXTERNAL_WEAK,
    id_external: Linkage.EXTERNAL,
}

CASTS = {
    id_addrspacecast: AddrSpaceCast,
    id_bitcast: BitCast,
    id_fpext: FPExt,
    id_fptosi: FPToSI,
    id_fptoui: FPToUI,
    id_fptrunc: FPTrunc,
    id_inttoptr: IntToPtr,
    id_ptrtoint: PtrToInt,
    id_ptrtoaddr: PtrToAddr,
    id_sext: SExt,
    id_sitofp: SIToFP,
    id_trunc: Trunc,
    id_uitofp: UIToFP,
    id_zext: ZExt,
}

ATTRIBUTES = {
    id_allocalign,
    id_allocptr,
    id_alwaysinline,
    id_builtin,
    id_cold,
    id_convergent,
    id_coro_only_destroy_when_complete,
    id_dead_on_unwind,
    id_disable_sanitizer_instrumentation,
    id_fn_ret_thunk_extern,
    id_hot,
    id_immarg,
    id_inreg,
    id_inlinehint,
    id_jumptable,
    id_minsize,
    id_mustprogress,
    id_naked,
    id_nest,
    id_noalias,
    id_nobuiltin,
    id_nocallback,
    id_nocapture,
    id_nocf_check,
    id_noduplicate,
    id_nofree,
    id_noimplicitfloat,
    id_noinline,
    id_nomerge,
    id_noprofile,
    id_norecurse,
    id_noredzone,
    id_noreturn,
    id_nosanitize_bounds,
    id_nosanitize_coverage,
    id_nosync,
    id_noundef,
    id_nounwind,
    id_nonlazybind,
    id_nonnull,
    id_null_pointer_is_valid,
    id_optforfuzzing,
    id_optdebug,
    id_optsize,
    id_optnone,
    id_presplitcoroutine,
    id_readnone,
    id_readonly,
    id_returned,
    id_returns_twice,
    id_signext,
    id_safestack,
    id_sanitize_address,
    id_sanitize_hwaddress,
    id_sanitize_memtag,
    id_sanitize_memory,
    id_sanitize_thread,
    id_shadowcallstack,
    id_skipprofile,
    id_speculatable,
    id_speculative_load_hardening,
    id_ssp,
    id_sspreq,
    id_sspstrong,
    id_strictfp,
    id_swiftasync,
    id_swifterror,
    id_swiftself,
    id_willreturn,
    id_writable,
    id_writeonly,
    id_zeroext,
    id_byref,
    id_byval,
    id_elementtype,
    id_inalloca,
    id_preallocated,
    id_sret,
    id_align,
    id_allockind,
    id_allocsize,
    id_dereferenceable,
    id_dereferenceable_or_null,
    id_memory,
    id_nofpclass,
    id_alignstack,
    id_uwtable,
    id_vscale_range,
    id_range,
    id_captures,
}

# The attributes of LLVM 23 (llvm/IR/Attributes.td) the scanner has no
# keyword for, and the function attributes its parser still reads and turns
# into `memory(...)`. Their arguments, if any, are kept as written. Any
# other word in an attribute list ends it, as in LLVM's parser.
ATTRIBUTE_WORDS = frozenset(
    {
        "argmemonly",
        "coro_elide_safe",
        "dead_on_return",
        "denormal_fpenv",
        "flatten",
        "hybrid_patchable",
        "inaccessiblemem_or_argmemonly",
        "inaccessiblememonly",
        "initializes",
        "nocreateundeforpoison",
        "nodivergencesource",
        "noext",
        "noipa",
        "nooutline",
        "sanitize_alloc_token",
        "sanitize_numerical_stability",
        "sanitize_realtime",
        "sanitize_realtime_blocking",
        "sanitize_type",
    }
)

PARAMETER_ATTRS_WITH_TYPE = {
    id_byval,
    id_byref,
    id_preallocated,
    id_inalloca,
    id_sret,
    id_elementtype,
}
PARAMETER_ATTRS_WITH_INT = {
    id_align,
    id_dereferenceable,
    id_dereferenceable_or_null,
    id_alignstack,
}


def _is_attribute_word(t: Token) -> bool:
    return t.__class__ is Identifier and t.value in ATTRIBUTE_WORDS


invalid_type = make_basic_type("invalid type", None)
invalid_symbol = "invalid symbol"
invalid_value = Value(type=invalid_type)

BINOPS = {
    id_add: Add,
    id_sub: Sub,
    id_fadd: FAdd,
    id_fsub: FSub,
    id_mul: Mul,
    id_fmul: FMul,
    id_udiv: UDiv,
    id_sdiv: SDiv,
    id_fdiv: FDiv,
    id_urem: URem,
    id_srem: SRem,
    id_frem: FRem,
    id_shl: Shl,
    id_lshr: LShr,
    id_ashr: AShr,
    id_and: And,
    id_or: Or,
    id_xor: Xor,
}

ATOMIC_ORDERINGS = {
    id_unordered: AtomicOrdering.UNORDERED,
    id_monotonic: AtomicOrdering.MONOTONIC,
    id_acquire: AtomicOrdering.ACQUIRE,
    id_release: AtomicOrdering.RELEASE,
    id_acq_rel: AtomicOrdering.ACQUIRE_RELEASE,
    id_seq_cst: AtomicOrdering.SEQUENTIALLY_CONSISTENT,
}

LANDING_PAD_CLAUSES = {
    id_catch: LandingPadClause.CATCH,
    id_filter: LandingPadClause.FILTER,
}

TAIL_CALL_KINDS = {
    id_tail: TailCallKind.TAIL,
    id_musttail: TailCallKind.MUSTTAIL,
    id_notail: TailCallKind.NOTAIL,
}

INSTRUCTION_FLAGS = {
    id_fast: FAST_MATH_FLAGS,
    id_reassoc: FLAG_REASSOC,
    id_nnan: FLAG_NNAN,
    id_ninf: FLAG_NINF,
    id_nsz: FLAG_NSZ,
    id_arcp: FLAG_ARCP,
    id_contract: FLAG_CONTRACT,
    id_afn: FLAG_AFN,
    id_nuw: FLAG_NUW,
    id_nsw: FLAG_NSW,
    id_exact: FLAG_EXACT,
    id_disjoint: FLAG_DISJOINT,
    id_nneg: FLAG_NNEG,
    id_samesign: FLAG_SAMESIGN,
}

PREDICATES = {
    id_eq: Predicate.EQ,
    id_ne: Predicate.NE,
    id_slt: Predicate.SLT,
    id_sgt: Predicate.SGT,
    id_sle: Predicate.SLE,
    id_sge: Predicate.SGE,
    id_ult: Predicate.ULT,
    id_ugt: Predicate.UGT,
    id_ule: Predicate.ULE,
    id_uge: Predicate.UGE,
    id_oeq: Predicate.OEQ,
    id_one: Predicate.ONE,
    id_olt: Predicate.OLT,
    id_ogt: Predicate.OGT,
    id_ole: Predicate.OLE,
    id_oge: Predicate.OGE,
    id_ord: Predicate.ORD,
    id_uno: Predicate.UNO,
    id_ueq: Predicate.UEQ,
    id_une: Predicate.UNE,
}


type TargetResolver = Callable[[bytes, bytes], tuple[bytes, DataLayout]]


@dataclass(slots=True)
class UnresolvedValueReference(Value):
    name_or_id: str | int

    __eq__ = object.__eq__
    __hash__ = object.__hash__


class UnresolvedGlobal(GlobalValue):
    pass


class InvalidInstruction(Instruction):
    def __init__(self) -> None:
        super().__init__(type=invalid_type, parent=None, operands=())


def _is_valid_vector_element_type(element_type: Type) -> bool:
    # Whether a target extension type may be a vector element is up to the
    # target; this parser does not know and lets it pass.
    return isinstance(
        element_type, (IntegerType, ByteType, PointerType, TargetExtType)
    ) or is_floating_point_type(element_type)


def _scalar_type(type: Type) -> Type:
    return type.element_type if isinstance(type, VectorType) else type


def _bit_width(type: Type) -> int | None:
    """Bits of an integer, byte or floating point type, else None."""
    if isinstance(type, (IntegerType, ByteType)):
        return type.bits
    if is_floating_point_type(type):
        return float_type_bits(type)
    return None


def _type_string(type: Type) -> str:
    """`type` as the printer writes it, for messages."""
    out = StringIO()
    print_type(print_context(out), type)
    return out.getvalue()


def _total_bits(type: Type) -> int | None:
    """Bits of a scalar, or of all elements of a fixed vector of scalars."""
    if isinstance(type, VectorType):
        element_bits = _bit_width(type.element_type)
        if element_bits is None or type.scalable:
            return None
        return element_bits * type.num_elements
    return _bit_width(type)


def _is_valid_cast(opcode: ConstantExprOpcode, source: Type, dest: Type) -> bool:
    if isinstance(source, VectorType) != isinstance(dest, VectorType):
        # A bitcast reinterprets the bits of a whole vector as one scalar, or
        # the other way around; nothing else mixes the two.
        return (
            opcode is ConstantExprOpcode.BITCAST
            and (source_size := _total_bits(source)) is not None
            and source_size == _total_bits(dest)
        )
    if (
        isinstance(source, VectorType)
        and isinstance(dest, VectorType)
        and (source.num_elements, source.scalable) != (dest.num_elements, dest.scalable)
    ):
        # Only a bitcast may regroup the bits of a vector.
        if opcode is not ConstantExprOpcode.BITCAST:
            return False
        source_bits = _bit_width(source.element_type)
        dest_bits = _bit_width(dest.element_type)
        return (
            source_bits is not None
            and dest_bits is not None
            and source.scalable == dest.scalable
            and source_bits * source.num_elements == dest_bits * dest.num_elements
        )
    source, dest = _scalar_type(source), _scalar_type(dest)

    if opcode is ConstantExprOpcode.TRUNC:
        return (
            isinstance(source, IntegerType)
            and isinstance(dest, IntegerType)
            and source.bits > dest.bits
        )
    if opcode is ConstantExprOpcode.INTTOPTR:
        return isinstance(source, IntegerType) and isinstance(dest, PointerType)
    if opcode in (ConstantExprOpcode.PTRTOINT, ConstantExprOpcode.PTRTOADDR):
        return isinstance(source, PointerType) and isinstance(dest, IntegerType)
    if opcode is ConstantExprOpcode.ADDRSPACECAST:
        return (
            isinstance(source, PointerType)
            and isinstance(dest, PointerType)
            and source != dest
        )
    assert opcode is ConstantExprOpcode.BITCAST
    if isinstance(source, PointerType) or isinstance(dest, PointerType):
        return source == dest
    source_bits, dest_bits = _bit_width(source), _bit_width(dest)
    return source_bits is not None and source_bits == dest_bits


def _struct_index(index: Value) -> int | None:
    """Which member an index into a struct selects: an `i32` constant, or a
    vector of them that all say the same."""
    if _scalar_type(index.type) != IntegerType(32):
        return None
    if isinstance(index, ConstantAggregateZero):
        return 0
    elements = index.operands if isinstance(index, ConstantVector) else [index]
    members = {
        element.value if isinstance(element, ConstantInt) else None
        for element in elements
    }
    return members.pop() if len(members) == 1 else None


def _are_valid_gep_indices(source_element_type: Type, indices: list[Value]) -> bool:
    """Whether `indices` walk into `source_element_type`. The first one steps
    over whole elements and fits any type."""
    current = source_element_type
    for index in indices[1:]:
        if isinstance(current, StructType):
            member = _struct_index(index)
            if member is None or not 0 <= member < len(current.element_types):
                return False
            current = current.element_types[member]
        elif isinstance(current, (ArrayType, VectorType)):
            current = current.element_type
        else:
            return False
    return True


def _vector_op_result_type(
    opcode: ConstantExprOpcode, operands: list[Value]
) -> Type | None:
    """The type of a vector constant expression, None for bad operands."""
    types = [operand.type for operand in operands]
    if opcode is ConstantExprOpcode.EXTRACTELEMENT:
        if len(types) != 2:
            return None
        vector, index = types
        if not isinstance(vector, VectorType) or not isinstance(index, IntegerType):
            return None
        return vector.element_type
    if len(types) != 3:
        return None
    if opcode is ConstantExprOpcode.INSERTELEMENT:
        vector, element, index = types
        if (
            not isinstance(vector, VectorType)
            or element != vector.element_type
            or not isinstance(index, IntegerType)
        ):
            return None
        return vector
    assert opcode is ConstantExprOpcode.SHUFFLEVECTOR
    first, second, mask = types
    if (
        not isinstance(first, VectorType)
        or first != second
        or not isinstance(mask, VectorType)
        or mask.element_type != IntegerType(32)
        or mask.scalable != first.scalable
    ):
        return None
    return VectorType(first.element_type, mask.num_elements, mask.scalable)


def _getelementptr_result_type(operands: list[Value]) -> Type:
    """The type of the base, and a vector of it if any operand is a vector."""
    base_type = operands[0].type
    if isinstance(base_type, VectorType):
        return base_type
    for operand in operands[1:]:
        operand_type = operand.type
        if isinstance(operand_type, VectorType):
            return VectorType(
                base_type, operand_type.num_elements, operand_type.scalable
            )
    return base_type


def _is_valid_shuffle_mask(vector_type: Type, mask: Value) -> bool:
    """A constant whose elements are poison or pick one of the elements of the
    two input vectors. A scalable mask can only be all zero or all poison."""
    assert isinstance(vector_type, VectorType)
    try:
        elements = shuffle_mask(mask)
    except ValueError:
        return False
    if elements is None:
        return True
    limit = 2 * vector_type.num_elements
    return all(element is None or 0 <= element < limit for element in elements)


def _is_keyword(token: Token) -> bool:
    return isinstance(token, SimpleToken) and token.value in IDENTIFIERS


def _overloaded_type(function_type: FunctionType) -> Type:
    """The type an intrinsic is most likely overloaded on: what it returns, or
    its first argument if it returns nothing."""
    if function_type.return_type is not typ_void:
        return function_type.return_type
    parameter_types = tuple(function_type.parameter_types)
    return parameter_types[0] if parameter_types else typ_void


def _mangled_type(type: Type) -> str:
    """`type` as intrinsic names spell it: `i32`, `f64`, `p0`, `v4i32`."""
    if isinstance(type, IntegerType):
        return f"i{type.bits}"
    if isinstance(type, PointerType):
        return f"p{type.address_space_id}"
    if isinstance(type, VectorType):
        prefix = "nxv" if type.scalable else "v"
        return f"{prefix}{type.num_elements}{_mangled_type(type.element_type)}"
    if isinstance(type, ArrayType):
        return f"a{type.num_elements}{_mangled_type(type.element_type)}"
    if is_floating_point_type(type):
        mangled = {typ_half: "f16", typ_bfloat: "bf16", typ_float: "f32"}
        mangled.update({typ_double: "f64", typ_x86_fp80: "f80", typ_fp128: "f128"})
        return mangled.get(type, "ppcf128")
    return "isVoid" if type is typ_void else "s"


@dataclass(slots=True)
class PendingBlockAddress:
    """A `blockaddress` whose function has not been defined yet."""

    block_address: BlockAddress
    placeholder: UnresolvedValueReference
    function: str | int
    line: int


class Parser:
    _errors: list[str]
    _module: Module
    _scanner: Scanner
    _t: Token
    _typ_pointer: Type
    # Whether `%name` may refer to a value, i.e. a function body is being read.
    _in_function: bool
    # From the datalayout. A function or call is in the program address space
    # unless it says otherwise. Global variables and allocas are in address
    # space 0 then; theirs only stand behind `addrspace("G")` and `("A")`.
    _program_address_space: int
    _globals_address_space: int
    _alloca_address_space: int
    # An instruction with a list of its own at the end (the indices of an
    # `extractvalue`) has already eaten the comma of its first attachment.
    _attachment_comma_eaten: bool
    # Where the construct being parsed started, if errors should be reported
    # there. The token under the cursor is one ahead, and by the time a
    # definition turns out to be wrong that is often on the next line.
    _error_line: int | None
    # Globals by name and, for the unnamed ones, by number.
    _unresolved_globals: dict[str | int, UnresolvedGlobal]
    _numbered_globals: list[GlobalValue | None]
    _unresolved_refs: list[UnresolvedValueReference]
    _value_map: dict[str, Value]
    _value_array: list[Value | None]
    # `%name` and `%N` types, and where the ones still lacking a definition
    # were first mentioned.
    _named_types: dict[str | int, IdentifiedStructType]
    # `%name = type [4 x i8]`: names for types that are not structs.
    _type_aliases: dict[str | int, Type]
    _undefined_types: dict[str | int, int]
    # The labels of every function defined so far, for `blockaddress`.
    _function_blocks: dict[str | int, dict[str | int, BasicBlock]]
    _pending_block_addresses: list[PendingBlockAddress]
    # Whether a `blockaddress` in a function the text never defines names a
    # `BlockLabel`, as in MIR's data, rather than being an error.
    detached_block_labels: bool
    # `!N` used before its definition: where to put the node once it exists.
    _metadata_patches: list[tuple[int, int, Callable[[MDNode], None]]]
    # Values mentioned inside metadata nodes of the function being read.
    _function_metadata_values: list[ValueAsMetadata]

    def __init__(
        self, scanner: Scanner, *, resolve_target: TargetResolver | None = None
    ) -> None:
        self._resolve_target = resolve_target
        self._target_resolved = False
        self._layout_specification = b""
        self._errors = []
        self._module = Module("")
        self._scanner = scanner
        self._t = error
        self._typ_pointer = PointerType(address_space_id=0)
        self._in_function = False
        self._program_address_space = 0
        self._globals_address_space = 0
        self._alloca_address_space = 0
        self._attachment_comma_eaten = False
        self._error_line = None
        self._unresolved_globals = {}
        self._numbered_globals = []
        self._unresolved_refs = []
        self._value_map = {}
        self._value_array = []
        self._named_types = {}
        self._type_aliases = {}
        self._undefined_types = {}
        self._function_blocks = {}
        self._pending_block_addresses = []
        self.detached_block_labels = False
        self._metadata_patches = []
        self._function_metadata_values = []

    def begin(self) -> None:
        self._next()

    def _error(self, message: str, *, at_token: bool = True) -> None:
        """Report a problem, placed at the token the parser is looking at.

        `at_token=False` is for the ones that belong to the module as a whole
        rather than to a position in it, where the last line read would only
        mislead.
        """
        if at_token:
            line = self._error_line
            if line is None:
                line = self._scanner.token_line
            message = f"line {line}: {message}"
        sys.stderr.write(f"{message}\n")
        self._errors.append(message)
        self._scanner.diagnostics.append(message)

    def _next(self) -> None:
        self._t = self._scanner.scan()

    def _eat(self, token: Token) -> None:
        assert self._t is token
        self._next()

    def _eat_cls(self, cls: type[Token]) -> None:
        assert self._t.__class__ is cls
        self._next()

    def _expect(self, token: Token) -> Token | None:
        t = self._t
        if t is not token:
            self._error(f"Expected '{token}', got '{t}'")
            self._next()
            return None
        result = t
        self._next()
        return result

    def _expect_cls(self, cls: type[_TT]) -> _TT | None:
        t = self._t
        if t.__class__ is not cls:
            self._error(f"Expected {cls.__name__}, got '{t}'")
            return None
        result = cast(_TT, t)
        self._next()
        return result

    def _maybe_eat(self, token: Token) -> Token | None:
        t = self._t
        if t is token:
            self._next()
            return t
        return None

    def _maybe_eat_word(self, word: str) -> bool:
        """A word that is no keyword of its own, such as a recent addition."""
        t = self._t
        if t.__class__ is Identifier and t.value == word:
            self._next()
            return True
        return False

    def _maybe_eat_cls(self, cls: type[_TT]) -> _TT | None:
        t = self._t
        if t.__class__ is cls:
            self._next()
            return cast(_TT, t)
        return None

    def _error_on_eos(self) -> bool:
        if self._t is eos:
            self._error("Unexpected end of stream")
            return True
        return False

    def _maybe_parse_linkage(self) -> Linkage | None:
        if linkage := LINKAGE_KINDS.get(self._t):
            self._next()
            return linkage
        return None

    def _maybe_parse_dso_local(self) -> bool:
        # The cases linkage and visibility imply are folded in by
        # `GlobalValue.maybe_set_dso_local()`.
        if self._maybe_eat(id_dso_local):
            return True
        if self._maybe_eat(id_dso_preemptable):
            return False
        return False

    def _maybe_parse_visibility(self, linkage: Linkage) -> Visibility:
        if self._maybe_eat(id_default):
            visibility = Visibility.DEFAULT
        elif self._maybe_eat(id_hidden):
            visibility = Visibility.HIDDEN
        elif self._maybe_eat(id_protected):
            visibility = Visibility.PROTECTED
        else:
            return Visibility.DEFAULT

        if is_local_linkage(linkage) and visibility is not Visibility.DEFAULT:
            self._error("Symbol with local linkage must have default visibility")
            return Visibility.DEFAULT
        return visibility

    def _maybe_parse_dll_storage_class(
        self, linkage: Linkage, dso_local: bool
    ) -> DLLStorageClass:
        if self._maybe_eat(id_dllimport):
            dll_storage_class = DLLStorageClass.DLLIMPORT
        elif self._maybe_eat(id_dllexport):
            dll_storage_class = DLLStorageClass.DLLEXPORT
        else:
            return DLLStorageClass.DEFAULT

        if is_local_linkage(linkage):
            self._error("Symbol with local linkage cannot have a DLL storage class")
            return DLLStorageClass.DEFAULT
        if dso_local and dll_storage_class is DLLStorageClass.DLLIMPORT:
            # An imported symbol lives in another DSO by definition.
            self._error("dso_location and DLL storage class mismatch")
            return DLLStorageClass.DEFAULT
        return dll_storage_class

    def _maybe_parse_thread_local(self) -> ThreadLocalMode | None:
        if not self._maybe_eat(id_thread_local):
            return None
        if self._maybe_eat(lparen) is None:
            return ThreadLocalMode.GENERAL_DYNAMIC
        t = self._t
        if t is id_localdynamic:
            tlm = ThreadLocalMode.LOCAL_DYNAMIC
        elif t is id_initialexec:
            tlm = ThreadLocalMode.INITIAL_EXEC
        elif t is id_localexec:
            tlm = ThreadLocalMode.LOCAL_EXEC
        else:
            self._error(f"Expected localdynamic, initialexec or localexec, got '{t}'")
            if t is not rparen:
                self._next()
            self._maybe_eat(rparen)
            return ThreadLocalMode.GENERAL_DYNAMIC
        self._next()
        self._expect(rparen)
        return tlm

    def _maybe_parse_unnamed_addr(self) -> UnnamedAddr:
        if self._maybe_eat(id_unnamed_addr):
            return UnnamedAddr.GLOBAL
        if self._maybe_eat(id_local_unnamed_addr):
            return UnnamedAddr.LOCAL
        return UnnamedAddr.NONE

    def _parse_unsigned(self, what: str) -> int | None:
        t = self._expect_cls(IntegerLiteral)
        if t is None:
            return None
        if t.value < 0:
            self._error(f"{what} must not be negative")
            return None
        return cast(int, t.value)

    def _maybe_parse_addrspace(self, default: int = 0) -> int:
        """`addrspace(N)`, or `default` if there is none."""
        if self._maybe_eat(id_addrspace) is None:
            return default
        self._expect(lparen)
        address_space_id: int | None
        if (symbolic := self._maybe_eat_cls(StringLiteral)) is not None:
            # `addrspace("A")`: one of the address spaces of the datalayout.
            address_space_id = {
                b"A": self._alloca_address_space,
                b"G": self._globals_address_space,
                b"P": self._program_address_space,
            }.get(symbolic.value)
            if address_space_id is None:
                self._error(f"Invalid symbolic addrspace {symbolic}")
        else:
            address_space_id = self._parse_unsigned("Address space")
        self._expect(rparen)
        if address_space_id is None:
            return default
        if address_space_id >= 1 << 24:
            self._error("Address space must fit 24 bits")
            return default
        return address_space_id

    def _parse_array_vector_type(self, is_vector: bool) -> Type:
        """After the `[` or `<`: `N x type` and the closing bracket."""
        scalable = False
        if is_vector and self._maybe_eat(id_vscale) is not None:
            scalable = True
            self._expect(id_x)

        num_elements = self._parse_unsigned("Type dimension")
        if num_elements is None:
            num_elements = 0
        elif num_elements.bit_length() > 64:
            self._error("Type dimension must fit 64 bit")

        self._expect(id_x)

        element_type = self._parse_type()

        if not is_vector:
            self._expect(rbracket)
            if not is_valid_element_type(element_type):
                self._error("Invalid array element type")
                return invalid_type
            return ArrayType(element_type, num_elements)

        self._expect(greater)
        if num_elements == 0:
            self._error("Zero element vector is illegal")
        if not _is_valid_vector_element_type(element_type):
            self._error("Invalid vector element type")
            return invalid_type
        return VectorType(element_type, num_elements, scalable)

    def _parse_struct_body(self) -> list[Type]:
        self._eat(lcurly)
        element_types: list[Type] = []
        if self._maybe_eat(rcurly) is not None:
            return element_types
        while True:
            if self._error_on_eos():
                break
            element_type = self._parse_type()
            if not is_valid_element_type(element_type):
                self._error("Invalid element type for struct")
            element_types.append(element_type)
            if self._maybe_eat(rcurly) is not None:
                break
            if self._expect(comma) is None:
                break
        return element_types

    def _named_type(self, key: str | int) -> IdentifiedStructType:
        """The struct type `%key`, created as a forward reference if it is
        new."""
        named_type = self._named_types.get(key)
        if named_type is None:
            named_type = IdentifiedStructType(key if isinstance(key, str) else None)
            self._named_types[key] = named_type
            self._undefined_types[key] = self._scanner.token_line
            self._module.struct_types.append(named_type)
        return named_type

    def _parse_target_ext_type(self) -> Type:
        """`target("name", types..., ints...)`"""
        self._eat(id_target)
        self._expect(lparen)
        name_token = self._expect_cls(StringLiteral)
        name = name_token.value.decode(errors="surrogateescape") if name_token else ""
        type_parameters: list[Type] = []
        int_parameters: list[int] = []
        while self._maybe_eat(comma) is not None:
            if self._error_on_eos():
                break
            if (integer := self._maybe_eat_cls(IntegerLiteral)) is not None:
                int_parameters.append(integer.value)
            elif int_parameters:
                self._error("Expected integer, types come before the integers")
                break
            else:
                type_parameters.append(self._parse_type())
        self._expect(rparen)
        return TargetExtType(name, type_parameters, int_parameters)

    def _parse_type(self) -> Type:
        t = self._t
        ir_type = BASIC_TYPES.get(t)
        if ir_type is not None:
            self._next()
            if isinstance(ir_type, PointerType):
                ir_type = PointerType(self._maybe_parse_addrspace())
        elif t.__class__ is INumber:
            if not 1 <= t.value < 1 << 23:
                self._error("Bitwidth for integer type out of range")
            ir_type = IntegerType(bits=t.value)
            self._next()
        elif t.__class__ is BNumber:
            if not 1 <= t.value < 1 << 23:
                self._error("Bitwidth for byte type out of range")
            ir_type = ByteType(bits=t.value)
            self._next()
        elif t is lbracket:
            self._next()
            ir_type = self._parse_array_vector_type(is_vector=False)
        elif t is less:
            self._next()
            if self._t is lcurly:
                ir_type = StructType(self._parse_struct_body(), packed=True)
                self._expect(greater)
            else:
                ir_type = self._parse_array_vector_type(is_vector=True)
        elif t is lcurly:
            ir_type = StructType(self._parse_struct_body())
        elif t.__class__ is ValueName or t.__class__ is ValueID:
            ir_type = self._type_aliases.get(t.value)
            if ir_type is None:
                ir_type = self._named_type(t.value)
            self._next()
        elif t is id_target:
            ir_type = self._parse_target_ext_type()
        else:
            self._error(f"Expected type, got '{t}'")
            return invalid_type

        # Suffixes: a function type, or the pointer spellings of old IR.
        while True:
            t = self._t
            if t is lparen:
                ir_type, arguments = self._parse_formal_arguments(
                    return_type=ir_type, accept_names=False
                )
                assert not arguments
            elif t is star:
                self._next()
                ir_type = self._typ_pointer
            elif t is id_addrspace:
                # `T addrspace(N)*` of old IR. The `ptr addrspace(N)` of today
                # has its address space taken above already.
                ir_type = PointerType(self._maybe_parse_addrspace())
                self._expect(star)
            else:
                return ir_type

    def _parse_symbol(self) -> str:
        t = self._expect_cls(Symbol)
        if t is None:
            return invalid_symbol
        return cast(str, t.value)

    def _maybe_parse_value_name_or_id(self) -> str | int | None:
        if (t_name := self._maybe_eat_cls(ValueName)) is not None:
            return cast(str, t_name.value)
        if (t_id := self._maybe_eat_cls(ValueID)) is not None:
            return cast(int, t_id.value)
        return None

    def _value_def(self, name_or_id: str | int | None, value: Value) -> None:
        value_array = self._value_array
        if isinstance(name_or_id, str):
            value_map = self._value_map
            if name_or_id in value_map:
                self._error(f"Multiple definitions for %{name_or_id}")
            self._value_map[name_or_id] = value
            value.name = name_or_id
        elif isinstance(name_or_id, int):
            expected_id = len(value_array)
            if name_or_id < expected_id:
                self._error(
                    "Bad value number. "
                    f"Expected %{expected_id} or greater, got {name_or_id}"
                )
            while len(value_array) < name_or_id:
                value_array.append(None)
        if not isinstance(name_or_id, str):
            # Only what has no name takes a number.
            value_array.append(value)

    def _parse_formal_arguments(
        self, return_type: Type, accept_names: bool
    ) -> tuple[FunctionType, list[Argument]]:
        if self._expect(lparen) is None:
            return FunctionType(invalid_type, (), True), []
        if self._maybe_eat(rparen) is not None:
            return FunctionType(return_type, (), False), []

        arguments: list[Argument] = []
        argument_types: list[Type] = []
        variable_arguments = False
        number = 0
        while True:
            if self._error_on_eos():
                break
            if self._maybe_eat(dotdotdot):
                variable_arguments = True
                self._expect(rparen)
                break
            argument_type = self._parse_type()
            argument_types.append(argument_type)
            attributes = self._maybe_parse_argument_attrs()
            if accept_names:
                name_or_id = self._maybe_parse_value_name_or_id()

                argument = Argument(
                    type=argument_type,
                    number=number,
                    attributes=attributes,
                )
                number += 1
                arguments.append(argument)

                self._value_def(name_or_id, argument)

            if self._maybe_eat(rparen) is not None:
                break
            self._expect(comma)

        function_type = FunctionType(
            return_type, tuple(argument_types), variable_arguments
        )
        return function_type, arguments

    def _maybe_parse_calling_conv(self) -> int:
        """`fastcc` and its like, or `cc <number>`; the C convention if there
        is none."""
        t = self._t
        if isinstance(t, (SimpleToken, Identifier)):
            word = str(t.value)
            number = CALLING_CONVENTION_KEYWORDS.get(word)
            if number is not None:
                self._next()
                return number
            if word == "cc":
                self._next()
                return self._parse_unsigned("Calling convention") or 0
            if word == RISCV_VLS_KEYWORD:
                # `riscv_vls_cc(N)`: one convention per vector length.
                self._next()
                self._expect(lparen)
                length = self._parse_unsigned("Vector length") or 0
                self._expect(rparen)
                number = RISCV_VLS_CALLING_CONVENTIONS.get(length)
                if number is None:
                    self._error("Invalid RISC-V VLS ABI vector length")
                    return CALLING_CONVENTION_C
                return number
            if word[:2] == "cc" and word[2:].isdecimal():
                # Old IR writes the number right behind: `cc10`.
                self._next()
                return int(word[2:])
        return CALLING_CONVENTION_C

    def _maybe_parse_argument_attrs(self) -> tuple[Attribute, ...]:
        attributes = []
        while True:
            t = self._t
            if t in PARAMETER_ATTRS_WITH_TYPE:
                self._next()
                self._expect(lparen)
                argument = self._parse_type()
                self._expect(rparen)
                attributes.append(Attribute(cast(str, t.value), argument))
                continue
            if t in PARAMETER_ATTRS_WITH_INT:
                self._next()
                parenthesized = self._maybe_eat(lparen) is not None
                argument = self._expect_cls(IntegerLiteral)
                if parenthesized:
                    self._expect(rparen)
                elif t is not id_align:
                    self._error(f"Expected parenthesized argument for {t}")
                if argument is not None:
                    attributes.append(Attribute(cast(str, t.value), argument.value))
                continue
            if (string := self._maybe_eat_cls(StringLiteral)) is not None:
                name = string.value.decode("utf-8", errors="surrogateescape")
                string_argument: str | None = None
                if self._maybe_eat(equal) is not None:
                    value = self._expect_cls(StringLiteral)
                    if value is not None:
                        string_argument = value.value.decode(
                            "utf-8", errors="surrogateescape"
                        )
                attributes.append(Attribute(name, string_argument, is_string=True))
                continue
            if t not in ATTRIBUTES and not _is_attribute_word(t):
                break
            self._next()
            argument = self._capture_parenthesized() if self._t is lparen else None
            attributes.append(Attribute(cast(str, t.value), argument))
        return tuple(attributes)

    def _maybe_parse_return_attrs(self) -> tuple[Attribute, ...]:
        return self._maybe_parse_argument_attrs()

    def _parse_function_header(self, define: bool) -> tuple[Function, int | None]:
        """Everything of a function up to its body, and the number it was
        given if it has no name.

        A declaration takes its metadata attachments in front, a definition
        behind the header.
        """
        leading_metadata: list[MetadataAttachment] = []
        if not define:
            while self._t.__class__ is MetadataName:
                self._parse_metadata_attachment(leading_metadata)

        linkage = self._maybe_parse_linkage()
        if linkage is None:
            linkage = Linkage.EXTERNAL
        dso_local = self._maybe_parse_dso_local()
        visibility = self._maybe_parse_visibility(linkage)
        dll_storage_class = self._maybe_parse_dll_storage_class(linkage, dso_local)
        calling_convention = self._maybe_parse_calling_conv()
        return_attributes = self._maybe_parse_return_attrs()
        return_type = self._parse_type()

        name = ""
        number: int | None = None
        if (symbol_id := self._maybe_eat_cls(SymbolID)) is not None:
            number = symbol_id.value
        else:
            name = self._parse_symbol()
        function_type, arguments = self._parse_formal_arguments(
            return_type, accept_names=True
        )
        unnamed_addr = self._maybe_parse_unnamed_addr()
        address_space_id = self._maybe_parse_addrspace(self._program_address_space)

        module = self._module
        function = Function(
            _parent=module,
            type=PointerType(address_space_id),
            value_type=function_type,
            name=name,
            linkage=linkage,
            visibility=visibility,
            dll_storage_class=dll_storage_class,
            dso_local=dso_local,
            unnamed_addr=unnamed_addr,
            arguments=arguments,
            return_attributes=return_attributes,
        )
        function.calling_convention = calling_convention
        # The list itself: the node of an attachment is defined later in
        # the file, and the patch that fills it in writes into this list.
        function.metadata = leading_metadata
        for argument in arguments:
            argument._parent = function
        attributes: list[Attribute] = []
        while True:
            attributes.extend(
                self._parse_attributes(
                    function.attribute_groups, in_function_header=True
                )
            )
            # `align N` may also stand between the attributes.
            if self._maybe_eat(id_align) is None:
                break
            function.alignment = self._parse_alignment() or 0
            if self._t in FUNCTION_HEADER_PROPERTIES:
                break
        function.attributes = tuple(attributes)

        function.section = self._maybe_parse_string_property(id_section)
        function.partition = self._maybe_parse_string_property(id_partition)
        if self._t is id_comdat:
            function.comdat = self._parse_comdat_reference(name)
        if self._maybe_eat(id_align) is not None:
            function.alignment = self._parse_alignment() or 0
        if self._maybe_eat(id_prefalign) is not None:
            function.preferred_alignment = self._parse_preferred_alignment()
        function.gc = self._maybe_parse_string_property(id_gc)
        if self._maybe_eat(id_prefix) is not None:
            function.set_prefix_data(self._parse_type_and_constant())
        if self._maybe_eat(id_prologue) is not None:
            function.set_prologue_data(self._parse_type_and_constant())
        if self._maybe_eat(id_personality) is not None:
            function.set_personality(self._parse_type_and_constant())

        if define:
            while self._t.__class__ is MetadataName:
                self._parse_metadata_attachment(function.metadata)
        return function, number

    def _maybe_parse_string_property(self, keyword: Token) -> bytes | None:
        """`keyword "string"`, if that is what comes next."""
        if self._maybe_eat(keyword) is None:
            return None
        string = self._expect_cls(StringLiteral)
        return string.value if string is not None else None

    def _parse_alignment(self) -> int | None:
        """The number behind `align`: a power of two."""
        alignment = self._parse_unsigned("Alignment")
        if alignment is None:
            return None
        if alignment.bit_count() != 1:
            self._error("Alignment is not a power of two")
            return None
        if alignment > MAX_ALIGNMENT:
            self._error("Huge alignments are not supported yet")
            return None
        return alignment

    def _parse_preferred_alignment(self) -> int:
        """The `(N)` behind `prefalign`: a power of two, 0 after an error."""
        if self._expect(lparen) is None:
            return 0
        alignment = self._parse_alignment()
        if self._expect(rparen) is None:
            return 0
        return alignment or 0

    def _parse_type_and_value(self) -> Value:
        value_type = self._parse_type()
        return self._parse_value(value_type)

    def _lookup_global(
        self, key: str | int, pointer_type: Type | None = None
    ) -> GlobalValue:
        """The global `@key`, or a stand-in until its definition shows up."""
        global_: GlobalValue | None
        if isinstance(key, str):
            global_ = self._module.symbols.get(key)
        else:
            numbered = self._numbered_globals
            global_ = numbered[key] if key < len(numbered) else None
        if global_ is None:
            unresolved_globals = self._unresolved_globals
            global_ = unresolved_globals.get(key)
            if global_ is None:
                if not isinstance(pointer_type, PointerType):
                    pointer_type = self._typ_pointer
                name = key if isinstance(key, str) else ""
                unresolved = UnresolvedGlobal(pointer_type, name, Linkage.EXTERNAL)
                unresolved_globals[key] = unresolved
                return unresolved
        return global_

    def _parse_global_reference(self, expected_type: Type) -> GlobalValue:
        t = self._t
        assert t.__class__ is Symbol or t.__class__ is SymbolID
        global_ = self._lookup_global(t.value, expected_type)
        if not isinstance(expected_type, PointerType):
            if expected_type is not invalid_type:
                self._error("Global variable reference must have pointer type")
        elif global_.type != expected_type:
            self._error(f"'{t}' is not in the address space of the expected type")
        self._next()
        return global_

    def _parse_value(self, value_type: Type) -> Value:
        value: Value | None
        t = self._t
        cls = t.__class__
        if not self._in_function:
            return self._parse_constant(value_type)

        if cls is ValueName:
            value_name = t.value
            self._next()
            value = self._value_map.get(value_name)
            if value is not None:
                self._check_value_type(value, value_type, value_name)
                return value
            value = UnresolvedValueReference(type=value_type, name_or_id=value_name)
            self._unresolved_refs.append(value)
            return value

        if cls is ValueID:
            value_id = t.value
            self._next()

            value_array = self._value_array
            if value_id < len(value_array):
                value = value_array[value_id]
            else:
                value = None
            if value is None:
                value = UnresolvedValueReference(type=value_type, name_or_id=value_id)
                self._unresolved_refs.append(value)
            else:
                self._check_value_type(value, value_type, value_id)
            return value

        return self._parse_constant(value_type)

    def _check_value_type(
        self, value: Value, expected_type: Type, name_or_id: str | int
    ) -> None:
        """A `%value` has the type of its definition, whatever is written in
        front of the use."""
        if value.type == expected_type or invalid_type in (value.type, expected_type):
            return
        self._error(
            f"'%{name_or_id}' defined with type '{_type_string(value.type)}' "
            f"but expected '{_type_string(expected_type)}'"
        )

    def _parse_type_and_constant(self) -> Value:
        constant_type = self._parse_type()
        return self._parse_constant(constant_type)

    def _parse_constant_list(self, closing: Token) -> list[Value]:
        """`type value, ...` up to and including `closing`."""
        elements: list[Value] = []
        if self._maybe_eat(closing) is not None:
            return elements
        while True:
            if self._error_on_eos():
                break
            elements.append(self._parse_type_and_constant())
            if self._maybe_eat(closing) is not None:
                break
            if self._expect(comma) is None:
                break
        return elements

    def _check_constant_type(self, actual: Type, expected: Type) -> bool:
        if actual == expected or invalid_type in (actual, expected):
            return True
        self._error("Constant expression type mismatch")
        return False

    def _parse_float_constant(self, expected_type: Type) -> Value:
        t = self._t
        self._next()
        if not is_floating_point_type(expected_type):
            if expected_type is not invalid_type:
                self._error("Floating-point constant invalid for type")
            return invalid_value

        cls = t.__class__
        if cls is FloatBitsLiteral:
            prefix, bits, num_bits = t.value
            required_type = FLOAT_BITS_PREFIX_TYPES.get(prefix, expected_type)
            if required_type is not expected_type:
                self._error(f"Floating-point constant '{t}' does not have this type")
                return invalid_value
            if num_bits != float_type_bits(expected_type):
                self._error("Float hex literal has incorrect number of bits")
                return invalid_value
            return self._module.constants.floating(expected_type, bits)

        fmt = FORMATS.get(expected_type)
        if fmt is None:
            assert expected_type is typ_ppc_fp128
            if cls is not FloatLiteral:
                self._error("Floating-point constant invalid for type")
                return invalid_value
            try:
                bits = parse_double_double_literal(t.value)
            except FloatLiteralError as e:
                self._error(str(e).capitalize())
                return invalid_value
            return self._module.constants.floating(expected_type, bits)
        if cls is HexDoubleLiteral:
            # Every type up to double is spelled as the double of that value.
            bits, exact = convert(t.value, DOUBLE, fmt)
            if not exact or fmt.bits > DOUBLE.bits:
                self._error("Floating-point constant invalid for type")
                return invalid_value
            return self._module.constants.floating(expected_type, bits)

        assert cls is FloatLiteral
        try:
            bits = parse_float_literal(fmt, t.value)
        except FloatLiteralError as e:
            self._error(str(e).capitalize())
            return invalid_value
        return self._module.constants.floating(expected_type, bits)

    def _parse_zero_initializer(self, expected_type: Type) -> Value:
        self._eat(id_zeroinitializer)
        if isinstance(expected_type, IntegerType):
            return self._module.constants.integer(expected_type, 0)
        if isinstance(expected_type, ByteType):
            return self._module.constants.byte(expected_type, 0)
        if isinstance(expected_type, PointerType):
            return self._module.constants.null(expected_type)
        if is_floating_point_type(expected_type):
            return self._module.constants.floating(expected_type, 0)
        if isinstance(expected_type, TargetExtType):
            if not target_type_properties(expected_type) & TARGET_HAS_ZERO_INIT:
                self._error("Invalid type for null constant")
                return invalid_value
            return self._module.constants.target_none(expected_type)
        if isinstance(expected_type, (ArrayType, VectorType, StructType)):
            if not is_first_class_type(expected_type):
                self._error("Invalid type for null constant")
            return self._module.constants.aggregate_zero(expected_type)
        if expected_type is not invalid_type:
            self._error("Invalid type for null constant")
        return invalid_value

    def _parse_struct_constant(self, expected_type: Type, packed: bool) -> Value:
        elements = self._parse_constant_list(rcurly)
        if packed:
            self._expect(greater)
        if not isinstance(expected_type, StructType):
            if expected_type is not invalid_type:
                self._error("Constant expression type mismatch")
            return invalid_value
        if expected_type.packed != packed:
            self._error("Packed'ness of initializer and type don't match")
        element_types = expected_type.element_types
        if len(elements) != len(element_types):
            self._error("Initializer with struct type has wrong # elements")
            return invalid_value
        for index, (element, element_type) in enumerate(
            zip(elements, element_types, strict=True)
        ):
            if element.type != element_type and element.type is not invalid_type:
                self._error(f"Element {index} of struct initializer doesn't match")
        return self._module.constants.aggregate(ConstantStruct, expected_type, elements)

    def _parse_sequence_constant(self, expected_type: Type, is_vector: bool) -> Value:
        """After the `[` or `<`: the elements of an array or vector."""
        elements = self._parse_constant_list(greater if is_vector else rbracket)
        kind = "Vector" if is_vector else "Array"
        if not elements:
            if is_vector:
                self._error("Constant vector must not be empty")
                return invalid_value
            if not isinstance(expected_type, ArrayType) or expected_type.num_elements:
                self._error("Invalid empty array initializer")
                return invalid_value
            return self._module.constants.aggregate(ConstantArray, expected_type, ())

        element_type = elements[0].type
        for index, element in enumerate(elements):
            if element.type != element_type and element.type is not invalid_type:
                self._error(f"{kind} element #{index} differs in type from the first")
        if element_type is invalid_type:
            return invalid_value
        actual_type: Type
        if is_vector:
            if not _is_valid_vector_element_type(element_type):
                self._error(
                    "Vector elements must have integer, pointer or floating point type"
                )
                return invalid_value
            actual_type = VectorType(element_type, len(elements))
        else:
            actual_type = ArrayType(element_type, len(elements))
        if not self._check_constant_type(actual_type, expected_type):
            return invalid_value
        if is_vector:
            return self._module.constants.aggregate(
                ConstantVector, expected_type, elements
            )
        return self._module.constants.aggregate(ConstantArray, expected_type, elements)

    def _parse_string_constant(self, expected_type: Type) -> Value:
        self._eat(id_c)
        string = self._expect_cls(StringLiteral)
        if string is None:
            return invalid_value
        data = string.value
        if not (
            isinstance(expected_type, ArrayType)
            and expected_type.element_type in (IntegerType(8), ByteType(8))
            and expected_type.num_elements == len(data)
        ):
            if expected_type is not invalid_type:
                self._error("Constant expression type mismatch")
            return invalid_value
        return self._module.constants.data_array(expected_type, data)

    def _parse_splat_constant(self, expected_type: Type) -> Value:
        self._eat(id_splat)
        self._expect(lparen)
        element = self._parse_type_and_constant()
        self._expect(rparen)
        if not isinstance(expected_type, VectorType):
            if expected_type is not invalid_type:
                self._error("Vector constant must have vector type")
            return invalid_value
        if not self._check_constant_type(element.type, expected_type.element_type):
            return invalid_value
        if expected_type.scalable:
            return self._module.constants.aggregate(
                ConstantSplat, expected_type, [element]
            )
        return self._module.constants.aggregate(
            ConstantVector, expected_type, [element] * expected_type.num_elements
        )

    def _parse_cast_constant(
        self, opcode: ConstantExprOpcode, expected_type: Type
    ) -> Value:
        self._next()
        self._expect(lparen)
        source = self._parse_type_and_constant()
        self._expect(id_to)
        dest_type = self._parse_type()
        self._expect(rparen)
        if invalid_type in (source.type, dest_type):
            return invalid_value
        if not _is_valid_cast(opcode, source.type, dest_type):
            self._error(f"Invalid {opcode.value} between these types")
            return invalid_value
        if not self._check_constant_type(dest_type, expected_type):
            return invalid_value
        return self._module.constants.expression(dest_type, opcode, [source])

    def _parse_binary_constant(
        self, opcode: ConstantExprOpcode, expected_type: Type
    ) -> Value:
        self._next()
        nuw = nsw = False
        if opcode is not ConstantExprOpcode.XOR:
            while True:
                if self._maybe_eat(id_nuw) is not None:
                    nuw = True
                elif self._maybe_eat(id_nsw) is not None:
                    nsw = True
                else:
                    break
        self._expect(lparen)
        lhs = self._parse_type_and_constant()
        self._expect(comma)
        rhs = self._parse_type_and_constant()
        self._expect(rparen)
        if invalid_type in (lhs.type, rhs.type):
            return invalid_value
        if lhs.type != rhs.type:
            self._error("Operands of constexpr must have same type")
            return invalid_value
        if not isinstance(_scalar_type(lhs.type), IntegerType):
            self._error("Constexpr requires integer or integer vector operands")
            return invalid_value
        if not self._check_constant_type(lhs.type, expected_type):
            return invalid_value
        return self._module.constants.expression(
            lhs.type, opcode, [lhs, rhs], nuw=nuw, nsw=nsw
        )

    def _maybe_parse_gep_flags(self) -> tuple[bool, bool, bool]:
        """`inbounds`, `nusw` and `nuw`, in any order."""
        inbounds = nusw = nuw = False
        while True:
            if self._maybe_eat(id_inbounds) is not None:
                inbounds = True
            elif self._maybe_eat(id_nusw) is not None:
                nusw = True
            elif self._maybe_eat(id_nuw) is not None:
                nuw = True
            else:
                return inbounds, nusw, nuw

    def _parse_getelementptr_constant(self, expected_type: Type) -> Value:
        self._eat(id_getelementptr)
        inbounds, nusw, nuw = self._maybe_parse_gep_flags()
        in_range: tuple[int, int] | None = None
        if self._maybe_eat(id_inrange) is not None:
            self._expect(lparen)
            start = self._expect_cls(IntegerLiteral)
            self._expect(comma)
            end = self._expect_cls(IntegerLiteral)
            self._expect(rparen)
            if start is not None and end is not None:
                if start.value >= end.value:
                    self._error("Expected end to be larger than start")
                in_range = (start.value, end.value)

        self._expect(lparen)
        source_element_type = self._parse_type()
        self._expect(comma)
        operands = self._parse_constant_list(rparen)
        if not operands or invalid_type in (operand.type for operand in operands):
            if not operands:
                self._error("Expected base pointer of getelementptr")
            return invalid_value
        if source_element_type is invalid_type:
            return invalid_value

        base, *indices = operands
        if not isinstance(_scalar_type(base.type), PointerType):
            self._error("Base of getelementptr must be a pointer")
            return invalid_value
        for index in indices:
            if not isinstance(_scalar_type(index.type), IntegerType):
                self._error("Getelementptr index must be an integer")
                return invalid_value
        result_type = _getelementptr_result_type(operands)
        if not is_sized_type(source_element_type, scalable_is_sized=True):
            self._error("Base element of getelementptr must be sized")
            return invalid_value
        if is_scalable_type(source_element_type):
            # Only the instruction takes one.
            self._error("Invalid base element for constant getelementptr")
            return invalid_value
        if not _are_valid_gep_indices(source_element_type, indices):
            self._error("Invalid getelementptr indices")
            return invalid_value
        if not self._check_constant_type(result_type, expected_type):
            return invalid_value
        return self._module.constants.gep(
            result_type,
            source_element_type,
            operands,
            nuw=nuw,
            inbounds=inbounds,
            nusw=nusw,
            in_range=in_range,
        )

    def _parse_vector_op_constant(
        self, opcode: ConstantExprOpcode, expected_type: Type
    ) -> Value:
        self._next()
        self._expect(lparen)
        operands = self._parse_constant_list(rparen)
        if invalid_type in (operand.type for operand in operands):
            return invalid_value
        result_type = _vector_op_result_type(opcode, operands)
        if result_type is None:
            self._error(f"Invalid {opcode.value} operands")
            return invalid_value
        if not self._check_constant_type(result_type, expected_type):
            return invalid_value
        return self._module.constants.expression(result_type, opcode, operands)

    def _parse_block_address(self, expected_type: Type) -> Value:
        """`blockaddress(@function, %block)`"""
        self._eat(id_blockaddress)
        line = self._scanner.token_line
        self._expect(lparen)
        t = self._t
        if t.__class__ is not Symbol and t.__class__ is not SymbolID:
            self._error("Expected function name in blockaddress")
            return invalid_value
        function_key = t.value
        function = self._lookup_global(function_key)
        self._next()
        self._expect(comma)
        label = self._t
        if label.__class__ is not ValueName and label.__class__ is not ValueID:
            self._error("Expected basic block name in blockaddress")
            return invalid_value
        self._next()
        self._expect(rparen)

        if isinstance(expected_type, PointerType):
            result_type: Type = expected_type
        else:
            if expected_type is not invalid_type:
                self._error("Constant expression type mismatch")
            result_type = self._typ_pointer
        placeholder = UnresolvedValueReference(type=typ_label, name_or_id=label.value)
        block_address = BlockAddress(result_type, (function, placeholder))
        pending = PendingBlockAddress(block_address, placeholder, function_key, line)
        if function_key in self._function_blocks:
            self._resolve_block_address(pending)
        else:
            # Its own function included: that one is only complete at its end.
            self._pending_block_addresses.append(pending)
        return block_address

    def resolve_detached_block_labels(self) -> None:
        """Let each `blockaddress` still waiting for its function's body
        name a `BlockLabel`, if the function is a declaration or unknown."""
        still_pending = []
        for pending in self._pending_block_addresses:
            function = pending.block_address.operands[BlockAddress.OP_function]
            if isinstance(function, Function) and function.basic_blocks:
                still_pending.append(pending)
                continue
            label = pending.placeholder.name_or_id
            text = str(label) if isinstance(label, int) else format_name(label)
            replace_all_uses_with(pending.placeholder, BlockLabel(typ_label, text))
        self._pending_block_addresses = still_pending

    def _resolve_block_address(self, pending: PendingBlockAddress) -> None:
        label = pending.placeholder.name_or_id
        block = self._function_blocks[pending.function].get(label)
        if block is None:
            self._error(
                f"line {pending.line}: Referenced value %{label} is not a basic block",
                at_token=False,
            )
            return
        replace_all_uses_with(pending.placeholder, block)

    def _parse_global_wrapper(
        self, cls: type[DSOLocalEquivalent | NoCFIValue], expected_type: Type
    ) -> Value:
        """`dso_local_equivalent @function`, `no_cfi @function`"""
        keyword = self._t
        self._next()
        t = self._t
        if t.__class__ is not Symbol and t.__class__ is not SymbolID:
            self._error(f"Expected global value name in {keyword}")
            return invalid_value
        global_ = self._parse_global_reference(expected_type)
        if cls is DSOLocalEquivalent and isinstance(global_, GlobalVariable):
            self._error(
                "Expected a function, alias to function, or ifunc in "
                "dso_local_equivalent"
            )
        return cls(global_.type, (global_,))

    def _parse_ptrauth(self, expected_type: Type) -> Value:
        """`ptrauth (ptr, i32 key[, i64 disc[, ptr addrdisc[, ptr deactivation]]])`"""
        self._eat(id_ptrauth)
        self._expect(lparen)
        operands = self._parse_constant_list(rparen)
        if invalid_type in (operand.type for operand in operands):
            return invalid_value
        if not 2 <= len(operands) <= 5:
            self._error("Expected two to five operands to ptrauth")
            return invalid_value
        pointer_type = operands[0].type
        if not isinstance(pointer_type, PointerType):
            self._error("Constant ptrauth base pointer must be a pointer")
            return invalid_value
        defaults: list[Value] = [
            self._module.constants.integer(IntegerType(64), 0),
            self._module.constants.null(self._typ_pointer),
            self._module.constants.null(self._typ_pointer),
        ]
        operands.extend(defaults[len(operands) - 2 :])
        expected_operand_types = (
            ("key", IntegerType(32), "i32"),
            ("integer discriminator", IntegerType(64), "i64"),
        )
        for index, (what, operand_type, spelling) in enumerate(
            expected_operand_types, start=1
        ):
            operand = operands[index]
            if not isinstance(operand, ConstantInt) or operand.type != operand_type:
                self._error(f"Constant ptrauth {what} must be {spelling} constant")
                return invalid_value
        for what, operand in (
            ("address discriminator", operands[3]),
            ("deactivation symbol", operands[4]),
        ):
            if not isinstance(operand.type, PointerType):
                self._error(f"Constant ptrauth {what} must be a pointer")
                return invalid_value
        if not self._check_constant_type(pointer_type, expected_type):
            return invalid_value
        return ConstantPtrAuth(pointer_type, operands=operands)

    def _parse_constant(self, expected_type: Type) -> Value:
        """A constant of `expected_type`: what initializes a global, and any
        operand that is not a `%value`."""
        outer_error_line = self._error_line
        self._error_line = self._scanner.token_line
        try:
            return self._parse_constant_here(expected_type)
        finally:
            self._error_line = outer_error_line

    def _parse_constant_here(self, expected_type: Type) -> Value:
        t = self._t
        cls = t.__class__
        if cls is ValueName or cls is ValueID:
            self._error(f"Invalid use of function-local name '{t}'")
            self._next()
            return invalid_value
        if cls is Symbol or cls is SymbolID:
            return self._parse_global_reference(expected_type)

        if cls is IntegerLiteral:
            self._next()
            if isinstance(expected_type, IntegerType):
                return self._module.constants.integer(expected_type, t.value)
            if isinstance(expected_type, ByteType):
                return self._module.constants.byte(expected_type, t.value)
            if expected_type is not invalid_type:
                self._error("Integer constant must have integer type")
            return invalid_value

        if cls is FloatLiteral or cls is HexDoubleLiteral or cls is FloatBitsLiteral:
            return self._parse_float_constant(expected_type)

        if t is id_true or t is id_false:
            self._next()
            if expected_type != IntegerType(1):
                if expected_type is not invalid_type:
                    self._error("Constant expression type mismatch")
                return invalid_value
            return self._module.constants.integer(expected_type, int(t is id_true))
        if t is id_null:
            self._next()
            if not isinstance(expected_type, PointerType):
                if expected_type is not invalid_type:
                    self._error("Null must be a pointer type")
                return invalid_value
            return self._module.constants.null(expected_type)
        if t is id_none:
            self._next()
            if expected_type is not typ_token:
                if expected_type is not invalid_type:
                    self._error("Invalid type for none constant")
                return invalid_value
            return self._module.constants.token_none(expected_type)
        if t is id_undef or t is id_poison:
            self._next()
            if not is_first_class_type(expected_type) or expected_type in (
                typ_label,
                typ_metadata,
                invalid_type,
            ):
                if expected_type is not invalid_type:
                    self._error(f"Invalid type for {t} constant")
                return invalid_value
            if t is id_poison:
                return self._module.constants.poison(expected_type)
            return self._module.constants.undef(expected_type)
        if t is id_zeroinitializer:
            return self._parse_zero_initializer(expected_type)

        if t is lcurly:
            self._next()
            return self._parse_struct_constant(expected_type, packed=False)
        if t is less:
            self._next()
            if self._maybe_eat(lcurly) is not None:
                return self._parse_struct_constant(expected_type, packed=True)
            return self._parse_sequence_constant(expected_type, is_vector=True)
        if t is lbracket:
            self._next()
            return self._parse_sequence_constant(expected_type, is_vector=False)
        if t is id_c:
            return self._parse_string_constant(expected_type)
        if t is id_splat:
            return self._parse_splat_constant(expected_type)

        if (opcode := CONSTANT_EXPR_CASTS.get(t)) is not None:
            return self._parse_cast_constant(opcode, expected_type)
        if (opcode := CONSTANT_EXPR_BINOPS.get(t)) is not None:
            return self._parse_binary_constant(opcode, expected_type)
        if (opcode := CONSTANT_EXPR_VECTOR_OPS.get(t)) is not None:
            return self._parse_vector_op_constant(opcode, expected_type)
        if t is id_getelementptr:
            return self._parse_getelementptr_constant(expected_type)
        if t is id_blockaddress:
            return self._parse_block_address(expected_type)
        if t is id_dso_local_equivalent:
            return self._parse_global_wrapper(DSOLocalEquivalent, expected_type)
        if t is id_no_cfi:
            return self._parse_global_wrapper(NoCFIValue, expected_type)
        if t is id_ptrauth:
            return self._parse_ptrauth(expected_type)
        if t in BINOPS or t in CASTS or t in (id_icmp, id_fcmp, id_select):
            self._error(f"{t} constexprs are no longer supported")
            self._next()
            if self._t is lparen:
                self._capture_parenthesized()
            return invalid_value

        self._error(f"Expected value, got '{t}'")
        self._next()
        return invalid_value

    def _parse_ret(self) -> Return:
        self._eat(id_ret)
        # `void` may also be the start of a function type: `ret void ()* null`.
        return_type = self._parse_type()
        value: Value | None = None
        if return_type is not typ_void:
            value = self._parse_value(return_type)
        return Return(parent=None, value=value)

    def _expect_predicate(self, is_fcmp: bool) -> Predicate:
        t = self._t
        pred = PREDICATES.get(t)
        if is_fcmp and (t is id_true or t is id_false):
            pred = Predicate.FCMP_TRUE if t is id_true else Predicate.FCMP_FALSE
        elif pred not in (FCMP_PREDICATES if is_fcmp else ICMP_PREDICATES):
            # `ult`, `ugt`, `ule` and `uge` mean something to both; the rest
            # belongs to one of them.
            pred = None
        if pred is None:
            kind = "a floating point" if is_fcmp else "an integer"
            self._error(f"Expected {kind} predicate, got '{t}'")
            pred = Predicate.EQ
        # Past it also if it was wrong: the operands still parse then.
        self._next()
        return pred

    def _parse_alloca(self) -> Alloca:
        """`alloca [inalloca] [swifterror] <type> [, <type> <count>]
        [, align N] [, addrspace(N)]`"""
        self._eat(id_alloca)
        inalloca = self._maybe_eat(id_inalloca) is not None
        swifterror = self._maybe_eat(id_swifterror) is not None
        allocated_type = self._parse_type()

        array_size: Value = self._module.constants.integer(IntegerType(32), 1)
        align = 0
        address_space_id = 0
        metadata: list[MetadataAttachment] = []
        first = True
        while self._maybe_eat(comma) is not None:
            if self._maybe_eat(id_align) is not None:
                align = self._parse_alignment() or 0
            elif self._t is id_addrspace:
                address_space_id = self._maybe_parse_addrspace()
            elif self._t.__class__ is MetadataName:
                self._parse_metadata_attachment(metadata)
            elif first:
                array_size = self._parse_type_and_value()
                if not isinstance(array_size.type, IntegerType) and (
                    array_size.type is not invalid_type
                ):
                    self._error("Element count must have integer type")
            else:
                self._error("Expected alignment, address space or metadata")
                break
            first = False
        instruction = Alloca(
            parent=None,
            array_size=array_size,
            allocated_type=allocated_type,
            align=align,
            address_space_id=address_space_id,
        )
        instruction.inalloca = inalloca
        instruction.swifterror = swifterror
        instruction.metadata = metadata
        return instruction

    def _maybe_parse_sync_scope(self) -> bytes | None:
        """`syncscope("name")`"""
        if self._maybe_eat(id_syncscope) is None:
            return None
        self._expect(lparen)
        name = self._expect_cls(StringLiteral)
        self._expect(rparen)
        return name.value if name is not None else None

    def _parse_ordering(self) -> AtomicOrdering:
        ordering = ATOMIC_ORDERINGS.get(self._t)
        if ordering is None:
            self._error(f"Expected ordering on atomic instruction, got '{self._t}'")
            if self._t.__class__ is Identifier:
                # A word that is no ordering; the rest still parses behind it.
                self._next()
            return AtomicOrdering.SEQUENTIALLY_CONSISTENT
        self._next()
        return ordering

    def _parse_memory_properties(
        self, instruction: Load | Store | AtomicCmpXchg | AtomicRMW
    ) -> None:
        """`, align N` and the metadata attachments."""
        while self._maybe_eat(comma) is not None:
            if self._maybe_eat(id_align) is not None:
                instruction.align = self._parse_alignment() or 0
            elif self._t.__class__ is MetadataName:
                self._parse_metadata_attachment(instruction.metadata)
            else:
                self._error("Expected alignment or metadata attachment")
                break

    def _parse_cmpxchg(self) -> AtomicCmpXchg | None:
        """`cmpxchg [weak] [volatile] ptr, T expected, T new [syncscope]
        <ordering> <ordering> [, align N]`"""
        self._eat(id_cmpxchg)
        weak = self._maybe_eat(id_weak) is not None
        volatile = self._maybe_eat(id_volatile) is not None
        ptr = self._parse_type_and_value()
        self._expect(comma)
        expected = self._parse_type_and_value()
        self._expect(comma)
        new = self._parse_type_and_value()
        sync_scope = self._maybe_parse_sync_scope()
        success_ordering = self._parse_ordering()
        failure_ordering = self._parse_ordering()
        if invalid_type in (ptr.type, expected.type, new.type):
            return None
        if expected.type != new.type:
            self._error("Compare value and new value type do not match")
            return None
        if AtomicOrdering.UNORDERED in (success_ordering, failure_ordering):
            self._error("Cmpxchg cannot be unordered")
        instruction = AtomicCmpXchg(
            None, ptr, expected, new, success_ordering, failure_ordering
        )
        instruction.weak = weak
        instruction.volatile = volatile
        instruction.sync_scope = sync_scope
        self._parse_memory_properties(instruction)
        self._default_atomic_alignment(instruction, new.type)
        return instruction

    def _default_atomic_alignment(
        self, instruction: AtomicCmpXchg | AtomicRMW, typ: Type
    ) -> None:
        """Without `align` an atomicrmw or cmpxchg is aligned to the size of
        its type, not to its ABI alignment (LangRef), as LLVM's parser fills
        it in. A size that is no power of two stays without one."""
        if instruction.align or typ is invalid_type:
            return
        try:
            size = self._module.data_layout.store_size(typ)
        except LayoutError:
            return
        if size > 0 and size & (size - 1) == 0:
            instruction.align = size

    def _parse_atomicrmw(self) -> AtomicRMW | None:
        """`atomicrmw [volatile] <operation> ptr, T value [syncscope]
        <ordering> [, align N]`"""
        self._eat(id_atomicrmw)
        volatile = self._maybe_eat(id_volatile) is not None
        elementwise = self._maybe_eat_word("elementwise")
        t = self._t
        operation = str(t.value) if isinstance(t, (SimpleToken, Identifier)) else ""
        if operation not in ATOMIC_RMW_OPERATIONS:
            self._error(f"Expected binary operation in atomicrmw, got '{t}'")
            # Carry on behind the word, so that the operands do not pile up
            # errors of their own.
            operation = "xchg"
        self._next()
        ptr = self._parse_type_and_value()
        self._expect(comma)
        value = self._parse_type_and_value()
        sync_scope = self._maybe_parse_sync_scope()
        ordering = self._parse_ordering()
        if ordering is AtomicOrdering.UNORDERED:
            self._error("Atomicrmw cannot be unordered")
        instruction = AtomicRMW(None, operation, ptr, value, ordering)
        instruction.volatile = volatile
        instruction.elementwise = elementwise
        instruction.sync_scope = sync_scope
        self._parse_memory_properties(instruction)
        self._default_atomic_alignment(instruction, value.type)
        return instruction

    def _parse_fence(self) -> Fence:
        self._eat(id_fence)
        sync_scope = self._maybe_parse_sync_scope()
        instruction = Fence(None, self._parse_ordering())
        instruction.sync_scope = sync_scope
        return instruction

    def _maybe_parse_instruction_flags(
        self, keyword: Token, instruction_class: type[Instruction]
    ) -> int:
        """`nuw`, `nsw`, `exact`, `disjoint`, `nneg`, `samesign` and the
        fast-math flags in any order, as far as the instruction after `keyword`
        takes them."""
        allowed = ALLOWED_FLAGS.get(instruction_class, 0)
        flags = 0
        while (flag := INSTRUCTION_FLAGS.get(self._t)) is not None:
            if flag & allowed:
                flags |= flag
            else:
                self._error(f"{self._t} does not apply to {keyword}")
            self._next()
        return flags

    def _check_fast_math_type(
        self, instruction: Instruction, what: str, line: int
    ) -> None:
        """A phi, select or call takes fast-math flags only if its result is
        made of floating point values. `line` is where it started: by now the
        cursor is past it."""
        if instruction.flags and not supports_fast_math_flags(instruction.type):
            self._error(
                f"line {line}: Fast-math-flags specified for {what} without "
                "floating-point scalar or vector return type",
                at_token=False,
            )
            instruction.flags = 0

    def _parse_vector_operation(self) -> Instruction | None:
        """`extractelement`, `insertelement` and `shufflevector`: two or three
        typed operands."""
        keyword = self._t
        opcode = CONSTANT_EXPR_VECTOR_OPS[keyword]
        line = self._scanner.token_line
        self._next()
        num_operands = 2 if opcode is ConstantExprOpcode.EXTRACTELEMENT else 3
        operands = [self._parse_type_and_value()]
        while len(operands) < num_operands:
            if self._maybe_eat(comma) is None:
                self._error(f"Expected {num_operands} operands to {keyword}")
                return None
            operands.append(self._parse_type_and_value())
        if invalid_type in (operand.type for operand in operands):
            return None

        valid = _vector_op_result_type(opcode, operands) is not None
        if valid and opcode is ConstantExprOpcode.SHUFFLEVECTOR:
            valid = _is_valid_shuffle_mask(operands[0].type, operands[2])
        if not valid:
            self._error(f"line {line}: Invalid {keyword} operands", at_token=False)
            return None
        if opcode is ConstantExprOpcode.EXTRACTELEMENT:
            return ExtractElement(None, *operands)
        if opcode is ConstantExprOpcode.INSERTELEMENT:
            return InsertElement(None, *operands)
        return ShuffleVector(None, *operands)

    def _parse_va_arg(self) -> VAArg:
        self._eat(id_va_arg)
        va_list = self._parse_type_and_value()
        self._expect(comma)
        argument_type = self._parse_type()
        if not is_first_class_type(argument_type):
            self._error("Invalid argument type for va_arg")
        return VAArg(argument_type, None, va_list)

    def _parse_aggregate_operation(self) -> Instruction | None:
        """`extractvalue` and `insertvalue`: an aggregate, for the latter the
        new member, and the constant indices of the member."""
        keyword = self._t
        line = self._scanner.token_line
        self._next()
        aggregate = self._parse_type_and_value()
        member: Value | None = None
        if keyword is id_insertvalue:
            self._expect(comma)
            member = self._parse_type_and_value()

        indices: list[int] = []
        while self._t is comma:
            self._next()
            if self._t.__class__ is MetadataName:
                # The attachments of the instruction; the comma was theirs.
                self._attachment_comma_eaten = True
                break
            index = self._parse_unsigned("Index")
            if index is None:
                return None
            indices.append(index)
        if invalid_type in (aggregate.type, member.type if member else None):
            return None

        member_type = indexed_member_type(aggregate.type, indices) if indices else None
        if not isinstance(aggregate.type, (StructType, ArrayType)) or (
            member_type is None
        ):
            what = "an index" if not indices else "valid indices"
            self._error(
                f"line {line}: {keyword} needs an aggregate and {what}",
                at_token=False,
            )
            return None
        if member is None:
            return ExtractValue(member_type, None, aggregate, indices)
        if member.type != member_type:
            self._error(
                f"line {line}: Inserted value is a '{_type_string(member.type)}', "
                f"the member a '{_type_string(member_type)}'",
                at_token=False,
            )
            return None
        return InsertValue(None, aggregate, member, indices)

    def _parse_fneg(self) -> FNeg:
        keyword = self._t
        self._eat(id_fneg)
        flags = self._maybe_parse_instruction_flags(keyword, FNeg)
        value = self._parse_type_and_value()
        instruction = FNeg(value.type, None, value)
        instruction.flags = flags
        return instruction

    def _parse_binop(self, binop: type[BinOp]) -> BinOp:
        keyword = self._t
        self._next()
        flags = self._maybe_parse_instruction_flags(keyword, binop)
        value_type = self._parse_type()
        lhs = self._parse_value(value_type)
        self._expect(comma)
        rhs = self._parse_value(value_type)
        result = binop(parent=None, type=value_type, lhs=lhs, rhs=rhs)
        result.flags = flags
        return result

    def _parse_phi(self) -> Phi:
        keyword = self._t
        line = self._scanner.token_line
        self._eat(id_phi)
        flags = self._maybe_parse_instruction_flags(keyword, Phi)
        value_type = self._parse_type()
        operands: list[Value] = []
        metadata: list[MetadataAttachment] = []

        # A phi in a block without predecessors has no inputs.
        while self._t is lbracket:
            self._expect(lbracket)
            in_value = self._parse_value(value_type)
            self._expect(comma)
            in_label = self._parse_value(typ_label)
            self._expect(rbracket)
            operands.append(in_value)
            operands.append(in_label)

            if not self._maybe_eat(comma):
                break
            if self._t.__class__ is MetadataName:
                self._parse_metadata_attachment(metadata)
                break

        instruction = Phi(parent=None, type=value_type, operands=operands)
        instruction.metadata = metadata
        instruction.flags = flags
        self._check_fast_math_type(instruction, "phi", line)
        return instruction

    def _parse_icmp_or_fcmp(self, op_t: Token) -> ICmp | FCmp:
        constructor: type[ICmp | FCmp] = ICmp if op_t is id_icmp else FCmp
        self._next()
        flags = self._maybe_parse_instruction_flags(op_t, constructor)
        pred = self._expect_predicate(op_t is id_fcmp)
        value_type = self._parse_type()
        lhs = self._parse_value(value_type)
        self._expect(comma)
        rhs = self._parse_value(value_type)
        instruction = constructor(parent=None, pred=pred, lhs=lhs, rhs=rhs)
        instruction.flags = flags
        return instruction

    def _parse_getelementptr(self) -> GetElementPtr:
        self._eat(id_getelementptr)
        inbounds, nusw, nuw = self._maybe_parse_gep_flags()
        source_element_type = self._parse_type()
        self._expect(comma)
        base = self._parse_type_and_value()
        operands = [base]
        metadata: list[MetadataAttachment] = []
        while self._maybe_eat(comma):
            if self._error_on_eos():
                break
            if self._t.__class__ is MetadataName:
                self._parse_metadata_attachment(metadata)
                break
            index = self._parse_type_and_value()
            operands.append(index)
        instruction = GetElementPtr(
            type=_getelementptr_result_type(operands),
            _parent=None,
            operands=operands,
            source_element_type=source_element_type,
            inbounds=inbounds,
            nusw=nusw,
            nuw=nuw,
        )
        instruction.metadata = metadata
        return instruction

    def _parse_cast(self, cast_new: type[CastInst]) -> CastInst:
        keyword = self._t
        self._next()
        flags = self._maybe_parse_instruction_flags(keyword, cast_new)
        # Not among the instruction flags: after `call` it is an attribute.
        if cast_new is AddrSpaceCast and self._maybe_eat(id_nonnull) is not None:
            flags |= FLAG_NONNULL
        value = self._parse_type_and_value()
        self._expect(id_to)
        dest_type = self._parse_type()

        return cast_new(dest_type, None, value, flags)

    def _parse_load(self) -> Load:
        self._eat(id_load)
        is_atomic = self._maybe_eat(id_atomic) is not None
        volatile = self._maybe_eat(id_volatile) is not None
        elementwise = self._maybe_eat_word("elementwise")
        load_type = self._parse_type()
        self._expect(comma)
        ptr = self._parse_type_and_value()
        instruction = Load(
            parent=None,
            datatype=load_type,
            ptr=ptr,
            align=0,
        )
        instruction.volatile = volatile
        instruction.elementwise = elementwise
        if is_atomic:
            instruction.sync_scope = self._maybe_parse_sync_scope()
            instruction.ordering = self._parse_ordering()
        self._parse_memory_properties(instruction)
        return instruction

    def _parse_store(self) -> Store:
        self._eat(id_store)
        is_atomic = self._maybe_eat(id_atomic) is not None
        volatile = self._maybe_eat(id_volatile) is not None
        store_value = self._parse_type_and_value()
        self._expect(comma)
        ptr = self._parse_type_and_value()
        instruction = Store(
            parent=None,
            value=store_value,
            ptr=ptr,
            align=0,
        )
        instruction.volatile = volatile
        if is_atomic:
            instruction.sync_scope = self._maybe_parse_sync_scope()
            instruction.ordering = self._parse_ordering()
        self._parse_memory_properties(instruction)
        return instruction

    def _parse_select(self) -> Select:
        keyword = self._t
        line = self._scanner.token_line
        self._eat(id_select)
        flags = self._maybe_parse_instruction_flags(keyword, Select)
        cond_value = self._parse_type_and_value()
        self._expect(comma)
        true_value = self._parse_type_and_value()
        self._expect(comma)
        false_value = self._parse_type_and_value()
        instruction = Select(
            parent=None,
            cond=cond_value,
            true_value=true_value,
            false_value=false_value,
        )
        instruction.flags = flags
        self._check_fast_math_type(instruction, "select", line)
        return instruction

    def _parse_br(self) -> Br | None:
        self._eat(id_br)
        value = self._parse_type_and_value()
        value_type = value.type
        if value_type == typ_label:
            return Br(parent=None, operands=(value,))
        if isinstance(value_type, IntegerType) and value_type.bits == 1:
            self._expect(comma)
            true_label = self._parse_type_and_value()
            self._expect(comma)
            false_label = self._parse_type_and_value()
            return Br(parent=None, operands=(value, true_label, false_label))
        self._error("br operand must be single label or i1")
        return None

    def _parse_switch(self) -> Switch | None:
        self._eat(id_switch)
        value = self._parse_type_and_value()
        self._expect(comma)
        default_dest = self._parse_type_and_value()
        self._expect(lbracket)

        cases: list[tuple[Value, Value]] = []
        while not self._maybe_eat(rbracket):
            if self._error_on_eos():
                break
            case_value = self._parse_type_and_value()
            self._expect(comma)
            case_dest = self._parse_type_and_value()
            cases.append((case_value, case_dest))

        return Switch(
            parent=None,
            value=value,
            default_dest=default_dest,
            cases=cases,
        )

    def _parse_inline_asm(self) -> Value:
        """`asm [sideeffect] [alignstack] [inteldialect] [unwind] "code",
        "constraints"`"""
        self._eat(id_asm)
        side_effects = self._maybe_eat(id_sideeffect) is not None
        align_stack = self._maybe_eat(id_alignstack) is not None
        intel_dialect = self._maybe_eat(id_inteldialect) is not None
        can_unwind = self._maybe_eat(id_unwind) is not None
        asm_string = self._expect_cls(StringLiteral)
        self._expect(comma)
        constraints = self._expect_cls(StringLiteral)
        if asm_string is None or constraints is None:
            return invalid_value
        return InlineAsm(
            type=self._typ_pointer,
            asm_string=asm_string.value,
            constraints=constraints.value,
            side_effects=side_effects,
            align_stack=align_stack,
            intel_dialect=intel_dialect,
            can_unwind=can_unwind,
        )

    def _parse_metadata_operand(self) -> Value:
        """What follows the type `metadata` in an argument list."""
        wrapper = MetadataAsValue(typ_metadata, None)

        def patch(node: MDNode) -> None:
            wrapper.metadata = node

        metadata = self._parse_metadata(patch)
        if isinstance(metadata, ValueAsMetadata):
            return MetadataAsValue(typ_metadata, None, metadata.value)
        wrapper.metadata = metadata
        return wrapper

    def _parse_call_arguments(
        self,
    ) -> tuple[list[Value], list[tuple[Attribute, ...]], bool] | None:
        """`(type [attributes] value, ...)`; the flag says whether the list
        ended in a literal `...`."""
        self._expect(lparen)
        arguments: list[Value] = []
        argument_attributes: list[tuple[Attribute, ...]] = []
        forwards_variadic_arguments = False
        if self._maybe_eat(rparen) is not None:
            return arguments, argument_attributes, False
        while True:
            if self._error_on_eos():
                return None
            if self._maybe_eat(dotdotdot) is not None:
                # Passes on the variadic arguments of a musttail caller.
                forwards_variadic_arguments = True
                self._expect(rparen)
                break
            argument_type = self._parse_type()
            attributes = self._maybe_parse_argument_attrs()
            if argument_type is typ_metadata:
                argument = self._parse_metadata_operand()
            else:
                argument = self._parse_value(argument_type)
            arguments.append(argument)
            argument_attributes.append(attributes)
            if self._maybe_eat(rparen) is not None:
                break
            if self._expect(comma) is None:
                return None
        return arguments, argument_attributes, forwards_variadic_arguments

    def _maybe_parse_operand_bundles(self, call: CallBase) -> None:
        """`[ "tag"(type value, ...), ... ]`"""
        if self._maybe_eat(lbracket) is None:
            return
        while True:
            if self._error_on_eos():
                return
            tag = self._expect_cls(StringLiteral)
            self._expect(lparen)
            inputs: list[Value] = []
            if self._maybe_eat(rparen) is None:
                while True:
                    input_type = self._parse_type()
                    if input_type is typ_metadata:
                        inputs.append(self._parse_metadata_operand())
                    else:
                        inputs.append(self._parse_value(input_type))
                    if self._maybe_eat(rparen) is not None:
                        break
                    if self._expect(comma) is None:
                        return
            if tag is not None:
                call.add_bundle(tag.value, inputs)
            if self._maybe_eat(rbracket) is not None:
                return
            if self._expect(comma) is None:
                return

    def _parse_call_site[CallT: CallBase](self, cls: type[CallT]) -> CallT | None:
        """What `call`, `invoke` and `callbr` share: `[cconv] [ret attrs]
        [addrspace(N)] <type> <callee>(<args>) [fn attrs] [operand bundles]`"""
        calling_convention = self._maybe_parse_calling_conv()
        return_attributes = self._maybe_parse_return_attrs()
        address_space_id = self._maybe_parse_addrspace(self._program_address_space)
        call_type = self._parse_type()
        if self._t is id_asm:
            target = self._parse_inline_asm()
        else:
            target = self._parse_value(PointerType(address_space_id))

        function_type: FunctionType | None
        if isinstance(call_type, FunctionType):
            function_type = call_type
            return_type = call_type.return_type
        else:
            function_type = None
            return_type = call_type

        parsed_arguments = self._parse_call_arguments()
        if parsed_arguments is None:
            return None
        arguments, argument_attributes, forwards_variadic_arguments = parsed_arguments

        argument_types = tuple(argument.type for argument in arguments)
        if function_type is None:
            function_type = FunctionType(
                return_type, argument_types, variable_arguments=False
            )
        call = cls(
            parent=None,
            function_type=function_type,
            target=target,
            arguments=arguments,
            tail=False,
            argument_attributes=argument_attributes,
        )
        call.forwards_variadic_arguments = forwards_variadic_arguments
        call.calling_convention = calling_convention
        call.return_attributes = return_attributes
        call.attributes = self._parse_attributes(call.attribute_groups)
        self._maybe_parse_operand_bundles(call)
        return call

    def _parse_call(self) -> Call | None:
        """`[tail | musttail | notail] call [fast-math flags] <call site>`"""
        tail_kind = TAIL_CALL_KINDS.get(self._t, TailCallKind.NONE)
        if tail_kind is not TailCallKind.NONE:
            self._next()
        keyword = self._t
        line = self._scanner.token_line
        self._expect(id_call)
        flags = self._maybe_parse_instruction_flags(keyword, Call)
        call = self._parse_call_site(Call)
        if call is None:
            return None
        call.tail_kind = tail_kind
        call.flags = flags
        self._check_fast_math_type(call, "call", line)
        return call

    def _parse_dbg_record(self) -> DbgRecord:
        """`#dbg_value(<metadata>, ...)`: metadata operands without the type
        in front."""
        kind = cast(str, self._t.value)
        self._next()
        self._expect(lparen)
        arguments: list[Value] = []
        if self._maybe_eat(rparen) is None:
            while True:
                if self._error_on_eos():
                    break
                arguments.append(self._parse_metadata_operand())
                if self._maybe_eat(rparen) is not None:
                    break
                if self._expect(comma) is None:
                    break
        return DbgRecord(None, kind, arguments)

    def _parse_use_list_order(self) -> tuple[Value, int, int] | None:
        """`uselistorder <type> <value>, { 1, 0 }`: a permutation of the
        value's uses.

        The order of a use list means nothing to this representation, so the
        directive is checked as LLVM's parser checks it and then dropped.
        Gives the value, the number of indexes and the line, for
        _check_use_count() once the uses are known, or None after an error.
        """
        line = self._scanner.token_line
        self._eat(id_uselistorder)
        value = self._parse_type_and_value()
        self._expect(comma)
        indexes = self._parse_use_list_indexes()
        if indexes is None:
            return None
        return value, len(indexes), line

    def _check_use_count(self, value: Value, count: int, line: int) -> None:
        """That `uselistorder` gave as many indexes as `value` has uses.

        The count is checked for a function-local value only, one that only
        instructions use: a global's or a constant's uses differ, as
        constant expressions are not shared here and a personality function
        is no use.
        """
        if not isinstance(value, (Argument, Instruction, BasicBlock)):
            return
        # A value in metadata, as debug records and `metadata` arguments
        # refer to it, is no use for LLVM, nor is a phi's incoming block.
        ignored = (
            (MetadataAsValue, Phi) if isinstance(value, BasicBlock) else MetadataAsValue
        )
        users = [use.user for use in value.uses if not isinstance(use.user, ignored)]
        if not all(isinstance(user, Instruction) for user in users):
            # A block's `blockaddress`.
            return
        uses = len(users)
        if uses == 0:
            message = "Value has no uses"
        elif uses == 1:
            message = "Value only has one use"
        elif uses != count:
            message = f"Wrong number of indexes, expected {uses}"
        else:
            return
        self._error(f"line {line}: {message}", at_token=False)

    def _parse_use_list_indexes(self) -> list[int] | None:
        """`{ 1, 0 }`, a permutation that changes the order of at least two
        uses, or None after an error."""
        line = self._scanner.token_line
        if self._expect(lcurly) is None:
            return None
        if self._t is rcurly:
            self._error("Expected non-empty list of uselistorder indexes")
            self._next()
            return None
        indexes: list[int] = []
        while True:
            index = self._expect_cls(IntegerLiteral)
            if index is None:
                return None
            indexes.append(index.value)
            if self._maybe_eat(comma) is None:
                break
        if self._expect(rcurly) is None:
            return None
        identity = list(range(len(indexes)))
        if len(indexes) < 2:
            message = "Expected >= 2 uselistorder indexes"
        elif sorted(indexes) != identity:
            message = "Expected distinct uselistorder indexes in range [0, size)"
        elif indexes == identity:
            message = "Expected uselistorder indexes to change the order"
        else:
            return indexes
        self._error(f"line {line}: {message}", at_token=False)
        return None

    def _skip_summary_entry(self) -> None:
        """`^0 = module: (...)`: the ThinLTO summary describes the module for a
        linker and is not kept."""
        self._eat_cls(SummaryID)
        self._expect(equal)
        # `kind:` and then either `(...)` or a single value.
        self._next()
        if self._t is not lparen:
            self._next()
            return
        depth = 0
        while self._t is not eos:
            t = self._t
            self._next()
            if t is lparen:
                depth += 1
            elif t is rparen:
                depth -= 1
                if depth == 0:
                    return
        self._error("Unexpected end of stream")

    def _parse_label(self) -> Value:
        """`label %block`"""
        self._expect(id_label)
        return self._parse_value(typ_label)

    def _parse_label_list(self) -> list[Value]:
        """`[label %a, label %b]`, possibly empty."""
        labels: list[Value] = []
        self._expect(lbracket)
        if self._maybe_eat(rbracket) is not None:
            return labels
        while True:
            if self._error_on_eos():
                break
            labels.append(self._parse_label())
            if self._maybe_eat(rbracket) is not None:
                break
            if self._expect(comma) is None:
                break
        return labels

    def _parse_invoke(self) -> Invoke | None:
        """`invoke <call site> to label %normal unwind label %unwind`"""
        self._eat(id_invoke)
        invoke = self._parse_call_site(Invoke)
        self._expect(id_to)
        normal = self._parse_label()
        self._expect(id_unwind)
        unwind = self._parse_label()
        if invoke is not None:
            invoke.set_destinations(normal, unwind)
        return invoke

    def _parse_callbr(self) -> CallBr | None:
        """`callbr <call site> to label %fallthrough [label %indirect, ...]`"""
        self._eat(id_callbr)
        callbr = self._parse_call_site(CallBr)
        self._expect(id_to)
        fallthrough = self._parse_label()
        indirect = self._parse_label_list()
        if callbr is not None:
            callbr.set_destinations(fallthrough, indirect)
        return callbr

    def _parse_landingpad(self) -> LandingPad:
        """`landingpad <type> [cleanup] (catch <T> <v> | filter <[N x T]> <v>)*`"""
        self._eat(id_landingpad)
        result_type = self._parse_type()
        cleanup = self._maybe_eat(id_cleanup) is not None
        clauses: list[tuple[LandingPadClause, Value]] = []
        while (kind := LANDING_PAD_CLAUSES.get(self._t)) is not None:
            self._next()
            value = self._parse_type_and_constant()
            is_array = isinstance(value.type, ArrayType)
            if is_array != (kind is LandingPadClause.FILTER) and (
                value.type is not invalid_type
            ):
                # The type of the clause value is what tells them apart.
                self._error(
                    "A filter clause takes an array, a catch clause anything else"
                )
            clauses.append((kind, value))
        if not cleanup and not clauses:
            self._error("Landingpad needs a cleanup or at least one clause")
        return LandingPad(result_type, None, cleanup, clauses)

    def _parse_indirectbr(self) -> IndirectBr:
        """`indirectbr ptr <address>, [label %a, ...]`"""
        self._eat(id_indirectbr)
        address = self._parse_type_and_value()
        if not isinstance(address.type, PointerType) and (
            address.type is not invalid_type
        ):
            self._error("Indirectbr address must have pointer type")
        self._expect(comma)
        return IndirectBr(None, address, self._parse_label_list())

    def _parse_parent_pad(self) -> Value:
        """`within none`, `within %pad`"""
        self._expect(id_within)
        return self._parse_value(typ_token)

    def _maybe_parse_unwind_destination(self) -> Value | None:
        """`unwind to caller` gives None, `unwind label %next` the block."""
        self._expect(id_unwind)
        if self._maybe_eat(id_to) is not None:
            self._expect(id_caller)
            return None
        return self._parse_label()

    def _parse_catchswitch(self) -> CatchSwitch:
        self._eat(id_catchswitch)
        parent_pad = self._parse_parent_pad()
        handlers = self._parse_label_list()
        if not handlers:
            self._error("Catchswitch needs at least one handler")
        unwind_destination = self._maybe_parse_unwind_destination()
        return CatchSwitch(None, parent_pad, handlers, unwind_destination)

    def _parse_funclet_pad(self, cls: type[FuncletPad]) -> FuncletPad:
        """`catchpad within %catchswitch [args]`, `cleanuppad within none []`"""
        self._next()
        parent_pad = self._parse_parent_pad()
        self._expect(lbracket)
        arguments: list[Value] = []
        if self._maybe_eat(rbracket) is None:
            while True:
                if self._error_on_eos():
                    break
                argument_type = self._parse_type()
                if argument_type is typ_metadata:
                    arguments.append(self._parse_metadata_operand())
                else:
                    arguments.append(self._parse_value(argument_type))
                if self._maybe_eat(rbracket) is not None:
                    break
                if self._expect(comma) is None:
                    break
        return cls(None, parent_pad, arguments)

    def _parse_catchret(self) -> CatchRet:
        self._eat(id_catchret)
        self._expect(id_from)
        pad = self._parse_value(typ_token)
        self._expect(id_to)
        return CatchRet(None, pad, self._parse_label())

    def _parse_cleanupret(self) -> CleanupRet:
        self._eat(id_cleanupret)
        self._expect(id_from)
        pad = self._parse_value(typ_token)
        return CleanupRet(None, pad, self._maybe_parse_unwind_destination())

    def _parse_operation(self) -> Instruction | None:
        """The instruction starting at its keyword, after any `%name =`."""
        t = self._t
        if t is id_phi:
            return self._parse_phi()
        if t is id_alloca:
            return self._parse_alloca()
        if t is id_load:
            return self._parse_load()
        if t is id_store:
            return self._parse_store()
        if t is id_cmpxchg:
            return self._parse_cmpxchg()
        if t is id_atomicrmw:
            return self._parse_atomicrmw()
        if t is id_fence:
            return self._parse_fence()
        if t is id_icmp or t is id_fcmp:
            return self._parse_icmp_or_fcmp(t)
        if (binop := BINOPS.get(t)) is not None:
            return self._parse_binop(binop)
        if t is id_call or t in TAIL_CALL_KINDS:
            return self._parse_call()
        if t is id_getelementptr:
            return self._parse_getelementptr()
        if (cast_new := CASTS.get(t)) is not None:
            return self._parse_cast(cast_new)
        if t is id_select:
            return self._parse_select()
        if t is id_fneg:
            return self._parse_fneg()
        if t is id_freeze:
            self._next()
            value = self._parse_type_and_value()
            return Freeze(value.type, None, value)
        if t is id_va_arg:
            return self._parse_va_arg()
        if t is id_extractvalue or t is id_insertvalue:
            return self._parse_aggregate_operation()
        if t in CONSTANT_EXPR_VECTOR_OPS:
            return self._parse_vector_operation()
        if t is id_ret:
            return self._parse_ret()
        if t is id_br:
            return self._parse_br()
        if t is id_switch:
            return self._parse_switch()
        if t is id_unreachable:
            self._next()
            return Unreachable(parent=None)
        if t.__class__ is DbgRecordName:
            return self._parse_dbg_record()
        if t is id_invoke:
            return self._parse_invoke()
        if t is id_callbr:
            return self._parse_callbr()
        if t is id_landingpad:
            return self._parse_landingpad()
        if t is id_resume:
            self._next()
            return Resume(None, self._parse_type_and_value())
        if t is id_indirectbr:
            return self._parse_indirectbr()
        if t is id_catchswitch:
            return self._parse_catchswitch()
        if t is id_catchpad:
            return self._parse_funclet_pad(CatchPad)
        if t is id_cleanuppad:
            return self._parse_funclet_pad(CleanupPad)
        if t is id_catchret:
            return self._parse_catchret()
        if t is id_cleanupret:
            return self._parse_cleanupret()
        self._error(f"Expected instruction, got '{t}'")
        self._next()
        return None

    def _parse_instruction(self) -> Instruction:
        name_or_id = self._maybe_parse_value_name_or_id()
        if name_or_id is not None:
            self._expect(equal)
        instruction = self._parse_operation()
        if instruction is None:
            instruction = InvalidInstruction()
        if name_or_id is not None and instruction.type is typ_void:
            self._error("Instructions returning void cannot have a name")
        elif name_or_id is not None or instruction.type is not typ_void:
            # Every result without a name takes the next number, whether or not
            # that number is written out.
            self._value_def(name_or_id, instruction)
        return instruction

    def _parse_function_body(self, arguments: list[Argument]) -> list[BasicBlock]:
        if not self._expect(lcurly):
            return []

        value_map = self._value_map

        basic_blocks: list[BasicBlock] = []
        current_block = None
        use_list_orders: list[tuple[Value, int, int]] = []

        block_name_or_id: str | int | None = None
        while True:
            if self._t is id_uselistorder:
                # Behind the last block, followed by nothing else.
                while self._t is id_uselistorder:
                    if (order := self._parse_use_list_order()) is not None:
                        use_list_orders.append(order)
                self._expect(rcurly)
                break

            if (label := self._maybe_eat_cls(Label)) is not None:
                block_name_or_id = label.value
                current_block = None
            elif (label_id := self._maybe_eat_cls(LabelID)) is not None:
                block_name_or_id = label_id.value
                current_block = None

            if current_block is None:
                current_block = BasicBlock()
                basic_blocks.append(current_block)

                self._value_def(block_name_or_id, current_block)
                block_name_or_id = None

            # Only a '}' ends the body, as in LLVM's parseFunctionBody; a
            # label just read is defined first, so that it is the only error.
            if self._t is eos:
                self._error("Found end of file when expecting more instructions")
                break

            instruction = self._parse_instruction()
            while self._attachment_comma_eaten or self._maybe_eat(comma) is not None:
                self._attachment_comma_eaten = False
                self._parse_metadata_attachment(instruction.metadata)
            current_block.append(instruction)
            instruction._parent = current_block
            if instruction.is_terminator:
                current_block = None

            if self._maybe_eat(rcurly) is not None:
                break

        value_array = self._value_array
        unresolved_refs = self._unresolved_refs
        resolved: dict[Value, Value] = {}
        for unresolved_ref in unresolved_refs:
            name_or_id = unresolved_ref.name_or_id
            if isinstance(name_or_id, str):
                value = value_map.get(name_or_id)
            else:
                assert isinstance(name_or_id, int)
                if name_or_id < len(value_array):
                    value = value_array[name_or_id]
                else:
                    value = None

            if value is None:
                self._error(f"No definition for value %{name_or_id}")
                continue
            self._check_value_type(value, unresolved_ref.type, name_or_id)
            replace_all_uses_with(unresolved_ref, value)
            resolved[unresolved_ref] = value

        # A value inside a metadata node, `!DIArgList(i32 %x)`, is not an
        # operand of anything, so the use lists above do not reach it.
        for value_metadata in self._function_metadata_values:
            if (value := resolved.get(value_metadata.value)) is not None:
                value_metadata.value = value
        self._function_metadata_values.clear()

        for value, count, line in use_list_orders:
            self._check_use_count(resolved.get(value, value), count, line)
        return basic_blocks

    def _register_global(self, global_: GlobalValue, number: int | None = None) -> None:
        """Add `global_` to the module. An unnamed one has no name and takes
        `number`, or the next free number if that is None."""
        name = global_.name
        module = self._module
        key: str | int
        if name:
            if name in module.symbols:
                self._error(f"Redefinition of global '@{name}'")
                return
            key = name
        else:
            numbered_globals = self._numbered_globals
            next_number = len(numbered_globals)
            if number is None:
                number = next_number
            elif number < next_number:
                self._error(
                    f"Variable expected to be numbered '@{next_number}' or greater"
                )
                return
            numbered_globals.extend([None] * (number - next_number))
            numbered_globals.append(global_)
            key = number

        unresolved = self._unresolved_globals.pop(key, None)
        if unresolved is not None:
            if unresolved.type != global_.type:
                self._error(
                    "Forward reference and definition of global have different types"
                )
            replace_all_uses_with(unresolved, global_)
        module.add_global(global_)

    def _record_function_blocks(self, function: str | int) -> None:
        """Remember the labels of the function body just read, and resolve
        every `blockaddress` that was waiting for them."""
        blocks: dict[str | int, BasicBlock] = {}
        for name, value in self._value_map.items():
            if isinstance(value, BasicBlock):
                blocks[name] = value
        for number, numbered_value in enumerate(self._value_array):
            if isinstance(numbered_value, BasicBlock) and numbered_value.name is None:
                blocks[number] = numbered_value
        self._function_blocks[function] = blocks

        still_pending = []
        for pending in self._pending_block_addresses:
            if pending.function == function:
                self._resolve_block_address(pending)
            else:
                still_pending.append(pending)
        self._pending_block_addresses = still_pending

    def _parse_define(self) -> None:
        self._eat(id_define)

        assert not self._value_map
        assert not self._value_array
        assert not self._unresolved_refs

        function, number = self._parse_function_header(define=True)
        self._register_global(function, number)
        self._in_function = True
        basic_blocks = self._parse_function_body(function.arguments)
        self._in_function = False
        function.extend(basic_blocks)
        self._record_function_blocks(function.name or len(self._numbered_globals) - 1)

        self._value_map.clear()
        self._value_array.clear()
        self._unresolved_refs.clear()

    def _parse_declare(self) -> None:
        self._eat(id_declare)

        assert not self._value_map
        assert not self._value_array
        assert not self._unresolved_refs

        function, number = self._parse_function_header(define=False)
        self._register_global(function, number)

        self._value_map.clear()
        self._value_array.clear()
        self._unresolved_refs.clear()

    def _capture_parenthesized(self) -> str:
        """The text between the `(` under the cursor and its `)`."""
        self._eat(lparen)
        parts: list[str] = []
        depth = 1
        while True:
            t = self._t
            if t is eos:
                self._error("Unexpected end of stream")
                break
            if t is lparen:
                depth += 1
            elif t is rparen:
                depth -= 1
                if depth == 0:
                    self._next()
                    break
            text = str(t)
            if parts and t is not comma and t is not rparen and parts[-1] != "(":
                parts.append(" ")
            parts.append(text)
            self._next()
        return "".join(parts)

    def _attribute_group(self, number: int) -> AttributeGroup:
        groups = self._module.attribute_groups
        group = groups.get(number)
        if group is None:
            group = AttributeGroup(number)
            groups[number] = group
        return group

    def _parse_attributes(
        self,
        group_references: list[AttributeGroup] | None,
        *,
        in_function_header: bool = False,
    ) -> tuple[Attribute, ...]:
        """The attributes of a global or of an attribute group. `#N` is only
        accepted if there is a list to collect them."""
        attributes: list[Attribute] = []
        while True:
            t = self._t
            if (group_id := self._maybe_eat_cls(AttrGroupID)) is not None:
                if group_references is None:
                    self._error("Cannot have an attribute group reference here")
                else:
                    group_references.append(self._attribute_group(group_id.value))
                continue
            if (string := self._maybe_eat_cls(StringLiteral)) is not None:
                name = string.value.decode("utf-8", errors="surrogateescape")
                argument: Type | int | str | None = None
                if self._maybe_eat(equal) is not None:
                    value = self._expect_cls(StringLiteral)
                    if value is not None:
                        argument = value.value.decode("utf-8", errors="surrogateescape")
                attributes.append(Attribute(name, argument, is_string=True))
                continue
            if t not in ATTRIBUTES and not _is_attribute_word(t):
                break
            if in_function_header and t is id_align:
                # `align 16` is a property of the function, written behind its
                # attributes; only an attribute group spells it `align=16`.
                break
            self._next()
            name = cast(str, t.value)
            if self._maybe_eat(equal) is not None:
                # `align=8`: how the keyword attributes with a value read in an
                # attribute group.
                integer = self._expect_cls(IntegerLiteral)
                attributes.append(Attribute(name, integer.value if integer else None))
            elif self._t is not lparen:
                attributes.append(Attribute(name))
            elif t in PARAMETER_ATTRS_WITH_TYPE:
                self._next()
                attributes.append(Attribute(name, self._parse_type()))
                self._expect(rparen)
            else:
                attributes.append(Attribute(name, self._capture_parenthesized()))
        return tuple(attributes)

    def _parse_attribute_group(self) -> None:
        """`attributes #N = { ... }`"""
        self._eat(id_attributes)
        group_id = self._expect_cls(AttrGroupID)
        self._expect(equal)
        self._expect(lcurly)
        attributes = self._parse_attributes(group_references=None)
        self._expect(rcurly)
        if group_id is None:
            return
        group = self._attribute_group(group_id.value)
        if not attributes:
            self._error("Attribute group has no attributes")
        # A group may be defined more than once; the definitions add up.
        group.attributes = (*group.attributes, *attributes)
        group.defined = True

    def _parse_comdat_definition(self) -> None:
        """`$name = comdat any`"""
        name = cast(str, self._t.value)
        self._eat_cls(ComdatName)
        self._expect(equal)
        self._expect(id_comdat)
        selection_kind = COMDAT_SELECTION_KINDS.get(self._t)
        if selection_kind is None:
            self._error(f"Expected comdat selection kind, got '{self._t}'")
            self._next()
            return
        self._next()
        comdat = self._comdat(name)
        if comdat.selection_kind is not None:
            self._error(f"Redefinition of comdat '${name}'")
            return
        comdat.selection_kind = selection_kind

    def _comdat(self, name: str) -> Comdat:
        comdats = self._module.comdats
        comdat = comdats.get(name)
        if comdat is None:
            comdat = Comdat(name)
            comdats[name] = comdat
        return comdat

    def _parse_comdat_reference(self, global_name: str) -> Comdat | None:
        """`comdat` or `comdat($name)`; without a name it is the global's."""
        self._eat(id_comdat)
        if self._maybe_eat(lparen) is not None:
            name_token = self._expect_cls(ComdatName)
            self._expect(rparen)
            if name_token is None:
                return None
            return self._comdat(name_token.value)
        if not global_name:
            self._error("Comdat cannot be unnamed")
            return None
        return self._comdat(global_name)

    def _parse_type_definition(self) -> None:
        """`%name = type { ... }`, `%name = type opaque`, and for old IR
        `%name = type <any type>`, which merely names that type."""
        key = cast("str | int", self._t.value)
        self._next()
        self._expect(equal)
        self._expect(id_type)

        is_forward_reference = key in self._undefined_types
        defined = key in self._named_types or key in self._type_aliases
        if defined and not is_forward_reference:
            self._error(f"Redefinition of type '%{key}'")
            self._parse_type()
            return

        t = self._t
        is_struct = t is id_opaque or t is lcurly
        if t is less:
            # Either a packed struct or a vector: both start the same way.
            struct_types = self._module.struct_types
            position = len(struct_types)
            packed_struct = self._parse_type()
            if not isinstance(packed_struct, StructType):
                self._define_type_alias(key, packed_struct, is_forward_reference)
                return
            named_type = self._named_type(key)
            if not is_forward_reference:
                # Ahead of the types its body mentioned for the first time.
                struct_types.remove(named_type)
                struct_types.insert(position, named_type)
            self._undefined_types.pop(key, None)
            named_type.set_body(packed_struct.element_types, packed=True)
            return
        if not is_struct:
            self._define_type_alias(key, self._parse_type(), is_forward_reference)
            return

        named_type = self._named_type(key)
        self._undefined_types.pop(key, None)
        if self._maybe_eat(id_opaque) is None:
            named_type.set_body(self._parse_struct_body())

    def _define_type_alias(
        self, key: str | int, aliased: Type, is_forward_reference: bool
    ) -> None:
        if is_forward_reference:
            # Every mention so far became a struct, which this is not.
            self._error(f"Forward references to non-struct type '%{key}'")
            self._undefined_types.pop(key, None)
            return
        self._type_aliases[key] = aliased

    def _parse_metadata_attachment(self, attachments: list[MetadataAttachment]) -> None:
        """`!kind !N`"""
        name = self._expect_cls(MetadataName)
        if name is None:
            return
        kind = self._module.metadata_kinds.register(cast(str, name.value))
        index = len(attachments)

        def patch(node: MDNode) -> None:
            attachments[index] = (kind, node)

        metadata = self._parse_metadata(patch)
        if not isinstance(metadata, MDNode):
            self._error("Expected metadata node for attachment")
            return
        attachments.append((kind, metadata))

    def _parse_global(
        self,
        name: str,
        number: int | None,
        explicit_linkage: bool,
        linkage: Linkage,
        visibility: Visibility,
        dll_storage_class: DLLStorageClass,
        dso_local: bool,
        thread_local_mode: ThreadLocalMode | None,
        unnamed_addr: UnnamedAddr,
    ) -> None:
        address_space_id = self._maybe_parse_addrspace()
        externally_initialized = self._maybe_eat(id_externally_initialized) is not None

        if self._maybe_eat(id_constant):
            constant = True
        elif self._maybe_eat(id_global):
            constant = False
        else:
            self._error(f"Expected global or constant, got '{self._t}'")
            constant = False
        global_type = self._parse_type()
        initializer: Value | None = None
        # A spelled out declaration linkage says there is no initializer.
        if not explicit_linkage or not is_valid_declaration_linkage(linkage):
            initializer = self._parse_constant(global_type)

        if global_type is not invalid_type:
            if not is_valid_element_type(global_type):
                self._error("Invalid type for global variable")
            elif initializer is not None and not is_sized_type(global_type):
                self._error("Global variable definition must have a sized type")
            elif contains_non_global_target_type(global_type):
                self._error("Global variable has illegal target extension type")

        global_var = GlobalVariable(
            type=global_type,
            name=name,
            linkage=linkage,
            visibility=visibility,
            dll_storage_class=dll_storage_class,
            dso_local=dso_local,
            unnamed_addr=unnamed_addr,
            thread_local_mode=thread_local_mode,
            constant=constant,
            initializer=initializer,
            address_space_id=address_space_id,
            externally_initialized=externally_initialized,
        )

        while self._maybe_eat(comma) is not None:
            t = self._t
            if self._maybe_eat(id_section) is not None:
                if (string := self._expect_cls(StringLiteral)) is not None:
                    global_var.section = string.value
            elif self._maybe_eat(id_partition) is not None:
                if (string := self._expect_cls(StringLiteral)) is not None:
                    global_var.partition = string.value
            elif self._maybe_eat(id_align) is not None:
                alignment = self._parse_alignment()
                if alignment is not None:
                    global_var.alignment = alignment
            elif self._maybe_eat(id_code_model) is not None:
                if (string := self._expect_cls(StringLiteral)) is not None:
                    if string.value not in CODE_MODELS:
                        self._error(f"Invalid code model {string}")
                    else:
                        global_var.code_model = string.value.decode("ascii")
            elif t is id_comdat:
                global_var.comdat = self._parse_comdat_reference(name)
            elif (sanitizer_flag := SANITIZER_FLAGS.get(t)) is not None:
                self._next()
                if sanitizer_flag not in global_var.sanitizer_flags:
                    global_var.sanitizer_flags.append(sanitizer_flag)
            elif t.__class__ is MetadataName:
                self._parse_metadata_attachment(global_var.metadata)
            else:
                self._error(f"Unknown global variable property '{t}'")
                self._next()
                break

        global_var.attributes = self._parse_attributes(global_var.attribute_groups)
        self._register_global(global_var, number)

    def _parse_alias_or_ifunc(
        self,
        name: str,
        number: int | None,
        linkage: Linkage,
        visibility: Visibility,
        dll_storage_class: DLLStorageClass,
        dso_local: bool,
        thread_local_mode: ThreadLocalMode | None,
        unnamed_addr: UnnamedAddr,
    ) -> None:
        """`alias <type>, <aliasee>` or `ifunc <type>, <resolver>`"""
        is_alias = self._t is id_alias
        kind = "alias" if is_alias else "ifunc"
        self._next()
        if linkage not in ALIAS_LINKAGES:
            self._error(f"Invalid linkage type for {kind}")
            linkage = Linkage.EXTERNAL

        value_type = self._parse_type()
        self._expect(comma)
        if self._t in UNTYPED_ALIASEE_STARTS:
            # The type of these follows from the expression alone.
            target = self._parse_constant(invalid_type)
        else:
            target = self._parse_type_and_constant()
        if target.type is not invalid_type and not isinstance(target.type, PointerType):
            self._error(f"An {kind} or ifunc must have pointer type")

        global_type = (
            target.type if isinstance(target.type, PointerType) else self._typ_pointer
        )
        global_value: GlobalAlias | GlobalIFunc
        if is_alias:
            global_value = GlobalAlias(
                type=global_type,
                operands=[target],
                name=name,
                linkage=linkage,
                visibility=visibility,
                dll_storage_class=dll_storage_class,
                dso_local=dso_local,
                unnamed_addr=unnamed_addr,
                value_type=value_type,
                thread_local_mode=thread_local_mode,
            )
        else:
            if thread_local_mode is not None:
                self._error("An ifunc cannot be thread_local")
            global_value = GlobalIFunc(
                type=global_type,
                operands=[target],
                name=name,
                linkage=linkage,
                visibility=visibility,
                dll_storage_class=dll_storage_class,
                dso_local=dso_local,
                unnamed_addr=unnamed_addr,
                value_type=value_type,
            )

        while self._maybe_eat(comma) is not None:
            if self._maybe_eat(id_partition) is not None:
                if (string := self._expect_cls(StringLiteral)) is not None:
                    global_value.partition = string.value
            elif self._t.__class__ is MetadataName and isinstance(
                global_value, GlobalIFunc
            ):
                self._parse_metadata_attachment(global_value.metadata)
            else:
                self._error(f"Unknown {kind} property '{self._t}'")
                break
        self._register_global(global_value, number)

    def _parse_global_definition(self) -> None:
        """A global variable, alias or ifunc: `@name = ...` or `@N = ...`.
        LLVM's grammar has one with nothing in front, but its parser does
        not take it."""
        t = self._t
        name = ""
        number: int | None = None
        if t.__class__ is Symbol:
            name = t.value
            self._next()
            self._expect(equal)
        elif t.__class__ is SymbolID:
            number = t.value
            self._next()
            self._expect(equal)

        linkage = self._maybe_parse_linkage()
        if linkage is None:
            explicit_linkage = False
            linkage = Linkage.EXTERNAL
        else:
            explicit_linkage = True
        dso_local = self._maybe_parse_dso_local()
        visibility = self._maybe_parse_visibility(linkage)
        dll_storage_class = self._maybe_parse_dll_storage_class(linkage, dso_local)
        thread_local_mode = self._maybe_parse_thread_local()
        unnamed_addr = self._maybe_parse_unnamed_addr()

        if self._t is id_alias or self._t is id_ifunc:
            self._parse_alias_or_ifunc(
                name,
                number,
                linkage,
                visibility,
                dll_storage_class,
                dso_local,
                thread_local_mode,
                unnamed_addr,
            )
            return
        self._parse_global(
            name,
            number,
            explicit_linkage,
            linkage,
            visibility,
            dll_storage_class,
            dso_local,
            thread_local_mode,
            unnamed_addr,
        )

    def _parse_metadata_node_reference(self, patch: Callable[[MDNode], None]) -> MDNode:
        """The number after a `!`. `patch` stores the node wherever this
        reference is kept, should it only be defined later."""
        number_token = self._expect_cls(IntegerLiteral)
        number = number_token.value if number_token is not None else -1
        node = self._module.metadata_nodes.get(number)
        if node is None:
            node = MDForwardReference(number=number)
            self._metadata_patches.append((number, self._scanner.token_line, patch))
        return node

    def _parse_metadata_tuple(self) -> MDTuple:
        self._eat(lcurly)
        node = MDTuple()
        operands = node.operands
        if self._maybe_eat(rcurly) is not None:
            return node
        while True:
            if self._error_on_eos():
                break

            def patch(
                resolved: MDNode,
                operands: list[Metadata | None] = operands,
                index: int = len(operands),
            ) -> None:
                operands[index] = resolved

            operands.append(self._parse_metadata(patch))
            if self._maybe_eat(rcurly) is not None:
                break
            if self._expect(comma) is None:
                break
        return node

    def _parse_specialized_metadata_field(
        self, patch: Callable[[MDNode], None], *, bare_tuple: bool = False
    ) -> Metadata | None:
        t = self._t
        if (integer := self._maybe_eat_cls(IntegerLiteral)) is not None:
            return MDInteger(integer.value)
        if (string := self._maybe_eat_cls(StringLiteral)) is not None:
            return MDFieldString(string.value)
        if bare_tuple and t is lcurly:
            operands = self._parse_metadata_tuple()
            operands.bare = True
            return operands
        if t.__class__ is Identifier or (
            _is_keyword(t) and t not in BASIC_TYPES and t is not id_null
        ):
            # `DIFlagPublic | DIFlagArtificial`, `DW_TAG_member`, `true`
            words = [str(t.value)]
            self._next()
            while self._maybe_eat(bar) is not None:
                words.append(str(self._t.value))
                self._next()
            return MDKeyword(tuple(words))
        return self._parse_metadata(patch)

    def _parse_specialized_metadata(self, kind: str) -> MDSpecializedNode:
        """After `!DIName`: `(field: value, ...)` or `(value, ...)`"""
        node = MDSpecializedNode(kind=kind)
        fields = node.fields
        self._expect(lparen)
        if self._maybe_eat(rparen) is not None:
            return node
        while True:
            if self._error_on_eos():
                break
            label = self._maybe_eat_cls(Label)
            field_name = cast(str, label.value) if label is not None else None

            def patch(
                resolved: MDNode,
                fields: list[tuple[str | None, Metadata | None]] = fields,
                index: int = len(fields),
                field_name: str | None = field_name,
            ) -> None:
                fields[index] = (field_name, resolved)

            field = self._parse_specialized_metadata_field(
                patch, bare_tuple=kind == "GenericDINode" and field_name == "operands"
            )
            fields.append((field_name, field))
            if self._maybe_eat(rparen) is not None:
                break
            if self._expect(comma) is None:
                break
        return node

    def _parse_metadata(
        self, patch: Callable[[MDNode], None], *, definition: bool = False
    ) -> Metadata | None:
        """Anything that can be a metadata operand; `null` gives None. Only
        the node of a `definition` may be `distinct`, as in LLVM."""
        if self._maybe_eat(id_null) is not None:
            return None
        distinct = self._maybe_eat(id_distinct) is not None
        if distinct and not definition:
            self._error("Expected metadata operand, got 'distinct'")
            return None
        node: MDNode
        if (name := self._maybe_eat_cls(MetadataName)) is not None:
            node = self._parse_specialized_metadata(name.value)
        elif self._maybe_eat(exclaim) is not None:
            if self._t is lcurly:
                node = self._parse_metadata_tuple()
            elif distinct:
                self._error(f"Expected metadata node after distinct, got '{self._t}'")
                return None
            elif (string := self._maybe_eat_cls(StringLiteral)) is not None:
                return MDString(string.value)
            else:
                return self._parse_metadata_node_reference(patch)
        elif distinct:
            self._error(f"Expected metadata node after distinct, got '{self._t}'")
            return None
        else:
            value_metadata = ValueAsMetadata(self._parse_type_and_value())
            if self._in_function:
                self._function_metadata_values.append(value_metadata)
            return value_metadata
        node.distinct = distinct
        return node

    def _parse_metadata_definition(self) -> None:
        """`!N = [distinct] !{ ... }` or `!N = !DIName(...)`"""
        self._eat(exclaim)
        line = self._scanner.token_line
        number_token = self._expect_cls(IntegerLiteral)
        self._expect(equal)
        nodes = self._module.metadata_nodes

        def patch(node: MDNode) -> None:
            # `!1 = !0` is not a thing, so nothing can end up here.
            raise AssertionError(node)

        metadata = self._parse_metadata(patch, definition=True)
        if number_token is None:
            return
        number = number_token.value
        if not isinstance(metadata, MDNode) or isinstance(metadata, MDForwardReference):
            self._error(
                f"line {line}: Expected metadata node for !{number}", at_token=False
            )
            return
        if number in nodes:
            self._error(
                f"line {line}: Metadata id !{number} is already used", at_token=False
            )
            return
        metadata.number = number
        nodes[number] = metadata

    def _parse_named_metadata(self) -> None:
        """`!name = !{!0, !1}`"""
        name = cast(str, self._t.value)
        self._eat_cls(MetadataName)
        self._expect(equal)
        self._expect(exclaim)
        named = NamedMetadata(name)
        operands = named.operands
        self._module.named_metadata.append(named)
        if self._expect(lcurly) is None or self._maybe_eat(rcurly) is not None:
            return
        while True:
            if self._error_on_eos():
                break

            def patch(
                resolved: MDNode,
                operands: list[MDNode] = operands,
                index: int = len(operands),
            ) -> None:
                operands[index] = resolved

            metadata = self._parse_metadata(patch)
            if isinstance(metadata, MDNode):
                operands.append(metadata)
            else:
                self._error("Named metadata operands must be metadata nodes")
            if self._maybe_eat(rcurly) is not None:
                break
            if self._expect(comma) is None:
                break

    def _parse_target_definition(self) -> None:
        """`target triple = "..."`, `target datalayout = "..."`"""
        self._eat(id_target)
        t = self._t
        if t is not id_triple and t is not id_datalayout:
            self._error(f"Expected triple or datalayout, got '{t}'")
            return
        self._next()
        self._expect(equal)
        string = self._expect_cls(StringLiteral)
        if string is None:
            return
        if t is id_triple:
            self._module.target_triple = string.value
            return
        self._layout_specification = string.value

    def _resolve_module_target(self) -> None:
        """Resolve the headers before definitions use their address spaces."""
        module = self._module
        try:
            if self._resolve_target is None:
                layout = DataLayout(self._layout_specification)
            else:
                module.target_triple, layout = self._resolve_target(
                    module.target_triple, self._layout_specification
                )
        except (LayoutError, InvalidKeywordError, UnsupportedTargetError) as error:
            self._error(str(error), at_token=False)
            return
        module.data_layout = layout
        defaults = default_address_spaces(layout)
        self._program_address_space = defaults.program
        self._globals_address_space = defaults.globals
        self._alloca_address_space = defaults.alloca
        self._target_resolved = True

    def _parse_module_asm_options(self) -> tuple[tuple[str, bytes], ...]:
        """`(target_features: "+avx", target_cpu: "znver4")` after `module
        asm`, or nothing."""
        if self._t is not lparen:
            return ()
        self._next()
        options: list[tuple[str, bytes]] = []
        while self._t is not rparen:
            key = self._t
            if key.__class__ is not Label:
                self._error("Expected 'name:' in module asm options")
                return tuple(options)
            self._next()
            value = self._expect_cls(StringLiteral)
            if value is None:
                return tuple(options)
            options.append((key.value, value.value))
            if self._t is not comma:
                break
            self._next()
        self._expect(rparen)
        return tuple(options)

    def _finish_module(self) -> None:
        """Report everything that was referenced but never defined."""
        for key, line in self._undefined_types.items():
            self._error(
                f"line {line}: Use of undefined type named '%{key}'", at_token=False
            )
        for comdat in self._module.comdats.values():
            if comdat.selection_kind is None:
                self._error(f"Use of undefined comdat '${comdat.name}'", at_token=False)
        # A reference to an attribute group that is never defined is not an
        # error: the assembler takes it for a group without attributes.
        nodes = self._module.metadata_nodes
        for number, line, patch in self._metadata_patches:
            node = nodes.get(number)
            if node is None:
                self._error(
                    f"line {line}: Use of undefined metadata '!{number}'",
                    at_token=False,
                )
                continue
            patch(node)
        if self.detached_block_labels:
            self.resolve_detached_block_labels()
        for pending in self._pending_block_addresses:
            self._error(
                f"line {pending.line}: Expected function name in blockaddress",
                at_token=False,
            )
        self._check_module_flags()
        self._check_alias_targets()
        for function in self._module.functions:
            parameters = [argument.type for argument in function.arguments]
            where = f"@{function.name}"
            self._check_allocsize(where, parameters, function.attributes)
            for group in function.attribute_groups:
                self._check_allocsize(where, parameters, group.attributes)
            for block in function.basic_blocks:
                for instruction in block.instructions:
                    if isinstance(instruction, CallBase):
                        self._check_call_allocsize(function, instruction)

    def _check_call_allocsize(self, function: Function, call: CallBase) -> None:
        """A call site's allocsize, checked against the called function
        type, as LLVM's verifier does."""
        parameters = list(call.function_type.parameter_types)
        where = f"call in @{function.name}"
        self._check_allocsize(where, parameters, call.attributes)
        for group in call.attribute_groups:
            self._check_allocsize(where, parameters, group.attributes)

    def _check_allocsize(
        self, where: str, parameters: list[Type], attributes: tuple[Attribute, ...]
    ) -> None:
        """An allocsize index must name an integer parameter of the function
        or called function type `where` names. A group may be defined later
        and shared by different signatures."""
        for attr in attributes:
            if attr.name != "allocsize" or attr.is_string:
                continue
            parts = attr.argument.split(",") if isinstance(attr.argument, str) else []
            if not 1 <= len(parts) <= 2 or not all(
                x.strip().isdecimal() for x in parts
            ):
                self._error(f"Invalid allocsize on {where}", at_token=False)
                continue
            for field, part in zip(
                ("element size", "number of elements"), parts, strict=False
            ):
                index = int(part)
                if index >= len(parameters):
                    reason = "is out of bounds"
                elif not isinstance(parameters[index], IntegerType):
                    reason = "must refer to an integer parameter"
                else:
                    continue
                self._error(
                    f"{where}: 'allocsize' {field} argument {reason}",
                    at_token=False,
                )
                break

    def _check_alias_targets(self) -> None:
        """Check direct alias targets after resolving forward references and
        module flags. PIC alone does not imply semantic interposition."""
        interposition = self._module.module_flag("SemanticInterposition")
        for alias in self._module.globals:
            if not isinstance(alias, GlobalAlias):
                continue
            target = alias.operands[GlobalAlias.OP_aliasee]
            if isinstance(target, GlobalAlias) and (
                target.linkage in (Linkage.WEAK_ANY, Linkage.LINKONCE_ANY)
                or (interposition and not target.dso_local)
            ):
                self._error(
                    f"Alias cannot point to an interposable alias: @{alias.name}",
                    at_token=False,
                )

    def _check_module_flags(self) -> None:
        """Reject a module flag key that `!llvm.module.flags` holds twice,
        except for `Require` (3) entries, as LLVM's verifier does: which of two
        values counts is not defined. Running clang's optimization pipeline
        again on its own output adds a second `CG Profile` so."""
        seen: set[bytes] = set()
        for named in self._module.named_metadata:
            if named.name != "llvm.module.flags":
                continue
            for node in named.operands:
                if not isinstance(node, MDTuple) or len(node.operands) != 3:
                    continue
                behavior, key, _value = node.operands
                if not isinstance(key, MDString):
                    continue
                if (
                    isinstance(behavior, ValueAsMetadata)
                    and isinstance(behavior.value, ConstantInt)
                    and behavior.value.value == 3
                ):
                    continue
                if key.value in seen:
                    name = key.value.decode(errors="backslashreplace")
                    self._error(
                        f'Duplicate module flag "{name}": module flag identifiers '
                        "must be unique (or of 'require' type)",
                        at_token=False,
                    )
                seen.add(key.value)

    def _declare_intrinsic(self, placeholder: UnresolvedGlobal) -> None:
        """Declare an `llvm.` function that is called without a declaration.

        For fabs and bswap check the unary signature and derive the name
        from its type even for one call. For other intrinsics one name
        stands for several overloads; each gets a declaration of its own, named
        after its first overloaded type the way `llvm.umax.i32` is, in place
        of any suffix the name was written with: `llvm.umax.i32` called on
        i64 too declares `llvm.umax.i64`. LLVM corrects such a name where
        its own rules say otherwise. Signatures
        whose first overloaded types agree would get the same name; that is
        an error rather than one declaration that only fits one of them.
        """
        call_sites: dict[FunctionType, list[Use]] = {}
        for use in placeholder.uses:
            user = use.user
            if not isinstance(user, CallBase) or use.index != CallBase.OP_target:
                return
            call_sites.setdefault(user.function_type, []).append(use)
        if not call_sites:
            return

        name = placeholder.name
        del self._unresolved_globals[name]
        base = lookup_intrinsic(name) or name
        for function_type, uses in call_sites.items():
            overload_name = name
            if base in ("llvm.fabs", "llvm.bswap"):
                # Both overload on T and take exactly one argument of T.
                result = function_type.return_type
                element = _scalar_type(result)
                valid = (
                    is_floating_point_type(element)
                    if base == "llvm.fabs"
                    else isinstance(element, IntegerType) and element.bits % 16 == 0
                )
                if (
                    not valid
                    or function_type.variable_arguments
                    or tuple(function_type.parameter_types) != (result,)
                ):
                    self._error(
                        f"Invalid signature for @{name}, expected "
                        + (
                            "T (T) with floating-point elements"
                            if base == "llvm.fabs"
                            else "T (T) with integer width divisible by 16"
                        ),
                        at_token=False,
                    )
                    continue
                overload_name = f"{base}.{_mangled_type(result)}"
            elif len(call_sites) > 1:
                overload_name = (
                    f"{base}.{_mangled_type(_overloaded_type(function_type))}"
                )
            function = self._module.symbols.get(overload_name)
            if function is not None and (
                not isinstance(function, Function)
                or function.value_type != function_type
            ):
                self._error(
                    f"Calls of '{name}' with different types need different"
                    f" declarations, but both would be '{overload_name}'",
                    at_token=False,
                )
                continue
            if function is None:
                function = Function(
                    type=PointerType(self._program_address_space),
                    value_type=function_type,
                    name=overload_name,
                    linkage=Linkage.EXTERNAL,
                    _parent=self._module,
                )
                function.declared_implicitly = True
                # The canonical name may itself have pending calls with a
                # different signature. Resolve each spelling independently.
                self._module.add_global(function)
            for use in uses:
                use.user.operands[use.index] = function
                function.uses.append(use)
        placeholder.uses.clear()

    def parse(self) -> Module | None:
        module = self._module
        while True:
            t = self._t
            cls = t.__class__
            if not self._target_resolved and t not in (id_target, id_source_filename):
                self._resolve_module_target()
                if self._errors:
                    return None
            # A function body reports against its own tokens; everything else
            # is about one definition, and said where that starts.
            self._error_line = None if t is id_define else self._scanner.token_line
            if t is id_define:
                self._parse_define()
            elif t is id_declare:
                self._parse_declare()
            elif cls is Symbol or cls is SymbolID:
                self._parse_global_definition()
            elif cls is ValueName or cls is ValueID:
                self._parse_type_definition()
            elif cls is ComdatName:
                self._parse_comdat_definition()
            elif t is id_attributes:
                self._parse_attribute_group()
            elif t is exclaim:
                self._parse_metadata_definition()
            elif cls is MetadataName:
                self._parse_named_metadata()
            elif t is id_target:
                if self._target_resolved:
                    self._error("Target definitions must precede module definitions")
                    return None
                self._parse_target_definition()
            elif t is id_uselistorder:
                if (order := self._parse_use_list_order()) is not None:
                    self._check_use_count(*order)
            elif cls is SummaryID:
                self._skip_summary_entry()
            elif t is id_source_filename:
                self._next()
                self._expect(equal)
                source_filename = self._expect_cls(StringLiteral)
                if source_filename is not None:
                    module.source_filename = source_filename.value
            elif t is id_module:
                self._next()
                self._expect(id_asm)
                options = self._parse_module_asm_options()
                if (string := self._expect_cls(StringLiteral)) is not None:
                    if options:
                        module.module_asm_options[len(module.module_asm)] = options
                    module.module_asm.append(string.value)
            elif t is eos:
                break
            else:
                self._error(f"Expected global, got '{t}'")
                break
        self._error_line = None

        unresolved_globals = self._unresolved_globals
        # In the order of their names, which is the order LLVM declares them in.
        for global_ in sorted(unresolved_globals.values(), key=lambda g: g.name):
            name = global_.name
            if not name.startswith("llvm."):
                continue
            self._declare_intrinsic(global_)

        if unresolved_globals:
            unresolved_names = [f"@{key}" for key in unresolved_globals]
            self._error(
                "Referenced globals without definition: " + " ".join(unresolved_names),
                at_token=False,
            )
        self._finish_module()

        if self._errors:
            return None
        return self._module


def parse(
    fp: TextIO,
    *,
    resolve_target: TargetResolver | None = None,
    llvm_intrinsic_attributes: bool = False,
    errors: list[str] | None = None,
) -> Module | None:
    """Read LLVM IR, optionally resolving target headers before definitions.

    The resolver receives the input triple and layout bytes and returns the
    effective triple and parsed layout. Without one, the original headers are
    preserved and an omitted layout uses LLVM defaults. Invalid layout text
    follows the same diagnostic/None convention as other parse errors.

    With `llvm_intrinsic_attributes`, every intrinsic declaration gets the
    function attributes LLVM gives it by its name in place of those it was
    written with, as LLVM's reader does (llvm_ir/intrinsics.py). Unlike
    LLVM's reader, it keeps the argument and return attributes as written:
    the table has no `immarg`, `captures(none)` or `range(...)`.

    Problems are written to stderr as they are found, and appended to
    `errors` if given. The parser carries on after one to report more, so
    the first is the cause and later ones may only follow from it.

    Apart from the legacy intrinsic spellings we upgrade, the module is
    what the text says, where LLVM's reader changes some of it:
    constant expressions stay as written (LLVM folds `bitcast (float
    1.0 to i32)` to `i32 1065353216` while reading), and the attributes of
    ATTRIBUTE_WORDS keep their arguments as written. A word LLVM 23 knows as
    no attribute is rejected, as LLVM rejects it. Not all that LLVM's parser
    checks is checked. The reader also checks module flag keys, direct
    alias targets and allocsize parameters. In general an attribute is not
    checked to apply where it stands, `uselistorder` compares its indexes
    with the uses of function-local values only, and a phi below a landing
    pad, or one naming a block that is not a predecessor, is read without
    complaint.
    """
    scanner = Scanner(fp)
    scanner.begin()
    parser = Parser(scanner, resolve_target=resolve_target)
    parser.begin()
    module = parser.parse()
    if errors is not None:
        errors.extend(scanner.diagnostics)
    if scanner.had_error():
        # A lexical error the parser managed to step over still means the
        # module is not what the file said.
        return None
    if module is not None:
        upgrade_deposit_extract_intrinsics(module)
        if llvm_intrinsic_attributes:
            assign_intrinsic_attributes(module)
    return module


def main() -> None:
    """Parse the file named on the command line, or stdin, and print it again."""
    if len(sys.argv) == 2:
        with open(sys.argv[1], encoding="utf-8") as source:
            module = parse(source)
    else:
        module = parse(sys.stdin)
    if module is None:
        sys.exit(1)
    print_module(print_context(sys.stdout, module), module)


if __name__ == "__main__":
    main()
