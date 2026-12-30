"""LLVM debug metadata to the DIE tree of one compile unit.

`UnitBuilder` follows llc's `DwarfUnit` and `DwarfCompileUnit` for what
milestone 1 writes (doc/debug_info.md): a DIE per type node, made where it
is first needed under its scope's DIE and kept, namespace and class scopes
made on demand, subprograms (declarations inside their class, definitions
with their code range and parameters, abstract ones for what was inlined),
template parameters, global variables and imported names. A node's DIE is
made once; attribute order is llc's.

    builder = UnitBuilder(unit_node, version, files, target, functions)
    for function in functions:
        builder.add_function(function)
    builder.global_die(variable, [(global_or_None, expression)])
    builder.imported_die(entity)    # then builder.local_entities
    builder.finish()
    builder.die    # the DW_TAG_compile_unit
"""

from __future__ import annotations

from collections.abc import Callable, Iterable, Sequence
from dataclasses import dataclass

from llvm_ir.constants import ConstantArray, ConstantDataArray, ConstantFP, ConstantInt
from llvm_ir.float_format import float_type_bits
from llvm_ir.globals import GlobalValue, GlobalVariable
from llvm_ir.metadata import (
    MDFieldString,
    MDInteger,
    MDKeyword,
    MDNode,
    MDSpecializedNode,
    MDString,
    MDTuple,
    Metadata,
    ValueAsMetadata,
)
from llvm_ir.types import IntegerType
from llvm_ir.values import Value

from .die import (
    Address,
    AddressOperation,
    Block,
    Constant,
    ConstantOperation,
    Die,
    Expression,
    Flag,
    Length,
    Reference,
    String,
)
from .dwarf import ACCESS, AT, ATE, CC, INL, LANG, OP, TAG, VIRTUALITY
from .leb128 import sleb128, uleb128
from .metadata import DI, is_definition, is_kind
from .target import DebugTarget

# Languages whose prototyped functions say so (llvm::dwarf::isC()).
_C_LANGUAGES = frozenset(
    LANG[name] for name in ("C89", "C", "C99", "C11", "C17", "C23", "ObjC")
)
_FORTRAN_LANGUAGES = frozenset(
    LANG[name]
    for name in ("Fortran77", "Fortran90", "Fortran95", "Fortran03", "Fortran08")
)
_UNSIGNED_ENCODINGS = frozenset(
    ATE[name]
    for name in ("unsigned", "unsigned_char", "boolean", "UTF", "UCS", "ASCII")
)
_UNSIZED_POINTERS = frozenset(
    TAG[name]
    for name in (
        "pointer_type",
        "ptr_to_member_type",
        "reference_type",
        "rvalue_reference_type",
    )
)


@dataclass(slots=True)
class DebugFunction:
    """What emission says about one function with a subprogram: the
    subprogram, the local variables its records name, the subprograms
    inlined into it and the declared ones it calls, and its code's labels
    and section."""

    subprogram: MDNode
    variables: tuple[MDNode, ...]
    inlined: tuple[MDNode, ...]
    called: tuple[MDNode, ...]
    begin: str
    end: str
    section: str
    # The function's position among all the module's emitted functions:
    # functions next to each other share a range.
    number: int


# The tag of a node kind whose `tag:` field may be left out.
_DEFAULT_TAGS = {
    "DIBasicType": "base_type",
    "DIStringType": "string_type",
    "DISubroutineType": "subroutine_type",
    "DITemplateTypeParameter": "template_type_parameter",
    "DITemplateValueParameter": "template_value_parameter",
}


_TYPE_KINDS = ("DIBasicType", "DIDerivedType", "DICompositeType", "DISubroutineType")


def _tag(node: MDNode) -> int | None:
    view = DI(node)
    word = view.keyword("tag")
    if word is None:
        default = _DEFAULT_TAGS.get(view.kind)
        return TAG[default] if default is not None else None
    try:
        return TAG.number(word)
    except KeyError:
        return None


