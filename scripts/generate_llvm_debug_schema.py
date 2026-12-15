#!/usr/bin/env python3
"""Generate bounded debug metadata tags and field schemas from an LLVM checkout."""

from __future__ import annotations

import argparse
import ast
import hashlib
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INPUTS = [
    "lib/AsmParser/LLParser.cpp",
    "include/llvm/IR/Metadata.def",
    "include/llvm/BinaryFormat/Dwarf.def",
    "include/llvm/BinaryFormat/Dwarf.h",
    "include/llvm/IR/DebugInfoFlags.def",
    "include/llvm/IR/DebugInfoMetadata.h",
]


# Fields of a later LLVM than the checkout's that clang 23 writes, as LLVM 23's LLParser.cpp
# declares them (python/test/debuginfo/ has them): accepted on top of the checkout's schema
# until the schema moves to LLVM 23, whose new node kinds and field types it does not read yet.
EXTRA_FIELDS = {
    "DILocation": [
        ("OPTIONAL", "atomGroup", "MDUnsignedField", " (0, UINT64_MAX)"),
        ("OPTIONAL", "atomRank", "MDUnsignedField", " (0, UINT8_MAX)"),
    ],
    "DIBasicType": [("OPTIONAL", "dataSize", "MDUnsignedField", " (0, UINT32_MAX)")],
    "DISubprogram": [("OPTIONAL", "keyInstructions", "MDBoolField", " ")],
    "DICompositeType": [("OPTIONAL", "enumKind", "DwarfEnumKindField", " ")],
    "DILabel": [
        ("OPTIONAL", "column", "ColumnField", " "),
        ("OPTIONAL", "isArtificial", "MDBoolField", " "),
        ("OPTIONAL", "coroSuspendIdx", "MDUnsignedField", " "),
    ],
}

# Likewise the names of such fields' values and the expression operations that later LLVMs write.
EXTRA_SYMBOLS = [
    ("DW_OP_LLVM_extract_bits_sext", "Operation", 0x1006),
    ("DW_OP_LLVM_extract_bits_zext", "Operation", 0x1007),
    ("DW_APPLE_ENUM_KIND_Closed", "EnumKind", 0),
    ("DW_APPLE_ENUM_KIND_Open", "EnumKind", 1),
]


def camel(name: str) -> str:
    if name.startswith("DISPFlag"):
        return "SpFlag" + name[len("DISPFlag") :]
    if name.startswith("DIFlag"):
        return "DiFlag" + name[len("DIFlag") :]
    if "_" not in name:
        return name.title() if name.isupper() else name
    return "".join(part[:1].upper() + part[1:].lower() for part in name.split("_"))


def number(expression: str) -> int:
    expression = re.sub(r"(?<=\d)[uUlL]+\b", "", expression.strip())

    def value(node):
        if isinstance(node, ast.Constant) and isinstance(node.value, int):
            return node.value
        if isinstance(node, ast.BinOp):
            a, b = value(node.left), value(node.right)
            if isinstance(node.op, ast.LShift):
                return a << b
            if isinstance(node.op, ast.BitOr):
                return a | b
        raise ValueError(f"unsupported LLVM integer expression: {expression}")

    return value(ast.parse(expression, mode="eval").body)


def field_variant(name: str) -> str:
    return {"checksumkind": "ChecksumKind", "apinotes": "ApiNotes"}.get(
        name, name[:1].upper() + name[1:]
    )


def node_variant(name: str) -> str:
    return {
        "GenericDINode": "Generic",
        "DIAssignID": "AssignId",
        "DIArgList": "ArgumentList",
    }.get(name, name[2:])


