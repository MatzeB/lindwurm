#!/usr/bin/env python3
"""Check triage boundaries, particularly promise and operand associations."""

import argparse
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import classify_pair  # noqa: E402


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    source = """
define i32 @f(i1 %condition, i32 %a, i32 %b) {
entry:
 br i1 %condition, label %left, label %right
left:
 br label %merge
right:
 br label %merge
merge:
 %p = phi i32 [%a, %left], [%b, %right]
 %v = add i32 %p, 1
 ret i32 %v
}
"""
    def classify(other):
        return classify_pair(source, other, "f")

    order = classify(source.replace("[%a, %left], [%b, %right]", "[%b, %right], [%a, %left]"))
    assert order["group"] == "operand_order_only"
    assert order["review"] == "structurally_accounted"
    for flag in ("nsw", "nuw", "nuw nsw"):
        other = source.replace("add i32", f"add {flag} i32")
        for result in (classify(other), classify_pair(other, source, "f")):
            assert result["group"] == "promise_only_review"
            assert result["review"] == "open", "flag differences require a directional proof"
    mutations = [
        source.replace("[%a, %left], [%b, %right]", "[%b, %left], [%a, %right]"),
        source.replace("add i32", "sub i32"),
        source.replace("add i32 %p, 1", "add nsw i32 %p, 2"),
        source.replace("ret i32 %v", "ret i32 %p"),
    ]
    for mutation in mutations:
        result = classify(mutation)
        assert result["group"] not in ("operand_order_only", "promise_only_review")
        assert result["review"] == "open"
    dead = source.replace(" %v = add", " %dead = mul i32 %a, 2\n %v = add")
    assert classify(dead)["group"] == "formula_or_cleanup_review"
    phi = source.replace(" %v = add", " %q = phi i32 [%b, %left], [%a, %right]\n %v = add")
    assert classify(phi)["group"] == "counter_excess_review"
    assert classify_pair(phi, source, "f")["group"] == "counter_reduction_review"
    print("14 triage checks pass; changed associations, flags, constants and live uses remain open")
    from review_lsr_promises import changed_promises

    flagged = source.replace("add i32", "add nsw i32")
    assert len(changed_promises(source, flagged, "f")) == 1
    extra = "define i32 @g(i32 %a) {\nentry:\n %v = add i32 %a, 1\n ret i32 %v\n}\n"
    for a, b in [
        (source, flagged.replace("add nsw i32 %p, 1", "add nsw i32 %p, 2")),
        (source + extra, flagged + extra.replace("add i32", "add nsw i32")),
    ]:
        try:
            changed_promises(a, b, "f")
        except ValueError:
            pass
        else:
            raise AssertionError("promise review must reject changed computation or outside-function promises")
    print("3 promise-review scope checks pass")
    from review_lsr_promises import placed_changed_promises

    ordered = source.replace(" %v = add", " %dead = mul i32 %a, 2\n %v = add")
    moved = ordered.replace(" %dead = mul i32 %a, 2\n", "").replace(" ret i32", " %dead = mul i32 %a, 2\n ret i32").replace("add i32", "add nsw i32")
    changes = placed_changed_promises(ordered, moved, "f")
    assert len(changes) == 1 and changes[0]["opcode"] == "Add" and changes[0]["position"] == 1
    for a, b in [
        (ordered, moved.replace("add nsw i32 %p, 1", "add nsw i32 %p, 2")),
        (ordered + extra, moved + extra.replace("add i32", "add nsw i32")),
    ]:
        try:
            placed_changed_promises(a, b, "f")
        except ValueError:
            pass
        else:
            raise AssertionError("placement must not hide changed computations or outside promises")
    print("3 mixed promise/placement pairing checks pass")
    from classify_lsr_differences import parse_module
    from lsr_cleanup_review import collapse_empty_forwarders, delete_unused_pure
    from review_lsr_promises import pair_projected_graphs

    projected_source = '''define i32 @f(i32 noundef %x) {
entry:
 %dead = mul i32 %x, 0
 br label %edge
edge: br label %body
body:
 %v = add i32 %x, 1
 ret i32 %v
}
'''
    flagged = projected_source.replace('add i32', 'add nsw i32')

    def project(module, selected):
        return {'dead': delete_unused_pure(module, selected), 'edges': collapse_empty_forwarders(module, selected)}

    stages, witnesses, changes = pair_projected_graphs(parse_module(projected_source), parse_module(flagged), 'f', project)
    assert stages['rust'] == {'dead': {'Mul': 1}, 'edges': 1}
    assert len(changes) == 1 and (changes[0]['block'], changes[0]['position']) == (2, 0)
    assert 'add nsw i32' in witnesses['rust'] and 'add nsw i32' not in witnesses['python']
    assert not pair_projected_graphs(parse_module(flagged), parse_module(flagged), 'f', project)[2]

    def reject(left, right, projector):
        try:
            pair_projected_graphs(parse_module(left), parse_module(right), 'f', projector)
        except ValueError:
            return
        raise AssertionError('projection paired a changed graph or an unauditable promise')

    reject(projected_source, flagged.replace('%x, 1', '%x, 2'), project)
    reject(projected_source + extra, flagged + extra.replace('add i32', 'add nsw i32'), project)
    from llvm_ir.instructions import Add, FLAG_NUW
    from llvm_ir.transform import erase_instruction, replace_all_uses_with

    def alter_promise(module, selected):
        result = project(module, selected)
        for function in module.functions:
            for block in function:
                for inst in block:
                    if isinstance(inst, Add) and inst.flags:
                        inst.flags = FLAG_NUW
        return result

    reject(projected_source, flagged, alter_promise)

    def synthesize(module, selected):
        result = project(module, selected)
        for function in module.functions:
            for block in function:
                for inst in list(block):
                    if isinstance(inst, Add) and inst.flags:
                        fresh = Add(None, inst.type, *inst.operands)
                        fresh.flags = inst.flags
                        fresh._parent = block
                        block.instructions.insert(block.instructions.index(inst), fresh)
                        replace_all_uses_with(inst, fresh)
                        erase_instruction(inst)
        return result

    reject(projected_source, flagged, synthesize)
    print('projected promises: raw position/witness preservation, equal promises and 4 scope/identity/property controls pass')

    from review_lsr_promises import retained_original_overflow
    from llvm_ir.instructions import FLAG_NSW

    change = {'opcode': 'Add', 'python_flags': (0, None), 'rust_flags': (FLAG_NSW, None)}
    prepared = dict.fromkeys(('original_instruction', 'properties_unchanged', 'inputs_unchanged',
                              'uses_equivalent', 'dependencies_after_gep_lowering_unchanged'), True)
    prepared['dependencies_unchanged'] = False
    assert retained_original_overflow(change, prepared)
    for field in ('original_instruction', 'properties_unchanged', 'inputs_unchanged',
                  'uses_equivalent', 'dependencies_after_gep_lowering_unchanged'):
        assert not retained_original_overflow(change, {**prepared, field: False}), field
    assert not retained_original_overflow({**change, 'opcode': 'GetElementPtr'}, prepared)
    assert not retained_original_overflow({**change, 'python_flags': (FLAG_NSW, None)}, prepared)
    print('GEP-prepared promises: original identity/properties/inputs/uses and prepared dependencies are all required')
    transported = dict.fromkeys(('original_instruction', 'properties_unchanged', 'inputs_unchanged',
                                'same_block', 'uses_equivalent_through_phi_transport',
                                'dependencies_after_gep_and_phi_transport_equivalent'), True)
    assert retained_original_overflow(change, transported)
    for field in transported:
        assert not retained_original_overflow(change, {**transported, field: False}), field
    print('PHI transport: original identity/properties/inputs/block, mapped consumers and prepared dependencies are all required')


if __name__ == "__main__":
    main()
