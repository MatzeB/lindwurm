"""`llvm.memcpy`, `llvm.memmove` and `llvm.memset` as calls of the C
library's routines, before the leaf check (`lower_aarch64_memory_calls()`).

Volatile ones are calls too, as LLVM lowers those it does not expand. The
`.inline` variants, which must not call the library, stay refused.
"""

from __future__ import annotations

from ir.ir import Operation
from isel import matchers as g
from isel.libcalls import expand_memory_intrinsic
from isel.lower_memops import MEMORY_INTRINSICS
from isel.rewrite import RewriteContext, RewriteRule, apply_rewrites, rewrites_of
from isel.rewrite_utils import replace_call
from llvm_ir.types import IntegerType
from mir.mifunction import MIFunction


def _memory_call(_ctx: RewriteContext, operation: Operation) -> bool:
    if g.call_properties(operation).bundles:
        return False
    call = expand_memory_intrinsic(
        operation,
        size_type=IntegerType(64),
        int_type=IntegerType(32),
        allow_volatile=True,
    )
    if call is None:
        return False
    replace_call(operation, call)
    return True


_RULES = rewrites_of(RewriteRule(_memory_call, callee_prefixes=MEMORY_INTRINSICS))


def lower_aarch64_memory_calls(function: MIFunction) -> None:
    apply_rewrites(_RULES, RewriteContext(function))
