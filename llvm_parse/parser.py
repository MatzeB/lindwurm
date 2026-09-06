from __future__ import annotations

import sys
from collections.abc import Callable
from dataclasses import dataclass
from typing import TextIO, TypeVar, cast

from llvm_ir.attributes import Attribute
from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.calling_convention import CallingConv
from llvm_ir.constants import (
    ConstantDataArray,
    ConstantInt,
    ConstantPointerNull,
)
from llvm_ir.dll_storage_class import DLLStorageClass
from llvm_ir.function import Argument, Function
from llvm_ir.globals import (
    GlobalValue,
    GlobalVariable,
    is_local_linkage,
    is_valid_declaration_linkage,
)
from llvm_ir.instructions import (
    FLAG_NSW,
    FLAG_NUW,
    Add,
    AddrSpaceCast,
    Alloca,
    And,
    AShr,
    BinOp,
    BitCast,
    Br,
    Call,
    CallBase,
    FAdd,
    FCmp,
    FDiv,
    FMul,
    FPExt,
    FPToSI,
    FPToUI,
    FPTrunc,
    FRem,
    FSub,
    GetElementPtr,
    ICmp,
    IntToPtr,
    Load,
    LShr,
    Mul,
    Or,
    Phi,
    Predicate,
    PtrToInt,
    Return,
    SDiv,
    Select,
    SExt,
    Shl,
    SIToFP,
    SRem,
    Store,
    Sub,
    Switch,
    Trunc,
    UDiv,
    UIToFP,
    URem,
    Xor,
    ZExt,
)
from llvm_ir.linkage import Linkage
from llvm_ir.module import Module
from llvm_ir.thread_local import ThreadLocalMode
from llvm_ir.transform import replace_all_uses_with
from llvm_ir.types import (
    ArrayType,
    FunctionType,
    IntegerType,
    PointerType,
    Type,
    make_basic_type,
    typ_double,
    typ_float,
    typ_label,
    typ_void,
)
from llvm_ir.unnamed_addr import UnnamedAddr
from llvm_ir.values import Value
from llvm_ir.visibility import Visibility

