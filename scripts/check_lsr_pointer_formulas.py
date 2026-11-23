#!/usr/bin/env python3
"""Check boundaries of diagnostic pointer-formula projections."""
import argparse
from pathlib import Path
import re
import sys
import subprocess
import tempfile

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from check_lsr_cleanup_review import links  # noqa: E402
from lsr_pointer_formulas import (  # noqa: E402
    commute_constant_byte_offsets, fold_stable_constant_byte_offsets, rebase_load_pointer_counters,
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--python-root", type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path, help='Verify constant-association guards and witnesses')
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    offset = """
target datalayout = "e-p:64:64:64:64"
define i8 @f(ptr %base, i64 %i) {
entry:
 %p = getelementptr i8, ptr %base, i64 1
 %q = getelementptr i8, ptr %p, i64 %i
 %v = load i8, ptr %q
 ret i8 %v
}
"""
    def commute(source):
        return commute_constant_byte_offsets(parse_module(source), "f")
    assert commute(offset) == 1
    offset_negatives = [
        offset.replace("getelementptr i8", "getelementptr inbounds i8", 1),
        offset.replace("getelementptr i8", "getelementptr nuw i8", 1),
        offset.replace("i64 %i", "i32 %i").replace("i64 1", "i32 1"),
        offset.replace("e-p:64:64:64:64", "e-p:64:64:64:32"),
        offset.replace(" %v = load", " %extra = load i8, ptr %p\n %v = load"),
        offset.replace("getelementptr i8", "getelementptr i16"),
        offset.replace("e-p:64:64:64:64", "e-p:64:64:64:64-p1:64:64:64:64-ni:1").replace("ptr %", "ptr addrspace(1) %"),
    ]
    for other in offset_negatives:
        assert commute(other) == 0
    phase = """
target datalayout = "e-p:64:64:64:64"
@data = global [4 x i32] zeroinitializer
define i32 @f(i32 %wanted) {
entry:
 %start = getelementptr i8, ptr @data, i64 4
 br label %loop
loop:
 %p = phi ptr [%start, %entry], [%next, %body]
 %v = phi i32 [1, %entry], [%loaded, %body]
 %match = icmp eq i32 %v, %wanted
 br i1 %match, label %exit, label %body
body:
 %loaded = load i32, ptr %p
 %next = getelementptr i8, ptr %p, i64 4
 %done = icmp eq i32 %loaded, 0
 br i1 %done, label %exit, label %loop
exit:
 ret i32 0
}
"""
    def rebase(source):
        return rebase_load_pointer_counters(parse_module(source), "f")
    assert rebase(phase) == 1
    phase_negatives = [
        phase.replace("getelementptr i8", "getelementptr inbounds i8", 1),
        phase.replace(" %done = icmp", " %extra = load i32, ptr %p\n %done = icmp"),
        phase.replace(" %done = icmp", " %extra = load i32, ptr %next\n %done = icmp"),
        phase.replace("%next = getelementptr i8, ptr %p, i64 4", "%next = getelementptr i8, ptr %p, i64 8"),
        phase.replace(" %match = icmp", " %unused = ptrtoint ptr %p to i64\n %match = icmp"),
        phase.replace("e-p:64:64:64:64", "e-p:64:64:64:32"),
    ]
    for other in phase_negatives:
        assert rebase(other) == 0
    print(f"pointer formula projections: 2 positives, {len(offset_negatives) + len(phase_negatives)} scope/flag/use/width guards pass")
    source = '''
target datalayout = "e-p:64:64:64:64"
define i32 @f(ptr noundef %base, ptr %out, i64 %offset) {
entry:
 %p = getelementptr i8, ptr %base, i64 12
 %q = getelementptr i8, ptr %p, i64 -8
 %r = getelementptr i8, ptr %p, i64 -4
 store ptr %p, ptr %out
 %a = load i32, ptr %q
 %b = load i32, ptr %r
 %sum = add i32 %a, %b
 ret i32 %sum
}
'''
    wrapped = source.replace('i64 12', 'i64 9223372036854775807').replace('i64 -8', 'i64 1')
    chain = source.replace(' %q =', ' %inner = getelementptr i8, ptr %p, i64 1\n %q =').replace(
        'ptr %p, i64 -8', 'ptr %inner, i64 -8')
    witnesses = []
    from llvm_ir.instructions import Store

    for text, expected in [(source, 2), (wrapped, 2), (chain, 3)]:
        module = parse_module(text)
        assert fold_stable_constant_byte_offsets(module, 'f') == expected
        links(module)
        output = printed(module)
        assert fold_stable_constant_byte_offsets(module, 'f') == 0
        assert printed(module) == output
        witnesses.append(output)
        function = next(f for f in module.functions if f.name == 'f')
        p = next(i for b in function for i in b if i.name == 'p')
        store = next(i for b in function for i in b if isinstance(i, Store))
        assert store.operands[0] is p and p.operands[0] is function.arguments[0]
        q = next(i for b in function for i in b if i.name == 'q')
        assert q.operands[0] is function.arguments[0]
        if text == source:
            assert q.operands[1].value == 4
        if text == wrapped:
            assert q.operands[1].value == -(1 << 63)
    # One unsafe nested address must prevent that fold without touching its flags.
    guards = [
        source.replace('ptr noundef %base', 'ptr %base'),
        source.replace('ptr %base, i64 12', 'ptr undef, i64 12'),
        source.replace('%p = getelementptr i8', '%p = getelementptr inbounds i8'),
        source.replace('i64 12\n', 'i64 %offset\n'),
        source.replace('i64 -8', 'i64 %offset').replace('i64 -4', 'i64 %offset'),
        source.replace(' %q = getelementptr i8', ' %q = getelementptr nuw i8').replace(' %r = getelementptr i8', ' %r = getelementptr nusw i8'),
        source.replace('i64 12\n', 'i64 12, !test !0\n') + '!0 = !{}\n',
        source.replace('i64 -8\n', 'i64 -8, !test !0\n').replace('i64 -4\n', 'i64 -4, !test !0\n') + '!0 = !{}\n',
        source.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'),
        source.replace('ptr noundef %base', 'ptr %slot').replace('entry:\n', 'entry:\n %base = load ptr, ptr %slot\n %used = load i8, ptr %base\n'),
    ]
    nonintegral = re.sub(r'\bptr\b', 'ptr addrspace(1)', source.replace(
        'e-p:64:64:64:64', 'e-p:64:64:64:64-p1:64:64:64:64-ni:1'))
    guards.append(nonintegral)
    for text in guards:
        module = parse_module(text)
        before = printed(module)
        assert fold_stable_constant_byte_offsets(module, 'f') == 0
        assert printed(module) == before
        links(module)
    if args.llvm_opt:
        sources = [source, wrapped, chain, *witnesses, *guards]
        with tempfile.TemporaryDirectory(prefix='lsr-constant-gep-') as directory:
            for i, text in enumerate(sources):
                path = Path(directory) / f'{i}.ll'
                path.write_text(text)
                subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)], check=True, capture_output=True, timeout=30)
        print(len(sources), 'constant-GEP source/guard/witness fixtures LLVM-verify')
    print('stable constant offsets: 3 association/wrap/chain positives, 11 scope guards; links/idempotence pass')


if __name__ == "__main__":
    main()