class UnitBuilder:
    def __init__(
        self,
        unit: MDNode,
        version: int,
        file_index: Callable[[MDNode | None], int | None],
        target: DebugTarget,
        functions: Sequence[DebugFunction],
    ) -> None:
        self.unit = unit
        self.version = version
        self.file_index = file_index
        self.target = target
        view = DI(unit)
        language = view.keyword("language")
        self.language = LANG.number(language) if language else 0
        self.minimal = view.keyword("emissionKind") == "LineTablesOnly"
        self.profiling = view.boolean("debugInfoForProfiling")
        self.dies: dict[MDNode, Die] = {}
        # The unit's functions, and the subprograms inlined into them with
        # the argument variables that records name.
        self.emitted = {function.subprogram for function in functions}
        self.inlined = _inlined_arguments(functions)
        # The abstract DIEs of subprograms and of their parameters.
        self.abstract: dict[MDNode, Die] = {}
        self.parameters: dict[MDNode, Die] = {}
        self.completed: set[MDNode] = set()
        # Imports and static variables of functions, for the unit's end.
        self.local_entities: list[MDNode] = []
        # DIEs of virtual functions whose class has no DIE yet.
        self.containing_types: list[tuple[Die, MDNode]] = []
        self.index_type: Die | None = None
        self.die = Die(TAG["compile_unit"])
        self.ranges: list[tuple[str, str, str]] = []

    # ------------------------------------------------------------ helpers

    def _string(self, die: Die, attribute: str, value: bytes) -> None:
        if value:
            die.add(AT[attribute], String(value))

    def _source_line(self, die: Die, node: MDNode) -> None:
        """`DW_AT_decl_file` and `DW_AT_decl_line`, for a nonzero line."""
        view = DI(node)
        line = view.integer("line")
        if line == 0:
            return
        index = self.file_index(view.node("file"))
        if index is not None:
            die.add(AT["decl_file"], Constant(index))
        die.add(AT["decl_line"], Constant(line))

    def _access(self, die: Die, node: MDNode) -> None:
        flags = DI(node).words("flags")
        if "DIFlagPublic" in flags:
            die.add(AT["accessibility"], Constant(ACCESS["public"], "data1"))
        elif "DIFlagProtected" in flags:
            die.add(AT["accessibility"], Constant(ACCESS["protected"], "data1"))
        elif "DIFlagPrivate" in flags:
            die.add(AT["accessibility"], Constant(ACCESS["private"], "data1"))

    def _type(self, die: Die, node: MDNode | None, attribute: str = "type") -> None:
        type_die = self.type_die(node)
        if type_die is not None:
            die.add(AT[attribute], Reference(type_die))

    def _is_c(self) -> bool:
        return self.language in _C_LANGUAGES

    def _unsigned(self, node: MDNode | None) -> bool:
        """llc's isUnsignedDIType()."""
        for _ in range(64):
            if node is None:
                return False
            view = DI(node)
            if view.kind == "DICompositeType":
                if _tag(node) != TAG["enumeration_type"]:
                    return True
                node = view.node("baseType")
                continue
            if view.kind == "DIDerivedType":
                if _tag(node) in _UNSIZED_POINTERS:
                    return True
                node = view.node("baseType")
                continue
            if view.kind == "DIBasicType":
                encoding = view.keyword("encoding")
                if encoding is not None and ATE.number(encoding) in _UNSIGNED_ENCODINGS:
                    return True
                return (
                    _tag(node) == TAG["unspecified_type"]
                    and view.string("name") == b"decltype(nullptr)"
                )
            return False
        return False

    def _constant(self, die: Die, constant: Value, type_node: MDNode | None) -> None:
        """`DW_AT_const_value` of an integer or floating-point constant of
        the type `type_node`; nothing for any other value."""
        if isinstance(constant, ConstantInt):
            assert isinstance(constant.type, IntegerType)
            unsigned = self._unsigned(type_node)
            attribute = _constant_value(constant.value, unsigned, constant.type.bits)
            die.add(AT["const_value"], attribute)
        elif isinstance(constant, ConstantFP):
            # Its encoding, as an unsigned integer.
            bits = float_type_bits(constant.type)
            die.add(AT["const_value"], _constant_value(constant.bits, True, bits))

    def _linkage_name(self, die: Die, name: bytes) -> None:
        """Without the `\\1` that keeps LLVM from mangling a name."""
        self._string(die, "linkage_name", name.removeprefix(b"\1"))

    # ------------------------------------------------------------ scopes

    def context_die(self, scope: MDNode | None) -> Die:
        """The DIE that the entities of `scope` go under."""
        if scope is None or is_kind(scope, "DIFile") or is_kind(scope, "DICompileUnit"):
            return self.die
        kind = DI(scope).kind
        if kind == "DINamespace":
            return self.namespace_die(scope)
        if kind == "DISubprogram":
            return self.subprogram_die(scope)
        if kind in ("DILexicalBlock", "DILexicalBlockFile"):
            # Lexical blocks come with milestone 4; their entities go to the
            # enclosing scope until then.
            return self.context_die(DI(scope).node("scope"))
        if kind in (
            "DIBasicType",
            "DIDerivedType",
            "DICompositeType",
            "DISubroutineType",
        ):
            die = self.type_die(scope)
            return die if die is not None else self.die
        return self.die

    def namespace_die(self, node: MDNode) -> Die:
        view = DI(node)
        context = self.context_die(view.node("scope"))
        die = self.dies.get(node)
        if die is not None:
            return die
        die = context.child(TAG["namespace"])
        self.dies[node] = die
        self._string(die, "name", view.string("name"))
        if view.boolean("exportSymbols"):
            die.add(AT["export_symbols"], Flag())
        return die

    # ------------------------------------------------------------ types

    def type_die(self, node: MDNode | None) -> Die | None:
        if node is None or not isinstance(node, MDSpecializedNode):
            return None
        known = self.dies.get(node)
        if known is not None:
            return known
        view = DI(node)
        tag = _tag(node)
        if view.kind == "DISubroutineType":
            tag = TAG["subroutine_type"]
        if tag is None:
            return None
        if tag == TAG["atomic_type"] and self.version < 5:
            return self.type_die(view.node("baseType"))
        context = self.context_die(view.node("scope"))
        die = self.dies.get(node)
        if die is not None:
            return die
        die = context.child(tag)
        self.dies[node] = die
        if view.kind == "DIBasicType":
            self._basic_type(die, node)
        elif view.kind == "DISubroutineType":
            self._subroutine_type(die, node)
        elif view.kind == "DICompositeType":
            self._composite_type(die, node)
        elif view.kind == "DIDerivedType":
            self._derived_type(die, node)
        return die

    def _basic_type(self, die: Die, node: MDNode) -> None:
        view = DI(node)
        self._string(die, "name", view.string("name"))
        if die.tag != TAG["unspecified_type"]:
            encoding = view.keyword("encoding")
            if encoding is not None:
                die.add(AT["encoding"], Constant(ATE.number(encoding), "data1"))
            size = (view.integer("size") + 7) >> 3
            die.add(AT["byte_size"], Constant(size))
            bits = view.integer("dataSize")
            if bits and bits != 8 * size and die.tag == TAG["base_type"]:
                # `_BitInt(13)` is in two bytes.
                die.add(AT["bit_size"], Constant(bits))
        if "DIFlagBigEndian" in view.words("flags"):
            die.add(AT["endianity"], Constant(1, "data1"))
        elif "DIFlagLittleEndian" in view.words("flags"):
            die.add(AT["endianity"], Constant(2, "data1"))

    def _derived_type(self, die: Die, node: MDNode) -> None:
        view = DI(node)
        self._type(die, view.node("baseType"))
        self._string(die, "name", view.string("name"))
        align = view.integer("align") >> 3
        if die.tag == TAG["typedef"] and self.version >= 5 and align:
            die.add(AT["alignment"], Constant(align, "udata"))
        size = view.integer("size") >> 3
        if size and die.tag not in _UNSIZED_POINTERS:
            die.add(AT["byte_size"], Constant(size))
        if die.tag == TAG["ptr_to_member_type"]:
            self._type(die, view.node("extraData"), "containing_type")
        self._access(die, node)
        if "DIFlagFwdDecl" not in view.words("flags"):
            self._source_line(die, node)
        if die.tag == TAG["template_alias"]:
            self._template_parameters(die, view.operands("extraData"))

    def _subroutine_type(self, die: Die, node: MDNode) -> None:
        view = DI(node)
        types = view.operands("types")
        if types and isinstance(types[0], MDNode):
            self._type(die, types[0])
        prototyped = not (len(types) == 2 and types[1] is None)
        self._arguments(die, types)
        if prototyped and self._is_c():
            die.add(AT["prototyped"], Flag())
        cc = view.keyword("cc")
        if cc is not None and cc != "DW_CC_normal":
            die.add(AT["calling_convention"], Constant(CC.number(cc), "data1"))
        flags = view.words("flags")
        if "DIFlagLValueReference" in flags:
            die.add(AT["reference"], Flag())
        if "DIFlagRValueReference" in flags:
            die.add(AT["rvalue_reference"], Flag())

    def _arguments(self, die: Die, types: Sequence[Metadata | None]) -> None:
        """llc's constructSubprogramArguments(): the parameter types after
        the return type, `...` for a trailing null."""
        for index in range(1, len(types)):
            argument = types[index]
            if not isinstance(argument, MDNode):
                die.child(TAG["unspecified_parameters"])
                continue
            parameter = die.child(TAG["formal_parameter"])
            self._type(parameter, argument)
            flags = DI(argument).words("flags")
            if "DIFlagArtificial" in flags:
                parameter.add(AT["artificial"], Flag())

    def _index_type(self) -> Die:
        if self.index_type is None:
            die = self.die.child(TAG["base_type"])
            die.add(AT["name"], String(b"__ARRAY_SIZE_TYPE__"))
            die.add(AT["byte_size"], Constant(8))
            die.add(AT["encoding"], Constant(ATE["unsigned"], "data1"))
            self.index_type = die
        return self.index_type

    def _default_lower_bound(self) -> int:
        if self.language in _FORTRAN_LANGUAGES:
            return 1
        return (
            0
            if self._is_c()
            or self.language
            in (
                LANG["C_plus_plus"],
                LANG["C_plus_plus_03"],
                LANG["C_plus_plus_11"],
                LANG["C_plus_plus_14"],
                LANG["C_plus_plus_17"],
                LANG["C_plus_plus_20"],
                LANG["C_plus_plus_23"],
                LANG["ObjC_plus_plus"],
                LANG["D"],
                LANG["Rust"],
                LANG["Swift"],
                LANG["Go"],
                LANG["Python"],
                LANG["Java"],
                LANG["OpenCL"],
                LANG["Zig"],
            )
            else -1
        )

    def _subrange(self, array: Die, node: MDNode) -> None:
        view = DI(node)
        die = array.child(TAG["subrange_type"])
        die.add(AT["type"], Reference(self._index_type()))
        lower = view.fields.get("lowerBound")
        if isinstance(lower, MDInteger):
            default = self._default_lower_bound()
            if default == -1 or lower.value != default:
                die.add(AT["lower_bound"], Constant(lower.value, "sdata"))
        count = view.fields.get("count")
        if isinstance(count, MDInteger) and count.value != -1:
            die.add(AT["count"], Constant(count.value))
        elif isinstance(count, MDNode) and is_kind(count, "DIGlobalVariable"):
            pass
        upper = view.fields.get("upperBound")
        if isinstance(upper, MDInteger):
            die.add(AT["upper_bound"], Constant(upper.value, "sdata"))
        stride = view.fields.get("stride")
        if isinstance(stride, MDInteger):
            die.add(AT["byte_stride"], Constant(stride.value, "sdata"))

    def _composite_type(self, die: Die, node: MDNode) -> None:
        view = DI(node)
        tag = die.tag
        flags = view.words("flags")
        if tag == TAG["array_type"]:
            if "DIFlagVector" in flags:
                die.add(AT["GNU_vector"], Flag())
                if _is_padded_vector(view):
                    die.add(AT["byte_size"], Constant(view.integer("size") >> 3))
            self._type(die, view.node("baseType"))
            for element in view.nodes("elements"):
                if is_kind(element, "DISubrange"):
                    self._subrange(die, element)
        elif tag == TAG["enumeration_type"]:
            base = view.node("baseType")
            unsigned = base is not None and self._unsigned(base)
            if base is not None:
                self._type(die, base)
                if "DIFlagEnumClass" in flags:
                    die.add(AT["enum_class"], Flag())
            for element in view.nodes("elements"):
                if not is_kind(element, "DIEnumerator"):
                    continue
                enumerator = die.child(TAG["enumerator"])
                element_view = DI(element)
                enumerator.add(AT["name"], String(element_view.string("name")))
                value = element_view.integer("value")
                enumerator.add(
                    AT["const_value"],
                    _enumerator_value(value, unsigned, view.integer("size")),
                )
        elif tag in (
            TAG["structure_type"],
            TAG["class_type"],
            TAG["union_type"],
            TAG["interface_type"],
        ):
            if tag != TAG["interface_type"]:
                self._template_parameters(die, view.operands("templateParams"))
            for element in view.nodes("elements"):
                self._element(die, element)
            if "DIFlagExportSymbols" in flags:
                die.add(AT["export_symbols"], Flag())
            holder = view.node("vtableHolder")
            if holder is not None:
                self._type(die, holder, "containing_type")
            if "DIFlagTypePassByValue" in flags:
                die.add(
                    AT["calling_convention"], Constant(CC["pass_by_value"], "data1")
                )
            elif "DIFlagTypePassByReference" in flags:
                die.add(
                    AT["calling_convention"], Constant(CC["pass_by_reference"], "data1")
                )
        self._string(die, "name", view.string("name"))
        if tag in (
            TAG["enumeration_type"],
            TAG["class_type"],
            TAG["structure_type"],
            TAG["union_type"],
        ):
            forward = "DIFlagFwdDecl" in flags
            size = view.integer("size") >> 3
            if size and (not forward or tag == TAG["enumeration_type"]):
                die.add(AT["byte_size"], Constant(size))
            elif not forward:
                die.add(AT["byte_size"], Constant(0))
            if forward:
                die.add(AT["declaration"], Flag())
            self._access(die, node)
            if not forward:
                self._source_line(die, node)
            align = view.integer("align") >> 3
            if align:
                die.add(AT["alignment"], Constant(align, "udata"))

    def _element(self, die: Die, element: MDNode) -> None:
        kind = DI(element).kind
        if kind == "DISubprogram":
            self.subprogram_die(element)
        elif kind == "DIDerivedType":
            tag = _tag(element)
            flags = DI(element).words("flags")
            if tag == TAG["friend"]:
                friend = die.child(TAG["friend"])
                self._type(friend, DI(element).node("baseType"), "friend")
            elif "DIFlagStaticMember" in flags:
                self.static_member_die(element)
            else:
                self._member(die, element)

    def _member(self, parent: Die, node: MDNode) -> None:
        view = DI(node)
        tag = _tag(node)
        assert tag is not None
        die = parent.child(tag)
        self.dies[node] = die
        self._string(die, "name", view.string("name"))
        self._type(die, view.node("baseType"))
        self._source_line(die, node)
        flags = view.words("flags")
        bitfield = "DIFlagBitField" in flags
        offset = view.integer("offset")
        if tag == TAG["inheritance"] and "DIFlagVirtual" in flags:
            # A virtual base has no fixed offset: `offset` is where, before
            # the object's vtable address, the vtable has the base's.
            read_offset = (
                bytes([OP["dup"], OP["deref"], OP["constu"]])
                + uleb128(offset)
                + bytes([OP["minus"], OP["deref"], OP["plus"]])
            )
            die.add(AT["data_member_location"], Expression((read_offset,)))
        elif bitfield:
            die.add(AT["bit_size"], Constant(view.integer("size")))
            die.add(AT["data_bit_offset"], Constant(offset))
        else:
            align = view.integer("align") >> 3
            if align:
                die.add(AT["alignment"], Constant(align, "udata"))
            die.add(AT["data_member_location"], Constant(offset >> 3))
        self._access(die, node)
        if "DIFlagVirtual" in flags:
            die.add(AT["virtuality"], Constant(VIRTUALITY["virtual"], "data1"))
        if "DIFlagArtificial" in flags:
            die.add(AT["artificial"], Flag())

    def static_member_die(self, node: MDNode) -> Die:
        view = DI(node)
        context = self.context_die(view.node("scope"))
        die = self.dies.get(node)
        if die is not None:
            return die
        tag = _tag(node)
        assert tag is not None
        die = context.child(tag)
        self.dies[node] = die
        self._string(die, "name", view.string("name"))
        self._type(die, view.node("baseType"))
        self._source_line(die, node)
        die.add(AT["external"], Flag())
        die.add(AT["declaration"], Flag())
        self._access(die, node)
        if "DIFlagArtificial" in view.words("flags"):
            die.add(AT["artificial"], Flag())
        constant = view.fields.get("extraData")
        if isinstance(constant, ValueAsMetadata):
            self._constant(die, constant.value, view.node("baseType"))
            array = _integer_array_bytes(constant.value)
            if array is not None:
                die.add(AT["const_value"], Block(array))
        align = view.integer("align") >> 3
        if align:
            die.add(AT["alignment"], Constant(align, "udata"))
        return die

    # ------------------------------------------------------------ subprograms

    def subprogram_die(self, node: MDNode) -> Die:
        """The DIE that stands for `node` where something refers to it or is
        declared in it: a declaration complete with its attributes; of a
        definition the abstract one if it was inlined or has no code here,
        else the one `add_function()` completes."""
        emitted = node in self.emitted and node not in self.inlined
        if emitted or self.minimal or not is_definition(node):
            return self._subprogram_die(node, self.dies)
        return self.abstract_die(node)

    def _subprogram_die(self, node: MDNode, dies: dict[MDNode, Die]) -> Die:
        """The DIE of `node` in `dies`; a definition's is only created."""
        die = dies.get(node)
        if die is not None:
            return die
        view = DI(node)
        declaration = view.node("declaration")
        if self.minimal or declaration is not None:
            context = self.die
        else:
            context = self.context_die(view.node("scope"))
        if declaration is not None and not self.minimal:
            self.subprogram_die(declaration)
        # Either may have created it.
        die = dies.get(node)
        if die is not None:
            return die
        die = context.child(TAG["subprogram"])
        dies[node] = die
        if not is_definition(node):
            self._subprogram_attributes(die, node)
        return die

    def abstract_die(self, node: MDNode) -> Die:
        """llc's abstract subprogram: what all the code of a function that
        was inlined has in common, its name, type and arguments. Its code
        and its inlined copies refer to it, and it is the scope of what the
        function declares."""
        die = self.abstract.get(node)
        if die is not None:
            return die
        die = self._subprogram_die(node, self.abstract)
        if die.attributes:
            # Made, with all it has, while its context was.
            return die
        self._subprogram_attributes(die, node)
        if not self.minimal or "DIFlagNameIsSimplified" in DI(node).words("flags"):
            self._template_parameters(die, DI(node).operands("templateParams"))
        form = "implicit_const" if self.version >= 5 else "data1"
        die.add(AT["inline"], Constant(INL["inlined"], form))
        return die

    def _abstract_children(self, node: MDNode) -> None:
        """The parameters of an inlined subprogram's abstract DIE and what
        it declares, made once: llc makes them after the DIE, when the first
        function into which it was inlined is done, so that what was
        declared in it in between comes first. One made only as a scope
        gets none."""
        die = self.abstract_die(node)
        if node in self.completed:
            return
        self.completed.add(node)
        object_pointer = None
        for variable in self._arguments_of(node, self.inlined.get(node, ())):
            parameter = die.child(TAG["formal_parameter"])
            self.parameters[variable] = parameter
            self._variable(parameter, variable)
            if "DIFlagObjectPointer" in DI(variable).words("flags"):
                object_pointer = parameter
        if object_pointer is not None:
            die.add(AT["object_pointer"], Reference(object_pointer))
        self._retained(node)

    def _arguments_of(self, node: MDNode, variables: Iterable[MDNode]) -> list[MDNode]:
        """The argument variables of `node` by number: those of `variables`
        and, as a parameter optimized out has no record left, of its
        retainedNodes, from which llc takes it too."""
        arguments = []
        for variable in dict.fromkeys((*variables, *DI(node).nodes("retainedNodes"))):
            if is_kind(variable, "DILocalVariable"):
                view = DI(variable)
                argument = view.integer("arg")
                if argument and view.node("scope") is node:
                    arguments.append((argument, variable))
        arguments.sort(key=lambda pair: pair[0])
        return [variable for _, variable in arguments]

    def _retained(self, node: MDNode) -> None:
        """What the retainedNodes of `node` declare besides its arguments:
        types, the types of local variables, whose own DIEs come with
        milestone 3, and for `finish()` imported names and static
        variables."""
        for retained in DI(node).nodes("retainedNodes"):
            kind = DI(retained).kind
            if kind == "DILocalVariable":
                self.type_die(DI(retained).node("type"))
            elif kind in _TYPE_KINDS:
                self.type_die(retained)
            elif kind in ("DIImportedEntity", "DIGlobalVariableExpression"):
                self.local_entities.append(retained)

    def _subprogram_definition_attributes(self, die: Die, node: MDNode) -> bool:
        """llc's applySubprogramDefinitionAttributes(): what a definition
        with a declaration adds, True when it refers to the declaration."""
        view = DI(node)
        declaration = view.node("declaration")
        declaration_linkage = b""
        if declaration is not None and not self.minimal:
            declaration_view = DI(declaration)
            types = self._types(node)
            declaration_types = self._types(declaration)
            if (
                types
                and declaration_types
                and isinstance(types[0], MDNode)
                and declaration_types[0] is not types[0]
            ):
                self._type(die, types[0])
            declaration_linkage = declaration_view.string("linkageName")
            if self.file_index(declaration_view.node("file")) != self.file_index(
                view.node("file")
            ):
                index = self.file_index(view.node("file"))
                if index is not None:
                    die.add(AT["decl_file"], Constant(index))
            if view.integer("line") != declaration_view.integer("line"):
                die.add(AT["decl_line"], Constant(view.integer("line")))
        if not is_definition(node):
            self._template_parameters(die, view.operands("templateParams"))
        linkage = view.string("linkageName")
        if linkage and linkage != declaration_linkage:
            self._linkage_name(die, linkage)
        if declaration is None or self.minimal:
            return False
        die.add(AT["specification"], Reference(self.subprogram_die(declaration)))
        return True

    def _types(self, node: MDNode) -> list[Metadata | None]:
        subroutine = DI(node).node("type")
        return DI(subroutine).operands("types") if subroutine is not None else []

    def _subprogram_attributes(self, die: Die, node: MDNode) -> None:
        """llc's applySubprogramAttributes(): with line tables only, just
        the name, and the source line for profiling."""
        located = not self.minimal or self.profiling
        if located and self._subprogram_definition_attributes(die, node):
            return
        view = DI(node)
        self._string(die, "name", view.string("name"))
        if located:
            self._source_line(die, node)
        if self.minimal:
            return
        flags = view.words("flags")
        sp_flags = view.words("spFlags")
        if "DIFlagPrototyped" in flags and self._is_c():
            die.add(AT["prototyped"], Flag())
        subroutine = view.node("type")
        types = self._types(node)
        cc = DI(subroutine).keyword("cc") if subroutine is not None else None
        if cc is not None and cc != "DW_CC_normal":
            die.add(AT["calling_convention"], Constant(CC.number(cc), "data1"))
        if types and isinstance(types[0], MDNode):
            self._type(die, types[0])
        virtuality = 0
        if "DISPFlagPureVirtual" in sp_flags:
            virtuality = VIRTUALITY["pure_virtual"]
        elif "DISPFlagVirtual" in sp_flags:
            virtuality = VIRTUALITY["virtual"]
        if virtuality:
            die.add(AT["virtuality"], Constant(virtuality, "data1"))
            index = view.fields.get("virtualIndex")
            # -1: not known.
            if isinstance(index, MDInteger) and index.value not in (-1, 0xFFFFFFFF):
                die.add(
                    AT["vtable_elem_location"],
                    Expression((bytes([OP["constu"]]) + uleb128(index.value),)),
                )
            containing = view.node("containingType")
            if containing is not None:
                # It gets no DIE for this alone, as with llc.
                type_die = self.dies.get(containing)
                if type_die is not None:
                    die.add(AT["containing_type"], Reference(type_die))
                else:
                    self.containing_types.append((die, containing))
        if "DISPFlagDefinition" not in sp_flags:
            die.add(AT["declaration"], Flag())
            self._arguments(die, types)
        if "DIFlagArtificial" in flags:
            die.add(AT["artificial"], Flag())
        if "DISPFlagLocalToUnit" not in sp_flags:
            die.add(AT["external"], Flag())
        self._access(die, node)
        if "DIFlagExplicit" in flags:
            die.add(AT["explicit"], Flag())
        if "DIFlagLValueReference" in flags:
            die.add(AT["reference"], Flag())
        if "DIFlagRValueReference" in flags:
            die.add(AT["rvalue_reference"], Flag())
        if "DIFlagNoReturn" in flags:
            die.add(AT["noreturn"], Flag())
        if "DISPFlagPure" in sp_flags:
            die.add(AT["pure"], Flag())
        if "DISPFlagElemental" in sp_flags:
            die.add(AT["elemental"], Flag())
        if "DISPFlagRecursive" in sp_flags:
            die.add(AT["recursive"], Flag())
        if self.version >= 5 and "DISPFlagDeleted" in sp_flags:
            die.add(AT["deleted"], Flag())

    def add_function(self, function: DebugFunction) -> None:
        """The DIEs a function's code needs: its own, with its range, and
        what the subprograms inlined into it and called by it declare."""
        node = function.subprogram
        self.ranges.append((function.begin, function.end, function.section))
        if self.minimal:
            # llc describes a function in a unit of line tables only where
            # something was inlined into it, and the inlined ones by name.
            if not function.inlined and not self.profiling:
                return
            for subprogram in function.inlined:
                self.abstract_die(subprogram)
        else:
            for subprogram in function.inlined:
                self._abstract_children(subprogram)
        die = self._subprogram_die(node, self.dies)
        die.add(AT["low_pc"], Address(function.begin))
        die.add(AT["high_pc"], Length(function.end, function.begin))
        if self.minimal:
            if node in self.inlined:
                die.add(AT["abstract_origin"], Reference(self.abstract_die(node)))
                return
            self._subprogram_attributes(die, node)
            if "DIFlagNameIsSimplified" in DI(node).words("flags"):
                self._template_parameters(die, DI(node).operands("templateParams"))
            return
        origin = None
        if node in self.inlined:
            # Its parameters refer to the abstract ones, also when it is
            # inlined only into a later function.
            self._abstract_children(node)
            origin = self.abstract_die(node)
        if origin is not None:
            die.add(AT["abstract_origin"], Reference(origin))
        else:
            self._subprogram_attributes(die, node)
        object_pointer = None
        for variable in self._arguments_of(node, function.variables):
            parameter = die.child(TAG["formal_parameter"])
            abstract = self.parameters.get(variable)
            if abstract is not None:
                parameter.add(AT["abstract_origin"], Reference(abstract))
            else:
                self._variable(parameter, variable)
            if "DIFlagObjectPointer" in DI(variable).words("flags"):
                object_pointer = parameter
        types = self._types(node)
        if len(types) > 1 and types[-1] is None:
            die.child(TAG["unspecified_parameters"])
        if origin is None:
            # llc gives a definition its attributes, and these with them,
            # after its scope's children.
            self._template_parameters(die, DI(node).operands("templateParams"))
            self._retained(node)
        # Only optimized code retains its variables.
        for variable in function.variables:
            self.type_die(DI(variable).node("type"))
        for subprogram in function.called:
            self.subprogram_die(subprogram)
        if object_pointer is not None:
            # llc adds it with the code's attributes, before the rest.
            die.attributes.insert(2, (AT["object_pointer"], Reference(object_pointer)))

    def finish(self) -> None:
        """What waits until every type that gets a DIE has one."""
        for die, node in self.containing_types:
            type_die = self.dies.get(node)
            if type_die is not None:
                die.add(AT["containing_type"], Reference(type_die))

    def imported_die(self, node: MDNode) -> Die | None:
        """llc's getOrCreateImportedEntityDIE(): a using-declaration or
        directive, None for an entity we write no DIE for."""
        die = self.dies.get(node)
        if die is None:
            context = self.context_die(DI(node).node("scope"))
            die = self._imported_die(context, node)
        return die

    def _imported_die(self, context: Die, node: MDNode) -> Die | None:
        view = DI(node)
        tag = _tag(node)
        entity = view.node("entity")
        if tag is None or entity is None:
            return None
        kind = DI(entity).kind
        target: Die | None
        if kind == "DINamespace":
            target = self.namespace_die(entity)
        elif kind == "DISubprogram":
            target = self.subprogram_die(entity)
        elif kind in _TYPE_KINDS:
            target = self.type_die(entity)
        elif kind == "DIGlobalVariable":
            target = self.global_die(entity, ())
        elif kind == "DIImportedEntity":
            target = self.imported_die(entity)
        else:
            target = self.dies.get(entity)
        if target is None:
            return None
        die = context.child(tag)
        self.dies[node] = die
        self._source_line(die, node)
        die.add(AT["import"], Reference(target))
        self._string(die, "name", view.string("name"))
        for element in view.nodes("elements"):
            if is_kind(element, "DIImportedEntity"):
                self._imported_die(die, element)
        return die

    def _variable(self, die: Die, node: MDNode) -> None:
        view = DI(node)
        self._string(die, "name", view.string("name"))
        align = view.integer("align") >> 3
        if align:
            die.add(AT["alignment"], Constant(align, "udata"))
        self._source_line(die, node)
        self._type(die, view.node("type"))
        if "DIFlagArtificial" in view.words("flags"):
            die.add(AT["artificial"], Flag())

    # ------------------------------------------------------------ templates

    def _template_parameters(
        self, die: Die, parameters: Sequence[Metadata | None]
    ) -> None:
        """llc's addTemplateParams(): a child of `die` for each template
        parameter."""
        for node in parameters:
            if not isinstance(node, MDSpecializedNode) or node.kind not in (
                "DITemplateTypeParameter",
                "DITemplateValueParameter",
            ):
                continue
            tag = _tag(node)
            if tag is None:
                continue
            view = DI(node)
            parameter = die.child(tag)
            # Template template parameters and packs have no type.
            if tag in (TAG["template_type_parameter"], TAG["template_value_parameter"]):
                self._type(parameter, view.node("type"))
            self._string(parameter, "name", view.string("name"))
            if view.boolean("defaulted"):
                parameter.add(AT["default_value"], Flag())
            if node.kind == "DITemplateValueParameter":
                self._template_value(parameter, view)

    def _template_value(self, die: Die, view: DI) -> None:
        """What a template value parameter stands for: a constant, the
        address of a global, a template's name or a pack's parameters. One
        optimized out (`poison`) has no value."""
        value = view.fields.get("value")
        if isinstance(value, ValueAsMetadata):
            if isinstance(value.value, GlobalValue):
                # The parameter is the address, not what is stored there.
                address = AddressOperation(self.target.symbol(value.value.name))
                stack_value = bytes([OP["stack_value"]])
                die.add(AT["location"], Expression((address, stack_value)))
            else:
                self._constant(die, value.value, view.node("type"))
        elif die.tag == TAG["GNU_template_template_param"]:
            if isinstance(value, (MDFieldString, MDString)):
                die.add(AT["GNU_template_name"], String(value.value))
        elif die.tag == TAG["GNU_template_parameter_pack"] and isinstance(
            value, MDTuple
        ):
            self._template_parameters(die, value.operands)

    # ------------------------------------------------------------ globals

    def global_die(
        self,
        variable: MDNode,
        locations: Sequence[tuple[GlobalVariable | None, MDNode | None]],
    ) -> Die:
        """llc's getOrCreateGlobalVariableDIE(): `variable` with the globals
        that hold it and their expressions."""
        known = self.dies.get(variable)
        if known is not None:
            return known
        view = DI(variable)
        context = self.context_die(view.node("scope"))
        die = context.child(TAG["variable"])
        self.dies[variable] = die
        declaration = view.node("declaration")
        if declaration is not None:
            die.add(AT["specification"], Reference(self.static_member_die(declaration)))
            if view.node("type") is not DI(declaration).node("baseType"):
                self._type(die, view.node("type"))
        else:
            self._string(die, "name", view.string("name"))
            self._type(die, view.node("type"))
            if not view.boolean("isLocal"):
                die.add(AT["external"], Flag())
            self._source_line(die, variable)
        if not view.boolean("isDefinition"):
            die.add(AT["declaration"], Flag())
        align = view.integer("align") >> 3
        if align:
            die.add(AT["alignment"], Constant(align, "udata"))
        self._template_parameters(die, view.operands("templateParams"))
        self._global_location(die, locations)
        self._linkage_name(die, view.string("linkageName"))
        return die

    def _global_location(
        self,
        die: Die,
        locations: Sequence[tuple[GlobalVariable | None, MDNode | None]],
    ) -> None:
        parts: list[bytes | AddressOperation | ConstantOperation] = []
        for global_variable, expression in locations:
            operations = expression_operations(expression)
            if operations is None:
                continue
            if len(locations) == 1 and is_constant(operations):
                opcode, value = operations[0]
                die.add(
                    AT["const_value"],
                    Constant(value, "udata" if opcode == "DW_OP_constu" else "sdata"),
                )
                return
            if global_variable is None:
                continue
            symbol = self.target.symbol(global_variable.name)
            if global_variable.thread_local_mode is not None:
                tls = self.target.thread_local_location(symbol)
                if tls is None:
                    continue
                directive, opcode = tls
                parts.append(ConstantOperation(directive))
                parts.append(bytes([opcode]))
            else:
                parts.append(AddressOperation(symbol))
            encoded = _encode_operations(operations)
            if encoded is None:
                return
            parts.append(encoded)
        if parts:
            die.add(AT["location"], Expression(tuple(p for p in parts if p != b"")))


