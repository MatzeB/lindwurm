"""LLVM compilation units own their parsed, immutable data layout.

The layout retains its original specification for printing. Generic modules
with no specification use LLVM defaults; a compilation driver may resolve
omitted target information before running transformations. Replacing a layout
leaves previously retained layout objects unchanged.
"""

from __future__ import annotations

from dataclasses import dataclass, field

from .alias_metadata import AliasFactPool
from .attributes import AttributeGroup
from .constant_pool import ConstantPool
from .constants import ConstantInt
from .data_layout import DataLayout
from .function import Function
from .globals import Comdat, GlobalValue
from .metadata import MDNode, MDString, MDTuple, NamedMetadata, ValueAsMetadata
from .metadata_kinds import MetadataKinds
from .types import IdentifiedStructType


@dataclass(slots=True, frozen=True)
class DefaultAddressSpaces:
    """Where functions, global variables and allocas are unless they say
    otherwise: the `P`, `G` and `A` components of the datalayout."""

    program: int = 0
    globals: int = 0
    alloca: int = 0


def default_address_spaces(data_layout: DataLayout) -> DefaultAddressSpaces:
    return DefaultAddressSpaces(
        data_layout.program_address_space,
        data_layout.globals_address_space,
        data_layout.alloca_address_space,
    )


@dataclass(slots=True)
class Module:
    module_id: str
    constants: ConstantPool = field(
        init=False, default_factory=ConstantPool, repr=False
    )
    source_filename: bytes = b""
    target_triple: bytes = b""
    data_layout: DataLayout = field(default_factory=DataLayout, repr=False)
    module_asm: list[bytes] = field(init=False, default_factory=list)
    # `module asm(target_features: "...", target_cpu: "...")`: the options
    # of a module asm entry, by its index, as a newer LLVM writes them.
    module_asm_options: dict[int, tuple[tuple[str, bytes], ...]] = field(
        init=False, default_factory=dict
    )
    # In declaration order, which also numbers the unnamed ones.
    struct_types: list[IdentifiedStructType] = field(init=False, default_factory=list)
    comdats: dict[str, Comdat] = field(init=False, default_factory=dict)
    attribute_groups: dict[int, AttributeGroup] = field(
        init=False, default_factory=dict
    )
    alias_fact_pool: AliasFactPool = field(
        init=False, default_factory=AliasFactPool, repr=False
    )
    metadata_kinds: MetadataKinds = field(
        init=False, default_factory=MetadataKinds, repr=False
    )
    metadata_nodes: dict[int, MDNode] = field(init=False, default_factory=dict)
    named_metadata: list[NamedMetadata] = field(init=False, default_factory=list)
    globals: list[GlobalValue] = field(init=False, default_factory=list)
    functions: list[Function] = field(init=False, default_factory=list)
    symbols: dict[str, GlobalValue] = field(init=False, default_factory=dict)

    __eq__ = object.__eq__
    __hash__ = object.__hash__

    def module_flag(self, name: str) -> int | None:
        """The integer value of the `!llvm.module.flags` entry `name`, such as
        "PIC Level", or None when the module has no such integer flag. An
        entry is `!{i32 behavior, !"name", value}`."""
        for named in self.named_metadata:
            if named.name != "llvm.module.flags":
                continue
            for node in named.operands:
                if not isinstance(node, MDTuple) or len(node.operands) != 3:
                    continue
                _behavior, key, value = node.operands
                if (
                    isinstance(key, MDString)
                    and key.value == name.encode()
                    and isinstance(value, ValueAsMetadata)
                    and isinstance(value.value, ConstantInt)
                ):
                    return value.value.value
        return None

    def add_global(self, global_: GlobalValue) -> None:
        if isinstance(global_, Function):
            global_._parent = self
            self.functions.append(global_)
        self.globals.append(global_)
        name = global_.name
        if not name:
            # Unnamed globals are known by their position among each other.
            return
        assert name not in self.symbols
        self.symbols[name] = global_

    def name_unnamed_globals(self) -> None:
        """Name the globals that have none (`@0`) as LLVM's mangler does,
        `__unnamed_N` in module order from 1, and enter them into `symbols`:
        code and data refer to globals by name, and what is in `symbols` is
        the module's data. The printer then prints these names, not numbers."""
        number = 1
        for global_ in self.globals:
            if global_.name:
                continue
            while f"__unnamed_{number}" in self.symbols:
                number += 1
            global_.name = f"__unnamed_{number}"
            self.symbols[global_.name] = global_
            number += 1

    def _add_symbol(self, global_: GlobalValue) -> None:
        name = global_.name
        self.symbols[name] = global_
