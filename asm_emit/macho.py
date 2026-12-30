"""Mach-O section specifiers in LLVM IR, as in MCSectionMachO.

The optional attributes print in bit order. A symbol stub also needs
the byte size of one entry, even in a section with no attributes.
"""

from __future__ import annotations

from passes.refusal import RefusedInputError

_TYPES = frozenset(
    [
        "regular",
        "zerofill",
        "cstring_literals",
        "4byte_literals",
        "8byte_literals",
        "16byte_literals",
        "literal_pointers",
        "non_lazy_symbol_pointers",
        "lazy_symbol_pointers",
        "symbol_stubs",
        "mod_init_funcs",
        "mod_term_funcs",
        "coalesced",
        "interposing",
        "thread_local_regular",
        "thread_local_zerofill",
        "thread_local_variables",
        "thread_local_variable_pointers",
        "thread_local_init_function_pointers",
    ]
)
_ATTRIBUTES = (
    "pure_instructions",
    "no_toc",
    "strip_static_syms",
    "no_dead_strip",
    "live_support",
    "self_modifying_code",
    "debug",
)
# MC already knows the types of standard sections.
_DEFAULTS = {
    ("__TEXT", "__text"): "regular,pure_instructions",
    ("__TEXT", "__cstring"): "cstring_literals",
    ("__TEXT", "__literal4"): "4byte_literals",
    ("__TEXT", "__literal8"): "8byte_literals",
    ("__TEXT", "__literal16"): "16byte_literals",
    ("__DATA", "__common"): "zerofill",
    ("__DATA", "__bss"): "zerofill",
    ("__DATA", "__mod_init_func"): "mod_init_funcs",
    ("__DATA", "__thread_data"): "thread_local_regular",
    ("__DATA", "__thread_bss"): "thread_local_zerofill",
    ("__DATA", "__thread_vars"): "thread_local_variables",
}


def macho_section(spec: bytes) -> str:
    """The .section line for an explicit function or data section."""
    parts = [s.strip() for s in spec.split(b",")]
    if (
        not 2 <= len(parts) <= 5
        or any(not 1 <= len(p) <= 16 for p in parts[:2])
        or any(c in spec for c in b"\n\r\0;")
        or b"//" in spec
    ):
        raise RefusedInputError(f"invalid Mach-O section {spec!r}")
    segment, name, kind, flags, size = (
        part.decode(errors="surrogateescape")
        for part in parts + [b""] * (5 - len(parts))
    )
    directive = f".section\t{segment},{name}"
    if not kind and not flags and not size:
        default = _DEFAULTS.get((segment, name))
        return directive if default is None else f"{directive},{default}"
    attrs = {attr.strip() for attr in flags.split("+") if attr}
    attrs.discard("none")
    if kind not in _TYPES or attrs.difference(_ATTRIBUTES):
        raise RefusedInputError(f"invalid Mach-O section {spec!r}")
    if kind == "symbol_stubs":
        try:
            width = int(size, 0)
        except ValueError:
            width = 0
        if not flags or not 0 < width < 1 << 32:
            raise RefusedInputError(f"invalid Mach-O stub size in {spec!r}")
        size = str(width)
    elif size:
        raise RefusedInputError(f"unexpected Mach-O stub size in {spec!r}")
    if kind != "regular" or attrs:
        directive += f",{kind}"
    if attrs or size:
        directive += "," + ("+".join(a for a in _ATTRIBUTES if a in attrs) or "none")
    return f"{directive},{size}" if size else directive