def _integer_array_bytes(constant: Value) -> bytes | None:
    """The bytes of a constant array of integers of whole bytes, each in
    little-endian order, as llc writes a static member's array; None for
    anything else and for more than a one-byte length's worth."""
    if isinstance(constant, ConstantDataArray):
        data = constant.data_elements
    elif isinstance(constant, ConstantArray) and constant.operands:
        parts = []
        for element in constant.operands:
            if not isinstance(element, ConstantInt):
                return None
            assert isinstance(element.type, IntegerType)
            bits = element.type.bits
            if bits % 8:
                return None
            parts.append((element.value % (1 << bits)).to_bytes(bits // 8, "little"))
        data = b"".join(parts)
    else:
        return None
    return data if len(data) <= 0xFF else None


def _inlined_arguments(
    functions: Iterable[DebugFunction],
) -> dict[MDNode, dict[MDNode, None]]:
    """The subprograms inlined into `functions`, each with the argument
    variables that the functions' records name."""
    result: dict[MDNode, dict[MDNode, None]] = {}
    for function in functions:
        for subprogram in function.inlined:
            result.setdefault(subprogram, {})
    if result:
        for function in functions:
            for variable in function.variables:
                view = DI(variable)
                scope = view.node("scope")
                if scope in result and view.integer("arg"):
                    result[scope].setdefault(variable, None)
    return result


def _is_padded_vector(vector: DI) -> bool:
    """Whether a vector type is larger than its elements, as three floats in
    16 bytes: only then does its size say anything."""
    element = vector.node("baseType")
    ranges = list(vector.nodes("elements"))
    if element is None or not ranges or not is_kind(ranges[0], "DISubrange"):
        return False
    count = DI(ranges[0]).integer("count")
    return vector.integer("size") != count * DI(element).integer("size")


def _signed64(value: int) -> int:
    """The signed 64-bit number with the bits of `value`."""
    return (value + (1 << 63)) % (1 << 64) - (1 << 63)


def _constant_value(value: int, unsigned: bool, bits: int) -> Constant | Block:
    """An integer constant of `bits` bits, a block when wider than 64."""
    value %= 1 << bits
    if not unsigned and value >> (bits - 1):
        value -= 1 << bits
    return _enumerator_value(value, unsigned, bits)


def _enumerator_value(value: int, unsigned: bool, bits: int) -> Constant | Block:
    """`value` of an enumeration type of `bits` bits. All enumerators of a
    type wider than 64 bits are blocks of the type's size, as clang writes
    them. (llc, reading text, takes the width from the digits and drops the
    bits of an incomplete last byte.)"""
    if bits <= 64 and -(1 << 63) <= value < 1 << 64:
        if unsigned:
            return Constant(value % (1 << 64), "udata")
        return Constant(_signed64(value), "sdata")
    # A negative number needs as many bits as its complement, and the sign.
    magnitude = value if value >= 0 else ~value
    needed = magnitude.bit_length() + (not unsigned)
    size = (max(bits, needed) + 7) // 8
    return Block((value % (1 << (8 * size))).to_bytes(size, "little"))


def expression_operations(
    expression: MDNode | None,
) -> list[tuple[str, int]] | None:
    """The operations of a `DIExpression` as (DW_OP name, operand) pairs,
    the operand 0 for those that take none and signed for `DW_OP_consts`;
    None when it is not one."""
    if expression is None:
        return []
    if not is_kind(expression, "DIExpression"):
        return None
    assert isinstance(expression, MDSpecializedNode)
    result: list[tuple[str, int]] = []
    pending: str | None = None
    for _, value in expression.fields:
        if isinstance(value, MDKeyword):
            if pending is not None:
                result.append((pending, 0))
            pending = value.words[0]
        elif isinstance(value, MDInteger) and pending is not None:
            # LLVM prints every operand as an unsigned 64-bit number.
            signed = pending == "DW_OP_consts"
            operand = _signed64(value.value) if signed else value.value
            result.append((pending, operand))
            pending = None
        else:
            return None
    if pending is not None:
        result.append((pending, 0))
    return result


def is_constant(operations: list[tuple[str, int]]) -> bool:
    return (
        len(operations) == 2
        and operations[0][0] in ("DW_OP_constu", "DW_OP_consts")
        and operations[1][0] == "DW_OP_stack_value"
    )


_SIMPLE_OPERATIONS = {
    "DW_OP_plus_uconst": "uleb",
    "DW_OP_constu": "uleb",
    "DW_OP_consts": "sleb",
    "DW_OP_deref_size": "byte",
    "DW_OP_plus": None,
    "DW_OP_minus": None,
    "DW_OP_mul": None,
    "DW_OP_div": None,
    "DW_OP_mod": None,
    "DW_OP_and": None,
    "DW_OP_or": None,
    "DW_OP_xor": None,
    "DW_OP_shl": None,
    "DW_OP_shr": None,
    "DW_OP_shra": None,
    "DW_OP_neg": None,
    "DW_OP_not": None,
    "DW_OP_dup": None,
    "DW_OP_over": None,
    "DW_OP_deref": None,
    "DW_OP_stack_value": None,
}


def _encode_operations(operations: list[tuple[str, int]]) -> bytes | None:
    """The bytes of the operations after a global's address, None for one
    milestone 1 does not translate."""
    out = bytearray()
    for name, operand in operations:
        if name not in _SIMPLE_OPERATIONS:
            return None
        if name == "DW_OP_constu" and operand < 32:
            out.append(OP["lit0"] + operand)
            continue
        out.append(OP.number(name))
        kind = _SIMPLE_OPERATIONS[name]
        if kind == "uleb":
            out += uleb128(operand)
        elif kind == "sleb":
            out += sleb128(operand)
        elif kind == "byte":
            out.append(operand)
    return bytes(out)
