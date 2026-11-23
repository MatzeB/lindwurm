#!/usr/bin/env python3
"""Execute countdown relations and the actual C random benchmark computations.

Reduced checks cover all i8 starts, bounded early exits and steps one/eight.
The actual main uses controlled strtol and output-capture interfaces; its math,
branches, memory and instruction promises are retained.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_counter_negation import rebase_countdowns  # noqa: E402
from check_lsr_pointer_differences import extract  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

VERSIONS = (("original", "input.ll"), ("python", "python.ll"), ("rust", "rust-output.ll"))


def run(opt, path, expected):
    result = subprocess.run([str(opt), "-passes=verify", "-disable-output", str(path)], capture_output=True, timeout=30, check=True)
    path.with_suffix('.verify.stderr').write_bytes(result.stderr)
    result = subprocess.run([str(opt.with_name("lli")), str(path)], capture_output=True, timeout=60, check=False)
    path.with_suffix('.run.stderr').write_bytes(result.stderr)
    if result.returncode != expected:
        raise ValueError(f"{path}: exit {result.returncode}, expected {expected}; {result.stderr.decode()[:1000]}")


def reduced_function(step, offset, negative):
    initial = "%seed" if not offset else "%sum"
    setup = "" if not offset else " %sum = add i8 %seed, 1\n"
    if negative:
        setup += f" %initial = sub i8 {-offset}, %seed\n"
    counter = "%initial" if negative else initial
    return f'''
define i64 @f(i8 noundef %seed, i16 %fuel, ptr %out) {{
entry:
{setup} store i8 {initial}, ptr @origin
 br label %loop
loop:
 %counter = phi i8 [{counter}, %entry], [%next, %latch]
 %iteration = phi i16 [0, %entry], [%count, %latch]
 %hash = phi i32 [0, %entry], [%hash_next, %latch]
 %count = add i16 %iteration, 1
 %wide = zext i16 %count to i32
 %mixed = mul i32 %hash, 33
 %hash_next = xor i32 %mixed, %wide
 store i32 %hash_next, ptr %out
 %cap = icmp eq i16 %count, %fuel
 br i1 %cap, label %exit, label %latch
latch:
 %next = add i8 %counter, {step if negative else -step}
 %zero = icmp eq i8 %next, 0
 br i1 %zero, label %exit, label %loop
exit:
 %stopped = phi i1 [false, %loop], [true, %latch]
 %h = zext i32 %hash_next to i64
 %hi = shl i64 %h, 32
 %n = zext i16 %count to i64
 %s = zext i1 %stopped to i64
 %flag = shl i64 %s, 16
 %a = or i64 %hi, %n
 %result = or i64 %a, %flag
 ret i64 %result
}}
'''


def reduced_oracle(seed, step, offset, fuel):
    counter, checksum = (seed + offset) & 255, 0
    for count in range(1, fuel + 1):
        checksum = ((checksum * 33) ^ count) & 0xFFFFFFFF
        if count == fuel:
            stopped = False
            break
        counter = (counter - step) & 255
        if counter == 0:
            stopped = True
            break
    return checksum << 32 | int(stopped) << 16 | count


def reduced_program():
    prefix = '@origin = global i8 0\n@output = global [3 x i32] zeroinitializer\n'
    bodies, tables, checkers, calls = [], [], [], []
    scenarios = 0
    for step in (1, 8):
        for offset in (0, 1):
            tag = f"s{step}o{offset}"
            source = reduced_function(step, offset, False)
            projected = parse_module('@origin = external global i8\n' + source)
            assert len(rebase_countdowns(projected, "f")) == 1
            projected_source = re.sub(r'^@origin = external global i8\n', '', printed(projected), flags=re.MULTILINE)
            versions = {"original": source, "projected": projected_source, "negated": reduced_function(step, offset, True)}
            rows = [(seed, fuel, reduced_oracle(seed, step, offset, fuel))
                    for seed in range(256) for fuel in (1, 2, 7, 32, 257)]
            scenarios += len(rows)
            table_type = f"[{len(rows)} x {{i8, i16, i64}}]"
            data = ',\n'.join(f'{{i8, i16, i64}} {{i8 {seed}, i16 {fuel}, i64 {expected}}}' for seed, fuel, expected in rows)
            tables.append(f'@{tag}_cases = constant {table_type} [{data}]\n')
            checks = []
            for version, body in versions.items():
                label = f"{tag}_{version}"
                bodies.append(body.replace('@f(', f'@{label}(', 1))
                checks.append(f'''
 store i32 123, ptr @output
 store i32 -1, ptr %out
 store i32 456, ptr %tail
 %{version} = call i64 @{label}(i8 %seed, i16 %fuel, ptr %out)
 %{version}_eq = icmp eq i64 %{version}, %expected
 %{version}_memory = load i32, ptr %out
 %{version}_m_eq = icmp eq i32 %{version}_memory, %expected_hash
 %{version}_first = load i32, ptr @output
 %{version}_first_ok = icmp eq i32 %{version}_first, 123
 %{version}_last = load i32, ptr %tail
 %{version}_last_ok = icmp eq i32 %{version}_last, 456
 %{version}_origin = load i8, ptr @origin
 %{version}_origin_ok = icmp eq i8 %{version}_origin, %expected_origin
 %{version}_v = and i1 %{version}_eq, %{version}_m_eq
 %{version}_guards = and i1 %{version}_first_ok, %{version}_last_ok
 %{version}_w = and i1 %{version}_v, %{version}_guards
 %{version}_ok = and i1 %{version}_w, %{version}_origin_ok
''')
            checkers.append(f'''
define i1 @{tag}_check() {{
entry:
 %out = getelementptr i32, ptr @output, i64 1
 %tail = getelementptr i32, ptr @output, i64 2
 br label %loop
loop:
 %index = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%ok, %loop]
 %row = getelementptr {table_type}, ptr @{tag}_cases, i64 0, i64 %index
 %seed = load i8, ptr %row
 %fuel_ptr = getelementptr {{i8, i16, i64}}, ptr %row, i64 0, i32 1
 %fuel = load i16, ptr %fuel_ptr
 %expected_ptr = getelementptr {{i8, i16, i64}}, ptr %row, i64 0, i32 2
 %expected = load i64, ptr %expected_ptr
 %hi = lshr i64 %expected, 32
 %expected_hash = trunc i64 %hi to i32
 %expected_origin = add i8 %seed, {offset}
{''.join(checks)}
 %a = and i1 %original_ok, %projected_ok
 %b = and i1 %a, %negated_ok
 %ok = and i1 %all, %b
 %next = add i64 %index, 1
 %done = icmp eq i64 %next, {len(rows)}
 br i1 %done, label %exit, label %loop
exit: ret i1 %ok
}}
''')
            calls.append(f' %r{len(calls)} = call i1 @{tag}_check()')
    tail = '\n'.join(calls) + '\n %a = and i1 %r0, %r1\n %b = and i1 %r2, %r3\n %ok = and i1 %a, %b\n %status = select i1 %ok, i32 0, i32 1\n ret i32 %status\n}\n'
    return prefix + ''.join(tables + bodies + checkers) + 'define i32 @main() {\n' + tail, scenarios


def actual_program(directory):
    functions, groups, hashes = [], {}, {}
    for version, filename in VERSIONS:
        source = (directory / filename).read_text()
        hashes[filename] = hashlib.sha256(source.encode()).hexdigest()
        body, attributes = extract(source, 'main', version, {'gen_random.last', '.str', 'strtol', 'printf'})
        body, count = re.subn(r'call i32 \(ptr, \.\.\.\) @printf\(', 'call i32 @capture(', body)
        if count != 1:
            raise ValueError('unexpected printf interface')
        # Attribute numbering can differ between saved printer versions.
        mapping = {number: str(len(groups) + index) for index, number in enumerate(sorted(attributes))}
        body = re.sub(r' #(\d+)', lambda m: ' #' + mapping[m[1]], body)
        groups.update({mapping[number]: value for number, value in attributes.items()})
        functions.append(body)
    rows = []
    for seed in (0, 42, 139967):
        for requested in [*range(1, 33), 63, 64, 65, 127, 128, 129, 255, 256, 257, 1000, 1001, 4096, 4097, (1 << 32) + 9, -(1 << 32) + 17]:
            state = seed
            for _ in range(requested & 0xFFFFFFFF):
                state = (state * 3877 + 29573) % 139968
            expected = '0x' + struct.pack('>d', (state * 100) / 139968.0).hex().upper()
            rows.append(f'{{i64, i64, i64, double}} {{i64 {requested}, i64 {seed}, i64 {state}, double {expected}}}')
    table_type = f'[{len(rows)} x {{i64, i64, i64, double}}]'
    prefix = f'''
@cases = constant {table_type} [{', '.join(rows)}]
@.str = constant [6 x i8] c"%.9f\\0A\\00"
@text = constant [2 x i8] c"1\\00"
@argv = global [2 x ptr] [ptr null, ptr @text]
@gen_random.last = global i64 42
@requested = global i64 0
@captured = global double 0.0
@printcalls = global i32 0
define i64 @strtol(ptr %s, ptr %e, i32 %base) {{
 %r = load i64, ptr @requested
 ret i64 %r
}}
define i32 @capture(ptr %format, double %value) {{
 store double %value, ptr @captured
 %old = load i32, ptr @printcalls
 %new = add i32 %old, 1
 store i32 %new, ptr @printcalls
 ret i32 0
}}
define i32 @main() {{
entry: br label %loop
loop:
 %index = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%ok, %loop]
 %row = getelementptr {table_type}, ptr @cases, i64 0, i64 %index
 %requested = load i64, ptr %row
 %seed_ptr = getelementptr {{i64, i64, i64, double}}, ptr %row, i64 0, i32 1
 %seed = load i64, ptr %seed_ptr
 %state_ptr = getelementptr {{i64, i64, i64, double}}, ptr %row, i64 0, i32 2
 %expected_state = load i64, ptr %state_ptr
 %value_ptr = getelementptr {{i64, i64, i64, double}}, ptr %row, i64 0, i32 3
 %expected_value = load double, ptr %value_ptr
 store i64 %requested, ptr @requested
'''
    checks = []
    for version, _ in VERSIONS:
        checks.append(f'''
 store i64 %seed, ptr @gen_random.last
 store i32 0, ptr @printcalls
 store double -1.0, ptr @captured
 %{version}_result = call i32 @{version}(i32 2, ptr @argv)
 %{version}_ret_ok = icmp eq i32 %{version}_result, 0
 %{version}_state = load i64, ptr @gen_random.last
 %{version}_state_ok = icmp eq i64 %{version}_state, %expected_state
 %{version}_value = load double, ptr @captured
 %{version}_value_ok = fcmp oeq double %{version}_value, %expected_value
 %{version}_calls = load i32, ptr @printcalls
 %{version}_calls_ok = icmp eq i32 %{version}_calls, 1
 %{version}_a = and i1 %{version}_ret_ok, %{version}_state_ok
 %{version}_b = and i1 %{version}_value_ok, %{version}_calls_ok
 %{version}_ok = and i1 %{version}_a, %{version}_b
''')
    tail = f'''
 %a = and i1 %original_ok, %python_ok
 %b = and i1 %a, %rust_ok
 %ok = and i1 %all, %b
 %next = add i64 %index, 1
 %done = icmp eq i64 %next, {len(rows)}
 br i1 %done, label %exit, label %loop
exit:
 %status = select i1 %ok, i32 0, i32 1
 ret i32 %status
}}
'''
    attrs = '\n'.join(f'attributes #{number} = {{ {value} }}' for number, value in groups.items())
    return ''.join(functions) + prefix + ''.join(checks) + tail + attrs + '\n', len(rows), hashes


def mutate_function(source, name, old, new):
    pattern = r'(^define[^\n]*@' + name + r'\([^\n]*\{\n[\s\S]*?^})'
    match = re.search(pattern, source, re.MULTILINE)
    if match is None or old not in match[0]:
        raise ValueError('negative control did not mutate')
    return source[:match.start()] + match[0].replace(old, new, 1) + source[match.end():]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--comparison-dir', required=True, type=Path)
    parser.add_argument('--output-dir', required=True, type=Path)
    parser.add_argument('--llvm-opt', required=True, type=Path)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--ledger', type=Path, default=Path(__file__).resolve().parent.parent / 'doc/strength_reduction_cases.json')
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    ledger = json.loads(args.ledger.read_text())
    reference = json.loads((args.comparison_dir / 'report.json').read_text())
    if ledger['python_revision'] != reference['python_revision']:
        parser.error('Python reference revision changed')
    case = next(c for c in ledger['cases'] if c['directory'] == 'case-00477')
    saved = args.comparison_dir / case['directory']
    for version in ('python', 'rust'):
        if hashlib.sha256((saved / f'{version}.ll').read_bytes()).hexdigest() != case[f'{version}_sha256']:
            raise ValueError('actual case differs from ledger')
    if unnamed((saved / 'rust-output.ll').read_text()) != (saved / 'rust.ll').read_text():
        raise ValueError('raw native output differs from canonical baseline')
    args.output_dir.mkdir(parents=True, exist_ok=False)
    reduced, scenarios = reduced_program()
    path = args.output_dir / 'reduced.ll'
    path.write_text(reduced)
    run(args.llvm_opt, path, 0)
    for name, old, new in [('wrong-phase', '%zero = icmp eq i8 %next', '%zero = icmp eq i8 %counter'),
                           ('wrong-step', '%next = add i8 %counter, 1', '%next = add i8 %counter, 2'),
                           ('omitted-store', ' store i32 %hash_next, ptr %out', '')]:
        path = args.output_dir / f'reduced-{name}.ll'
        path.write_text(mutate_function(reduced, 's1o0_negated', old, new))
        run(args.llvm_opt, path, 1)
    actual, count, sources = actual_program(saved)
    path = args.output_dir / 'actual-random.ll'
    path.write_text(actual)
    run(args.llvm_opt, path, 0)
    rust_body = re.search(r'^define[^\n]*@rust\([^\n]*\{\n[\s\S]*?^}', actual, re.MULTILINE)[0]
    update = re.search(r'(%[\w.]+) = add i32 (%[\w.]+), 1\n', rust_body)
    store = re.search(r'^\s*store i64 [^\n]+, ptr @gen_random.last[^\n]*', rust_body, re.MULTILINE)
    if update is None or store is None:
        raise ValueError('actual negative control did not identify the recurrence/store')
    for name, old, new in [('wrong-phase', f'icmp eq i32 {update[1]}, 0', f'icmp eq i32 {update[2]}, 0'),
                           ('omitted-store', store[0], '')]:
        path = args.output_dir / f'actual-{name}.ll'
        path.write_text(mutate_function(actual, 'rust', old, new))
        run(args.llvm_opt, path, 1)
    report = {'python_revision': ledger['python_revision'], 'actual_case': case['directory'],
              'reduced_scenarios': scenarios, 'reduced_calls': scenarios * 3,
              'reduced_negative_controls': 3, 'actual_random_scenarios': count,
              'actual_random_calls': count * 3, 'actual_sources': sources,
              'actual_negative_controls': 2,
              'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
