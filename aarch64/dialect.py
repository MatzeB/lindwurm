"""Canonical spelling of AArch64 MIR registers and instructions."""

from __future__ import annotations

from mir.target_dialect import TargetDialect

AARCH64_DIALECT = TargetDialect(name="aarch64", alias="a", example_register="x0")
