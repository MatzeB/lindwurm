from __future__ import annotations

import sys
from dataclasses import dataclass
from typing import Callable, TextIO, TypeVar, cast

from llvm_ir.basic_block import BasicBlock, Instruction
from llvm_ir.constants import ConstantDataArray, ConstantInt
from llvm_ir.function import Argument, Function
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.instructions import (
    Add,
    And,
    AShr,
    Br,
    Call,
    FAdd,
    FCmp,
    FDiv,
    FMul,
    FRem,
    FSub,
    ICmp,
    Load,
    LShr,
    Mul,
    Or,
    Phi,
    Predicate,
    Return,
    SDiv,
    Shl,
    SRem,
    Store,
    Sub,
    UDiv,
    URem,
    Xor,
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
from llvm_ir.values import Value

from .identifiers import (
    id_add,
    id_alias,
    id_align,
    id_and,
    id_appending,
    id_ashr,
    id_available_externally,
    id_br,
    id_c,
    id_call,
    id_common,
    id_constant,
    id_declare,
    id_define,
    id_double,
    id_eq,
    id_extern_weak,
    id_external,
    id_fadd,
    id_fcmp,
    id_fdiv,
    id_float,
    id_fmul,
    id_frem,
    id_fsub,
    id_global,
    id_icmp,
    id_ifunc,
    id_initialexec,
    id_internal,
    id_label,
    id_linkonce,
    id_linkonce_odr,
    id_load,
    id_local_unnamed_addr,
    id_localdynamic,
    id_localexec,
    id_lshr,
    id_mul,
    id_ne,
    id_oeq,
    id_oge,
    id_ogt,
    id_ole,
    id_olt,
    id_one,
    id_or,
    id_ord,
    id_phi,
    id_private,
    id_ptr,
    id_ret,
    id_sdiv,
    id_sge,
    id_sgt,
    id_shl,
    id_sle,
    id_slt,
    id_srem,
    id_store,
    id_sub,
    id_thread_local,
    id_udiv,
    id_ueq,
    id_uge,
    id_ugt,
    id_ule,
    id_ult,
    id_une,
    id_unnamed_addr,
    id_uno,
    id_urem,
    id_void,
    id_weak,
    id_weak_odr,
    id_x,
    id_xor,
)
from .scanner import Scanner
from .tokens import (
    IntegerLiteral,
    INumber,
    Label,
    StringLiteral,
    Symbol,
    Token,
    ValueName,
    comma,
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
    id_linkonce: Linkage.LINKONCE,
    id_linkonce_odr: Linkage.LINKONCE_ODR,
    id_available_externally: Linkage.AVAILABLE_EXTERNALLY,
    id_appending: Linkage.APPENDING,
    id_common: Linkage.COMMON,
    id_extern_weak: Linkage.EXTERNAL_WEAK,
    id_external: Linkage.EXTERNAL,
}

invalid_type = make_basic_type("invalid type")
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
    name: str


@dataclass(slots=True)
class UnresolvedGlobal(GlobalValue):
    pass


class Parser:
    _errors: list[str]
    _module: Module
    _scanner: Scanner
    _t: Token
    _typ_pointer: Type
    _unresolved_globals: dict[str, UnresolvedGlobal]
    _unresolved_refs: list[UnresolvedValueReference]
    _value_map: dict[str, Value]

    def __init__(self, scanner: Scanner) -> None:
        self._errors = []
        self._module = Module("")
        self._scanner = scanner
        self._t = error
        self._typ_pointer = PointerType(address_space_id=0)
        self._unresolved_globals = {}
        self._unresolved_refs = []
        self._value_map = {}

    def begin(self) -> None:
        self._next()

    def _error(self, message: str) -> None:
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
            self._error(f"Expected {token}, got {t}")
            self._next()
            return None
        result = t
        self._next()
        return result

    def _expect_cls(self, cls: type[_TT]) -> _TT | None:
        t = self._t
        if t.__class__ is not cls:
            self._error(f"Expected {cls.__name__}, got {t}")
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

    def _maybe_parse_linkage(self) -> Linkage:
        if linkage := LINKAGE_KINDS.get(self._t):
            self._next()
            return linkage
        return Linkage.EXTERNAL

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
            self._error(
                f"Expected localdynamic, initialexec or localexec, got {t}"
            )
            return None
        self._expect(rparen)
        return tlm

    def _maybe_parse_unnamed_addr(self) -> None:
        if self._maybe_eat(id_unnamed_addr) or self._maybe_eat(
            id_local_unnamed_addr
        ):
            # TODO: do something with this
            pass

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
            self._error(f"Expected type, got {t}")
            return invalid_type

        # TODO type modifiers?
        return ir_type

    def _parse_symbol(self) -> str:
        t = self._expect_cls(Symbol)
        if t is None:
            return invalid_symbol
        return cast(str, t.value)

    def _maybe_parse_value_name(self) -> str | None:
        if (t := self._maybe_eat_cls(ValueName)) is not None:
            return str(t.value)
        return None

    def _parse_formal_arguments(self) -> list[Argument]:
        if self._expect(lparen) is None:
            return []
        if self._maybe_eat(rparen) is not None:
            return []

        arguments: list[Argument] = []
        number = 0
        while True:
            if self._error_on_eos():
                break
            argument_type = self._parse_type()
            # TODO parse extra attributes
            name = self._maybe_parse_value_name()

            argument = Argument(type=argument_type, number=number)
            argument.name = name
            number += 1
            arguments.append(argument)

            if self._maybe_eat(rparen) is not None:
                break
            self._expect(comma)
        return arguments

    def _parse_function_header(self, define: bool) -> Function:
        # TODO incomplete
        linkage = self._maybe_parse_linkage()
        return_type = self._parse_type()

        name = self._parse_symbol()
        arguments = self._parse_formal_arguments()

        argument_types = tuple(argument.type for argument in arguments)
        function_type = FunctionType(
            return_type,
            parameter_types=argument_types,
            variable_arguments=False,
        )
        module = self._module
        function = Function(
            _parent=module,
            type=function_type,
            name=name,
            linkage=linkage,
            arguments=arguments,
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
                global_ = UnresolvedGlobal(
                    self._typ_pointer, name, Linkage.EXTERNAL
                )
                unresolved_globals[name] = global_
        return global_

    def _parse_value(self, value_type: Type) -> Value:
        t = self._t
        cls = t.__class__
        if cls is ValueName:
            value_name = t.value
            self._next()
            value = self._value_map.get(value_name)
            if value is not None:
                return value
            value = UnresolvedValueReference(name=value_name, type=value_type)
            self._unresolved_refs.append(value)
            return value

        if cls is Symbol:
            global_ = self._lookup_global(t.value)
            self._next()
            return global_

        if cls is IntegerLiteral:
            self._next()
            return ConstantInt(type=value_type, value=t.value)
        self._error(f"Expected value, got {t}")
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
            self._error(f"Expected predicate, got {t}")
            return Predicate.EQ
        self._next()
        return pred

    def _parse_binop(self, binop: Callable[..., Instruction]) -> Instruction:
        value_type = self._parse_type()
        lhs = self._parse_value(value_type)
        self._expect(comma)
        rhs = self._parse_value(value_type)
        return binop(parent=None, type=value_type, lhs=lhs, rhs=rhs)

    def _parse_phi(self) -> Phi:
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
        pred = self._expect_predicate()
        value_type = self._parse_type()
        lhs = self._parse_value(value_type)
        self._expect(comma)
        rhs = self._parse_value(value_type)
        constructor: type[ICmp | FCmp] = ICmp if op_t is id_icmp else FCmp
        return constructor(parent=None, pred=pred, lhs=lhs, rhs=rhs)

    def _parse_load(self) -> Load:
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
        self._next()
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

    def _parse_br(self) -> Br | None:
        self._next()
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
        self._error("br operand must be single lable or i1")
        return None

    def _parse_call(self) -> Call | None:
        return_type = self._parse_type()
        target = self._parse_value(self._typ_pointer)

        self._expect(lparen)
        arguments = []
        if self._maybe_eat(rparen) is None:
            while True:
                if self._error_on_eos():
                    return None

                argument = self._parse_type_and_value()
                arguments.append(argument)
                if self._maybe_eat(rparen) is not None:
                    break
                self._expect(comma)

        argument_types = tuple(argument.type for argument in arguments)
        function_type = FunctionType(
            return_type, argument_types, variable_arguments=False
        )
        return Call(
            parent=None,
            function_type=function_type,
            target=target,
            arguments=arguments,
        )

    def _parse_instruction(self) -> Instruction | None:
        t = self._t
        if (value_name := self._maybe_eat_cls(ValueName)) is not None:
            name = value_name.value
            self._expect(equal)
            op_t = self._t
            self._next()
            instruction: Instruction | None
            if op_t is id_phi:
                instruction = self._parse_phi()
            elif op_t is id_load:
                instruction = self._parse_load()
            elif op_t is id_icmp or op_t is id_fcmp:
                instruction = self._parse_icmp_or_fcmp(op_t)
            elif (binop := BINOPS.get(op_t)) is not None:
                instruction = self._parse_binop(binop)
            elif op_t is id_call:
                instruction = self._parse_call()
            else:
                self._error(f"Unknown instruction {op_t}")
                self._value_map[name] = invalid_value
                return None

            if name in self._value_map:
                self._error(f"Multiple definitions for {name}")
            if instruction is not None:
                self._value_map[name] = instruction
                instruction.name = name
            return instruction

        if t is id_call:
            return self._parse_call()
        if t is id_store:
            return self._parse_store()
        if t is id_ret:
            return self._parse_ret()
        if t is id_br:
            return self._parse_br()

        self._error(f"Expected instruction, got {t}")
        self._next()
        return None

    def _parse_function_body(
        self, arguments: list[Argument]
    ) -> list[BasicBlock]:
        if not self._expect(lcurly):
            return []

        assert len(self._unresolved_refs) == 0
        value_map = self._value_map
        assert len(value_map) == 0
        for argument in arguments:
            name = argument.name
            if name is not None:
                value_map[name] = argument

        basic_blocks: list[BasicBlock] = []
        current_block = None

        block_name = None
        while True:
            if self._t is eos:
                break

            if (label := self._maybe_eat_cls(Label)) is not None:
                block_name = label.value
                current_block = None

            instruction = self._parse_instruction()
            if instruction is None:
                continue
            if current_block is None:
                current_block = BasicBlock()
                basic_blocks.append(current_block)

                if block_name is not None:
                    current_block.name = block_name
                    value_map[block_name] = current_block
                    block_name = None

            current_block.append(instruction)
            instruction._parent = current_block
            if isinstance(instruction, Br):
                current_block = None

            if self._maybe_eat(rcurly) is not None:
                break

        unresolved_refs = self._unresolved_refs
        for unresolved_ref in unresolved_refs:
            name = unresolved_ref.name
            value = value_map.get(name)
            if value is None:
                self._error(f"No definition for value %{name}")
                continue
            replace_all_uses_with(unresolved_ref, value)

        unresolved_refs.clear()
        value_map.clear()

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

        function = self._parse_function_header(define=True)
        self._register_global(function)
        basic_blocks = self._parse_function_body(function.arguments)
        function.basic_blocks = basic_blocks

    def _parse_declare(self) -> None:
        self._eat(id_declare)
        function = self._parse_function_header(define=False)
        self._register_global(function)

    def _parse_global_value(self, expected_type: Type) -> Value:
        # TODO: very incomplete and misses the ValID + convert step.
        t = self._t
        if isinstance(t, Symbol):
            name = t.value
            self._next()
            return self._lookup_global(name)
        if isinstance(t, IntegerLiteral):
            integer_value = t.value
            self._next()
            return ConstantInt(expected_type, integer_value)
        if t == id_c:
            self._next()
            mt = self._expect_cls(StringLiteral)
            if mt is None:
                self._error(f"Expected string literal, got {t}")
                return invalid_value
            data = mt.value
            return ConstantDataArray(expected_type, data)
        self._error(f"Expected constant value, got {t}")
        return invalid_value

    def _parse_global(
        self,
        name: str,
        linkage: Linkage,
        thread_local_mode: ThreadLocalMode | None,
    ) -> None:
        # addr_space = self._maybe_parse_addr_space()

        if self._maybe_eat(id_constant):
            constant = True
        elif self._maybe_eat(id_global):
            constant = False
        else:
            self._error(f"Expected global or constant, got {self._t}")
            constant = False
        global_type = self._parse_type()
        initializer: Value | None = None
        if linkage != Linkage.EXTERNAL:
            initializer = self._parse_global_value(global_type)

        global_var = GlobalVariable(
            type=global_type,
            name=name,
            linkage=linkage,
            thread_local_mode=thread_local_mode,
            constant=constant,
            initializer=initializer,
        )
        self._module.add_global(global_var)

        while self._maybe_eat(comma) is not None:
            if self._maybe_eat(id_align) is not None:
                if (at := self._expect_cls(IntegerLiteral)) is not None:
                    alignment = at.value
                    global_var.alignment = alignment
            else:
                self._error(f"Unsupported attribute {self._t}")

    def _parse_named_global(self) -> None:
        name = self._t.value
        self._next()
        self._expect(equal)
        linkage = self._maybe_parse_linkage()
        thread_local_mode = self._maybe_parse_thread_local()
        self._maybe_parse_unnamed_addr()

        if self._maybe_eat(id_alias) or self._maybe_eat(id_ifunc):
            self._next()
            self._error("TODO: alias/ifunc")
            return
        self._parse_global(name, linkage, thread_local_mode)

    def parse(self) -> Module | None:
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
                self._error(f"Unexpected token {t}")
                break
        unresolved_globals = self._unresolved_globals
        if unresolved_globals:
            unresolved_names = [g.name for g in unresolved_globals.values()]
            self._error(
                "Referenced globals without definition: "
                + " ".join(unresolved_names)
            )

        if self._errors:
            return None
        return self._module


def parse(fp: TextIO) -> Module | None:
    scanner = Scanner(fp)
    scanner.begin()
    parser = Parser(scanner)
    parser.begin()
    return parser.parse()
