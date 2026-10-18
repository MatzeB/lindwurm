#!/usr/bin/env python3
"""Record IVUsers traversal order, slots and processed nodes from Python llparse."""
from __future__ import annotations
import argparse
import difflib
import hashlib
import json
import subprocess
import sys
from io import StringIO
from pathlib import Path
sys.dont_write_bytecode = True
from generate_loop_recurrence_expectations import FIXTURES as DESCRIPTION_FIXTURES
ROOT = Path(__file__).resolve().parent.parent
FIXTURES = [*DESCRIPTION_FIXTURES, "iv_users.ll", "lsr_uses.ll"]


def generate(python_root: Path, classify: bool = False, groups: bool = False):
    sys.path.insert(0, str(python_root))
    from llvm_analysis.loops import function_loops
    from llvm_analysis.recurrence import Extended, Product, Quotient, MinMax, Rec, Linear, LoopRecurrences, type_bits
    from llvm_ir.values import Value
    from llvm_ir.instructions import DbgRecord, Phi, ICmp, Load, Store, AtomicRMW, AtomicCmpXchg, Predicate
    from llvm_ir.data_layout import DataLayout
    from llvm_parse.parser import parse
    from isel.preparation import lower_geps
    from isel.strength_reduction import collect_uses, _Instance, _access_type, dominator_tree
    from isel.lsr_formula import Registers, UseKind
    from llvm_print.print import print_context, print_type
    from types import SimpleNamespace, MethodType
    from x86.strength_reduction import X86StrengthReductionPolicy
    from x86.gen.features import X86Feature
    from x86.emit_data import DEFAULT_DATA_LAYOUT
    lines = []
    hashes = {}
    role_refinements = []
    for fixture in [*FIXTURES, *(["lsr_fixups.ll"] if groups else [])]:
        source = (ROOT / "tests/fixtures" / fixture).read_text()
        hashes[fixture] = hashlib.sha256(source.encode()).hexdigest()
        module = parse(StringIO(source))
        for function in module.functions:
            if not function.basic_blocks:
                continue
            lower_geps(function, DataLayout(module.data_layout or DEFAULT_DATA_LAYOUT), scalar_only=True)
            loops = function_loops(function)
            manager = LoopRecurrences(loops)
            labels = {}
            for block in function:
                for index, instruction in enumerate(instruction for instruction in block if not isinstance(instruction, DbgRecord)):
                    labels[instruction] = (len(labels), f"{block.name}:{index}")
            def encode(form):
                def term(value):
                    if isinstance(value, Value):
                        return value.name
                    if isinstance(value, Rec):
                        return f"r{value.header.name}({encode(value.start)};{encode(value.step)})"
                    if isinstance(value, MinMax):
                        return f"{value.kind}{value.bits}(" + ",".join(sorted(encode(operand) for operand in value.operands)) + ")"
                    if isinstance(value, Quotient):
                        return f"q{value.divisor}({encode(value.numerator)})"
                    if isinstance(value, Product):
                        factors = sorted(f"l({encode(factor)})" if isinstance(factor, Linear) else term(factor) for factor in value.factors)
                        return f"p{value.bits}(" + ",".join(factors) + ")"
                    assert isinstance(value, Extended), value
                    original = value.value
                    if isinstance(original, Value):
                        original = manager.linear(type_bits(original.type), 0, [(original, 1)])
                    return f"{'s' if value.signed else 'u'}{value.bits}({encode(original)})"
                return f"{form.bits}:{form.constant}:" + ";".join(sorted(f"{term(value)}={coefficient}" for value, coefficient in form.terms))
            for loop in loops:
                processed = set()
                uses = collect_uses(manager.of(loop.header), processed)
                prefix = [fixture, function.name, loop.header.name]
                latches = [block for block in loop.header.predecessors() if block in loop.blocks]
                scope = SimpleNamespace(blocks=loop.blocks, latch=latches[0] if len(latches) == 1 else None, dominators=dominator_tree(function), recurrences=manager.of(loop.header))
                registers = Registers(scope.recurrences)
                def type_text(ty):
                    if ty is None:
                        return "-"
                    out = StringIO()
                    print_type(print_context(out, module), ty)
                    return out.getvalue()
                scope.registers = registers
                scope.policy = X86StrengthReductionPolicy(SimpleNamespace(features=X86Feature(0)))
                scope.uses, scope.use_map = [], {}
                scope._reconcile_new_offset = MethodType(_Instance._reconcile_new_offset, scope)
                grouped = []
                for index, use in enumerate(uses):
                    indices = [index for index, operand in enumerate(use.user.operands) if operand is use.operand]
                    if not classify and not groups:
                        slots = ",".join(map(str, indices))
                        base = use.expression.base.name if use.expression.base is not None else "-"
                        lines.append("\t".join([*prefix, "use", str(index), labels[use.operand][1], labels[use.user][1], slots, str(use.post_increment).lower(), base, encode(use.expression.start), encode(use.expression.step)]))
                        continue
                    if scope.latch is not None:
                        use.post_increment = _Instance._should_use_post_increment(scope, use)
                    expression = _Instance._normalized(scope, use)
                    access = _access_type(use.user, use.operand)
                    kind = UseKind.ADDRESS if access is not None else UseKind.BASIC
                    if isinstance(use.user, ICmp) and use.user.pred in (Predicate.EQ, Predicate.NE):
                        lhs, rhs = use.user.operands
                        other = lhs if rhs is use.operand else rhs
                        bound = scope.recurrences.describe(other)
                        if other is not use.operand and bound is not None and bound.is_invariant():
                            difference = registers.add(bound, expression, -1)
                            if difference is not None and difference.base is None:
                                kind = UseKind.ICMP_ZERO
                                expression = difference
                    roles = []
                    outside_flags = []
                    for slot in indices:
                        slot_kind, slot_access = kind, access
                        address_index = 1 if isinstance(use.user, Store) else 0 if isinstance(use.user, (Load, AtomicRMW, AtomicCmpXchg)) else None
                        if kind is UseKind.ADDRESS and slot != address_index:
                            slot_kind, slot_access = UseKind.BASIC, None
                            role_refinements.append({"key": [*prefix, str(index), str(slot)], "python_group_kind": "address", "native_slot_kind": "basic", "reason": "This slot stores the pointer value; only the other slot is a memory address."})
                        occurrence = use.user.operands[slot + 1] if isinstance(use.user, Phi) else use.user.parent
                        outside_flags.append(occurrence not in loop.blocks)
                        if groups:
                            group_index, offset, rest = _Instance._get_use(scope, expression, slot_kind, slot_access)
                            if group_index == len(grouped):
                                grouped.append((rest, []))
                            grouped[group_index][1].append((use, slot, offset, outside_flags[-1]))
                        roles.append(f"{slot}:{slot_kind.name.lower()}:{type_text(slot_access)}:{str(outside_flags[-1]).lower()}")
                    assert all(outside_flags) == _Instance._fully_outside(scope, SimpleNamespace(user=use.user, operand=use.operand))
                    base = expression.base.name if expression.base is not None else "-"
                    if not groups:
                        lines.append("\t".join([*prefix, "classified", str(index), labels[use.operand][1], labels[use.user][1], str(use.post_increment).lower(), base, encode(expression.start), encode(expression.step), "|".join(roles)]))
                if groups:
                    for index, (expression, fixups) in enumerate(grouped):
                        group = scope.uses[index]
                        base = expression.base.name if expression.base is not None else "-"
                        outside = all(outside for _, _, _, outside in fixups)
                        lines.append("\t".join([*prefix, "group", str(index), group.kind.name.lower(), type_text(group.access), str(group.min_offset), str(group.max_offset), str(outside).lower(), base, encode(expression.start), encode(expression.step)]))
                        for use, slot, offset, outside in fixups:
                            lines.append("\t".join([*prefix, "fixup", str(index), labels[use.operand][1], labels[use.user][1], str(slot), str(use.post_increment).lower(), str(offset), str(outside).lower()]))
                visited = ",".join(labels[value][1] for value in sorted(processed, key=lambda value: labels[value][0])) or "-"
                lines.append("\t".join([*prefix, "processed", visited]))
    text = "\n".join(lines) + "\n"
    sources = ["llvm_analysis/recurrence.py", "llvm_analysis/loops.py", "isel/preparation.py", "isel/strength_reduction.py"]
    manifest = {
        "python_revision": subprocess.check_output(["git", "-C", str(python_root), "rev-parse", "HEAD"], text=True).strip(),
        "inputs": {name: hashlib.sha256((python_root / name).read_bytes()).hexdigest() for name in sources},
        "fixtures": hashes,
        "observations": len(lines),
        "uses": sum(row.split("\t")[3] in ("use", "classified") for row in lines),
        "loops": sum(row.split("\t")[3] == "processed" for row in lines),
        "output_sha256": hashlib.sha256(text.encode()).hexdigest(),
    }
    if classify or groups:
        manifest["slot_role_refinements"] = role_refinements
        manifest["phase"] = "post-increment and initial use classification, before target offset grouping"
    if groups:
        manifest["phase"] = "initial target-aware fixup grouping before exit preparation, formulas or search"
        manifest["inputs"].update({name: hashlib.sha256((python_root / name).read_bytes()).hexdigest() for name in ["isel/lsr_formula.py", "x86/strength_reduction.py"]})
        manifest["groups"] = sum(row.split("\t")[3] == "group" for row in lines)
        manifest["fixups"] = sum(row.split("\t")[3] == "fixup" for row in lines)
        manifest["slot_semantics"] = "Invoke actual _get_use/_reconcile_new_offset once per exact operand role; repeated operands remain separate fixups."
    return text, json.dumps(manifest, indent=2) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path.home() / "dev/llparse")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--rust-binary", type=Path)
    parser.add_argument("--classify", action="store_true")
    parser.add_argument("--groups", action="store_true")
    args = parser.parse_args()
    text, manifest = generate(args.python_root.resolve(), args.classify, args.groups)
    stem = "python_lsr_fixups" if args.groups else "python_lsr_uses" if args.classify else "python_iv_users"
    for name, content in [(f"{stem}.tsv", text), (f"{stem}.json", manifest)]:
        path = ROOT / "tests/fixtures" / name
        if args.check:
            if path.read_text() != content:
                raise SystemExit(f"out of date: {path}")
        else:
            path.write_text(content)
    if args.rust_binary:
        for fixture in [*FIXTURES, *(["lsr_fixups.ll"] if args.groups else [])]:
            expected = "\n".join("\t".join(row.split("\t")[1:]) for row in text.splitlines() if row.split("\t")[0] == fixture) + "\n"
            result = subprocess.run([str(args.rust_binary.resolve(strict=True)), str(ROOT / "tests/fixtures" / fixture), *(["--groups"] if args.groups else ["--classify"] if args.classify else [])], capture_output=True, text=True, timeout=30)
            if result.returncode or result.stderr or result.stdout != expected:
                difference = "".join(difflib.unified_diff(expected.splitlines(True), result.stdout.splitlines(True), fromfile="Python", tofile="Rust"))
                raise SystemExit(f"IV user mismatch: {fixture}\n{result.stderr}\n{difference}")
        if args.groups:
            print(f"live native fixup groups match {len(text.splitlines())} Python observations with documented per-slot roles")
        elif args.classify:
            refinements = len(json.loads(manifest)["slot_role_refinements"])
            print(f"live native LSR classification checked against {len(text.splitlines())} Python observations ({refinements} exact-slot role refinements)")
        else:
            print(f"live native IV users match all {len(text.splitlines())} Python observations")
    print("IV user expectations are current" if args.check else "generated IV user expectations")

if __name__ == "__main__":
    main()
