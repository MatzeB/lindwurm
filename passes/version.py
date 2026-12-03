"""The compiler's name and version, as its output records them.

`IDENT` marks what this code generator wrote: the ELF assembly's `.ident`
(a `.comment` entry in the object and in every binary linked from it,
`readelf -p .comment`) and the debug info's `DW_AT_producer`. For example,
`.ident "lindwurm 0.1.0"`.

Benchmark caches key executables by their bytes, so the string must stay
the same from commit to commit: change `VERSION` by hand on a release, and
never derive it from the Git revision.
"""

from __future__ import annotations

NAME = "lindwurm"
VERSION = "0.1.0"
IDENT = f"{NAME} {VERSION}"
