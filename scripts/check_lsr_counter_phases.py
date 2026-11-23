#!/usr/bin/env python3
"""Check private phases, inverse offsets and fixed exits with bounded LLVM runs.

The execution oracle models modular counters independently of the IR rewrite.
This is representative reduced execution, not execution of corpus ADPCM/FFT IO.
"""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_counter_phases import fold_inverse_integer_offsets, normalize_fixed_iteration_tests, retime_private_update_tests  # noqa: E402

SOURCE = '''define i16 @f(i8 noundef %seed, i8 %stop, i16 %fuel) {
entry:
 %start = add i8 %seed, 1
 br label %head
head:
 %c = phi i8 [%start, %entry], [%u, %latch]
 %tick = phi i16 [0, %entry], [%next, %latch]
 %next = add i16 %tick, 1
 %cap = icmp eq i16 %next, %fuel
 br i1 %cap, label %exit, label %latch
latch:
 %u = add i8 %c, -1
 %test = icmp sgt i8 %u, %stop
 br i1 %test, label %head, label %exit
exit:
 ret i16 %next
}
'''
INVERSE = '''define i8 @f(i8 noundef %x, ptr %out) {
entry:
 %inner = add i8 %x, 5
 %outer = sub i8 %inner, 5
 store i8 %inner, ptr %out
 ret i8 %outer
}
'''


def verify(opt, directory, name, source, *, execute=False, success=True):
    path = directory / (name + '.ll')
    path.write_text(source)
    subprocess.run([str(opt), '-passes=verify', '-disable-output', str(path)],
                   capture_output=True, check=True, timeout=30)
    if execute:
        result = subprocess.run([str(opt.with_name('lli')), str(path)], capture_output=True, timeout=60)
        path.with_suffix('.stderr').write_bytes(result.stderr)
        assert result.returncode == (0 if success else 1), (name, result.returncode, result.stderr)


