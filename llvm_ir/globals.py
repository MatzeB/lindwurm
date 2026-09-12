from __future__ import annotations

from dataclasses import dataclass, field
from typing import ClassVar

from .constants import Constant
from .dll_storage_class import DLLStorageClass
from .linkage import Linkage
from .thread_local import ThreadLocalMode
from .types import PointerType, Type
from .unnamed_addr import UnnamedAddr
from .values import User, Value
from .visibility import Visibility


def is_local_linkage(linkage: Linkage) -> bool:
    """Whether the definition is only visible inside this module."""
    return linkage in (Linkage.PRIVATE, Linkage.INTERNAL)


def is_valid_declaration_linkage(linkage: Linkage) -> bool:
    """Whether a global with `linkage` may be a declaration, i.e. have no body
    or initializer."""
    return linkage in (Linkage.EXTERNAL, Linkage.EXTERNAL_WEAK)


@dataclass(slots=True)
class GlobalValue(Constant):
    name: str
    linkage: Linkage
    visibility: Visibility = field(kw_only=True, default=Visibility.DEFAULT)
    dll_storage_class: DLLStorageClass = field(
        kw_only=True, default=DLLStorageClass.DEFAULT
    )
    # Definition cannot be preempted at (dynamic) link time. Stored rather than
    # derived: the IR may state it for cases we cannot prove. The implied cases
    # are folded in by `maybe_set_dso_local()`, so reading the field is enough.
    dso_local: bool = field(kw_only=True, default=False)
    unnamed_addr: UnnamedAddr = field(kw_only=True, default=UnnamedAddr.NONE)

    def __post_init__(self) -> None:
        User.__post_init__(self)
        self.maybe_set_dso_local()

    def has_local_linkage(self) -> bool:
        return is_local_linkage(self.linkage)

    def implicit_dso_local(self) -> bool:
        """Whether linkage and visibility already imply `dso_local`.

        A local definition cannot be replaced by one from another module, and
        neither can one the dynamic linker is not allowed to export. The textual
        IR leaves the keyword out in those cases. An `extern_weak` symbol is
        excluded: it may stay unresolved and then evaluates to zero, which is
        outside of this object.
        """
        return self.has_local_linkage() or (
            self.visibility is not Visibility.DEFAULT
            and self.linkage is not Linkage.EXTERNAL_WEAK
        )

    def maybe_set_dso_local(self) -> None:
        """Apply the cases linkage and visibility imply. Never clears the flag:
        the IR stating `dso_preemptable` does not make an implied case
        preemptable."""
        if self.implicit_dso_local():
            self.dso_local = True

    def set_linkage(self, linkage: Linkage) -> None:
        if is_local_linkage(linkage):
            # A symbol invisible outside of this module has nothing to say about
            # how others should see it.
            self.visibility = Visibility.DEFAULT
            self.dll_storage_class = DLLStorageClass.DEFAULT
        self.linkage = linkage
        self.maybe_set_dso_local()

    def set_visibility(self, visibility: Visibility) -> None:
        assert not self.has_local_linkage() or visibility is Visibility.DEFAULT
        self.visibility = visibility
        self.maybe_set_dso_local()

    def set_dll_storage_class(self, dll_storage_class: DLLStorageClass) -> None:
        assert (
            not self.has_local_linkage() or dll_storage_class is DLLStorageClass.DEFAULT
        )
        self.dll_storage_class = dll_storage_class

    __eq__ = object.__eq__
    __hash__ = object.__hash__


@dataclass(slots=True)
class GlobalObject(GlobalValue):
    value_type: Type
    alignment: int = field(init=False, default=1)


@dataclass(slots=True)
class GlobalVariable(GlobalObject):
    thread_local_mode: ThreadLocalMode | None
    constant: bool

    def __init__(
        self,
        type: Type,
        name: str,
        linkage: Linkage,
        thread_local_mode: ThreadLocalMode | None,
        constant: bool,
        initializer: Value | None,
        visibility: Visibility = Visibility.DEFAULT,
        dll_storage_class: DLLStorageClass = DLLStorageClass.DEFAULT,
        dso_local: bool = False,
        unnamed_addr: UnnamedAddr = UnnamedAddr.NONE,
    ) -> None:
        operands = [initializer] if initializer is not None else []
        GlobalObject.__init__(
            self,
            type=PointerType(0),
            value_type=type,
            operands=operands,
            name=name,
            linkage=linkage,
            visibility=visibility,
            dll_storage_class=dll_storage_class,
            dso_local=dso_local,
            unnamed_addr=unnamed_addr,
        )
        self.thread_local_mode = thread_local_mode
        self.constant = constant

    OP_initializer: ClassVar[int] = 0

    __eq__ = object.__eq__
    __hash__ = object.__hash__