def field_type(ty: str, arguments: str) -> str:
    arguments = re.sub(r"/\*.*?\*/", "", arguments).replace("\\", "").strip()
    args = [arg.strip() for arg in arguments.strip("()").split(",") if arg.strip()]

    def integer(s):
        return {
            "UINT8_MAX": "u8::MAX as u64",
            "UINT16_MAX": "u16::MAX as u64",
            "UINT32_MAX": "u32::MAX as u64",
            "UINT64_MAX": "u64::MAX",
            "INT64_MAX": "i64::MAX",
            "INT64_MIN": "i64::MIN",
            "INT32_MAX": "i32::MAX as i64",
            "INT32_MIN": "i32::MIN as i64",
        }.get(s, s)

    if ty == "MDUnsignedField":
        return f"Unsigned({integer(args[1]) if len(args) > 1 else 'u64::MAX'})"
    if ty == "LineField":
        return "Unsigned(u32::MAX as u64)"
    if ty == "ColumnField":
        return "Unsigned(u16::MAX as u64)"
    if ty == "MDAPSIntField":
        return "Integer"
    if ty == "MDBoolField":
        return "Boolean"
    if ty == "MDFieldList":
        return "MetadataList"
    if ty == "MDStringField":
        return f"String {{ allow_empty: {'false' if 'false' in args else 'true'} }}"
    if ty == "MDField":
        return f"Metadata {{ allow_null: {'false' if 'false' in args else 'true'} }}"
    if ty in ("MDSignedField", "MDSignedOrMDField"):
        low, high = (
            (integer(args[1]), integer(args[2]))
            if len(args) >= 3
            else ("i64::MIN", "i64::MAX")
        )
        if ty == "MDSignedField":
            return f"Signed {{ min: {low}, max: {high} }}"
        return f"SignedOrMetadata {{ min: {low}, max: {high}, allow_null: {'false' if 'false' in args else 'true'} }}"
    domains = {
        "DwarfTagField": ("Tag", "0xffff"),
        "DwarfAttEncodingField": ("Encoding", "0xff"),
        "DwarfLangField": ("Language", "0xffff"),
        "DwarfCCField": ("CallingConvention", "0xff"),
        "DwarfVirtualityField": ("Virtuality", "2"),
        "DwarfMacinfoTypeField": ("Macro", "0xff"),
        "DIFlagField": ("Flag", "u32::MAX as u64"),
        "DISPFlagField": ("SubprogramFlag", "u32::MAX as u64"),
        "ChecksumKindField": ("Checksum", "3"),
        "EmissionKindField": ("Emission", "3"),
        "DwarfEnumKindField": ("EnumKind", "1"),
        "NameTableKindField": ("NameTable", "3"),
    }
    domain, maximum = domains[ty]
    return f"Symbols {{ kind: DebugSymbolKind::{domain}, max: {maximum}, combination: {'true' if ty in ('DIFlagField', 'DISPFlagField') else 'false'}, numeric: {'false' if ty == 'ChecksumKindField' else 'true'} }}"


def field_default(ty: str, arguments: str, required: bool) -> str:
    """Omitted-field state, including fields whose constructors track presence.

    Never turn an unseen MDEitherField or checksum kind into a guessed value:
    LLParser ignores its constructor's numeric placeholder until it is Seen.
    """
    if required:
        return "None"
    arguments = re.sub(r"/\*.*?\*/", "", arguments).replace("\\", "").strip()
    args = [arg.strip() for arg in arguments.strip("()").split(",") if arg.strip()]
    if ty in ("MDSignedOrMDField", "ChecksumKindField", "DwarfEnumKindField"):
        default = "Unspecified"
    elif ty == "MDField":
        default = "Null"
    elif ty == "MDStringField":
        default = "EmptyString"
    elif ty == "MDFieldList":
        default = "EmptyList"
    elif ty == "MDBoolField":
        value = args[0].removeprefix("=").strip() if args else "false"
        assert value in ("true", "false"), (ty, arguments)
        default = f"Boolean({value})"
    else:
        value = args[0] if args else "0"
        if value.startswith("dwarf::"):
            default = f"Symbol(DebugSymbol::{camel(value.removeprefix('dwarf::'))})"
        else:
            value = {
                "UINT32_MAX": str(2**32 - 1),
                "UINT64_MAX": str(2**64 - 1),
            }.get(value, value)
            default = f"Integer({number(value)})"
    return f"Some(DebugFieldDefault::{default})"