def fixture_checks(opt, directory):
    annotation = '\n!0 = !{!"keep"}\n'
    cases = [
        (SOURCE, 1),
        (SOURCE.replace('add i8 %seed, 1', 'sub i8 %seed, -1').replace('add i8 %c, -1', 'sub i8 %c, 1'), 1),
        (SOURCE.replace('add i8 %c, -1', 'add i8 %c, 255'), 1),
        (SOURCE.replace('i8', 'i129'), 1),
        (SOURCE.replace('i8 noundef %seed', 'i8 %seed'), 1),
        (SOURCE.replace('icmp sgt', 'icmp samesign ugt'), 1),
        (SOURCE.replace('i8 noundef %seed', 'i8 %seed').replace(
            ' ret i16 %next', ' %other = zext i8 %start to i16\n %answer = xor i16 %next, %other\n ret i16 %answer'), 0),
        (SOURCE.replace('i8 noundef %seed', 'ptr %p').replace(
            'entry:\n', 'entry:\n %seed = load volatile i8, ptr %p\n'), 1),
        (SOURCE.replace('add i8 %seed, 1', 'add i8 undef, 1'), 1),
        (SOURCE.replace('add i8 %seed, 1', 'add i8 poison, 1'), 1),
        (SOURCE.replace('add i8 %seed', 'add nsw i8 %seed'), 0),
        (SOURCE.replace('add i8 %c', 'add nsw i8 %c'), 0),
        (SOURCE.replace('add i8 %c', 'add nuw i8 %c'), 0),
        (SOURCE.replace('add i8 %seed, 1', 'add i8 %seed, 2'), 0),
        (SOURCE.replace('add i8 %c, -1', 'add i8 %c, 0'), 0),
        (SOURCE.replace(' %next =', ' %extra = add i8 %c, 1\n %next ='), 0),
        (SOURCE.replace(' %test =', ' %extra = add i8 %u, 1\n %test ='), 0),
        (SOURCE.replace(' br i1 %test', ' %extra = xor i1 %test, true\n br i1 %test'), 0),
        (SOURCE.replace('i8 %c, -1\n', 'i8 %c, -1, !annotation !0\n') + annotation, 0),
        (SOURCE.replace('i8 %seed, 1\n', 'i8 %seed, 1, !annotation !0\n') + annotation, 0),
        (SOURCE.replace('[%u, %latch]\n', '[%u, %latch], !annotation !0\n') + annotation, 0),
        (SOURCE.replace('%u, %stop\n', '%u, %stop, !annotation !0\n') + annotation, 0),
        # Sharing the start with an independent observer does not erase it.
        (SOURCE.replace(' ret i16 %next', ' %other = zext i8 %start to i16\n %answer = xor i16 %next, %other\n ret i16 %answer'), 1),
        (SOURCE.replace(' %start =', ' %frozen = freeze i8 undef\n %start =').replace('add i8 %seed, 1', 'add i8 %frozen, 1'), 1),
        # A poison-generating root stays in the graph and reaches the test.
        (SOURCE.replace(' %start =', ' %root = add nsw i8 %seed, 1\n %start =').replace('add i8 %seed, 1', 'add i8 %root, 1'), 1),
    ]
    for i, (source, count) in enumerate(cases):
        module = parse_module(source)
        assert len(retime_private_update_tests(module, 'f')) == count, i
        links(module)
        assert retime_private_update_tests(module, 'f') == []
        text = printed(module)
        if 'samesign' in source:
            assert 'icmp samesign ugt' in text
        if 'load volatile' in source:
            assert text.count('load volatile') == 1
        if 'add i8 poison' in source:
            assert 'phi i8 [poison,' in text
        verify(opt, directory, f'phase-{i}', text)
    inverse_cases = [
        (INVERSE, 1), (INVERSE.replace('i8', 'i129'), 1),
        (INVERSE.replace('add i8 %x, 5', 'sub i8 %x, -5'), 1),
        (INVERSE.replace('sub i8 %inner, 5', 'add i8 %inner, 251'), 1),
        (INVERSE.replace('i8 noundef %x', 'i8 %x'), 1),
        (INVERSE.replace('i8 noundef %x', 'i8 %x').replace('store i8 %inner', 'store i8 %outer'), 0),
        (INVERSE.replace('add i8 %x, 5', 'add i8 undef, 5'), 1),
        (INVERSE.replace('add i8 %x, 5', 'add i8 poison, 5'), 1),
        (INVERSE.replace('entry:\n', 'entry:\n %loaded = load volatile i8, ptr %out\n').replace('add i8 %x, 5', 'add i8 %loaded, 5'), 1),
        (INVERSE.replace('add i8 %x', 'add nsw i8 %x'), 0),
        (INVERSE.replace('sub i8 %inner', 'sub nuw i8 %inner'), 0),
        (INVERSE.replace('i8 %inner, 5\n', 'i8 %inner, 5, !annotation !0\n') + annotation, 0),
        (INVERSE.replace('i8 %x, 5\n', 'i8 %x, 5, !annotation !0\n') + annotation, 0),
        (INVERSE.replace('sub i8 %inner, 5', 'sub i8 %inner, 4'), 0),
    ]
    for i, (source, count) in enumerate(inverse_cases):
        module = parse_module(source)
        assert fold_inverse_integer_offsets(module, 'f') == count, i
        links(module)
        assert fold_inverse_integer_offsets(module, 'f') == 0
        result = printed(module)
        assert 'store i' in result and '%inner =' in result  # Shared inner remains.
        if 'load volatile' in source:
            assert result.count('load volatile') == 1
        if 'add i8 poison' in source:
            assert 'ret i8 poison' in result
        verify(opt, directory, f'inverse-{i}', result)
    return len(cases) + len(inverse_cases)


def oracle(seed, stop, fuel, predicate):
    current = seed
    def signed(value):
        return value if value < 128 else value - 256
    for count in range(1, fuel + 1):
        a, b = (signed(current), signed(stop)) if predicate.startswith('s') else (current, stop)
        comparison = {'eq': a == b, 'ne': a != b, 'lt': a < b,
                      'le': a <= b, 'gt': a > b, 'ge': a >= b}[predicate.lstrip('su')]
        if count == fuel or not comparison:
            return count
        current = (current - 1) % 256
    raise AssertionError('fuel did not terminate')


