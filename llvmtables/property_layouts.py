"""Share one dataclass among the properties classes with the same fields.

`@dataclass` takes long when a generated instruction module loads. The
properties classes of instructions with the same fields subclass one
dataclass of those fields: an instruction's own class only has to be its
own type.
"""

from __future__ import annotations

from dataclasses import dataclass, field


@dataclass(slots=True)
class PropertyLayouts:
    """The layout classes written so far, by base class and fields."""

    names: dict[tuple[str, str], str] = field(default_factory=dict)

    def declare(self, name: str, base: str, body: str) -> str:
        """The source of properties class `name`, preceded by its layout, a
        dataclass on `base` with the field lines `body`, at its first use."""
        source = ""
        layout = self.names.get((base, body))
        if layout is None:
            layout = f"_Layout{len(self.names)}"
            self.names[base, body] = layout
            source = (
                "@dataclass(slots=True, unsafe_hash=True)\n"
                f"class {layout}({base}):\n{body}\n"
            )
        return source + f"class {name}({layout}):\n    __slots__ = ()\n\n"
