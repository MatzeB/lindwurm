from __future__ import annotations

from collections.abc import Callable, Mapping
from dataclasses import dataclass, field
from enum import Enum
from functools import partial
from typing import Any, TextIO

from ir.ir import (
    INVALID_VALUE,
    TERMINATOR,
    Block,
    Operand,
    Operation,
    OperationName,
    Type,
    Value,
)
from isel import generic_ext_ops, generic_ops
from isel.generic_symbols import GENERIC_UNQUALIFIED_SYMBOLS, SYMBOL_NAMESPACES
from llvm_ir.metadata import MDNode
from llvm_ir.target import UnsupportedTargetError
from mir.exceptions import (
    ClauseKind,
    FunctionExceptions,
    LandingPadActions,
    LandingPadClause,
)
from mir.jump_table import MIJumpTable, block_jump_table, set_block_jump_table
from mir.mifunction import (
    FUNCTION_PROPERTY_KEYWORDS,
    FunctionDebug,
    MIFunction,
    ProfileCounts,
    register_stack_object,
    set_abnormal_entry,
    set_block_address,
    set_block_alignment,
    set_block_line_run,
    set_irr_loop_weight,
    set_landing_pad,
    set_no_edge_hoist,
    set_value_name,
)
from mir.mimodule import MIModule
from mir.mioperation import (
    FixedRegisterOperand,
    MIOperationProperties,
    RegisterClassOperand,
    add_mi_operand,
    is_mi_operation,
    operand_constraints,
)
from mir.mistack import StackObject
from mir.mistate import StateType
from mir.mitarget import MITarget
from mir.pseudo_probe import PseudoProbe, parse_probe, set_block_probes
from mir.registers import Register
from mir.stack_model import StackContentsType, StackModel
from mir.target_dialect import TargetDialect, unqualified_symbols

from .scan import (
    AT,
    CARET,
    COLON,
    COMMA,
    DOLLAR,
    EOS,
    EQUAL,
    EXCLAIM,
    GREATER,
    LBRACE,
    LBRACKET,
    LPAREN,
    NEWLINE,
    PERCENT,
    RBRACE,
    RBRACKET,
    RPAREN,
    Name,
    Number,
    QuotedName,
    Scanner,
    Token,
)


class ParseError(Exception):
    """Raised on the first thing that does not make sense.

    A dump is machine-written, so there is nothing to recover to and nothing to
    gain from soldiering on: report where it went wrong and stop.
    """


def _no_operation_name(_name: str) -> OperationName | None:
    return None


def _no_constraint(_parse: Parser, _for_result: bool) -> Type | None:
    """Dialects that annotate nothing after a `:` need no hook."""
    return None


def _no_properties(_parse: Parser, _name: OperationName, _block: Block) -> Any:
    return None


def _no_finish(_parse: Parser, _operation: Operation) -> None:
    """Last look at an operation once its results and operands are in place."""


def _no_data(parse: Parser, _text: str, _line: int) -> None:
    raise parse.fail("this dialect has no module data")


def _no_llvm(parse: Parser, _kind: str, _text: str) -> Any:
    raise parse.fail("this dialect reads no LLVM text")


def _no_register(_name: str) -> Register | None:
    return None


# The kinds of named constants of an older text form, `$P.SLT`, with the
# dialect and kind of their replacement.
_LEGACY_GENERIC_KINDS = {
    "P": ("generic", "predicate"),
    "AtomicOrdering": ("generic", "ordering"),
    "TailCall": ("generic", "tail_call"),
    "Linkage": ("generic", "linkage"),
    "Visibility": ("generic", "visibility"),
    "DLLStorage": ("generic", "dll_storage"),
    "UnnamedAddr": ("generic", "unnamed_addr"),
    "TLS": ("generic", "tls"),
}


@dataclass(slots=True)
class ParseContext:
    """The dialect hooks, mirroring `PrintContext`'s.

    `parse_properties` also consumes whatever separates the properties from the
    operands, since it is the dialect that chose to write one.
    """

    lookup_operation_name: Callable[[str], OperationName | None] = _no_operation_name
    parse_constraint: Callable[[Parser, bool], Type | None] = _no_constraint
    parse_properties: Callable[[Parser, OperationName, Block], Any] = _no_properties
    finish_operation: Callable[[Parser, Operation], None] = _no_finish
    lookup_register: Callable[[str], Register | None] = _no_register
    # Reads the text of a `data { ... }` block, which starts on the given
    # line, into the module (doc/mir_self_contained.md).
    parse_data: Callable[[Parser, str, int], None] = _no_data
    # Reads LLVM text of a kind of function entry: "attributes" for the
    # attributes of the function, "constant" for its personality.
    parse_llvm: Callable[[Parser, str, str], Any] = _no_llvm
    dialect_operations: Mapping[str, Mapping[str, OperationName]] = field(
        default_factory=dict
    )
    # The target's dialect: its registers, classes and named constants. None
    # reads generic MIR only.
    dialect: TargetDialect | None = None
    _target_unqualified: dict[str, Enum] = field(init=False, repr=False)

    def __post_init__(self) -> None:
        dialect = self.dialect
        self._target_unqualified = (
            {}
            if dialect is None
            else unqualified_symbols(dialect.name, dialect.symbol_namespaces)
        )

    def symbol_namespace(
        self, dialect: str, kind: str
    ) -> tuple[type[Enum], bool] | None:
        """The enum of a kind of named constant, and whether its members
        also spell without the kind."""
        if dialect == "generic":
            return SYMBOL_NAMESPACES.get((dialect, kind))
        if self.dialect is not None and dialect == self.dialect.name:
            return self.dialect.symbol_namespaces.get(kind)
        return None

    def unqualified_symbol(self, dialect: str, name: str) -> Enum | None:
        if dialect == "generic":
            return GENERIC_UNQUALIFIED_SYMBOLS.get(name)
        if self.dialect is not None and dialect == self.dialect.name:
            return self._target_unqualified.get(name)
        return None

    def target_alias(self) -> str:
        """The alias the target's dialect is written with."""
        return "?" if self.dialect is None else self.dialect.alias


