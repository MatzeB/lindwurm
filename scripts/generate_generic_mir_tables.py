#!/usr/bin/env python3
"""Dump Python's generic MIR definition (isel/generic_ops.py, isel/generic_ext_ops.py
and isel/generic_symbols.py) as JSON: the ground truth for the Rust tables.

The Rust opcode registry (`GenericOp`, `GENERIC_INFO`), the properties records and the
symbol enums are checked against this file by tests, so a change to the Python
definition shows up as a failing test instead of silent drift. Run without arguments to
rewrite tests/fixtures/generic_mir/tables.json and the Rust tables, with --check to compare
them. The Rust tables go through rustfmt (as `cargo fmt` leaves them), which must be on PATH
(`nix develop`).
"""
from __future__ import annotations

import argparse
import subprocess
import dataclasses
import hashlib
import json
import sys
from enum import Enum
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "tests/fixtures/generic_mir/tables.json"
RUST_OUTPUT = ROOT / "src/mir/generic/tables.rs"
RUST_SYMBOLS = ROOT / "src/mir/generic/symbols.rs"
RUST_RECORDS = ROOT / "src/mir/generic/records.rs"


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
    from isel import generic_ext_ops as ext_ops
    from isel import generic_ops as ops
    from isel import generic_symbols as symbols
    from x86.dialect import X86_DIALECT
    from llvm_ir import instructions as llvm_instructions
    from mir.mioperation import MIOperationProperties

    from mir import arbitrary, infinite_loops, mistack, mistate, returns_twice

    names = [
        (key, value)
        for module in (ops, ext_ops)
        for key, value in vars(module).items()
        if key.startswith("I_") and isinstance(value, ops.OperationName)
    ]
    # Generic operations that the MIR layer itself defines, after those of generic_ops.
    helpers = [
        ("ARBITRARY", arbitrary.ARBITRARY),
        ("ARBITRARY_STATE", arbitrary.ARBITRARY_STATE),
        ("STATE_JOIN", mistate.STATE_JOIN),
        ("LOOP_INFINITE", infinite_loops.LOOP_INFINITE),
        ("ABNORMAL_DISPATCH", returns_twice.ABNORMAL_DISPATCH),
        ("FRAME_SETUP", mistack.FRAME_SETUP),
    ]

    def spec(item):
        return {
            "kind": type(item).__name__,
            "name": item.name,
            **{
                key: getattr(item, key)
                for key in ("operand_index", "result_index", "writes", "optional")
                if hasattr(item, key)
            },
            # A TrailingState's predicate of the operations with nothing to order: whether
            # there is one (the verifier's generic_call_order()).
            **({"unordered": item.unordered is not None} if hasattr(item, "unordered") else {}),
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
    for value in [
        *vars(ops).values(),
        *vars(ext_ops).values(),
        arbitrary.ArbitraryProperties,
    ]:
        if (
            isinstance(value, type)
            and dataclasses.is_dataclass(value)
            and issubclass(value, MIOperationProperties)
            and value.__name__ not in seen
            and (
                value.__module__ in (ops.__name__, ext_ops.__name__)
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
    namespaces = dict(symbols.SYMBOL_NAMESPACES)
    for kind, entry in X86_DIALECT.symbol_namespaces.items():
        namespaces[X86_DIALECT.name, kind] = entry
    for (dialect, kind), (enum, unqualified) in namespaces.items():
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
        # In the order the keywords are written.
        "flag_keywords": [
            [int(bits), keyword] for bits, keyword in llvm_instructions.FLAG_KEYWORDS.items()
        ],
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
        python_root / "isel/generic_ext_ops.py",
        python_root / "isel/generic_symbols.py",
        python_root / "x86/dialect.py",
        python_root / "mir/arbitrary.py",
        python_root / "mir/mistate.py",
        python_root / "mir/infinite_loops.py",
        python_root / "mir/returns_twice.py",
        python_root / "mir/mistack.py",
    ]
    document["sources"] = {
        path.relative_to(python_root).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
        for path in sources
    }
    return document


def camel(name: str) -> str:
    return "".join(part.capitalize() for part in name.split("_"))


PROPS_VARIANTS = {
    "MIOperationProperties": "Plain",
    "LLVMSourceProperties": "LlvmSource",
    "GetElementPtrProperties": "Gep",
    "AtomicRMWProperties": "AtomicRmw",
}
TRAITS = {
    "TERMINATOR": "Terminator",
    "KEEP": "Keep",
    "unscheduled": "Unscheduled",
    "no_code": "NoCode",
    "distinct": "Distinct",
    "jump_table_dispatch": "JumpTableDispatch",
    "block_address_branch": "BlockAddressBranch",
    "MI_OPERATION": "MiOperation",
}


def props_variant(class_name: str) -> str:
    return PROPS_VARIANTS.get(class_name) or class_name.removesuffix("Properties")


def rust_tables(document: dict) -> str:
    """The Rust opcode enum and its side table, in Python's definition order."""
    operations = document["operations"]
    used = {op["properties_type"] for op in operations}
    classes = [c["name"] for c in document["properties"] if c["name"] in used]
    kinds = ["MIOperationProperties", *[c for c in classes if c != "MIOperationProperties"]]
    allowed = {}
    for key in ("binop_allowed_flags", "compare_allowed_flags"):
        allowed.update(document[key])
    allowed["I_Select"] = document["select_allowed_flags"]
    allowed["I_FNeg"] = document["fneg_allowed_flags"]
    out = [
        "// @generated by scripts/generate_generic_mir_tables.py from isel/generic_ops.py and isel/generic_ext_ops.py;",
        "// do not edit. Run the script again after the Python definition changes.",
        "",
        "/// The generic opcodes, in Python's definition order; `GenericOp as usize` is the",
        "/// opcode's index in `GENERIC_INFO` and, in a MIR context, its `OpId`.",
        "#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]",
        "#[repr(u16)]",
        "pub enum GenericOp {",
    ]
    out += [f"    {camel(op['name'])}," for op in operations]
    out += [
        "}",
        f"pub const GENERIC_OP_COUNT: usize = {len(operations)};",
        "",
        "/// Which record of `GenericProps` an opcode carries.",
        "#[derive(Clone, Copy, Debug, PartialEq, Eq)]",
        "pub enum PropsKind {",
    ]
    out += [f"    {props_variant(k)}," for k in kinds]
    out += [
        "}",
        "",
        "#[derive(Clone, Copy, Debug, PartialEq, Eq)]",
        "pub enum GenericTrait {",
    ]
    out += [f"    {v}," for v in TRAITS.values()]
    out += [
        "}",
        "",
        "/// How an opcode uses its block's outgoing edges (`ControlFlowShape`).",
        "#[derive(Clone, Copy, Debug, PartialEq, Eq)]",
        "pub enum ControlFlow {",
    ]
    shapes = ["NONE", "JUMP", "INDIRECT", "CONDITIONAL", "CONDITIONAL_FIXED", "EXIT",
              "NORETURN", "ALWAYS", "DISPATCH", "INVOKE", "ASM_GOTO"]
    out += [f"    {camel(shape.lower())}," for shape in shapes]
    out += [
        "}",
        "",
        "#[derive(Clone, Copy, Debug, PartialEq, Eq)]",
        "pub enum PredicateSet {",
        "    None,",
        "    Integer,",
        "    Floating,",
        "    WideCompare,",
        "}",
        "",
        "/// Per-opcode data beyond the registry entry: the side table indexed by `GenericOp`.",
        "#[derive(Clone, Copy, Debug)]",
        "pub struct GenericInfo {",
        "    pub op: GenericOp,",
        "    pub spelling: &'static str,",
        "    pub traits: &'static [GenericTrait],",
        "    pub props: PropsKind,",
        "    pub control_flow: ControlFlow,",
        "    /// LLVM instruction flag bits the opcode may carry.",
        "    pub allowed_flags: u32,",
        "    pub predicates: PredicateSet,",
        "    /// Operands and results with a fixed state role: `(is_result, index)`.",
        "    pub state_slots: &'static [(bool, u8)],",
        "    /// The state of an opcode whose operand list varies, last (Python's `TrailingState`).",
        "    pub trailing_state: Option<TrailingState>,",
        "}",
        "",
        "/// A state as the last operand and, if the opcode `writes` one, the last result; with",
        "/// `optional` an operation may have none at all, and one that reads the arbitrary state need",
        "/// not write one (Python's `TrailingState`).",
        "#[derive(Clone, Copy, Debug, PartialEq, Eq)]",
        "pub struct TrailingState {",
        "    pub writes: bool,",
        "    pub optional: bool,",
        "    /// Only a call whose attributes leave nothing to order may go without a state or read",
        "    /// the arbitrary one (`isel::call_state`).",
        "    pub unordered: bool,",
        "}",
        "",
        "/// Instruction flag bits and keywords, in the order the keywords are written.",
        "pub const FLAG_KEYWORDS: [(u32, &str); "
        + str(len(document["flag_keywords"]))
        + "] = [",
    ]
    out += [f'    ({bits}, "{keyword}"),' for bits, keyword in document["flag_keywords"]]
    out += [
        "];",
        "",
        "pub static GENERIC_INFO: [GenericInfo; GENERIC_OP_COUNT] = [",
    ]
    for op in operations:
        traits = ", ".join(f"GenericTrait::{TRAITS[t]}" for t in op["traits"])
        predicates = {
            "I_ICmp": "Integer",
            "I_FCmp": "Floating",
            "I_WideCompare": "WideCompare",
        }.get(op["constant"], "None")
        slots = ", ".join(
            f"({'true' if 'result_index' in spec else 'false'}, {spec.get('result_index', spec.get('operand_index'))})"
            for spec in op["operands_results"]
            if spec["kind"] in ("ReadState", "WriteState")
        )
        trailing = [spec for spec in op["operands_results"] if spec["kind"] == "TrailingState"]
        assert all(
            spec["kind"] in ("ReadState", "WriteState", "TrailingState")
            for spec in op["operands_results"]
        ), op["name"]
        trailing_state = (
            "Some(TrailingState { "
            f"writes: {str(trailing[0]['writes']).lower()}, "
            f"optional: {str(trailing[0]['optional']).lower()}, "
            f"unordered: {str(trailing[0]['unordered']).lower()} }})"
            if trailing
            else "None"
        )
        out += [
            "    GenericInfo {",
            f"        op: GenericOp::{camel(op['name'])},",
            f"        spelling: \"{op['name']}\",",
            f"        traits: &[{traits}],",
            f"        props: PropsKind::{props_variant(op['properties_type'])},",
            f"        control_flow: ControlFlow::{camel(op['control_flow'].lower())},",
            f"        allowed_flags: {allowed.get(op['constant'], 0)},",
            f"        predicates: PredicateSet::{predicates},",
            f"        state_slots: &[{slots}],",
            f"        trailing_state: {trailing_state},",
            "    },",
        ]
    out += ["];", ""]
    return "\n".join(out)


def rust_symbols(document: dict) -> str:
    """The closed symbol sets of the generic dialect, with Python's spellings."""
    out = [
        "// @generated by scripts/generate_generic_mir_tables.py from isel/generic_symbols.py;",
        "// do not edit.",
        "",
        "/// A member of a closed set of named constants, written `$g.name` (unqualified sets) or",
        "/// `$g.kind.name`.",
        "pub trait Symbol: Copy + Sized + 'static {",
        "    const KIND: &'static str;",
        "    const UNQUALIFIED: bool;",
        "    const ALL: &'static [Self];",
        "    fn name(self) -> &'static str;",
        "    fn from_name(name: &str) -> Option<Self> {",
        "        Self::ALL.iter().copied().find(|member| member.name() == name)",
        "    }",
        "}",
        "",
    ]
    for entry in document["symbols"]:
        if entry["dialect"] != "generic":
            continue
        enum = entry["enum"]
        members = [m[0] for m in entry["members"]]
        out += [
            "#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]",
            f"pub enum {enum} {{",
        ]
        out += [f"    {camel(m.lower())}," for m in members]
        out += ["}", f"impl Symbol for {enum} {{", f'    const KIND: &\'static str = "{entry["kind"]}";',
                f"    const UNQUALIFIED: bool = {str(entry['unqualified']).lower()};",
                "    const ALL: &'static [Self] = &["]
        out += [f"        Self::{camel(m.lower())}," for m in members]
        out += ["    ];", "    fn name(self) -> &'static str {", "        match self {"]
        out += [f'            Self::{camel(m.lower())} => "{m.lower()}",' for m in members]
        out += ["        }", "    }", "}", ""]
    return "\n".join(out)


# Records written by hand (their text form is special): constants, the LLVM source payload,
# and records without fields.
CUSTOM_RECORDS = {"IConstProperties", "FConstProperties", "LLVMSourceProperties"}
RUST_TYPES = {
    "int": "i64",
    "int | None": "Option<i64>",
    "bool": "bool",
    "str": "String",
    "bytes": "Bytes",
    "bytes | None": "Option<Bytes>",
    "tuple[int, ...]": "Vec<i64>",
    "tuple[int, ...] | None": "Option<Vec<i64>>",
    "Predicate": "Predicate",
    "AtomicOrdering": "AtomicOrdering",
    "AtomicOrdering | None": "Option<AtomicOrdering>",
    "ExtensionKind | None": "Option<ExtensionKind>",
    "TailCallKind": "TailCallKind",
    "tuple[LandingPadClause, ...]": "Vec<LandingPadClause>",
    "LLVMType": "LlvmType",
    "FunctionType": "LlvmType",
    "tuple[Attribute, ...]": "Vec<DataValue>",
    "tuple[tuple[Attribute, ...], ...]": "Vec<Vec<DataValue>>",
    "tuple[OperandBundle, ...]": "Vec<DataValue>",
    "RegisterClass | None": "Option<crate::x86::registers::RegisterClass>",
    # LLVM's alias metadata (llvm_ir/alias_metadata.py): a TBAATag record and (scope, domain)
    # pairs, shared within a module.
    "TBAATag | None": "Option<SharedTag>",
    "PseudoProbe | None": "crate::mir::pseudo_probe::CallProbe",
    "Scopes | None": "Option<SharedScopes>",
}


def rust_default(value, rust_type: str) -> str | None:
    if isinstance(value, dict) and value.get("missing"):
        return None
    if isinstance(value, dict) and "enum" in value:
        return f"{value['enum'].replace('DLLStorageClass', 'DllStorageClass')}::{camel(value['member'].lower())}"
    if rust_type == "crate::mir::pseudo_probe::CallProbe":
        return "crate::mir::pseudo_probe::ProbeData(None)"
    if rust_type == "bool":
        return "true" if value else "false"
    if value is None:
        return "None"
    if isinstance(value, list):
        return "Vec::new()"
    return str(value)


def record_constructor(name: str, fields: list[str]) -> list[str]:
    """`new()` with the fields that have no default, in order, as Python's
    dataclass takes them; `Default` where every field has one."""
    required, defaults = [], []
    for line in fields:
        declaration = line.strip().rstrip(",")
        field, rest = declaration.split(": ", 1)
        if " = " in rest:
            rust_type, default = rest.split(" = ", 1)
            defaults.append((field, default))
        else:
            required.append((field, rest))
    parameters = ", ".join(f"{field}: {rust_type}" for field, rust_type in required)
    body = [f"{field}," for field, _ in required]
    body += [f"{field}: {default}," for field, default in defaults]
    out = [
        f"impl {name} {{",
        f"    pub fn new({parameters}) -> Self {{",
        "        Self {",
        *(f"            {line}" for line in body),
        "        }",
        "    }",
        "}",
    ]
    if not required:
        out += [
            f"impl Default for {name} {{",
            "    fn default() -> Self {",
            "        Self::new()",
            "    }",
            "}",
        ]
    return out



# The records GenericProps boxes: the large ones, which would give every operation their size.
BOXED_RECORDS = (
    "IConst", "LlvmSource", "Cast", "BinOp", "Compare", "Select", "Gep", "Alloca",
    "Load", "Store", "AtomicCmpXchg", "AtomicRmw", "Fence", "Call", "BuiltinCall",
    "InlineAsmCall", "Gather", "Scatter",
)

# Keep these fields in the Python fixture until the corresponding Rust port.
DEFERRED_FIELDS = {
    ("LoadProperties", "min_object_offset"): ("a64dbcf8a", "Only AArch64 records object offsets."),
    ("StoreProperties", "min_object_offset"): ("a64dbcf8a", "Only AArch64 records object offsets."),
    ("LoadProperties", "keep_constant"): ("ebaaaf114", "Only AArch64 loads pieces of constant data."),
    # Empty and unprinted on x86.
    **{
        (record, "variadic_types"): ("25bf573b9", "Only AArch64 splits variadic arguments.")
        for record in ("CallProperties", "BuiltinCallProperties", "InlineAsmCallProperties")
    },
}


def rust_records(document: dict) -> str:
    deferred = DEFERRED_FIELDS.copy()
    out = [
        "// @generated by scripts/generate_generic_mir_tables.py from isel/generic_ops.py and isel/generic_ext_ops.py;",
        "// do not edit.",
        "use super::props::*;",
        "use crate::mir::DataValue;",
        "",
    ]
    used = {op["properties_type"] for op in document["operations"]}
    call_fields = []
    for cls in document["properties"]:
        name = cls["name"]
        if name not in used or name in CUSTOM_RECORDS or name == "MIOperationProperties":
            continue
        fields = []
        shared = []
        for field in cls["fields"]:
            if not field["init"] or field["name"] == "operand_constraints":
                continue
            if deferred.pop((name, field["name"]), None) is not None:
                continue
            rust_type = RUST_TYPES[field["type"]]
            if field["name"] == "flags":
                rust_type = "Flags"
            if field["name"] == "callee_name":
                # A symbol: bytes, which Python reads as `str` with surrogateescape.
                rust_type = "crate::bytes::ByteString"
            default = rust_default(field["default"], rust_type)
            if field["name"] == "flags":
                default = "Flags(0)"
            suffix = f" = {default}" if default is not None else ""
            line = f"    {field['name']}: {rust_type}{suffix},"
            if props_variant(name) in ("Call", "BuiltinCall", "InlineAsmCall") and field["name"] in (
                "attributes", "argument_attributes", "return_attributes",
                "callee_return_attributes", "callee_argument_attributes",
            ):
                if not shared:
                    fields.append("    call_attributes: super::call_attributes::SharedCallAttributes = Default::default(),")
                shared.append(line)
            else:
                fields.append(line)
        if shared:
            if not call_fields:
                out += ["record!(CallAttributes {", *shared, "});"]
                out += record_constructor("CallAttributes", shared)
                call_fields = shared
            assert shared == call_fields
        out.append(f"record!({props_variant(name)} {{")
        out += fields
        out.append("});")
        out += record_constructor(props_variant(name), fields)
    out.append("")
    if deferred:
        (record, field), (commit, reason) = next(iter(deferred.items()))
        raise SystemExit(f"Missing deferred field {record}.{field} from {commit}. {reason}")
    out.append("// Which record each properties kind carries, for `GenericProps`.")
    kinds = ["Plain"] + [props_variant(c["name"]) for c in document["properties"]
                         if c["name"] in used and c["name"] != "MIOperationProperties"]
    out.append("generic_props! {")
    out.append("    inline: [")
    out.extend(f"        {kind}," for kind in kinds if kind not in BOXED_RECORDS)
    out.append("    ],")
    out.append("    boxed: [")
    out.extend(f"        {kind}," for kind in kinds if kind in BOXED_RECORDS)
    out.append("    ],")
    out.append("}")
    out.append("")
    return "\n".join(out)


def rustfmt(text: str) -> str:
    """`text` as `cargo fmt` formats it."""
    try:
        result = subprocess.run(
            ["rustfmt", "--edition", "2024", "--emit", "stdout"],
            input=text, capture_output=True, text=True, check=True,
            cwd=Path(__file__).resolve().parent.parent,
        )
    except FileNotFoundError:
        raise SystemExit("rustfmt is not on PATH: run under `nix develop`")
    except subprocess.CalledProcessError as error:
        raise SystemExit(f"rustfmt failed: {error.stderr}")
    return result.stdout


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    document = generate(args.python_root.resolve())
    outputs = [
        (OUTPUT, json.dumps(document, indent=1) + "\n"),
        (RUST_OUTPUT, rustfmt(rust_tables(document))),
        (RUST_SYMBOLS, rustfmt(rust_symbols(document))),
        (RUST_RECORDS, rustfmt(rust_records(document))),
    ]
    for path, text in outputs:
        if args.check:
            if not path.exists() or path.read_text() != text:
                raise SystemExit(f"out of date: {path}")
        elif not path.exists() or path.read_text() != text:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
            print(f"wrote {path}")
    if args.check:
        print("generic MIR tables are current")


if __name__ == "__main__":
    main()
