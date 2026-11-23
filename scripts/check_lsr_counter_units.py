#!/usr/bin/env python3
"""Check finite counter scaling, guard ranges, and executable observations."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_counter_units import guarded_ranges, scale_private_counters, unsigned_range  # noqa: E402

SOURCE = '''define i64 @f(i32 noundef %n, i64 %early_at, ptr %out) {
entry:
 %positive = icmp sgt i32 %n, 0
 br i1 %positive, label %check, label %exit
check:
 %small = icmp ult i32 %n, 4
 br i1 %small, label %exit, label %pre
pre:
 %ext = zext i32 %n to i64
 %quotient = lshr i64 %ext, 2
 %narrow = trunc i64 %quotient to i29
 %wide = zext i29 %narrow to i64
 %bound = shl i64 %wide, 2
 br label %loop
loop:
 %i = phi i64 [0, %pre], [%up, %latch]
 %hash = phi i64 [0, %pre], [%sum, %latch]
 %byte = shl i64 %i, 3
 store i64 %byte, ptr %out
 %mixed = mul i64 %hash, 131
 %sum = add i64 %mixed, %byte
 %leave = icmp eq i64 %byte, %early_at
 br i1 %leave, label %exit, label %latch
latch:
 %up = add i64 %i, 4
 %done = icmp eq i64 %bound, %up
 br i1 %done, label %exit, label %loop
exit:
 %result = phi i64 [0, %entry], [0, %check], [%sum, %loop], [%sum, %latch]
 ret i64 %result
}
'''

NARROW = '''define i8 @f(ptr %out) {
entry: br label %loop
loop:
 %i = phi i8 [0, %entry], [%up, %loop]
 %byte = shl i8 %i, 3
 store i8 %byte, ptr %out
 %up = add i8 %i, 4
 %done = icmp eq i8 %up, 28
 br i1 %done, label %exit, label %loop
exit: ret i8 %byte
}
'''


def predicate(kind, a, b, bits):
    size, sign = 1 << bits, 1 << (bits - 1)
    if kind.startswith('s'):
        a, b = (v if v < sign else v - size for v in (a, b))
    return {'eq': a == b, 'ne': a != b, 'lt': a < b, 'le': a <= b, 'gt': a > b, 'ge': a >= b}[kind.lstrip('su')]


def check_ranges():
    from isel.strength_reduction import dominator_tree

    count = 0
    for kind in ('eq', 'ne', 'ult', 'ule', 'ugt', 'uge', 'slt', 'sle', 'sgt', 'sge'):
        for constant in range(16):
            for truth in (False, True):
                for swap in (False, True):
                    a, b = ('%n', str(constant)) if not swap else (str(constant), '%n')
                    yes, no = ('pre', 'exit') if truth else ('exit', 'pre')
                    source = f'''define i4 @f(i4 noundef %n) {{
entry: %test = icmp {kind} i4 {a}, {b}
 br i1 %test, label %{yes}, label %{no}
pre: ret i4 %n
exit: ret i4 0
}}
'''
                    module = parse_module(source)
                    f = next(f for f in module.functions if f.name == 'f')
                    pre = next(b for b in f if b.name == 'pre')
                    ranges = guarded_ranges(f, pre, dominator_tree(f))
                    expected = [n for n in range(16) if predicate(kind, constant if swap else n, n if swap else constant, 4) == truth]
                    assert (ranges is None) == (not expected)
                    if expected:
                        lo, hi = ranges[f.arguments[0]]
                        assert all(lo <= n <= hi for n in expected)
                    count += 1
    diamond = '''define i8 @f(i8 noundef %n) {
entry:
 %test = icmp ugt i8 %n, 0
 br i1 %test, label %pre, label %bridge
bridge: br label %pre
pre: ret i8 %n
}
'''
    module = parse_module(diamond)
    f = next(f for f in module.functions if f.name == 'f')
    assert guarded_ranges(f, next(b for b in f if b.name == 'pre'), dominator_tree(f)) == {}
    expressions = [('zext i8 %n to i16', lambda n: n), ('trunc i8 %n to i4', lambda n: n & 15),
                   ('lshr i8 %n, 2', lambda n: n >> 2), ('shl i8 %n, 2', lambda n: (n << 2) & 255),
                   ('and i8 %n, 60', lambda n: n & 60), ('and i8 %n, 85', lambda n: n & 85)]
    for expression, concrete in expressions:
        result_type = 'i16' if expression.startswith('zext') else 'i4' if expression.startswith('trunc') else 'i8'
        module = parse_module(f'define {result_type} @f(i8 noundef %n) {{\nentry: %r = {expression}\n ret {result_type} %r\n}}\n')
        f = next(f for f in module.functions if f.name == 'f')
        r = next(i for b in f for i in b if i.name == 'r')
        for lo in (0, 1, 3, 4, 15, 63, 64, 127, 128, 250):
            for hi in (lo, min(255, lo + 3), 255):
                bounds = unsigned_range(r, {f.arguments[0]: (lo, hi)})
                assert bounds is not None and all(bounds[0] <= concrete(n) <= bounds[1] for n in range(lo, hi + 1))
    return count


def execution_program(source, projected, narrow_projected):
    from check_lsr_pointer_differences import extract

    original, _ = extract(source, 'f', 'original', set())
    rewritten, _ = extract(projected, 'f', 'projected', set())
    small_bodies = ''
    small_checks = ''
    small_previous = 'true'
    for label, text in [('small_original', NARROW), ('small_projected', narrow_projected)]:
        small_bodies += extract(text, 'f', label, set())[0]
        small_checks += f''' store i8 0, ptr @out
 %r_{label} = call i8 @{label}(ptr @out)
 %v_{label} = load i8, ptr @out
 %e_{label} = icmp eq i8 %r_{label}, -64
 %o_{label} = icmp eq i8 %v_{label}, -64
 %b_{label} = and i1 %e_{label}, %o_{label}
 %a_{label} = and i1 {small_previous}, %b_{label}
'''
        small_previous = f'%a_{label}'
    prefix = '@out = global i64 0\n'
    rows = []
    for n in (-2147483648, -3, -1, 0, *range(1, 258)):
        for early in (-1, 0, 32, 64, 128, 512):
            trips = max(n, 0) // 4
            if early >= 0 and early // 32 < trips:
                trips = early // 32 + 1
            result = 0
            for turn in range(trips):
                result = (result * 131 + 32 * turn) & ((1 << 64) - 1)
            result = (result + (1 << 63)) % (1 << 64) - (1 << 63)
            last = 32 * (trips - 1) if trips else 13
            rows.append(f'{{i32, i64, i64, i64}} {{i32 {n}, i64 {early}, i64 {result}, i64 {last}}}')
    prefix += f'@rows = private constant [{len(rows)} x {{i32, i64, i64, i64}}] [' + ','.join(rows) + ']\n'
    main = f'''define i32 @main() {{
entry:
{small_checks}
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [{small_previous}, %entry], [%ok, %loop]
 %row = getelementptr [{len(rows)} x {{i32, i64, i64, i64}}], ptr @rows, i64 0, i64 %i
 %n = load i32, ptr %row
 %ep = getelementptr {{i32, i64, i64, i64}}, ptr %row, i32 0, i32 1
 %early = load i64, ptr %ep
 %rp = getelementptr {{i32, i64, i64, i64}}, ptr %row, i32 0, i32 2
 %result = load i64, ptr %rp
 %lp = getelementptr {{i32, i64, i64, i64}}, ptr %row, i32 0, i32 3
 %last = load i64, ptr %lp
'''
    previous = '%all'
    for label in ('original', 'projected'):
        main += f''' store i64 13, ptr @out
 %r_{label} = call i64 @{label}(i32 %n, i64 %early, ptr @out)
 %l_{label} = load i64, ptr @out
 %eq_{label} = icmp eq i64 %r_{label}, %result
 %le_{label} = icmp eq i64 %l_{label}, %last
 %both_{label} = and i1 %eq_{label}, %le_{label}
 %all_{label} = and i1 {previous}, %both_{label}
'''
        previous = f'%all_{label}'
    main += f''' %ok = and i1 {previous}, true
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, {len(rows)}
 br i1 %done, label %exit, label %loop
exit: %status = select i1 %ok, i32 0, i32 1
 ret i32 %status
}}
'''
    return prefix + original + rewritten + small_bodies + main, len(rows) * 2 + 2


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path)
    parser.add_argument('--output-dir', type=Path, help='Keep verified execution artifacts')
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    ranges = check_ranges()
    variant = SOURCE.replace('icmp eq i64 %bound, %up', 'icmp ne i64 %up, %bound').replace(
        'br i1 %done, label %exit, label %loop', 'br i1 %done, label %loop, label %exit')
    constant = SOURCE.replace('%bound = shl i64 %wide, 2', '%bound = add i64 0, 12').replace('i64 %bound, %up', 'i64 12, %up')
    positives = [SOURCE, variant, constant, NARROW]
    witnesses = []
    for source in positives:
        module = parse_module(source)
        changes = scale_private_counters(module, 'f')
        assert len(changes) == 1 and changes[0]['shift'] == 3
        links(module)
        text = printed(module)
        assert ('add i8 %i, 32' if source == NARROW else 'add i64 %i, 32') in text
        assert scale_private_counters(module, 'f') == [] and printed(module) == text
        witnesses.append(text)
    guards = [SOURCE.replace('i32 noundef %n', 'i32 %n'),
              SOURCE.replace('%positive = icmp sgt i32 %n, 0', '%positive = icmp ne i32 %n, 0'),
              SOURCE.replace('%small = icmp ult i32 %n, 4', '%small = icmp ult i32 %n, 0'),
              SOURCE.replace('%up = add i64', '%up = add nsw i64'),
              SOURCE.replace('%byte = shl i64', '%byte = shl nuw i64'),
              SOURCE.replace('%up = add i64 %i, 4', '%up = add i64 %i, 3'),
              SOURCE.replace('%up = add i64 %i, 4', '%up = add i64 %i, -4'),
              SOURCE.replace('i64 %bound, %up', 'i64 0, %up'),
              SOURCE.replace('i64 %bound, %up', 'i64 6, %up'),
              SOURCE.replace('i64 %i, 3', 'i64 %i, 62'),
              SOURCE.replace('store i64 %byte', 'store i64 %i'),
              SOURCE.replace(' %done =', ' store i64 %up, ptr %out\n %done ='),
              SOURCE.replace('[0, %pre]', '[1, %pre]', 1),
              SOURCE.replace('%done = icmp eq', '%done = icmp ult'),
              SOURCE.replace('br i1 %done, label %exit, label %loop', 'br i1 %done, label %loop, label %exit'),
              SOURCE.replace(' %leave =', ' %other = shl i64 %i, 2\n store i64 %other, ptr %out\n %leave ='),
              SOURCE.replace('i64 %i, 3\n', 'i64 %i, 3, !test !0\n') + '!0 = !{}\n',
              NARROW.replace('i8 %i, 3', 'i8 %i, 4').replace('i8 %up, 28', 'i8 %up, 24'),
              NARROW.replace('entry: br label %loop', 'entry: ret i8 0\ndeadpre: br label %loop').replace('[0, %entry]', '[0, %deadpre]')]
    for source in guards:
        module = parse_module(source)
        before = printed(module)
        assert scale_private_counters(module, 'f') == [], source
        assert printed(module) == before
        links(module)
    print(ranges, 'exhaustive i4 predicate/arm/order range checks; diamond guard and 180 expression ranges pass')
    print('counter units: 4 EQ/NE/constant/narrow positives,', len(guards), 'scope/property/wrap/use guards; links/idempotence pass')
    if args.llvm_opt:
        from check_lsr_pointer_phase_execution import replace_function, verify_run
        with tempfile.TemporaryDirectory(prefix='lsr-counter-units-') as temp:
            directory = args.output_dir or Path(temp)
            if args.output_dir:
                directory.mkdir(parents=True, exist_ok=False)
            sources = [*positives, *witnesses, *guards]
            for i, source in enumerate(sources):
                path = Path(temp) / f'{i}.ll'
                path.write_text(source)
                subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)], check=True, capture_output=True, timeout=30)
            source, calls = execution_program(SOURCE, witnesses[0], witnesses[-1])
            path = directory / 'counter-units.ll'
            path.write_text(source)
            assert verify_run(args.llvm_opt, path).returncode == 0
            controls = [lambda body: body.replace('store i64 %i, ptr %out', 'store i64 0, ptr %out'),
                        lambda body: body.replace('shl i64 %wide, 5', 'shl i64 %wide, 6')]
            for index, mutate in enumerate(controls):
                path = directory / f'control-{index}.ll'
                path.write_text(replace_function(source, 'projected', mutate))
                assert verify_run(args.llvm_opt, path).returncode == 1
            print(len(sources), 'source/guard/witness fixtures verify;', calls, 'execution calls and two defined controls pass')
            if args.output_dir:
                report = {'range_checks': ranges, 'expression_ranges': 180, 'positive_cases': len(positives),
                          'scope_guards': len(guards), 'verified_fixtures': len(sources), 'calls': calls, 'negative_controls': 2,
                          'fixture_sha256': [hashlib.sha256(s.encode()).hexdigest() for s in sources],
                          'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.glob('*.ll')}}
                (directory / 'report.json').write_text(json.dumps(report, indent=2) + '\n')


if __name__ == '__main__':
    main()
