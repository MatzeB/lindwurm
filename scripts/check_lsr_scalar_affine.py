#!/usr/bin/env python3
"""Check exact-width observed counter phases and affine equality views."""
import argparse
import hashlib
from itertools import product
import json
from pathlib import Path
import re
import sys

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from check_lsr_counter_phases import verify  # noqa: E402
from check_lsr_stable_base_execution import field, main_loop  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_affine_counters import normalize_affine_cycles, normalize_affine_observations, normalize_scalar_affine_views  # noqa: E402
from lsr_counter_phases import hoist_integer_counter_updates  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

SOURCE = '''define i16 @f(i8 noundef %seed, i8 noundef %bound, i16 noundef %limit, ptr %out) {
entry:
 %start = add i8 %seed, 1
 %negative = sub i8 0, %bound
 br label %head
head:
 %c = phi i8 [%start, %entry], [%u, %latch]
 %tick = phi i16 [0, %entry], [%next, %latch]
 %cap = icmp eq i16 %tick, %limit
 br i1 %cap, label %exit, label %latch
latch:
 %index = zext i16 %tick to i64
 %address = getelementptr i8, ptr %out, i64 %index
 store volatile i8 %c, ptr %address
 %u = add i8 %c, 1
 %difference = add i8 %negative, %u
 %test = icmp eq i8 %difference, 1
 %next = add i16 %tick, 1
 br i1 %test, label %exit, label %head
exit:
 %count = phi i16 [%tick, %head], [%next, %latch]
 ret i16 %count
}
'''


def project(module):
    result = normalize_scalar_affine_views(module, 'f')
    hoist_integer_counter_updates(module, 'f')
    links(module)
    return result


def fixtures(opt, output):
    checked = 0
    for bits, step in product((1, 8, 17, 32, 64, 129), (1, -1)):
        source = SOURCE.replace('i8', f'i{bits}').replace(f'add i{bits} %seed, 1', f'add i{bits} %seed, {step}').replace(f'add i{bits} %c, 1', f'add i{bits} %c, {step}')
        module = parse_module(source)
        assert normalize_affine_cycles(module, 'f', integer_bits=bits)['cycles'] == 1
        normalize_affine_observations(module, 'f', integer_bits=bits, equalities=True)
        links(module)
        verify(opt, output, f'width-{bits}-{step}', printed(module))
        checked += 1
    for change in (
        lambda s: s.replace('i8 noundef %seed', 'i8 %seed'),
        lambda s: s.replace('%u = add i8', '%u = add nsw i8'),
        lambda s: s.replace('%u = add i8', '%u = add nuw i8'),
        lambda s: s.replace('i8 %c, 1\n', 'i8 %c, 1, !annotation !0\n') + '\n!0 = !{!"keep"}\n',
        lambda s: s.replace('[%u, %latch]\n', '[%u, %latch], !annotation !0\n') + '\n!0 = !{!"keep"}\n',
        lambda s: s.replace('i8 %c, 1', 'i8 %c, 2'),
    ):
        source = change(SOURCE)
        module = parse_module(source)
        assert normalize_affine_cycles(module, 'f', integer_bits=8, unit_stride_only=True)['cycles'] == 0
        links(module)
        verify(opt, output, f'guard-{checked}', printed(module))
        checked += 1
    # An opaque promised value can be poison. A zero coefficient must retain
    # its strict dependency; do not replace x-x with a defined zero.
    source = '''define i1 @f(i8 noundef %seed) {
 %p = add nsw i8 %seed, 1
 %x = sub i8 %p, %p
 %c = icmp eq i8 %x, 0
 ret i1 %c
}
'''
    module = parse_module(source)
    normalize_affine_observations(module, 'f', integer_bits=8, equalities=True)
    result = printed(module)
    assert 'add nsw i8' in result and re.search(r'mul i8 %\w+, 0', result)
    links(module)
    verify(opt, output, 'poison-dependency', result)
    checked += 1
    for comparison in ('samesign eq', 'ult', 'eq'):
        source = SOURCE.replace('icmp eq i8', f'icmp {comparison} i8')
        if comparison == 'eq':
            source = source.replace('%difference, 1\n', '%difference, 1, !annotation !0\n') + '\n!0 = !{!"keep"}\n'
        module = parse_module(source)
        project(module)
        result = printed(module)
        assert f'icmp {comparison} i8' in result
        if comparison == 'eq':
            assert '!annotation' in result
        links(module)
        verify(opt, output, f'comparison-{checked}', result)
        checked += 1
    return checked


