#!/usr/bin/env python3
"""Check exact pointer recurrence sharing, properties, and live update users."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_pointer_formulas import share_stable_pointer_counters  # noqa: E402

SOURCE = '''target datalayout = "e-p:64:64:64:64"
define i64 @f(ptr noundef %base, ptr noundef %other, ptr %out, i64 %trips) {
entry: br label %head
head:
 %a = phi ptr [%base, %entry], [%an, %body]
 %b = phi ptr [%base, %entry], [%bn, %body]
 %i = phi i64 [0, %entry], [%next, %body]
 %hash = phi i64 [0, %entry], [%sum, %body]
 %p = getelementptr i8, ptr %a, i64 8
 %q = getelementptr i8, ptr %b, i64 8
 %v = load i64, ptr %p
 %w = load i64, ptr %q
 %mixed = mul i64 %hash, 131
 %one = add i64 %mixed, %v
 %sum = add i64 %one, %w
 br label %body
body:
 %an = getelementptr i8, ptr %a, i64 16
 %bn = getelementptr i8, ptr %b, i64 16
 store ptr %bn, ptr %out
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %trips
 br i1 %done, label %exit, label %head
exit: ret i64 %sum
}
'''

NESTED = '''target datalayout = "e-p:64:64:64:64"
define void @f(ptr noundef %base, ptr %out, i64 %outer_count, i64 %inner_count) {
entry: br label %outer
outer:
 %a = phi ptr [%base, %entry], [%an, %tail]
 %b = phi ptr [%base, %entry], [%bn, %tail]
 %i = phi i64 [0, %entry], [%in, %tail]
 %seed_a = getelementptr i8, ptr %a, i64 8
 %seed_b = getelementptr i8, ptr %b, i64 8
 br label %pre
pre: br label %inner
inner:
 %c = phi ptr [%seed_a, %pre], [%cn, %inner]
 %d = phi ptr [%seed_b, %pre], [%dn, %inner]
 %j = phi i64 [0, %pre], [%jn, %inner]
 %x = load i64, ptr %c
 %y = load i64, ptr %d
 %sum = add i64 %x, %y
 store i64 %sum, ptr %out
 %cn = getelementptr i8, ptr %c, i64 8
 %dn = getelementptr i8, ptr %d, i64 8
 %jn = add i64 %j, 1
 %jd = icmp eq i64 %jn, %inner_count
 br i1 %jd, label %tail, label %inner
tail:
 %an = getelementptr i8, ptr %a, i64 16
 %bn = getelementptr i8, ptr %b, i64 16
 %in = add i64 %i, 1
 %id = icmp eq i64 %in, %outer_count
 br i1 %id, label %exit, label %outer
exit: ret void
}
'''


def execution_program(projected):
    from check_lsr_pointer_differences import extract
    original, _ = extract(SOURCE, 'f', 'original', set())
    rewritten, _ = extract(projected, 'f', 'projected', set())
    prefix = '''@data = global [128 x i64] zeroinitializer, align 16
@out = global ptr null
define void @fill(i64 %seed) {
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %m = mul i64 %i, 37
 %v = add i64 %m, %seed
 %p = getelementptr i64, ptr @data, i64 %i
 store i64 %v, ptr %p
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 128
 br i1 %done, label %exit, label %loop
exit: ret void
}
'''
    main, previous, calls = 'define i32 @main() {\nentry:\n', 'true', 0
    for seed in (0, 17, 255):
        for base in (0, 1, 7, 16, 64):
            for trips in (1, 2, 3, 7, 16):
                expected = 0
                for turn in range(trips):
                    expected = (expected * 131 + 2 * ((base + 1 + 2 * turn) * 37 + seed)) & ((1 << 64) - 1)
                expected = (expected + (1 << 63)) % (1 << 64) - (1 << 63)
                for label in ('original', 'projected'):
                    main += f''' call void @fill(i64 {seed})
 store ptr null, ptr @out
 %b{calls} = getelementptr i64, ptr @data, i64 {base}
 %o{calls} = getelementptr i64, ptr @data, i64 {base + 4}
 %e{calls} = getelementptr i64, ptr @data, i64 {base + 2 * trips}
 %r{calls} = call i64 @{label}(ptr %b{calls}, ptr %o{calls}, ptr @out, i64 {trips})
 %p{calls} = load ptr, ptr @out
 %re{calls} = icmp eq i64 %r{calls}, {expected}
 %pe{calls} = icmp eq ptr %p{calls}, %e{calls}
 %both{calls} = and i1 %re{calls}, %pe{calls}
 %all{calls} = and i1 {previous}, %both{calls}
'''
                    previous = f'%all{calls}'
                    calls += 1
    main += f' %status = select i1 {previous}, i32 0, i32 1\n ret i32 %status\n}}\n'
    return prefix + original + rewritten + main, calls


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path)
    parser.add_argument('--output-dir', type=Path)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    from llvm_ir.instructions import GetElementPtr, Load, Phi
    swapped = SOURCE.replace('%b = phi ptr [%base, %entry], [%bn, %body]', '%b = phi ptr [%bn, %body], [%base, %entry]')
    frozen = SOURCE.replace('entry: br label', 'entry: %fixed = freeze ptr undef\n br label').replace('ptr [%base,', 'ptr [%fixed,')
    hoisted = SOURCE.replace(' %an = getelementptr i8, ptr %a, i64 16\n %bn = getelementptr i8, ptr %b, i64 16\n', '')
    hoisted = hoisted.replace(' %p =', ' %an = getelementptr i8, ptr %a, i64 16\n %bn = getelementptr i8, ptr %b, i64 16\n %p =')
    positives = [(SOURCE, 1), (swapped, 1), (frozen, 1), (hoisted, 1), (NESTED, 2)]
    witnesses = []
    for source, expected in positives:
        module = parse_module(source)
        counts = share_stable_pointer_counters(module, 'f')
        assert counts['phis'] == expected
        if source == NESTED:
            assert counts['rounds'] == 2
        links(module)
        body = next(f for f in module.functions if f.name == 'f')
        assert sum(isinstance(i, Load) for b in body for i in b) == 2
        assert sum(isinstance(i, Phi) for b in body for i in b) == (4 if source == NESTED else 3)
        output = printed(module)
        assert share_stable_pointer_counters(module, 'f')['phis'] == 0 and printed(module) == output
        witnesses.append(output)
        assert all(i.source_element_type.bits == 8 for b in body for i in b if isinstance(i, GetElementPtr))
    guards = [SOURCE.replace('ptr noundef %base', 'ptr %base'),
              SOURCE.replace('%b = phi ptr [%base,', '%b = phi ptr [%other,'),
              SOURCE.replace('%bn = getelementptr i8, ptr %b, i64 16', '%bn = getelementptr i8, ptr %b, i64 32'),
              SOURCE.replace('%bn = getelementptr i8', '%bn = getelementptr inbounds i8'),
              SOURCE.replace('%bn = getelementptr i8', '%bn = getelementptr nuw i8'),
              SOURCE.replace('ptr %b, i64 16\n', 'ptr %b, i64 16, !test !0\n') + '!0 = !{}\n',
              SOURCE.replace('%b = phi ptr [%base, %entry], [%bn, %body]', '%b = phi ptr [%base, %entry], [%bn, %body], !test !0') + '!0 = !{}\n',
              SOURCE.replace('e-p:64:64:64:64', 'e-p:32:32:32:32'),
              SOURCE.replace('%bn = getelementptr i8, ptr %b', '%bn = getelementptr i8, ptr %a')]
    independent = frozen.replace('entry: %fixed =', 'entry: %another = freeze ptr undef\n %fixed =').replace(
        '%b = phi ptr [%fixed,', '%b = phi ptr [%another,')
    guards.append(independent)
    loaded = SOURCE.replace('entry: br label', 'entry: %loaded = load ptr, ptr %other\n br label').replace('ptr [%base,', 'ptr [%loaded,')
    guards.append(loaded)
    ni = SOURCE.replace('e-p:64:64:64:64', 'e-p:64:64:64:64-p1:64:64:64:64-ni:1')
    guards.append(re.sub(r'\bptr\b', 'ptr addrspace(1)', ni))
    for source in guards:
        module = parse_module(source)
        before = printed(module)
        assert share_stable_pointer_counters(module, 'f')['phis'] == 0
        assert printed(module) == before
        links(module)
    print('pointer congruence: 5 order/freeze/placement/nested positives and', len(guards), 'root/step/property/layout guards pass')
    if args.llvm_opt:
        from check_lsr_pointer_phase_execution import replace_function, verify_run
        with tempfile.TemporaryDirectory(prefix='lsr-pointer-congruence-') as temp:
            directory = args.output_dir or Path(temp)
            if args.output_dir:
                directory.mkdir(parents=True, exist_ok=False)
            sources = [*(s for s, _ in positives), *witnesses, *guards]
            for i, source in enumerate(sources):
                path = Path(temp) / f'{i}.ll'
                path.write_text(source)
                subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)], check=True, capture_output=True, timeout=30)
            source, calls = execution_program(witnesses[0])
            path = directory / 'pointer-congruence.ll'
            path.write_text(source)
            assert verify_run(args.llvm_opt, path).returncode == 0
            controls = [lambda b: b.replace('i64 16\n', 'i64 24\n'),
                        lambda b: re.sub(r'(?m)^[ \t]*store ptr %[^\n]+\n', '', b, count=1)]
            for i, mutate in enumerate(controls):
                path = directory / f'control-{i}.ll'
                path.write_text(replace_function(source, 'projected', mutate))
                assert verify_run(args.llvm_opt, path).returncode == 1
            report = {'positive_cases': len(positives), 'scope_guards': len(guards), 'verified_fixtures': len(sources),
                      'calls': calls, 'negative_controls': 2,
                      'fixture_sha256': [hashlib.sha256(s.encode()).hexdigest() for s in sources],
                      'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.glob('*.ll')}}
            (directory / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
            print(len(sources), 'source/guard/witness fixtures verify;', calls, 'execution calls and two defined controls pass')


if __name__ == '__main__':
    main()
