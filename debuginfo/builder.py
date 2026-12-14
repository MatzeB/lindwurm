"""LLVM debug metadata to the DIE tree of one compile unit.

`UnitBuilder` follows llc's `DwarfUnit` and `DwarfCompileUnit` for what
milestone 1 writes (doc/debug_info.md): a DIE per type node, made where it
is first needed under its scope's DIE and kept, namespace and class scopes
made on demand, subprograms (declarations inside their class, definitions
with their code range and parameters), template parameters and global
variables. A node's DIE is made once; attribute order is llc's.

    builder = UnitBuilder(unit_node, version, files, target)
    builder.add_function(record)
    builder.add_global(variable, [(global_or_None, expression)])
    builder.die    # the DW_TAG_compile_unit
"""

from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass

from llvm_ir.constants import ConstantFP, ConstantInt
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
from .dwarf import ACCESS, AT, ATE, CC, LANG, OP, TAG, VIRTUALITY
from .leb128 import sleb128, uleb128
from .metadata import DI, is_kind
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
    subprogram, the local variables its records name, and its code's labels
    and section."""

    subprogram: MDNode
    variables: tuple[MDNode, ...]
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
    ) -> None:
        self.unit = unit
        self.version = version
        self.file_index = file_index
        self.target = target
        view = DI(unit)
        language = view.keyword("language")
        self.language = LANG.number(language) if language else 0
        self.minimal = view.keyword("emissionKind") == "LineTablesOnly"
        self.dies: dict[MDNode, Die] = {}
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
        align = view.integer("align") >> 3
        if align:
            die.add(AT["alignment"], Constant(align, "udata"))
        return die

    # ------------------------------------------------------------ subprograms

    def subprogram_die(self, node: MDNode) -> Die:
        """The DIE of `node`: a declaration complete with its attributes, a
        definition only created (its attributes come with its code)."""
        view = DI(node)
        context = self.die if self.minimal else self.context_die(view.node("scope"))
        die = self.dies.get(node)
        if die is not None:
            return die
        declaration = view.node("declaration")
        if declaration is not None and not self.minimal:
            context = self.die
            self.subprogram_die(declaration)
            die = self.dies.get(node)
            if die is not None:
                return die
        die = context.child(TAG["subprogram"])
        self.dies[node] = die
        if "DISPFlagDefinition" not in view.words("spFlags"):
            self._subprogram_attributes(die, node)
        return die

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
        if "DISPFlagDefinition" not in view.words("spFlags"):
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
        """llc's applySubprogramAttributes()."""
        if self._subprogram_definition_attributes(die, node):
            return
        view = DI(node)
        self._string(die, "name", view.string("name"))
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
            if isinstance(index, MDInteger):
                die.add(
                    AT["vtable_elem_location"],
                    Expression((bytes([OP["constu"]]) + uleb128(index.value),)),
                )
            self._type(die, view.node("containingType"), "containing_type")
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
        """The DIE of a function's code: its range, then its subprogram's
        attributes and parameters."""
        node = function.subprogram
        die = self.subprogram_die(node)
        die.add(AT["low_pc"], Address(function.begin))
        die.add(AT["high_pc"], Length(function.end, function.begin))
        self.ranges.append((function.begin, function.end, function.section))
        self._subprogram_attributes(die, node)
        if self.minimal:
            if "DIFlagNameIsSimplified" in DI(node).words("flags"):
                self._template_parameters(die, DI(node).operands("templateParams"))
            return
        parameters = []
        # A parameter optimized out has no record left, but stays in
        # retainedNodes, from which llc takes it too.
        retained = [
            node
            for node in DI(node).nodes("retainedNodes")
            if is_kind(node, "DILocalVariable")
        ]
        for variable in dict.fromkeys((*function.variables, *retained)):
            view = DI(variable)
            argument = view.integer("arg")
            if argument and view.node("scope") is node:
                parameters.append((argument, variable))
        object_pointer = None
        for _, variable in sorted(parameters, key=lambda pair: pair[0]):
            parameter = die.child(TAG["formal_parameter"])
            self._variable(parameter, variable)
            if "DIFlagObjectPointer" in DI(variable).words("flags"):
                object_pointer = parameter
        types = self._types(node)
        if len(types) > 1 and types[-1] is None:
            die.child(TAG["unspecified_parameters"])
        # llc gives a definition its attributes, and these with them, after
        # its scope's children.
        self._template_parameters(die, DI(node).operands("templateParams"))
        # Types declared in the function: retainedNodes keeps them, and
        # their scope puts their DIEs under the subprogram's, as llc does.
        for retained in DI(node).nodes("retainedNodes"):
            if any(is_kind(retained, kind) for kind in _TYPE_KINDS):
                self.type_die(retained)
        if object_pointer is not None:
            # llc adds it with the code's attributes, before the rest.
            die.attributes.insert(2, (AT["object_pointer"], Reference(object_pointer)))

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

    def add_global(
        self,
        variable: MDNode,
        locations: Sequence[tuple[GlobalVariable | None, MDNode | None]],
    ) -> None:
        """llc's getOrCreateGlobalVariableDIE(): `variable` with the globals
        that hold it and their expressions."""
        if variable in self.dies:
            return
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
                offset = self.target.thread_local_offset(symbol)
                if offset is None:
                    continue
                parts.append(ConstantOperation(offset))
                parts.append(bytes([OP["GNU_push_tls_address"]]))
            else:
                parts.append(AddressOperation(symbol))
            encoded = _encode_operations(operations)
            if encoded is None:
                return
            parts.append(encoded)
        if parts:
            die.add(AT["location"], Expression(tuple(p for p in parts if p != b"")))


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
