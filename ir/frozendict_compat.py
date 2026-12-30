"""The PEP 814 builtin, with dict compatibility on older supported Python.

Keep this module independent of generated tables so both the generators'
outputs and hand-maintained backend tables can import it without a cycle.
Typing stubs predating Python 3.15 use dict's generic parameters and read API.
"""

from __future__ import annotations

import builtins
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from builtins import dict as frozendict
else:
    frozendict = getattr(builtins, "frozendict", dict)