from .identifiers import (
    id_add,
    id_addrspacecast,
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
    id_appending,
    id_ashr,
    id_available_externally,
    id_bitcast,
    id_br,
    id_builtin,
    id_byref,
    id_byval,
    id_c,
    id_call,
    id_ccc,
    id_cold,
    id_coldcc,
    id_common,
    id_constant,
    id_convergent,
    id_coro_only_destroy_when_complete,
    id_dead_on_unwind,
    id_declare,
    id_default,
    id_define,
    id_dereferenceable,
    id_dereferenceable_or_null,
    id_disable_sanitizer_instrumentation,
    id_dllexport,
    id_dllimport,
    id_double,
    id_dso_local,
    id_dso_preemptable,
    id_elementtype,
    id_eq,
    id_extern_weak,
    id_external,
    id_fadd,
    id_false,
    id_fastcc,
    id_fcmp,
    id_fdiv,
    id_float,
    id_fmul,
    id_fn_ret_thunk_extern,
    id_fpext,
    id_fptosi,
    id_fptoui,
    id_fptrunc,
    id_frem,
    id_fsub,
    id_getelementptr,
    id_global,
    id_hidden,
    id_hot,
    id_icmp,
    id_ifunc,
    id_immarg,
    id_inalloca,
    id_inbounds,
    id_initialexec,
    id_inlinehint,
    id_inreg,
    id_internal,
    id_inttoptr,
    id_jumptable,
    id_label,
    id_linkonce,
    id_linkonce_odr,
    id_load,
    id_local_unnamed_addr,
    id_localdynamic,
    id_localexec,
    id_lshr,
    id_memory,
    id_minsize,
    id_mul,
    id_mustprogress,
    id_naked,
    id_ne,
    id_nest,
    id_noalias,
    id_nobuiltin,
    id_nocallback,
    id_nocapture,
    id_nocf_check,
    id_noduplicate,
    id_nofpclass,
    id_nofree,
    id_noimplicitfloat,
    id_noinline,
    id_nomerge,
    id_nonlazybind,
    id_nonnull,
    id_noprofile,
    id_norecurse,
    id_noredzone,
    id_noreturn,
    id_nosanitize_bounds,
    id_nosanitize_coverage,
    id_nosync,
    id_noundef,
    id_nounwind,
    id_nsw,
    id_null,
    id_null_pointer_is_valid,
    id_nuw,
    id_oeq,
    id_oge,
    id_ogt,
    id_ole,
    id_olt,
    id_one,
    id_optdebug,
    id_optforfuzzing,
    id_optnone,
    id_optsize,
    id_or,
    id_ord,
    id_phi,
    id_preallocated,
    id_preserve_allcc,
    id_preserve_mostcc,
    id_preserve_nonecc,
    id_presplitcoroutine,
    id_private,
    id_protected,
    id_ptr,
    id_ptrtoint,
    id_range,
    id_readnone,
    id_readonly,
    id_ret,
    id_returned,
    id_returns_twice,
    id_safestack,
    id_sanitize_address,
    id_sanitize_hwaddress,
    id_sanitize_memory,
    id_sanitize_memtag,
    id_sanitize_thread,
    id_sdiv,
    id_select,
    id_sext,
    id_sge,
    id_sgt,
    id_shadowcallstack,
    id_shl,
    id_signext,
    id_sitofp,
    id_skipprofile,
    id_sle,
    id_slt,
    id_source_filename,
    id_speculatable,
    id_speculative_load_hardening,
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
    id_tail,
    id_thread_local,
    id_to,
    id_true,
    id_trunc,
    id_udiv,
    id_ueq,
    id_uge,
    id_ugt,
    id_uitofp,
    id_ule,
    id_ult,
    id_une,
    id_unnamed_addr,
    id_uno,
    id_urem,
    id_uwtable,
    id_void,
    id_vscale_range,
    id_weak,
    id_weak_odr,
    id_willreturn,
    id_writable,
    id_writeonly,
    id_x,
    id_xor,
    id_zeroext,
    id_zeroinitializer,
    id_zext,
)
from .scanner import Scanner
from .tokens import (
    IntegerLiteral,
    INumber,
    Label,
    LabelID,
    StringLiteral,
    Symbol,
    Token,
    ValueID,
    ValueName,
    comma,
    dotdotdot,
    eos,
    equal,
    error,
    lbracket,
    lcurly,
    lparen,
    rbracket,
    rcurly,
    rparen,
)

_TT = TypeVar("_TT", bound=Token, covariant=True)

BASIC_TYPES = {
    id_double: typ_double,
    id_float: typ_float,
    id_label: typ_label,
    id_ptr: PointerType(address_space_id=0),
    id_void: typ_void,
}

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

CCONV_KINDS = {
    id_ccc: CallingConv.C,
    id_fastcc: CallingConv.FAST,
    id_coldcc: CallingConv.COLD,
    id_preserve_nonecc: CallingConv.PRESERVE_NONE,
    id_preserve_mostcc: CallingConv.PRESERVE_MOST,
    id_preserve_allcc: CallingConv.PRESERVE_ALL,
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
}

PARAMETER_ATTRS_WITH_TYPE = {
    id_byval,
    id_byref,
    id_preallocated,
    id_inalloca,
    id_sret,
    id_elementtype,
}
PARAMETER_ATTRS_WITH_INT = {
    id_dereferenceable,
    id_dereferenceable_or_null,
    id_alignstack,
}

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


@dataclass(slots=True)
class UnresolvedValueReference(Value):
    name_or_id: str | int


class UnresolvedGlobal(GlobalValue):
    pass


class InvalidInstruction(Instruction):
    def __init__(self) -> None:
        super().__init__(type=invalid_type, parent=None, operands=())


