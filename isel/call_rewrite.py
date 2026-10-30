"""Stable call-preparation stage backed by the general rewrite framework.

Keep this stage name for serialized MIR captures while the registry and its
operation/fixpoint runner live in isel.rewriter.
"""

from __future__ import annotations

from isel.rewriter import RewriteContext, Rewrites
from mir.mifunction import MIFunction


def rewrite_calls(function: MIFunction, rewrites: Rewrites[RewriteContext]) -> bool:
    return rewrites.snapshot_calls(function, RewriteContext(function))
