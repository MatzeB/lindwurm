"""LLVM's fixed attachment kind IDs and each module's custom names."""

from __future__ import annotations

from dataclasses import dataclass, field

# llvm/include/llvm/IR/FixedMetadataKinds.def, in ID order.
FIXED_METADATA_KIND_NAMES = (
    "dbg",
    "tbaa",
    "prof",
    "fpmath",
    "range",
    "tbaa.struct",
    "invariant.load",
    "alias.scope",
    "noalias",
    "nontemporal",
    "llvm.mem.parallel_loop_access",
    "nonnull",
    "dereferenceable",
    "dereferenceable_or_null",
    "make.implicit",
    "unpredictable",
    "invariant.group",
    "align",
    "llvm.loop",
    "type",
    "section_prefix",
    "absolute_symbol",
    "associated",
    "callees",
    "irr_loop",
    "llvm.access.group",
    "callback",
    "llvm.preserve.access.index",
    "vcall_visibility",
    "noundef",
    "annotation",
    "nosanitize",
    "func_sanitize",
    "exclude",
    "memprof",
    "callsite",
    "kcfi_type",
    "pcsections",
    "DIAssignID",
    "coro.outside.frame",
    "mmra",
    "noalias.addrspace",
    "callee_type",
    "nofree",
    "captures",
    "alloc_token",
    "implicit.ref",
    "nofpclass",
    "call_target",
    "inline_history",
    "elf_section_properties",
    "guid",
    "mem.cache_hint",
    "block.uniformity.profile",
    "callgraph",
)
_FIXED_IDS = {name: kind for kind, name in enumerate(FIXED_METADATA_KIND_NAMES)}

MD_DBG = _FIXED_IDS["dbg"]
MD_TBAA = _FIXED_IDS["tbaa"]
MD_PROF = _FIXED_IDS["prof"]
MD_RANGE = _FIXED_IDS["range"]
MD_TBAA_STRUCT = _FIXED_IDS["tbaa.struct"]
MD_ALIAS_SCOPE = _FIXED_IDS["alias.scope"]
MD_NOALIAS = _FIXED_IDS["noalias"]
MD_NONNULL = _FIXED_IDS["nonnull"]
MD_UNPREDICTABLE = _FIXED_IDS["unpredictable"]
MD_SECTION_PREFIX = _FIXED_IDS["section_prefix"]
MD_IRR_LOOP = _FIXED_IDS["irr_loop"]


@dataclass(slots=True)
class MetadataKinds:
    """Custom kinds are assigned in order of first use within this module."""

    _custom_ids: dict[str, int] = field(default_factory=dict)
    _custom_names: list[str] = field(default_factory=list)

    def register(self, name: str) -> int:
        kind = _FIXED_IDS.get(name)
        if kind is not None:
            return kind
        kind = self._custom_ids.get(name)
        if kind is None:
            kind = len(FIXED_METADATA_KIND_NAMES) + len(self._custom_names)
            self._custom_ids[name] = kind
            self._custom_names.append(name)
        return kind

    def name(self, kind: int) -> str:
        if kind < len(FIXED_METADATA_KIND_NAMES):
            return FIXED_METADATA_KIND_NAMES[kind]
        return self._custom_names[kind - len(FIXED_METADATA_KIND_NAMES)]