def generate(llvm: Path):
    contents = {path: (llvm / path).read_text() for path in INPUTS}
    parser = contents[INPUTS[0]]
    nodes = []
    fields = set()
    for match in re.finditer(
        r"bool LLParser::parse((?:DI\w+|GenericDINode))\(", parser
    ):
        end = parser.index("\n}\n", match.start())
        body = parser[match.start() : end]
        entries = []
        declared = re.findall(r"\b(OPTIONAL|REQUIRED)\((\w+),\s*(\w+),([^;]*?)\);", body)
        names = {field for _, field, _, _ in declared}
        extra = [e for e in EXTRA_FIELDS.get(match[1], []) if e[1] not in names]
        for requirement, name, ty, args in declared + extra:
            required = requirement == "REQUIRED"
            entries.append(
                (name, required, field_type(ty, args), field_default(ty, args, required))
            )
            fields.add(name)
        name = match[1]
        form = {
            "DIExpression": "Expression",
            "DIArgList": "ArgumentList",
            "DIAssignID": "Empty",
        }.get(name, "Named")
        nodes.append((name, entries, form, name in ("DICompileUnit", "DIAssignID")))
    expected = set(
        re.findall(
            r"^HANDLE_SPECIALIZED_MDNODE_LEAF(?:_UNIQUABLE)?\((\w+)\)",
            contents[INPUTS[1]],
            re.MULTILINE,
        )
    ) | {"DIArgList"}
    assert {node[0] for node in nodes} == expected, (
        expected - {n[0] for n in nodes},
        {n[0] for n in nodes} - expected,
    )
    symbols = []
    domains = {
        "TAG": ("DW_TAG_", "Tag"),
        "ATE": ("DW_ATE_", "Encoding"),
        "LANG": ("DW_LANG_", "Language"),
        "CC": ("DW_CC_", "CallingConvention"),
        "VIRTUALITY": ("DW_VIRTUALITY_", "Virtuality"),
        "OP": ("DW_OP_", "Operation"),
    }
    dwarf = contents[INPUTS[2]]
    for macro, (prefix, domain) in domains.items():
        for code, name in re.findall(
            r"^HANDLE_DW_" + macro + r"\(([^,]+),\s*(\w+)", dwarf, re.MULTILINE
        ):
            symbols.append((prefix + name, domain, number(code)))
    header = contents[INPUTS[3]]
    for name, code in re.findall(
        r"\b(DW_OP_LLVM_\w+|DW_MACINFO_\w+)\s*=\s*(0x[\da-fA-F]+)", header
    ):
        symbols.append(
            (name, "Operation" if name.startswith("DW_OP") else "Macro", number(code))
        )
    flags = contents[INPUTS[4]]
    for macro, prefix, domain in [
        ("DI", "DIFlag", "Flag"),
        ("DISP", "DISPFlag", "SubprogramFlag"),
    ]:
        for code, name in re.findall(
            r"^HANDLE_" + macro + r"_FLAG\((.+),\s*(\w+)\)", flags, re.MULTILINE
        ):
            # Zero and Largest are enum bookkeeping, not accepted symbolic
            # flags in LLParser (zero flags use the numeric spelling 0).
            if name not in ("Largest", "Zero"):
                symbols.append((prefix + name, domain, number(code)))
    info = contents[INPUTS[5]]
    for block, domain, prefix in [
        ("enum DebugEmissionKind", "Emission", ""),
        ("enum class DebugNameTableKind", "NameTable", ""),
    ]:
        body = info[info.index(block) :].split("};", 1)[0]
        current = -1
        for line in body.splitlines()[1:]:
            m = re.match(r"\s*(\w+)(?:\s*=\s*(\d+))?\s*,", line)
            if m:
                current = int(m[2]) if m[2] else current + 1
                symbols.append((prefix + m[1], domain, current))
    for name, code in re.findall(r"\b(CSK_(?:MD5|SHA1|SHA256))\s*=\s*(\d+)", info):
        symbols.append((name, "Checksum", int(code)))
    known = {symbol[0] for symbol in symbols}
    symbols += [symbol for symbol in EXTRA_SYMBOLS if symbol[0] not in known]
    assert len({x[0] for x in symbols}) == len(symbols)
    assert len({camel(x[0]) for x in symbols}) == len(symbols)
    lines = [
        "// Generated by scripts/generate_llvm_debug_schema.py; do not edit.",
        "use super::{DebugFieldDefault, DebugFieldSchema, DebugFieldType, DebugNodeForm, DebugSymbolKind};",
        "",
        "#[rustfmt::skip]",
        "debug_tags! { DebugNodeKind {",
    ]
    lines += [f'    {node_variant(name)} => "{name}",' for name, *_ in nodes]
    lines += ["}}", "", "#[rustfmt::skip]", "debug_tags! { DebugField {"]
    lines += [f'    {field_variant(name)} => "{name}",' for name in sorted(fields)]
    lines += ["}}", "", "#[rustfmt::skip]", "debug_symbols! {"]
    lines += [
        f'    {camel(name)} => ("{name}", {domain}, {hex(code)}),'
        for name, domain, code in symbols
    ]
    lines += [
        "}",
        "",
        "impl DebugNodeKind {",
        "    pub fn form(self) -> DebugNodeForm {",
        "        match self {",
    ]
    lines += [
        f"            Self::{node_variant(name)} => DebugNodeForm::{form},"
        for name, _, form, _ in nodes
    ]
    lines += [
        "        }",
        "    }",
        "    pub fn requires_distinct(self) -> bool {",
        "        matches!(self, Self::CompileUnit | Self::AssignId)",
        "    }",
        "    #[rustfmt::skip]",
        "    pub fn fields(self) -> &'static [DebugFieldSchema] {",
        "        match self {",
    ]
    for name, entries, _, _ in nodes:
        lines.append(f"            Self::{node_variant(name)} => &[")
        for name, required, ty, default in entries:
            lines.append(
                f"                DebugFieldSchema {{ field: DebugField::{field_variant(name)}, required: {str(required).lower()}, value_type: DebugFieldType::{ty}, default: {default} }},"
            )
        lines.append("            ],")
    lines += ["        }", "    }", "}", ""]
    text = "\n".join(lines)
    manifest = {
        "llvm_revision": subprocess.check_output(
            ["git", "-C", str(llvm), "rev-parse", "HEAD"], text=True
        ).strip(),
        "inputs": {
            name: hashlib.sha256(value.encode()).hexdigest()
            for name, value in contents.items()
        },
        "node_kinds": len(nodes),
        "fields": len(fields),
        "field_contracts": sum(len(entries) for _, entries, _, _ in nodes),
        "optional_field_defaults": sum(
            not required for _, entries, _, _ in nodes for _, required, _, _ in entries
        ),
        "named_symbols": len(symbols),
        "output_sha256": hashlib.sha256(text.encode()).hexdigest(),
    }
    return text, json.dumps(manifest, indent=2) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--llvm-root", type=Path, default=Path.home() / "dev/llvm-project/llvm"
    )
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    outputs = generate(args.llvm_root)
    paths = [
        ROOT / "src/llvm_ir/debug_metadata/generated.rs",
        ROOT / "src/llvm_ir/debug_metadata/manifest.json",
    ]
    for path, text in zip(paths, outputs):
        if args.check:
            if not path.exists() or path.read_text() != text:
                raise SystemExit(f"out of date: {path}")
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
    print(
        "debug metadata schema is current"
        if args.check
        else "generated debug metadata schema"
    )


if __name__ == "__main__":
    main()
