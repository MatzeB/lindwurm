#!/usr/bin/env python3
"""Check private comparison phases and inverse offsets with bounded LLVM runs.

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
from lsr_counter_phases import fold_inverse_integer_offsets, retime_private_update_tests  # noqa: E402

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
        assert (result.returncode == 0) == success, (name, result.returncode, result.stderr)


def fixture_checks(opt, directory):
    annotation = '\n!0 = !{!"keep"}\n'
    cases = [
        (SOURCE, 1),
        (SOURCE.replace('add i8 %seed, 1', 'sub i8 %seed, -1').replace('add i8 %c, -1', 'sub i8 %c, 1'), 1),
        (SOURCE.replace('add i8 %c, -1', 'add i8 %c, 255'), 1),
        (SOURCE.replace('i8', 'i129'), 1),
        (SOURCE.replace('i8 noundef %seed', 'i8 %seed'), 0),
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
        verify(opt, directory, f'phase-{i}', printed(module))
    inverse_cases = [
        (INVERSE, 1), (INVERSE.replace('i8', 'i129'), 1),
        (INVERSE.replace('add i8 %x, 5', 'sub i8 %x, -5'), 1),
        (INVERSE.replace('sub i8 %inner, 5', 'add i8 %inner, 251'), 1),
        (INVERSE.replace('i8 noundef %x', 'i8 %x'), 0),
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
    for predicate in ('eq', 'ne', 'ult', 'ule', 'ugt', 'uge', 'slt', 'sle', 'sgt', 'sge'):
        source = SOURCE.replace('icmp sgt', 'icmp ' + predicate)
        module = parse_module(source)
        assert len(retime_private_update_tests(module, 'f')) == 1
        projected = printed(module).replace('@f(', '@projected(')
        records = [(seed, stop, fuel, oracle(seed, stop, fuel, predicate))
                   for seed in range(256) for stop in (0, 1, 63, 127, 128, 129, 254, 255)
                   for fuel in (1, 2, 17, 257)]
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
        verify(opt, directory, 'execute-' + predicate, program, execute=True)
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
    module = parse_module(INVERSE)
    assert fold_inverse_integer_offsets(module, 'f') == 1
    program = INVERSE.replace('@f(', '@original(') + printed(module).replace('@f(', '@projected(')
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path.home() / 'dev/llparse')
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root))
    args.output_dir.mkdir(parents=True, exist_ok=False)
    fixtures = fixture_checks(args.llvm_opt, args.output_dir)
    calls = execution(args.llvm_opt, args.output_dir)
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    report = {'python_revision': revision, 'fixtures': fixtures, 'execution_calls': calls,
              'defined_controls': 2, 'scope': 'Reduced private test phases: every i8 seed, eight bounds, four fuel limits, ten predicates. Corpus ADPCM/FFT functions are not executed here.',
              'sources_sha256': {name: hashlib.sha256(Path(__file__).with_name(name).read_bytes()).hexdigest()
                                 for name in ('lsr_counter_phases.py', 'lsr_phi_roles.py', 'lsr_graph_order.py', Path(__file__).name)}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(f'{fixtures} LLVM fixtures; {calls} reduced executions; two wrong-phase controls rejected')


if __name__ == '__main__':
    main()