def execution(opt, directory):
    calls = 0
    first_program = None
    for kind in ('eq', 'ne', 'ult', 'ule', 'ugt', 'uge', 'slt', 'sle', 'sgt', 'sge', 'samesign ugt'):
        predicate = kind.removeprefix('samesign ')
        source = SOURCE.replace('noundef ', '').replace('icmp sgt', 'icmp ' + kind)
        module = parse_module(source)
        assert len(retime_private_update_tests(module, 'f')) == 1
        projected = printed(module).replace('@f(', '@projected(')
        records = [(seed, stop, fuel, oracle(seed, stop, fuel, predicate))
                   for seed in range(256) for stop in (0, 1, 63, 127, 128, 129, 254, 255)
                   for fuel in (1, 2, 17, 257)
                   if not kind.startswith('samesign') or (seed < 128) == (stop < 128)]
        table = ',\n'.join('[4 x i16] [' + ', '.join(f'i16 {x}' for x in row) + ']' for row in records)
        program = f'@cases = constant [{len(records)} x [4 x i16]] [\n{table}\n]\n'
        program += source.replace('@f(', '@original(') + projected
        program += '''define i32 @main() {
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%ni, %loop]
 %row = getelementptr [4 x i16], ptr @cases, i64 %i
 %seed16 = load i16, ptr %row
 %seed = trunc i16 %seed16 to i8
 %s = getelementptr i16, ptr %row, i64 1
 %stop16 = load i16, ptr %s
 %stop = trunc i16 %stop16 to i8
 %fp = getelementptr i16, ptr %row, i64 2
 %fuel = load i16, ptr %fp
 %ep = getelementptr i16, ptr %row, i64 3
 %expected = load i16, ptr %ep
 %a = call i16 @original(i8 %seed, i8 %stop, i16 %fuel)
 %b = call i16 @projected(i8 %seed, i8 %stop, i16 %fuel)
 %ok0 = icmp eq i16 %a, %expected
 %ok1 = icmp eq i16 %b, %expected
 %ok = and i1 %ok0, %ok1
 %ni = add i64 %i, 1
'''
        program += f' %more = icmp ult i64 %ni, {len(records)}\n'
        program += ''' %continue = and i1 %ok, %more
 br i1 %continue, label %loop, label %exit
exit:
 %status = select i1 %ok, i32 0, i32 1
 ret i32 %status
}
'''
        verify(opt, directory, 'execute-' + kind.replace(' ', '-'), program, execute=True)
        calls += 2 * len(records)
        if predicate == 'sgt':
            first_program = program
    # Both mutants are defined and still fuel-bounded; neither may pass.
    assert first_program is not None
    for i, mutated in enumerate((
        first_program.replace('%test = icmp sgt i8 %c, %stop', '%test = icmp sgt i8 %u, %stop'),
        first_program.replace('%c = phi i8 [%seed,', '%c = phi i8 [%start,'),
    )):
        assert mutated != first_program, i
        verify(opt, directory, f'wrong-phase-{i}', mutated, execute=True, success=False)
    inverse = INVERSE.replace('noundef ', '')
    module = parse_module(inverse)
    assert fold_inverse_integer_offsets(module, 'f') == 1
    program = inverse.replace('@f(', '@original(') + printed(module).replace('@f(', '@projected(')
    program += '''define i32 @main() {
entry:
 %out = alloca i8
 br label %loop
loop:
 %i = phi i16 [0, %entry], [%ni, %loop]
 %seed = trunc i16 %i to i8
 %inner = add i8 %seed, 5
 %a = call i8 @original(i8 %seed, ptr %out)
 %ma = load i8, ptr %out
 %b = call i8 @projected(i8 %seed, ptr %out)
 %mb = load i8, ptr %out
 %ok0 = icmp eq i8 %a, %seed
 %ok1 = icmp eq i8 %b, %seed
 %ok2 = icmp eq i8 %ma, %inner
 %ok3 = icmp eq i8 %mb, %inner
 %p0 = and i1 %ok0, %ok1
 %p1 = and i1 %ok2, %ok3
 %ok = and i1 %p0, %p1
 %ni = add i16 %i, 1
 %more = icmp ult i16 %ni, 256
 %continue = and i1 %ok, %more
 br i1 %continue, label %loop, label %exit
exit:
 %status = select i1 %ok, i32 0, i32 1
 ret i32 %status
}
'''
    verify(opt, directory, 'execute-inverse', program, execute=True)
    return calls + 512


FIXED = '''define i16 @f(ptr %out) {
entry: br label %loop
loop:
 %i = phi i8 [1, %entry], [%next, %loop]
 %ticks = phi i16 [0, %entry], [%count, %loop]
 %next = add i8 %i, 1
 %count = add i16 %ticks, 1
 %scaled = mul i8 %i, 2
 %value = add i8 %scaled, 5
 store i8 %value, ptr %out
 %test = icmp eq i8 %value, 39
 br i1 %test, label %exit, label %loop
exit: ret i16 %count
}
'''


