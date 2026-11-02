#!/usr/bin/env python3
"""Dump Python's generic MIR definition (isel/generic_ops.py and
isel/generic_symbols.py) as JSON: the ground truth for the Rust tables.

The Rust opcode registry (`GenericOp`, `GENERIC_INFO`), the properties records and the
symbol enums are checked against this file by tests, so a change to the Python
definition shows up as a failing test instead of silent drift. Run without arguments to
rewrite tests/fixtures/generic_mir/tables.json, with --check to compare it.
"""
from __future__ import annotations

import argparse
import dataclasses
import hashlib
import json
import sys
from enum import Enum
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "tests/fixtures/generic_mir/tables.json"


def encode(value):
    """A JSON form of a field default or table entry, with enums spelled by member."""
    if value is dataclasses.MISSING:
        return {"missing": True}
    if isinstance(value, Enum):
        return {"enum": type(value).__name__, "member": value.name}
    if isinstance(value, (bytes, bytearray)):
        return {"bytes": value.hex()}
    if isinstance(value, (tuple, list)):
        return [encode(item) for item in value]
    if isinstance(value, (bool, int, str)) or value is None:
        return value
    return {"repr": repr(value)}


def properties_class(cls, base):
    fields = []
    for field in dataclasses.fields(cls):
        if field.default is not dataclasses.MISSING:
            default = encode(field.default)
        elif field.default_factory is not dataclasses.MISSING:
            default = {"factory": encode(field.default_factory())}
        else:
            default = {"missing": True}
        fields.append(
            {
                "name": field.name,
                "type": str(field.type),
                "init": field.init,
                "kw_only": bool(field.kw_only),
                "default": default,
            }
        )
    return {
        "name": cls.__name__,
        "bases": [b.__name__ for b in cls.__bases__ if issubclass(b, base)],
        "fields": fields,
    }


def generate(python_root: Path) -> dict:
    sys.path.insert(0, str(python_root))
    from isel import generic_ops as ops
    from isel import generic_symbols as symbols
    from llvm_ir import instructions as llvm_instructions
    from mir.mioperation import MIOperationProperties

    from mir import arbitrary, infinite_loops, mistack, state_join

    names = [
        (key, value)
        for key, value in vars(ops).items()
        if key.startswith("I_") and isinstance(value, ops.OperationName)
    ]
    # Generic operations that the MIR layer itself defines, after those of generic_ops.
    helpers = [
        ("ARBITRARY", arbitrary.ARBITRARY),
        ("STATE_JOIN", state_join.STATE_JOIN),
        ("LOOP_INFINITE", infinite_loops.LOOP_INFINITE),
        ("FRAME_SETUP", mistack.FRAME_SETUP),
    ]

    def spec(item):
        return {
            "kind": type(item).__name__,
            "name": item.name,
            **{
                key: getattr(item, key)
                for key in ("operand_index", "result_index")
                if hasattr(item, key)
            },
        }

    operations = []
    for key, op in [*names, *helpers]:
        operations.append(
            {
                "constant": key,
                "name": op.name,
                "namespace": op.namespace,
                "traits": sorted(trait.name for trait in op.traits),
                "properties_type": op.properties_type.__name__,
                "control_flow": op.control_flow.name,
                "operands_results": [spec(item) for item in op.operands_results],
            }
        )
    classes = []
    seen = set()
    for value in [*vars(ops).values(), arbitrary.ArbitraryProperties]:
        if (
            isinstance(value, type)
            and dataclasses.is_dataclass(value)
            and issubclass(value, MIOperationProperties)
            and value.__name__ not in seen
            and (
                value.__module__ == ops.__name__
                or value is arbitrary.ArbitraryProperties
            )
        ):
            seen.add(value.__name__)
            classes.append(properties_class(value, MIOperationProperties))
    by_constant = {key: op for key, op in names}
    constant_of = {op: key for key, op in [*names, *helpers]}

    def keyed(table, convert):
        return {constant_of[op]: convert(item) for op, item in table.items()}

    def predicates(table):
        return sorted(p.name for p in table)

    symbol_sets = []
    for (dialect, kind), (enum, unqualified) in symbols.SYMBOL_NAMESPACES.items():
        symbol_sets.append(
            {
                "dialect": dialect,
                "kind": kind,
                "enum": enum.__name__,
                "unqualified": unqualified,
                "members": [[member.name, encode(member.value)] for member in enum],
            }
        )
    document = {
        "operations": operations,
        "properties": classes,
        "binop_allowed_flags": keyed(ops.BINOP_ALLOWED_FLAGS, int),
        "compare_allowed_flags": keyed(ops.COMPARE_ALLOWED_FLAGS, int),
        "compare_predicates": keyed(ops.COMPARE_PREDICATES, predicates),
        "select_allowed_flags": ops.SELECT_ALLOWED_FLAGS,
        "fneg_allowed_flags": ops.FNEG_ALLOWED_FLAGS,
        "flag_keywords": {
            str(bits): keyword
            for bits, keyword in sorted(
                (int(k), v) for k, v in llvm_instructions.FLAG_KEYWORDS.items()
            )
        },
        "default_attributes": {k: encode(v) for k, v in ops.DEFAULT_ATTRIBUTES.items()},
        "default_global_attributes": {
            k: encode(v) for k, v in ops.DEFAULT_GLOBAL_ATTRIBUTES.items()
        },
        "special_calls": sorted(constant_of[op] for op in ops.SPECIAL_CALLS),
        "nonterminating_calls": sorted(
            constant_of[op] for op in ops.NONTERMINATING_CALLS
        ),
        "symbols": symbol_sets,
    }
    assert set(document["binop_allowed_flags"]) <= set(by_constant)
    sources = [
        python_root / "isel/generic_ops.py",
        python_root / "isel/generic_symbols.py",
        python_root / "mir/arbitrary.py",
        python_root / "mir/state_join.py",
        python_root / "mir/infinite_loops.py",
        python_root / "mir/mistack.py",
    ]
    document["sources"] = {
        path.relative_to(python_root).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
        for path in sources
    }
    return document


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    text = json.dumps(generate(args.python_root.resolve()), indent=1) + "\n"
    if args.check:
        if not OUTPUT.exists() or OUTPUT.read_text() != text:
            raise SystemExit(f"out of date: {OUTPUT}")
        print("generic MIR tables are current")
        return
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(text)
    print(f"wrote {OUTPUT}")


if __name__ == "__main__":
    main()