def _common_function_type(value: Value) -> FunctionType | None:
    function_type: FunctionType | None = None
    for use in value.uses:
        user = use.user
        if not isinstance(user, CallBase):
            return None
        user_function_type = user.function_type
        if function_type is not None and user_function_type != function_type:
            return None
        function_type = user_function_type
    return function_type


class Parser:
    _errors: list[str]
    _module: Module
    _scanner: Scanner
    _t: Token
    _typ_pointer: Type
    _unresolved_globals: dict[str, UnresolvedGlobal]
    _unresolved_refs: list[UnresolvedValueReference]
    _value_map: dict[str, Value]
    _value_array: list[Value | None]

    def __init__(self, scanner: Scanner) -> None:
        self._errors = []
        self._module = Module("")
        self._scanner = scanner
        self._t = error
        self._typ_pointer = PointerType(address_space_id=0)
        self._unresolved_globals = {}
        self._unresolved_refs = []
        self._value_map = {}
        self._value_array = []

    def begin(self) -> None:
        self._next()

    def _error(self, message: str, *, at_token: bool = True) -> None:
        """Report a problem, placed at the token the parser is looking at.

        `at_token=False` is for the ones that belong to the module as a whole
        rather than to a position in it, where the last line read would only
        mislead.
        """
        if at_token:
            message = f"line {self._scanner.token_line}: {message}"
        sys.stderr.write(f"{message}\n")
        self._errors.append(message)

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
        self._expect(lparen)
        t = self._t
        if t == id_localdynamic:
            tlm = ThreadLocalMode.LOCAL_DYNAMIC
        elif t == id_initialexec:
            tlm = ThreadLocalMode.INITIAL_EXEC
        elif t == id_localexec:
            tlm = ThreadLocalMode.LOCAL_EXEC
        else:
            self._error(f"Expected localdynamic, initialexec or localexec, got '{t}'")
            return None
        self._expect(rparen)
        return tlm

    def _maybe_parse_unnamed_addr(self) -> UnnamedAddr:
        if self._maybe_eat(id_unnamed_addr):
            return UnnamedAddr.GLOBAL
        if self._maybe_eat(id_local_unnamed_addr):
            return UnnamedAddr.LOCAL
        return UnnamedAddr.NONE

    def _parse_array_vector_type(self) -> Type:
        self._eat(lbracket)

        t = self._expect_cls(IntegerLiteral)
        if not t:
            num_elements = 0
        else:
            num_elements = t.value
            if num_elements < 0:
                self._error("Type dimension must not be negative")
            if num_elements.bit_count() > 64:
                self._error("Type dimension must fit 64 bit")

        self._expect(id_x)

        element_type = self._parse_type()

        self._expect(rbracket)
        return ArrayType(element_type, num_elements)

    def _parse_type(self) -> Type:
        t = self._t
        ir_type = BASIC_TYPES.get(t)
        if ir_type is not None:
            self._next()
        elif t.__class__ is INumber:
            ir_type = IntegerType(bits=t.value)
            self._next()
        elif t == lbracket:
            return self._parse_array_vector_type()
        else:
            self._error(f"Expected type, got '{t}'")
            return invalid_type

        if self._t == lparen:
            function_type, arguments = self._parse_formal_arguments(
                return_type=ir_type, accept_names=False
            )
            assert not arguments
            return function_type

        # TODO type modifiers?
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

    def _maybe_parse_calling_conv(self) -> CallingConv:
        t = self._t
        calling_conv = CCONV_KINDS.get(t)
        if calling_conv is None:
            return CallingConv.C
        self._next()
        return calling_conv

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
                self._expect(lparen)
                argument = self._expect_cls(IntegerLiteral)
                self._expect(rparen)
                if argument is not None:
                    attributes.append(Attribute(cast(str, t.value), argument.value))
                continue
            if t not in ATTRIBUTES:
                break
            self._next()
            attributes.append(Attribute(cast(str, t.value)))
        return tuple(attributes)

    def _maybe_parse_return_attrs(self) -> tuple[Attribute, ...]:
        return self._maybe_parse_argument_attrs()

    def _parse_function_header(self, define: bool) -> Function:
        # TODO incomplete
        linkage = self._maybe_parse_linkage()
        if linkage is None:
            linkage = Linkage.EXTERNAL
        dso_local = self._maybe_parse_dso_local()
        visibility = self._maybe_parse_visibility(linkage)
        dll_storage_class = self._maybe_parse_dll_storage_class(linkage, dso_local)
        _cconv = self._maybe_parse_calling_conv()
        return_attributes = self._maybe_parse_return_attrs()
        return_type = self._parse_type()

        name = self._parse_symbol()
        function_type, arguments = self._parse_formal_arguments(
            return_type, accept_names=True
        )
        unnamed_addr = self._maybe_parse_unnamed_addr()

        module = self._module
        function = Function(
            _parent=module,
            type=self._typ_pointer,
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
        for argument in arguments:
            argument._parent = function
        return function

    def _parse_type_and_value(self) -> Value:
        value_type = self._parse_type()
        return self._parse_value(value_type)

    def _lookup_global(self, name: str) -> GlobalValue:
        global_ = self._module.symbols.get(name)
        if global_ is None:
            unresolved_globals = self._unresolved_globals
            global_ = unresolved_globals.get(name)
            if global_ is None:
                global_ = UnresolvedGlobal(self._typ_pointer, name, Linkage.EXTERNAL)
                unresolved_globals[name] = global_
        return global_

    def _parse_value(self, value_type: Type) -> Value:
        value: Value | None
        t = self._t
        cls = t.__class__
        if cls is ValueName:
            value_name = t.value
            self._next()
            value = self._value_map.get(value_name)
            if value is not None:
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
            return value

        if cls is Symbol:
            global_ = self._lookup_global(t.value)
            self._next()
            return global_

        if cls is IntegerLiteral:
            self._next()
            return ConstantInt(type=value_type, value=t.value)

        if t is id_true:
            self._next()
            return ConstantInt(type=value_type, value=1)
        if t is id_false:
            self._next()
            return ConstantInt(type=value_type, value=0)
        if t is id_null:
            self._next()
            return ConstantPointerNull(type=value_type)

        self._error(f"Expected value, got '{t}'")
        self._next()
        return invalid_value

    def _parse_ret(self) -> Return:
        self._eat(id_ret)
        if self._maybe_eat(id_void) is None:
            value: Value | None = self._parse_type_and_value()
        else:
            value = None
        return Return(parent=None, value=value)

    def _expect_predicate(self) -> Predicate:
        t = self._t
        pred = PREDICATES.get(t)
        if pred is None:
            self._error(f"Expected predicate, got '{t}'")
            return Predicate.EQ
        self._next()
        return pred

    def _parse_alloca(self) -> Alloca:
        self._eat(id_alloca)
        allocated_type = self._parse_type()

        align = 1
        while self._maybe_eat(comma):
            if self._maybe_eat(id_align):
                if (at := self._expect_cls(IntegerLiteral)) is not None:
                    align = at.value
            else:
                self._error("TODO: other alloca properties")

        array_size = ConstantInt(type=IntegerType(bits=32), value=1)
        return Alloca(
            parent=None,
            array_size=array_size,
            allocated_type=allocated_type,
            align=align,
        )

    def _parse_binop(self, binop: Callable[..., BinOp]) -> BinOp:
        self._next()
        flags = 0
        while True:
            if self._maybe_eat(id_nuw):
                flags |= FLAG_NUW
                continue
            if self._maybe_eat(id_nsw):
                flags |= FLAG_NSW
                continue
            break
        value_type = self._parse_type()
        lhs = self._parse_value(value_type)
        self._expect(comma)
        rhs = self._parse_value(value_type)
        result = binop(parent=None, type=value_type, lhs=lhs, rhs=rhs)
        result.flags = flags
        return result

    def _parse_phi(self) -> Phi:
        self._eat(id_phi)
        value_type = self._parse_type()
        operands: list[Value] = []

        while True:
            self._expect(lbracket)
            in_value = self._parse_value(value_type)
            self._expect(comma)
            in_label = self._parse_value(typ_label)
            self._expect(rbracket)
            operands.append(in_value)
            operands.append(in_label)

            if not self._maybe_eat(comma):
                break

        return Phi(parent=None, type=value_type, operands=operands)

    def _parse_icmp_or_fcmp(self, op_t: Token) -> ICmp | FCmp:
        self._next()
        pred = self._expect_predicate()
        value_type = self._parse_type()
        lhs = self._parse_value(value_type)
        self._expect(comma)
        rhs = self._parse_value(value_type)
        constructor: type[ICmp | FCmp] = ICmp if op_t is id_icmp else FCmp
        return constructor(parent=None, pred=pred, lhs=lhs, rhs=rhs)

    def _parse_getelementptr(self) -> GetElementPtr:
        self._eat(id_getelementptr)
        inbounds = self._maybe_eat(id_inbounds) is not None
        source_element_type = self._parse_type()
        self._expect(comma)
        base = self._parse_type_and_value()
        operands = [base]
        while self._maybe_eat(comma):
            if self._error_on_eos():
                break
            index = self._parse_type_and_value()
            operands.append(index)
        return GetElementPtr(
            type=self._typ_pointer,
            _parent=None,
            operands=operands,
            source_element_type=source_element_type,
            inbounds=inbounds,
        )

    def _parse_cast(
        self, cast_new: Callable[[Type, BasicBlock | None, Value], Instruction]
    ) -> Instruction:
        self._next()
        value = self._parse_type_and_value()
        self._expect(id_to)
        dest_type = self._parse_type()

        return cast_new(dest_type, None, value)

    def _parse_load(self) -> Load:
        self._eat(id_load)
        load_type = self._parse_type()
        self._expect(comma)
        ptr = self._parse_type_and_value()
        align = 1
        while self._maybe_eat(comma):
            if self._maybe_eat(id_align):
                if (at := self._expect_cls(IntegerLiteral)) is not None:
                    align = at.value
            else:
                self._error("TODO: other load properties")
        return Load(
            parent=None,
            datatype=load_type,
            ptr=ptr,
            align=align,
        )

    def _parse_store(self) -> Store:
        self._eat(id_store)
        store_value = self._parse_type_and_value()
        self._expect(comma)
        ptr = self._parse_type_and_value()
        align = 1
        while self._maybe_eat(comma):
            if self._maybe_eat(id_align):
                if (at := self._expect_cls(IntegerLiteral)) is not None:
                    align = at.value
            else:
                self._error("TODO: other store properties")
        return Store(
            parent=None,
            value=store_value,
            ptr=ptr,
            align=align,
        )

    def _parse_select(self) -> Select:
        self._eat(id_select)
        cond_value = self._parse_type_and_value()
        self._expect(comma)
        true_value = self._parse_type_and_value()
        self._expect(comma)
        false_value = self._parse_type_and_value()
        return Select(
            parent=None,
            cond=cond_value,
            true_value=true_value,
            false_value=false_value,
        )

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

    def _parse_call(self, tail: bool) -> Call | None:
        if tail:
            self._eat(id_tail)
        self._expect(id_call)

        call_type = self._parse_type()
        target = self._parse_value(self._typ_pointer)

        function_type: FunctionType | None
        if isinstance(call_type, FunctionType):
            function_type = call_type
            return_type = call_type.return_type
        else:
            function_type = None
            return_type = call_type

        self._expect(lparen)
        arguments = []
        argument_attributes = []
        if self._maybe_eat(rparen) is None:
            while True:
                if self._error_on_eos():
                    return None

                argument_type = self._parse_type()
                attributes = self._maybe_parse_argument_attrs()

                argument = self._parse_value(argument_type)
                arguments.append(argument)
                argument_attributes.append(attributes)
                if self._maybe_eat(rparen) is not None:
                    break
                self._expect(comma)

        argument_types = tuple(argument.type for argument in arguments)
        if function_type is None:
            function_type = FunctionType(
                return_type, argument_types, variable_arguments=False
            )
        return Call(
            parent=None,
            function_type=function_type,
            target=target,
            arguments=arguments,
            tail=tail,
            argument_attributes=argument_attributes,
        )

    def _parse_instruction(self) -> Instruction:
        instruction: Instruction | None
        t = self._t
        if (name_or_id := self._maybe_parse_value_name_or_id()) is not None:
            self._expect(equal)
            op_t = self._t
            if op_t is id_phi:
                instruction = self._parse_phi()
            elif op_t is id_alloca:
                instruction = self._parse_alloca()
            elif op_t is id_load:
                instruction = self._parse_load()
            elif op_t is id_icmp or op_t is id_fcmp:
                instruction = self._parse_icmp_or_fcmp(op_t)
            elif (binop := BINOPS.get(op_t)) is not None:
                instruction = self._parse_binop(binop)
            elif op_t is id_tail:
                instruction = self._parse_call(True)
            elif op_t is id_call:
                instruction = self._parse_call(False)
            elif op_t is id_getelementptr:
                instruction = self._parse_getelementptr()
            elif (cast_new := CASTS.get(op_t)) is not None:
                instruction = self._parse_cast(cast_new)
            elif op_t is id_select:
                instruction = self._parse_select()
            else:
                self._error(f"Unknown instruction '{op_t}'")
                instruction = None

            if instruction is None:
                instruction = InvalidInstruction()
            self._value_def(name_or_id, instruction)
            return instruction

        if t is id_tail:
            instruction = self._parse_call(True)
        elif t is id_call:
            instruction = self._parse_call(False)
        elif t is id_store:
            instruction = self._parse_store()
        elif t is id_ret:
            instruction = self._parse_ret()
        elif t is id_br:
            instruction = self._parse_br()
        elif t is id_switch:
            instruction = self._parse_switch()
        else:
            self._error(f"Expected instruction, got '{t}'")
            self._next()
            instruction = None

        if instruction is None:
            instruction = InvalidInstruction()
        return instruction

    def _parse_function_body(self, arguments: list[Argument]) -> list[BasicBlock]:
        if not self._expect(lcurly):
            return []

        value_map = self._value_map

        basic_blocks: list[BasicBlock] = []
        current_block = None

        block_name_or_id: str | int | None = None
        while True:
            if self._t is eos:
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

            instruction = self._parse_instruction()
            current_block.append(instruction)
            instruction._parent = current_block
            if instruction.is_terminator:
                current_block = None

            if self._maybe_eat(rcurly) is not None:
                break

        value_array = self._value_array
        unresolved_refs = self._unresolved_refs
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
            replace_all_uses_with(unresolved_ref, value)

        return basic_blocks

    def _register_global(self, global_: GlobalValue) -> None:
        name = global_.name
        module = self._module
        if name in module.globals:
            self._error(f"Multiple definitions for global @{name}")
            return
        unresolved = self._unresolved_globals.pop(name, None)
        if unresolved is not None:
            replace_all_uses_with(unresolved, global_)
        module.add_global(global_)

    def _parse_define(self) -> None:
        self._eat(id_define)

        assert not self._value_map
        assert not self._value_array
        assert not self._unresolved_refs

        function = self._parse_function_header(define=True)
        self._register_global(function)
        basic_blocks = self._parse_function_body(function.arguments)
        function.basic_blocks = basic_blocks

        self._value_map.clear()
        self._value_array.clear()
        self._unresolved_refs.clear()

    def _parse_declare(self) -> None:
        self._eat(id_declare)

        assert not self._value_map
        assert not self._value_array
        assert not self._unresolved_refs

        function = self._parse_function_header(define=False)
        self._register_global(function)

        self._value_map.clear()
        self._value_array.clear()
        self._unresolved_refs.clear()

    def _parse_global_value(self, expected_type: Type) -> Value:
        # TODO: very incomplete and misses the ValID + convert step.
        t = self._t
        if (symbol := self._maybe_eat_cls(Symbol)) is not None:
            name = symbol.value
            return self._lookup_global(name)
        if (literal := self._maybe_eat_cls(IntegerLiteral)) is not None:
            integer_value = literal.value
            return ConstantInt(expected_type, integer_value)
        if self._maybe_eat(id_c):
            mt = self._expect_cls(StringLiteral)
            if mt is None:
                self._error(f"Expected string literal, got '{t}'")
                return invalid_value
            data = mt.value
            return ConstantDataArray(expected_type, data)
        if self._maybe_eat(id_zeroinitializer):
            # TODO
            return ConstantDataArray(expected_type, b"")

        self._error(f"Expected constant value, got '{t}'")
        return invalid_value

    def _parse_global(
        self,
        name: str,
        explicit_linkage: bool,
        linkage: Linkage,
        visibility: Visibility,
        dll_storage_class: DLLStorageClass,
        dso_local: bool,
        thread_local_mode: ThreadLocalMode | None,
        unnamed_addr: UnnamedAddr,
    ) -> None:
        # addr_space = self._maybe_parse_addr_space()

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
            initializer = self._parse_global_value(global_type)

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
        )

        while self._maybe_eat(comma) is not None:
            if self._maybe_eat(id_align) is not None:
                if (at := self._expect_cls(IntegerLiteral)) is not None:
                    alignment = at.value
                    global_var.alignment = alignment
            else:
                self._error(f"Unsupported attribute '{self._t}'")

        self._register_global(global_var)

    def _parse_named_global(self) -> None:
        name = self._t.value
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

        if self._maybe_eat(id_alias) or self._maybe_eat(id_ifunc):
            self._next()
            self._error("TODO: alias/ifunc")
            return
        self._parse_global(
            name,
            explicit_linkage,
            linkage,
            visibility,
            dll_storage_class,
            dso_local,
            thread_local_mode,
            unnamed_addr,
        )

    def parse(self) -> Module | None:
        module = self._module
        while True:
            if self._maybe_eat(id_source_filename):
                self._expect(equal)
                source_filename = self._expect_cls(StringLiteral)
                if source_filename is not None:
                    module.source_filename = source_filename.value
            else:
                break

        while True:
            t = self._t
            if t is id_define:
                self._parse_define()
            elif t is id_declare:
                self._parse_declare()
            elif isinstance(t, Symbol):
                self._parse_named_global()
            elif t is eos:
                break
            else:
                self._error(f"Expected global, got '{t}'")
                break

        unresolved_globals = self._unresolved_globals
        for global_ in list(unresolved_globals.values()):
            name = global_.name
            if not name.startswith("llvm."):
                continue
            function_type = _common_function_type(global_)
            if function_type is None:
                continue
            function = Function(
                type=self._typ_pointer,
                value_type=function_type,
                name=name,
                linkage=Linkage.EXTERNAL,
                _parent=module,
            )
            self._register_global(function)

        if unresolved_globals:
            unresolved_names = [g.name for g in unresolved_globals.values()]
            self._error(
                "Referenced globals without definition: " + " ".join(unresolved_names),
                at_token=False,
            )

        if self._errors:
            return None
        return self._module


def parse(fp: TextIO) -> Module | None:
    scanner = Scanner(fp)
    scanner.begin()
    parser = Parser(scanner)
    parser.begin()
    module = parser.parse()
    if scanner.had_error():
        # A lexical error the parser managed to step over still means the
        # module is not what the file said.
        return None
    return module