def fixed_checks(opt, directory):
    from itertools import product
    from math import gcd

    annotation = '\n!0 = !{!"keep"}\n'
    two_blocks = FIXED.replace('[%next, %loop]', '[%next, %latch]').replace('[%count, %loop]', '[%count, %latch]')
    two_blocks = two_blocks.replace('label %exit, label %loop', 'label %exit, label %latch')
    two_blocks = two_blocks.replace('exit: ret', 'latch: br label %loop\nexit: ret')
    cases = [
        (FIXED, 1), (FIXED.replace('i8', 'i129'), 1),
        (two_blocks, 1),
        (two_blocks.replace('latch: br label %loop', 'latch:\n %early = icmp eq i16 %count, 3\n br i1 %early, label %exit, label %loop'), 1),
        (FIXED.replace('icmp eq', 'icmp ne').replace('label %exit, label %loop', 'label %loop, label %exit'), 1),
        (FIXED.replace('i8 %value, 39', 'i8 39, %value'), 1),
        (FIXED.replace('mul i8 %i, 2', 'shl i8 %i, 1'), 1),
        (FIXED.replace('add i8 %scaled, 5', 'sub i8 %scaled, -5'), 1),
        (FIXED.replace('icmp eq i8 %value, 39', 'icmp eq i8 %i, 17'), 0),
        (FIXED.replace('i8 %value, 39', 'i8 %value, 40'), 0),  # No modular solution.
        (FIXED.replace('mul i8 %i, 2', 'mul i8 %i, 0'), 0),
        (FIXED.replace('[1, %entry]', '[0, %entry]'), 0),
        (FIXED.replace('add i8 %i, 1', 'add i8 %i, 2'), 0),
        (FIXED.replace('mul i8', 'mul nsw i8'), 0),
        (FIXED.replace('add i8 %scaled', 'add nuw i8 %scaled'), 0),
        (FIXED.replace('add i8 %i', 'add nsw i8 %i'), 0),
        (FIXED.replace('mul i8 %i, 2', 'shl i8 %i, 8'), 0),
        (FIXED.replace('mul i8 %i, 2', 'mul i8 %i, undef'), 0),
        (FIXED.replace('mul i8 %i, 2', 'mul i8 %i, poison'), 0),
        (FIXED.replace('%value, 39\n', '%value, 39, !annotation !0\n') + annotation, 0),
        (FIXED.replace('i8 %scaled, 5\n', 'i8 %scaled, 5, !annotation !0\n') + annotation, 0),
        (FIXED.replace('[%next, %loop]\n', '[%next, %loop], !annotation !0\n') + annotation, 0),
        (FIXED.replace(' br i1 %test', ' %other = xor i1 %test, true\n br i1 %test'), 0),
        (FIXED.replace('label %exit, label %loop', 'label %loop, label %exit'), 0),
    ]
    for i, (source, expected) in enumerate(cases):
        module = parse_module(source)
        assert len(normalize_fixed_iteration_tests(module, 'f')) == expected, i
        assert normalize_fixed_iteration_tests(module, 'f') == []
        links(module)
        text = printed(module)
        assert 'store i' in text and '%value =' in text  # Shared scaled observer remains.
        verify(opt, directory, f'fixed-guard-{i}', text)

    # Exhaust the congruence law in all widths through i8. Build the true first
    # occurrence by enumeration, independently of the inverse/gcd solver.
    laws = 0
    for bits in range(1, 9):
        size = 1 << bits
        for a in range(1, size):
            firsts = {}
            for turn in range(1, size + 1):
                firsts.setdefault(a * turn % size, turn)
            divisor = gcd(a, size)
            for delta in range(size):
                if delta % divisor:
                    assert delta not in firsts
                else:
                    period = size // divisor
                    first = delta // divisor * pow(a // divisor, -1, period) % period
                    assert (first or period) == firsts[delta]
                laws += 1

    calls, controls = 0, 0
    for predicate in ('eq', 'ne'):
        parts, checks = [], []
        for a, b, target, shape in product((1, 2, 3, 6, 16, 128, 255), (0, 5), (1, 2, 17, 256), ('self', 'latch', 'early')):
            bound = (a * target + b) % 256
            first = next(turn for turn in range(1, 257) if (a * turn + b) % 256 == bound)
            source = FIXED if shape == 'self' else two_blocks
            first_observed = first
            if shape == 'early':
                early = first // 2 + 1
                source = source.replace('latch: br label %loop', f'latch:\n %early = icmp eq i16 %count, {early}\n br i1 %early, label %exit, label %loop')
                first_observed = min(first, early)
            source = source.replace('mul i8 %i, 2', f'mul i8 %i, {a}').replace('add i8 %scaled, 5', f'add i8 %scaled, {b}')
            source = source.replace('i8 %value, 39', f'i8 %value, {bound}')
            if predicate == 'ne':
                source = source.replace('icmp eq i8', 'icmp ne i8')
                continuation = 'loop' if shape == 'self' else 'latch'
                source = source.replace('label %exit, label %' + continuation, 'label %' + continuation + ', label %exit', 1)
            module = parse_module(source)
            assert len(normalize_fixed_iteration_tests(module, 'f')) == 1
            tag = str(len(checks))
            projected_name = 'projected' + tag
            parts.extend((source.replace('@f(', '@original' + tag + '('),
                          printed(module).replace('@f(', '@' + projected_name + '(')))
            for version in ('original', 'projected'):
                i = str(len(checks))
                checks.append(f''' %r{i} = call i16 @{version}{tag}(ptr %out)
 %m{i} = load i8, ptr %out
 %t{i} = icmp eq i16 %r{i}, {first_observed}
 %v{i} = icmp eq i8 %m{i}, {(a * first_observed + b) % 256}
 %ok{i} = and i1 %t{i}, %v{i}
 %all{i} = and i1 {'true' if i == '0' else '%all' + str(int(i) - 1)}, %ok{i}
''')
            calls += 2
        harness = '\ndefine i32 @main() {\nentry:\n %out = alloca i8\n' + ''.join(checks)
        harness += f' %status = select i1 %all{len(checks) - 1}, i32 0, i32 1\n ret i32 %status\n}}\n'
        program = ''.join(parts) + harness
        verify(opt, directory, 'execute-fixed-' + predicate, program, execute=True)
        # The last function has an early exit: shifting its canonical bound to
        # one forces an earlier, defined exit instead of hiding behind that exit.
        target_test = f'icmp {predicate} i8 %i, {first % 256}'
        mutated = printed(module).replace(target_test, f'icmp {predicate} i8 %i, 1')
        assert mutated != printed(module)
        mutant = ''.join(parts[:-1]) + mutated.replace('@f(', '@' + projected_name + '(') + harness
        verify(opt, directory, 'wrong-fixed-' + predicate, mutant, execute=True, success=False)
        controls += 1
    return len(cases), laws, calls, controls


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root))
    args.output_dir.mkdir(parents=True, exist_ok=False)
    fixtures = fixture_checks(args.llvm_opt, args.output_dir)
    calls = execution(args.llvm_opt, args.output_dir)
    fixed_fixtures, fixed_laws, fixed_calls, fixed_controls = fixed_checks(args.llvm_opt, args.output_dir)
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    report = {'python_revision': revision, 'fixtures': fixtures, 'execution_calls': calls,
              'defined_controls': 2, 'scope': 'Reduced single-read test phases: every defined i8 seed, eight bounds, four fuel limits, ten predicates, plus same-sign unsigned comparisons. Fixtures check opaque/undef/poison seeds without executing undefined paths. Corpus applications are not executed here.',
              'fixed_iteration': {'fixtures': fixed_fixtures, 'modular_laws': fixed_laws,
                                  'execution_calls': fixed_calls, 'defined_controls': fixed_controls},
              'sources_sha256': {name: hashlib.sha256(Path(__file__).with_name(name).read_bytes()).hexdigest()
                                 for name in ('lsr_counter_phases.py', 'lsr_phi_roles.py', 'lsr_graph_order.py', Path(__file__).name)}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(f'{fixtures} LLVM fixtures; {calls} reduced executions; two wrong-phase controls rejected')
    print(f'Fixed exits: {fixed_fixtures} fixtures; {fixed_laws} congruences; {fixed_calls} executions; {fixed_controls} controls')


if __name__ == '__main__':
    main()