@dataclass(slots=True)
class Parser:
    """Reads back what `mir_print/print.py` writes.

    Everything per-function is reset by `_begin_function()`: names are only
    unique within a function, and so are the deferred references.
    """

    scanner: Scanner
    context: ParseContext
    # Picks the context once the target declarations are read, as
    # mir/targets.py does by the triple; `context` serves until then.
    select_context: Callable[[MITarget], ParseContext] | None = None
    triple_line: int = field(init=False, default=0)
    function: MIFunction = field(init=False, default_factory=lambda: MIFunction(None))
    values: dict[tuple[bool, str], Value] = field(init=False, default_factory=dict)
    blocks: dict[str, Block] = field(init=False, default_factory=dict)
    block_lines: dict[str, int] = field(init=False, default_factory=dict)
    stack_objects: dict[str, StackObject] = field(init=False, default_factory=dict)
    jump_tables: dict[int, MIJumpTable] = field(init=False, default_factory=dict)
    dialect_state: dict[str, Any] = field(init=False, default_factory=dict, repr=False)
    # The module being read, and what dialects keep for all of its functions.
    module: MIModule = field(init=False, repr=False)
    module_state: dict[str, Any] = field(init=False, default_factory=dict, repr=False)
    dialect_imports: dict[str, str] = field(init=False, default_factory=dict)
    deferred: list[Callable[[], None]] = field(init=False, default_factory=list)
    #: The result types of the operation whose properties are being read: a
    #: constant's spelling may depend on its type.
    result_types: list[Type] = field(init=False, default_factory=list)

    value_numbered: bool = field(init=False, default=False)

    # ---------------------------------------------------------------- tokens

    @property
    def token(self) -> Token:
        return self.scanner.token

    def advance(self) -> Token:
        return self.scanner.scan()

    def parse_symbol(self) -> Enum:
        """Resolve a dotted named constant, separately from physical registers."""
        self.expect(DOLLAR)
        symbol = self.expect_name("a symbolic constant (namespace.name)")
        parts = symbol.split(".")
        if len(parts) not in (2, 3):
            legacy_kinds = dict(_LEGACY_GENERIC_KINDS)
            target = self.context.dialect
            if target is not None:
                legacy_kinds.update(
                    (legacy, (target.name, kind))
                    for legacy, kind in target.legacy_symbol_kinds.items()
                )
            legacy, _, member = symbol.partition(".")
            if legacy in legacy_kinds:
                dialect, kind = legacy_kinds[legacy]
                alias = "g" if dialect == "generic" else self.context.target_alias()
                namespace = self.context.symbol_namespace(dialect, kind)
                member_name = member.lower()
                replacement = (
                    f"${alias}.{member_name}"
                    if namespace is not None and namespace[1]
                    else f"${alias}.{kind}.{member_name}"
                )
                raise self.fail(
                    f"old symbolic constant '${symbol}'; use '{replacement}'"
                )
            raise self.fail(
                f"expected a dialect, kind and name in symbolic constant '${symbol}'"
            )
        dialect = parts[0]
        imported = self.dialect_imports.get(dialect)
        if imported is None:
            raise self.fail(
                f"dialect alias '{dialect}' is not imported; "
                f"add '{dialect} = import ...'"
            )
        if len(parts) == 2:
            name = parts[1]
            if name != name.lower():
                raise self.fail(
                    "symbolic constant names are lowercase: "
                    f"use '${dialect}.{name.lower()}'"
                )
            value = self.context.unqualified_symbol(imported, name)
            if value is None:
                raise self.fail(f"unknown symbolic constant '${symbol}'")
            return value  # type: ignore[return-value]
        _, kind, name = parts
        namespace = self.context.symbol_namespace(imported, kind)
        if namespace is None:
            raise self.fail(f"unknown symbolic constant namespace '${dialect}.{kind}'")
        enum, unqualified = namespace
        if name != name.lower():
            raise self.fail(
                "symbolic constant names are lowercase: "
                f"use '${dialect}.{kind}.{name.lower()}'"
            )
        value = enum.__members__.get(name.upper())
        if value is None:
            raise self.fail(f"unknown symbolic constant '${symbol}'")
        if unqualified:
            return value
        return value

    def parse_register(
        self, *, sigil: bool = True, type_position: bool = False
    ) -> Register:
        if sigil:
            self.expect(DOLLAR)
        target = self.context.dialect
        if target is None:
            raise self.fail("registers require a target dialect")
        prefix = target.alias
        example = f"{prefix}.{target.example_register}"
        spelling = self.expect_name(f"an {target.name} register ('{example}')")
        alias, dot, register_name = spelling.partition(".")
        if not dot or self.dialect_imports.get(alias) != target.name:
            if spelling.isupper() and target.legacy_registers:
                hint = (
                    f"{prefix}.{spelling.lower()}"
                    if type_position or not sigil
                    else f"${prefix}.{spelling.lower()}"
                )
                old_spelling = f"${spelling}" if sigil else spelling
                raise self.fail(f"old register '{old_spelling}'; use '{hint}'")
            hint = f"'${example}' as an operand" if sigil else f"'{example}' as a type"
            raise self.fail(
                f"registers require an imported {target.name} dialect, e.g. {hint}"
            )
        if register_name != register_name.lower():
            raise self.fail(
                f"register names are lowercase: use '${alias}.{register_name.lower()}'"
            )
        register = self.context.lookup_register(register_name)
        if register is None:
            raise self.fail(
                f"unknown {target.name} register '${alias}.{register_name}'"
            )
        return register

    def fail(self, message: str) -> ParseError:
        return ParseError(f"line {self.scanner.token_line}: {message}")

    def maybe(self, token: Token) -> bool:
        if self.token is not token:
            return False
        self.advance()
        return True

    def expect(self, token: Token) -> None:
        if self.token is not token:
            raise self.fail(f"expected '{token.text}', got '{self.token.text}'")
        self.advance()

    def expect_name(self, what: str) -> str:
        token = self.token
        if not isinstance(token, Name):
            raise self.fail(f"expected {what}, got '{token.text}'")
        self.advance()
        return token.text

    def expect_value_name(self) -> str:
        if not self.maybe(PERCENT):
            raise self.fail("expected SSA value '%name'; bare value names are obsolete")
        token = self.token
        self.value_numbered = isinstance(token, Number) and token.text.isdecimal()
        if self.value_numbered:
            self.advance()
            return token.text
        return self.expect_name("an SSA value name after '%'")

    def expect_number(self, what: str) -> int:
        token = self.token
        if not isinstance(token, Number):
            raise self.fail(f"expected {what}, got '{token.text}'")
        self.advance()
        return token.value

    def successor_probabilities(self) -> tuple[int, ...]:
        """`(0x7c000000, 0x04000000)` after `probabilities=`: numerators
        over 2^31."""
        self.expect(LPAREN)
        numerators = []
        while True:
            numerator = self.expect_number("an edge probability")
            if not 0 <= numerator <= 1 << 31:
                raise self.fail(f"edge probability {numerator} is not in [0, 2^31]")
            numerators.append(numerator)
            if not self.maybe(COMMA):
                break
        self.expect(RPAREN)
        return tuple(numerators)

    def probabilities_property(self) -> tuple[tuple[int, ...], bool]:
        """A terminator's `probabilities=(...)`, then optionally
        `, profiled=true`, as `format_successor_probabilities()` of
        mir_print/print.py writes them: the numerators and whether they come
        from profile weights."""
        if not self.maybe_name("probabilities"):
            raise self.fail("expected 'probabilities=(...)' after the properties")
        self.expect(EQUAL)
        probabilities = self.successor_probabilities()
        profiled = False
        if self.maybe(COMMA):
            if not self.maybe_name("profiled"):
                raise self.fail("expected 'profiled=true' after the probabilities")
            self.expect(EQUAL)
            if not self.maybe_name("true"):
                raise self.fail("expected 'profiled=true' after the probabilities")
            profiled = True
        return probabilities, profiled

    def maybe_name(self, text: str) -> bool:
        """Consume the identifier `text` if that is what comes next."""
        token = self.token
        if type(token) is Name and token.text == text:
            self.advance()
            return True
        return False

    def skip_newlines(self) -> None:
        while self.token is NEWLINE:
            self.advance()

    def end_of_line(self) -> None:
        if self.token is NEWLINE:
            self.advance()
        elif self.token is not EOS and self.token is not RBRACE:
            raise self.fail(f"unexpected '{self.token.text}' at end of line")

    # ------------------------------------------------------------ references

    def defer(self, resolve: Callable[[], None]) -> None:
        """Run `resolve` once the whole function has been read."""
        self.deferred.append(resolve)

    def block_named(self, name: str) -> Block:
        """The block called `name`, made now if it has not been defined yet.

        A terminator may jump forwards, so a reference creates the block and
        the definition later fills it in. It joins `function.blocks` only when
        defined, which is what keeps entry first and exit last.
        """
        block = self.blocks.get(name)
        if block is None:
            block = Block(parent=self.function)
            set_value_name(block, name)
            self.blocks[name] = block
            self.block_lines[name] = self.scanner.token_line
        return block

    def stack_object_named(self, name: str) -> StackObject | None:
        return self.stack_objects.get(name)

    def _resolve_value(
        self, operand: Operand, name: str, line: int, numbered: bool
    ) -> None:
        value = self.values.get((numbered, name))
        if value is None:
            raise ParseError(f"line {line}: '%{name}' is not defined")
        operand.set(value)

    def _define_value(self, value: Value, name: str, numbered: bool) -> None:
        if (numbered, name) in self.values:
            raise self.fail(f"'%{name}' is defined twice")
        self.values[numbered, name] = value
        set_value_name(value, name, numbered=numbered)

    # -------------------------------------------------------------- function

    def parse(self) -> MIModule:
        """The module the input describes."""
        self.advance()
        self.skip_newlines()
        module = MIModule(self._parse_target())
        self.module = module
        if self.select_context is not None:
            try:
                self.context = self.select_context(module.target)
            except UnsupportedTargetError as error:
                raise ParseError(f"line {self.triple_line}: {error}") from None
        if self.maybe_name("addrsig"):
            self.expect(LBRACKET)
            names: list[str] = []
            while not self.maybe(RBRACKET):
                names.append(self._quoted_text("an address-significant symbol"))
                if not self.maybe(COMMA):
                    self.expect(RBRACKET)
                    break
            module.addrsig = tuple(names)
            self.end_of_line()
            self.skip_newlines()
        while self.token is not EOS:
            # A dump written function by function imports a dialect, and
            # adds data, where a function first needs it.
            while isinstance(self.token, Name) and self.token.text != "func":
                self._parse_data()
                self._parse_imports()
            if self.token is EOS:
                break
            module.add(self._parse_function())
            self.skip_newlines()
        return module

    def _parse_data(self) -> None:
        """A `data { ... }` block of the module's data in LLVM syntax."""
        while self.maybe_name("data"):
            if self.token is not LBRACE:
                raise self.fail("expected '{' after 'data'")
            line = self.scanner.token_line + 1
            text = self.scanner.raw_block()
            if self.scanner.errors:
                raise self.fail("malformed data block")
            self.context.parse_data(self, text, line)
            self.advance()
            self.end_of_line()
            self.skip_newlines()

    def _parse_imports(self) -> None:
        """Read file-scoped aliases: after the target declarations, or between
        functions, ahead of the first use."""
        dialects = self.context.dialect_operations
        while isinstance(self.token, Name) and self.token.text not in ("func", "data"):
            alias = self.expect_name("a dialect alias")
            self.expect(EQUAL)
            if not self.maybe_name("import"):
                raise self.fail("expected 'import' after dialect alias and '='")
            known = " or ".join(f"'{name}'" for name in dialects)
            dialect = self.expect_name(f"a known dialect ({known})")
            if dialect not in dialects:
                raise self.fail(f"unknown dialect '{dialect}'")
            if alias in self.dialect_imports:
                raise self.fail(f"duplicate dialect alias '{alias}'")
            self.dialect_imports[alias] = dialect
            self.end_of_line()
            self.skip_newlines()

    def resolve_operation_name(self, spelling: str) -> OperationName | None:
        alias, separator, name = spelling.partition(".")
        if not separator:
            legacy = self.context.lookup_operation_name(spelling)
            if legacy is None and spelling.startswith("I_"):
                candidate = getattr(generic_ops, spelling, None) or getattr(
                    generic_ext_ops, spelling, None
                )
                if isinstance(candidate, OperationName):
                    legacy = candidate
            if legacy is not None and legacy.namespace is not None:
                alias = (
                    "g"
                    if legacy.namespace == "generic"
                    else self.context.target_alias()
                )
                text_name = legacy.text_name or legacy.name
                raise self.fail(
                    f"old operation spelling '{spelling}'; use '{alias}.{text_name}'"
                )
            raise self.fail(
                f"operation '{spelling}' must use an imported dialect alias, "
                "for example 'g.iconst'"
            )
        dialect = self.dialect_imports.get(alias)
        if dialect is None:
            raise self.fail(
                f"dialect alias '{alias}' is not imported; add '{alias} = import ...'"
            )
        operation = self.context.dialect_operations[dialect].get(name)
        if operation is None:
            raise self.fail(f"unknown {dialect} operation '{alias}.{name}'")
        return operation

    def _parse_target(self) -> MITarget:
        values: dict[str, str] = {}
        while self.maybe_name("target"):
            line = self.scanner.token_line
            key = self.expect_name("triple or datalayout")
            if key == "triple":
                self.triple_line = line
            if key not in ("triple", "datalayout"):
                raise self.fail(f"unknown target declaration '{key}'")
            if key in values:
                raise self.fail(f"duplicate target {key} declaration")
            self.expect(EQUAL)
            if not isinstance(self.token, QuotedName):
                raise self.fail(f"target {key} must be a quoted string")
            value = self.expect_name(f"target {key}")
            if not value.strip():
                raise self.fail(f"target {key} must be non-empty")
            try:
                value.encode("utf-8")
            except UnicodeEncodeError:
                raise self.fail(f"invalid target {key}: expected UTF-8") from None
            values[key] = value
            self.end_of_line()
            self.skip_newlines()
        for key in ("triple", "datalayout"):
            if key not in values:
                raise self.fail(f"missing required target {key} declaration")
        return MITarget(values["triple"], values["datalayout"])

    def _begin_function(self) -> MIFunction:
        function = MIFunction(container=None)
        self.function = function
        self.values = {}
        self.blocks = {}
        self.block_lines = {}
        self.stack_objects = {}
        self.jump_tables = {}
        self.deferred = []
        self.dialect_state = {}
        return function

    def _type_info(self) -> str | None:
        if self.maybe_name("null"):
            return None
        self.expect(AT)
        return self.expect_name("a type info symbol")

    def _landing_pad_actions(self) -> LandingPadActions:
        """`cleanup, catch @_ZTIi, catch null, filter [@_ZTIc])` after
        `landing_pad(`, the inverse of format_landing_pad_actions()."""
        cleanup = False
        clauses: list[LandingPadClause] = []
        while not self.maybe(RPAREN):
            if clauses or cleanup:
                self.expect(COMMA)
            if self.maybe_name("cleanup"):
                cleanup = True
            elif self.maybe_name("catch"):
                clauses.append(LandingPadClause(ClauseKind.CATCH, (self._type_info(),)))
            elif self.maybe_name("filter"):
                self.expect(LBRACKET)
                infos: list[str | None] = []
                while not self.maybe(RBRACKET):
                    if infos:
                        self.expect(COMMA)
                    infos.append(self._type_info())
                clauses.append(LandingPadClause(ClauseKind.FILTER, tuple(infos)))
            else:
                raise self.fail("expected 'cleanup', 'catch' or 'filter'")
        return LandingPadActions(cleanup, tuple(clauses))

    def _quoted_text(self, what: str) -> str:
        token = self.token
        if not isinstance(token, QuotedName):
            raise self.fail(f"expected {what} in quotes, got '{token.text}'")
        self.advance()
        return token.text

    def _maybe_function_entry(self, function: MIFunction) -> bool:
        """`type_infos`, `block_addresses` or `constant_pool` before the
        first block (doc/mir_syntax.md)."""
        if type(self.token) is not Name or function.blocks:
            return False
        keyword = self.token.text
        if keyword == "section_prefix":
            self.advance()
            function.section_prefix = self._quoted_text("a text section prefix")
            self.end_of_line()
            return True
        if keyword == "profile":
            self.advance()
            counts = []
            for name in ("entry", "cold"):
                if not self.maybe_name(name):
                    raise self.fail(f"expected '{name}=' and a count")
                self.expect(EQUAL)
                counts.append(self.expect_number("a count"))
                if counts[-1] < 0:
                    raise self.fail("a profile count is not negative")
            function.profile_counts = ProfileCounts(*counts)
            self.end_of_line()
            return True
        if keyword == "constant_pool":
            self.advance()
            if self.token is not LBRACE:
                raise self.fail("expected '{' after 'constant_pool'")
            text = self.scanner.raw_block()
            if self.scanner.errors:
                raise self.fail("malformed constant pool")
            function.constant_pool = self.context.parse_llvm(self, "globals", text)
            self.advance()
            self.end_of_line()
            return True
        if keyword == "block_addresses":
            self.advance()
            self.expect(LBRACKET)
            labels: list[str] = []
            while not self.maybe(RBRACKET):
                labels.append(self._quoted_text("a blockaddress label"))
                if not self.maybe(COMMA):
                    self.expect(RBRACKET)
                    break
            function.block_addresses = tuple(labels)
            self.end_of_line()
            return True
        if keyword == "type_infos":
            self.advance()
            personality = function.personality
            name = getattr(personality, "name", None)
            if not isinstance(name, str) or not name:
                raise self.fail("type_infos need a personality entry before them")
            self.expect(LBRACKET)
            infos: list[str | None] = []
            while not self.maybe(RBRACKET):
                infos.append(self._type_info())
                if not self.maybe(COMMA):
                    self.expect(RBRACKET)
                    break
            function.exceptions = FunctionExceptions(name, tuple(infos))
            self.end_of_line()
            return True
        return False

    def _parse_function(self) -> MIFunction:
        if not self.maybe_name("func"):
            raise self.fail(f"expected 'func', got '{self.token.text}'")
        function = self._begin_function()
        self.expect(AT)
        function.name = self.expect_name("a function symbol")

        keywords = {
            keyword: property for property, keyword in FUNCTION_PROPERTY_KEYWORDS
        }
        while isinstance(self.token, Name):
            text = self.token.text
            property = keywords.get(text) if type(self.token) is Name else None
            if property is not None:
                function.add_property(property)
            else:
                raise self.fail(f"unknown function keyword '{text}'")
            self.advance()

        function_body_line = self.scanner.token_line
        self.expect(LBRACE)
        if self.token is CARET and self.scanner.token_line == function_body_line:
            raise self.fail("block labels must start on a new line")
        self.skip_newlines()
        while self.token is not RBRACE:
            if self._maybe_function_entry(function):
                pass
            elif (
                type(self.token) is Name
                and self.token.text in ("attributes", "personality")
                and not function.blocks
            ):
                # LLVM text up to the end of the line.
                keyword = self.token.text
                text = self.scanner.rest_of_line()
                self.advance()
                if keyword == "attributes":
                    function.attributes = self.context.parse_llvm(self, keyword, text)
                else:
                    function.personality = self.context.parse_llvm(
                        self, "constant", text
                    )
                self.end_of_line()
            elif (
                type(self.token) is Name
                and self.token.text == "debug"
                and not function.blocks
            ):
                self.advance()
                function.debug = self._parse_debug()
                self.end_of_line()
            elif type(self.token) is Name and self.token.text == "context":
                raise self.fail(
                    "MIR has no context any more: its facts are function "
                    "entries and the module's data (doc/mir_syntax.md)"
                )
            elif self.maybe_name("frame"):
                self._parse_frame()
            elif self.maybe_name("jump_tables"):
                self._parse_jump_tables()
            else:
                self._parse_block()
            self.skip_newlines()
        self.expect(RBRACE)
        self.end_of_line()

        # A successor names a block that may not have been read yet, so a typo
        # only shows up as a block nothing ever defined.
        for name, block in self.blocks.items():
            if block not in function.blocks:
                line = self.block_lines[name]
                raise ParseError(f"line {line}: block '{name}' is never defined")

        for resolve in self.deferred:
            resolve()
        return function

    def _parse_debug(self) -> FunctionDebug:
        """`debug !12 variables [!20, !21] inlined [!30] called [!40]`: the
        function's subprogram and variables and the subprograms inlined into
        it and called, nodes of the module's data (doc/debug_info.md)."""
        data = self.module.data if self.module is not None else None
        if data is None:
            raise self.fail("'debug' needs the module's data")
        subprogram = self._metadata_node(data.metadata_nodes)
        return FunctionDebug(
            subprogram,
            variables=self._metadata_nodes("variables", data.metadata_nodes),
            inlined=self._metadata_nodes("inlined", data.metadata_nodes),
            called=self._metadata_nodes("called", data.metadata_nodes),
        )

    def _metadata_nodes(
        self, name: str, nodes: Mapping[int, MDNode]
    ) -> tuple[MDNode, ...]:
        """`name [!1, !2]`, or nothing."""
        found: list[MDNode] = []
        if self.maybe_name(name):
            self.expect(LBRACKET)
            while not self.maybe(RBRACKET):
                found.append(self._metadata_node(nodes))
                if not self.maybe(COMMA):
                    self.expect(RBRACKET)
                    break
        return tuple(found)

    def _metadata_node(self, nodes: Mapping[int, MDNode]) -> MDNode:
        self.expect(EXCLAIM)
        number = self.expect_number("a metadata node number")
        node = nodes.get(number)
        if node is None:
            raise self.fail(f"metadata !{number} is not in the module's data")
        return node

    def _parse_jump_tables(self) -> None:
        self.expect(LBRACE)
        self.skip_newlines()
        while self.token is not RBRACE:
            index = self.expect_number("a jump-table ID")
            if index < 0 or index in self.jump_tables:
                raise self.fail("invalid or duplicate jump-table ID")
            self.expect(COLON)
            self.expect(CARET)
            dispatch = self.block_named(self.expect_name("a dispatch block after '^'"))
            entries: list[int] = []
            while self.maybe(COMMA):
                entries.append(self.expect_number("an outgoing-edge index"))
            if block_jump_table(dispatch) is not None:
                raise self.fail("dispatch block already owns a jump table")
            table = MIJumpTable(tuple(entries))
            self.jump_tables[index] = table
            set_block_jump_table(dispatch, table)
            self.end_of_line()
            self.skip_newlines()
        self.expect(RBRACE)

    def _parse_frame(self) -> None:
        """`frame { name: size=8, align=8 … size=48 }`."""
        function = self.function
        self.expect(LBRACE)
        self.skip_newlines()
        while self.token is not RBRACE:
            name = self.expect_name("a slot name or 'size'")
            if name == "size" and self.token is EQUAL:
                self.advance()
                function.frame_size = self.expect_number("the frame size")
            else:
                self.expect(COLON)
                size = self._keyword_number("size")
                self.expect(COMMA)
                alignment = self._keyword_number("align")
                stack_object = StackObject(size_bytes=size, alignment=alignment)
                while self.token is COMMA:
                    self.advance()
                    kind = self.expect_name(
                        "'incoming', 'outgoing', 'offset', 'pushed', "
                        "'pushed_store', 'protector', 'model', "
                        "'does_not_escape' or 'lifetime_scoped'"
                    )
                    self.expect(EQUAL)
                    if kind in (
                        "does_not_escape",
                        "lifetime_scoped",
                        "pushed_store",
                        "protector",
                    ):
                        escape = self.expect_name("'true' or 'false'")
                        if escape not in ("true", "false"):
                            raise self.fail(f"expected 'true' or 'false' for {kind}")
                        setattr(stack_object, kind, escape == "true")
                        continue
                    if kind == "protected_array":
                        rank = self.expect_number("the array protection class")
                        if rank not in (1, 2):
                            raise self.fail("expected array protection class 1 or 2")
                        stack_object.protected_array = rank
                        continue
                    if kind == "model":
                        model = self.expect_name("a stack model")
                        try:
                            stack_object.model = StackModel(model)
                        except ValueError as error:
                            raise self.fail(f"unknown stack model '{model}'") from error
                        continue
                    if kind == "pushed":
                        stack_object.pushed = self.parse_register()
                        continue
                    offset = self.expect_number("a stack offset")
                    if kind == "incoming":
                        stack_object.incoming_offset = offset
                    elif kind == "outgoing":
                        stack_object.outgoing_offset = offset
                    elif kind == "offset":
                        stack_object.offset = offset
                    else:
                        raise self.fail("expected incoming, outgoing or offset")
                if name in self.stack_objects:
                    raise self.fail(f"slot '{name}' is declared twice")
                self.stack_objects[name] = stack_object
                register_stack_object(function, stack_object, name)
            self.end_of_line()
            self.skip_newlines()
        self.expect(RBRACE)

    def _keyword_number(self, keyword: str) -> int:
        if not self.maybe_name(keyword):
            raise self.fail(f"expected '{keyword}', got '{self.token.text}'")
        self.expect(EQUAL)
        return self.expect_number(f"a value for '{keyword}'")

    # ----------------------------------------------------------------- block

    def pseudo_probe(self) -> PseudoProbe:
        """A probe in quotes, as `probe_text()` writes it."""
        try:
            return parse_probe(self._quoted_text("a pseudo probe"))
        except ValueError as error:
            raise self.fail(str(error)) from error

    def _parse_block(self) -> None:
        if not self.maybe(CARET):
            raise self.fail(
                "expected a block label '^name(...):'; "
                "block bodies no longer use braces"
            )
        name = self.expect_name("a block name")
        block = self.block_named(name)
        if block in self.function.blocks:
            raise self.fail(f"block '{name}' is defined twice")
        self.function.blocks.append(block)

        if self.maybe(LPAREN):
            while not self.maybe(RPAREN):
                argument_name = self.expect_value_name()
                constraint = self._parse_annotation(for_result=True)
                argument = block.add_argument(constraint)
                self._define_value(argument, argument_name, self.value_numbered)
                if not self.maybe(COMMA):
                    self.expect(RPAREN)
                    break

        if self.maybe_name("align"):
            self.expect(EQUAL)
            alignment = self.expect_number("the block alignment")
            if alignment <= 0 or alignment & (alignment - 1):
                raise self.fail(f"block alignment {alignment} is not a power of 2")
            set_block_alignment(block, alignment)
        if self.maybe_name("line_run"):
            self.expect(EQUAL)
            set_block_line_run(block, self.expect_number("the blocks of a line run"))
        if self.maybe_name("landing_pad"):
            set_landing_pad(
                block, self._landing_pad_actions() if self.maybe(LPAREN) else None
            )
        if self.maybe_name("no_edge_hoist"):
            set_no_edge_hoist(block)
        if self.maybe_name("abnormal_entry"):
            set_abnormal_entry(block)
        if self.maybe_name("block_address"):
            self.expect(EQUAL)
            set_block_address(block, self._quoted_text("a blockaddress label"))
        if self.maybe_name("irr_loop_weight"):
            self.expect(EQUAL)
            set_irr_loop_weight(
                block, self.expect_number("an irreducible loop header weight")
            )
        if self.maybe_name("pseudo_probes"):
            self.expect(EQUAL)
            self.expect(LPAREN)
            probes = [self.pseudo_probe()]
            while self.maybe(COMMA):
                probes.append(self.pseudo_probe())
            self.expect(RPAREN)
            set_block_probes(block, tuple(probes))

        if self.token is LBRACE:
            raise self.fail("block bodies no longer use braces; end the label with ':'")
        self.expect(COLON)
        self.end_of_line()
        self.skip_newlines()
        while (
            self.token is not RBRACE
            and self.token is not CARET
            and not (
                type(self.token) is Name and self.token.text in ("frame", "jump_tables")
            )
        ):
            if self.maybe(GREATER):
                if not block.operations or not block.operations[-1].has_trait(
                    TERMINATOR
                ):
                    raise self.fail("block exit must follow a terminator")
                self._parse_edge(block)
            elif block.operations and block.operations[-1].has_trait(TERMINATOR):
                raise self.fail("expected '>' before an edge destination")
            else:
                self._parse_operation(block)
            self.skip_newlines()

    def _parse_annotation(self, for_result: bool) -> Type:
        """The `:x.gr64<sub_32bit>` that follows a value name."""
        self.expect(COLON)
        if self.maybe_name("contents"):
            self.expect(LPAREN)
            name = self.expect_name("a stack object")
            self.expect(RPAREN)
            constraint = StackContentsType(StackObject(0, 1))
            self.defer(partial(self._resolve_contents_type, constraint, name))
            return constraint
        constraint = self.context.parse_constraint(self, for_result)
        if constraint is None:
            raise self.fail("unrecognised constraint")
        return constraint

    def _resolve_contents_type(self, type: StackContentsType, name: str) -> None:
        slot = self.stack_objects.get(name)
        if slot is None:
            raise self.fail(f"unknown stack object '{name}' in contents type")
        type.stack_object = slot

    # ------------------------------------------------------------- operation

    def _parse_operation(self, block: Block) -> None:
        results: list[tuple[str, Type, bool]] = []
        if self.token is PERCENT:
            while True:
                result_name = self.expect_value_name()
                results.append(
                    (
                        result_name,
                        self._parse_annotation(for_result=True),
                        self.value_numbered,
                    )
                )
                if not self.maybe(COMMA):
                    break
            self.expect(EQUAL)
        opcode = self.expect_name("an operation name or '%name' result")
        if self.token is COLON:
            raise self.fail("result names require '%'; bare value names are obsolete")

        name = self.resolve_operation_name(opcode)
        assert name is not None

        self.result_types = [result[1] for result in results]
        properties = self.context.parse_properties(self, name, block)
        operation = Operation(name=name, block=block, properties=properties)
        block.operations.append(operation)

        for result_name, constraint, numbered in results:
            result = operation.add_result(constraint)
            self._define_value(result, result_name, numbered)

        if self.token is not NEWLINE and self.token is not RBRACE:
            self._parse_operands(operation)

        self.context.finish_operation(self, operation)
        self.end_of_line()

    def _parse_operands(self, operation: Operation) -> None:
        while True:
            self._parse_operand(operation)
            if not self.maybe(COMMA):
                return

    def _parse_operand(self, operation: Operation) -> None:
        if self.maybe(DOLLAR):
            if not self.maybe_name("INVALID_VALUE"):
                raise self.fail(f"expected 'INVALID_VALUE', got '{self.token.text}'")
            # A cleared operand carries no constraint to print, so there is
            # none to read back either.
            operation.add_operand(INVALID_VALUE)
            if isinstance(operation.properties, MIOperationProperties):
                operand_constraints(operation).append(None)
            return

        line = self.scanner.token_line
        name = self.expect_value_name()
        numbered = self.value_numbered
        if self.token is COLON:
            constraint = self._parse_annotation(for_result=False)
            assert isinstance(
                constraint,
                (
                    FixedRegisterOperand,
                    RegisterClassOperand,
                    StateType,
                    StackContentsType,
                ),
            )
            operand = add_mi_operand(operation, constraint)
            self.defer(partial(self._resolve_value, operand, name, line, numbered))
            return

        if not is_mi_operation(operation):
            operand = operation.add_operand()
            if isinstance(operation.properties, MIOperationProperties):
                operand_constraints(operation).append(None)
            self.defer(partial(self._resolve_value, operand, name, line, numbered))
            return
        raise self.fail(f"expected a constraint for operand '{name}'")

    def _parse_edge(self, block: Block) -> None:
        self.expect(CARET)
        target = self.block_named(self.expect_name("an edge destination after '^'"))
        edge = block.add_successor(target)
        while self.token is not NEWLINE and self.token is not RBRACE:
            operand = edge.add_operand()
            if self.maybe(DOLLAR):
                if not self.maybe_name("INVALID_VALUE"):
                    raise self.fail(
                        f"expected 'INVALID_VALUE', got '{self.token.text}'"
                    )
            else:
                line = self.scanner.token_line
                name = self.expect_value_name()
                self.defer(
                    partial(
                        self._resolve_value, operand, name, line, self.value_numbered
                    )
                )
            if not self.maybe(COMMA):
                break
        self.end_of_line()


def parse_file(
    context: ParseContext | Callable[[MITarget], ParseContext], fp: TextIO
) -> MIModule:
    """The module of a MIR file, read with `context`, or with the context a
    function gives for the file's target declarations."""
    scanner = Scanner(fp)
    scanner.begin()
    if isinstance(context, ParseContext):
        parser = Parser(scanner, context)
    else:
        parser = Parser(scanner, ParseContext(), select_context=context)
    try:
        module = parser.parse()
    except ParseError as error:
        # The parser only sees an `error` token; the scanner knows what was
        # actually wrong with it, and that is the message worth showing.
        if scanner.errors:
            raise ParseError("; ".join(scanner.errors)) from error
        raise
    if scanner.errors:
        raise ParseError("; ".join(scanner.errors))
    return module