def execute(opt, output):
    from check_lsr_pointer_phase_execution import replace_function

    calls = 0
    for step, predicate, factor in product((1, -1), ('eq', 'ne'), (1, 2)):
        records = []
        for seed in range(256):
            for delta in (-4, 0, 1, 17):
                bound = (seed + delta) % 256
                period = 256 // factor
                first = (delta * step) % period or period
                for limit in (0, 1, 2, 3, 7, 8, 17, 128, 257):
                    records.append((seed, bound, limit, min(first, limit)))
        rows = ','.join(f'%case {{i8 {s}, i8 {b}, i16 {n}, i16 {c}}}' for s, b, n, c in records)
        prefix = f'%case = type {{i8, i8, i16, i16}}\n@rows = constant [{len(records)} x %case] [{rows}]\n'
        prefix += f'''@data = global [320 x i8] zeroinitializer
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
define i1 @check(i8 %seed, i16 %count) {{
entry:
 %n = zext i16 %count to i64
 %s = zext i8 %seed to i64
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%combined, %loop]
 %inside = icmp ult i64 %i, %n
 %position = add i64 %i, 1
 %offset = mul i64 %position, {step}
 %sum = add i64 %s, %offset
 %byte = trunc i64 %sum to i8
 %expected = select i1 %inside, i8 %byte, i8 177
 %p = getelementptr i8, ptr @data, i64 %i
 %actual = load i8, ptr %p
 %ok = icmp eq i8 %actual, %expected
 %combined = and i1 %all, %ok
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 320
 br i1 %done, label %exit, label %loop
exit: ret i1 %combined
}}
'''
        source = SOURCE.replace('add i8 %seed, 1', f'add i8 %seed, {step}').replace('add i8 %c, 1', f'add i8 %c, {step}').replace('%difference, 1', f'%difference, {step}')
        if factor != 1:
            source = source.replace(' %test =', f' %scaled = mul i8 %difference, {factor}\n %test =').replace(f'icmp eq i8 %difference, {step}', f'icmp eq i8 %scaled, {step * factor}')
        if predicate == 'ne':
            source = source.replace('icmp eq i8', 'icmp ne i8').replace('br i1 %test, label %exit, label %head', 'br i1 %test, label %head, label %exit')
        module = parse_module(source)
        project(module)
        canonical = printed(module)
        project(module)
        assert unnamed(printed(module)) == unnamed(canonical)
        bodies = {'original': source.replace('@f(', '@original('), 'projected': printed(module).replace('@f(', '@projected(')}
        before = ''.join(field(i, ty, name) for i, (ty, name) in enumerate(
            [('i8', 'seed'), ('i8', 'bound'), ('i16', 'limit'), ('i16', 'count')]))
        before += ' call void @llvm.memset.p0.i64(ptr @data, i8 177, i64 320, i1 false)'
        after = ''' %memory = call i1 @check(i8 %seed, i16 %count)
 %returned = icmp eq i16 %actual, %count
 %ok = and i1 %memory, %returned'''
        main = main_loop(len(records), bodies, before,
                         ' %actual = call i16 @$label(i8 %seed, i8 %bound, i16 %limit, ptr @data)', after)
        program = prefix + ''.join(bodies.values()) + main
        verify(opt, output, f'execute-{step}-{predicate}-{factor}', program, execute=True)
        calls += 2 * len(records)
        if step == 1 and predicate == 'eq' and factor == 1:
            wrong_store = replace_function(program, 'projected', lambda s: re.sub(r'store volatile i8 %\w+,', 'store volatile i8 0,', s, count=1))
            verify(opt, output, 'wrong-store', wrong_store, execute=True, success=False)
            wrong_test = replace_function(program, 'projected', lambda s: re.sub(r'(icmp eq i8 %\w+, )0', r'\g<1>1', s, count=1))
            verify(opt, output, 'wrong-test', wrong_test, execute=True, success=False)
    return calls


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root))
    args.output_dir.mkdir(parents=True, exist_ok=False)
    checked = fixtures(args.llvm_opt, args.output_dir)
    calls = execute(args.llvm_opt, args.output_dir)
    report = {'fixtures': checked, 'execution_calls': calls, 'defined_controls': 2,
              'sources_sha256': {name: hashlib.sha256(Path(__file__).with_name(name).read_bytes()).hexdigest()
                                 for name in (Path(__file__).name, 'lsr_affine_counters.py')},
              'scope': 'Exact-width stable unit recurrences with stored current values, observed updates and affine EQ/NE exits; all i8 seeds, both strides, EQ/NE with unit and noninvertible even coefficients, four bound offsets, nine caps including zero and full wrap; entire storage and returned count checked. Arbitrary-width and poison/promise guards are structural; no corpus application execution.'}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(checked, 'fixtures;', calls, 'observed-phase calls; two controls rejected')


if __name__ == '__main__':
    main()
