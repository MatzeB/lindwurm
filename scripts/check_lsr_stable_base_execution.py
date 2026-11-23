#!/usr/bin/env python3
"""Execute actual sturm/fillrand/zeromatrix bodies after stable base association."""
import argparse
import json
from pathlib import Path
import re
import struct
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import byte_global, digest, signed  # noqa: E402
from check_lsr_pointer_phase_execution import functions, replace_function, verify_run  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402


def main_loop(count, bodies, before, invoke, after):
    """Run each actual version over the same independently specified records."""
    result = ''
    for label in bodies:
        result += f'''define i1 @run_{label}() {{
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%combined, %loop]
 %row = getelementptr [{count} x %case], ptr @rows, i64 0, i64 %i
{before}
{invoke.replace('$label', label)}
{after}
 %combined = and i1 %all, %ok
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, {count}
 br i1 %done, label %exit, label %loop
exit: ret i1 %combined
}}
'''
    result += 'define i32 @main() {\nentry:\n'
    previous = 'true'
    for label in bodies:
        result += f' %r_{label} = call i1 @run_{label}()\n %all_{label} = and i1 {previous}, %r_{label}\n'
        previous = f'%all_{label}'
    return result + f' %status = select i1 {previous}, i32 0, i32 1\n ret i32 %status\n}}\n'


def field(index, kind, name):
    return f' %{name}_p = getelementptr %case, ptr %row, i32 0, i32 {index}\n %{name} = load {kind}, ptr %{name}_p\n'


def double(value):
    return '0x' + struct.pack('>d', value).hex().upper()


def sturm_cases():
    lengths = (-(1 << 31), -3, -1, 0, 1, 2, 3, 4, 5, 7, 8, 9, 12, 15, 16, 17, 31, 32, 33, 63, 64, 65)
    for n in lengths:
        for x in (0.0, -0.0, 0.5, -2.0, 10.0):
            for pattern in range(6):
                a, b, beta = [], [], []
                for i in range(max(n, 0)):
                    a.append(((-2.0, 3.0)[i % 2], (i * 7 % 11) - 5.0, x, x, (i * 13 % 17) / 4.0, -0.0)[pattern])
                    b.append((0.0, (i % 5) / 4.0, 0.0, (-1.0, 2.0, -3.0)[i % 3], (i % 7) - 3.0, -0.0)[pattern])
                    beta.append((0.0, (i % 5) / 8.0, 0.0, 0.0, (i % 3) / 2.0, -0.0)[pattern])
                yield n, x, a, b, beta
    # No fast-math promises: ordered negativity and unordered nonzero must keep
    # their distinct behavior for NaN, infinity and signed zero.
    for n in (1, 3, 4, 5, 8, 9, 17):
        for special in (float('nan'), float('inf'), -float('inf')):
            yield n, 0.0, [special if i % 3 == 0 else -1.0 for i in range(n)], [1.0] * n, [0.5] * n
            yield n, special, [float(i - 2) for i in range(n)], [-0.0] * n, [0.0] * n


def sturm_program(saved, projected):
    bodies, attrs, hashes = functions(saved, projected, 'sturm', {'llvm.fabs.f64'})
    prefix = '%case = type {i32, double, ptr, ptr, ptr, i32}\ndeclare double @llvm.fabs.f64(double)\n'
    rows = []
    zero_pivots = 0
    for index, (n, x, a, b, beta) in enumerate(sturm_cases()):
        q, expected = 1.0, 0
        for av, bv, betav in zip(a, b, beta, strict=True):
            if q == 0.0:
                zero_pivots += 1
                term = abs(bv) * (1 << 52)
            else:
                term = betav / q
            q = (av - x) - term
            expected += q < 0.0
        for name, values in [('a', a), ('b', b), ('beta', beta)]:
            padded = [37.0, -19.0, *values, 11.0, 13.0, 17.0, 23.0]
            prefix += f'@{name}{index} = private constant [{len(padded)} x double] [' + ','.join('double ' + double(v) for v in padded) + '], align 16\n'
        rows.append(f'%case {{i32 {n}, double {double(x)}, ptr getelementptr (i8, ptr @a{index}, i64 16), '
                    f'ptr getelementptr (i8, ptr @b{index}, i64 16), ptr getelementptr (i8, ptr @beta{index}, i64 16), i32 {expected}}}')
    assert zero_pivots > 0
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ','.join(rows) + ']\n'
    before = ''.join(field(i, kind, name) for i, (kind, name) in enumerate(
        [('i32', 'n'), ('double', 'x'), ('ptr', 'a'), ('ptr', 'b'), ('ptr', 'beta'), ('i32', 'expected')]))
    main = main_loop(len(rows), bodies, before,
                     ' %actual = call i32 @$label(i32 %n, ptr %a, ptr %b, ptr %beta, double %x)',
                     ' %ok = icmp eq i32 %actual, %expected')
    return prefix + ''.join(bodies.values()) + main + attrs, len(rows), hashes, {'zero_pivot_steps': zero_pivots}


def matrix_program(saved, projected):
    bodies, attrs, hashes = functions(saved, projected, 'zeromatrix', {'llvm.memset.p0.i64'})
    # Every row and table guard is real storage. Reverse and shared-row maps
    # exercise loaded pointer identities independently of the byte-index phase.
    stride, size = 384, 40 * 384
    prefix = f'''%case = type {{i32, i32, i64, i64, i64}}
@data = global [{size} x i8] zeroinitializer, align 16
@table = global [40 x ptr] zeroinitializer, align 16
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
define ptr @physical(i64 %index, i64 %mode) {{
 %guard = icmp ult i64 %index, 2
 %logical = sub i64 %index, 2
 %reverse = sub i64 37, %logical
 %shared = and i64 %logical, 1
 %is_reverse = icmp eq i64 %mode, 1
 %is_shared = icmp eq i64 %mode, 2
 %ordinary = select i1 %is_reverse, i64 %reverse, i64 %logical
 %chosen = select i1 %is_shared, i64 %shared, i64 %ordinary
 %guard_row = add i64 %index, 38
 %row = select i1 %guard, i64 %guard_row, i64 %chosen
 %offset = mul i64 %row, {stride}
 %inside = add i64 %offset, 16
 %ptr = getelementptr i8, ptr @data, i64 %inside
 ret ptr %ptr
}}
define i8 @pattern(i64 %i, i64 %seed) {{
 %m = mul i64 %i, 37
 %s = add i64 %m, %seed
 %r = urem i64 %s, 255
 %v = add i64 %r, 1
 %byte = trunc i64 %v to i8
 ret i8 %byte
}}
define void @setup(i64 %seed, i64 %mode) {{
entry: br label %bytes
bytes:
 %i = phi i64 [0, %entry], [%next, %bytes]
 %byte = call i8 @pattern(i64 %i, i64 %seed)
 %p = getelementptr i8, ptr @data, i64 %i
 store i8 %byte, ptr %p
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, {size}
 br i1 %done, label %tables, label %bytes
tables:
 %j = phi i64 [0, %bytes], [%jn, %tables]
 %value = call ptr @physical(i64 %j, i64 %mode)
 %slot = getelementptr ptr, ptr @table, i64 %j
 store ptr %value, ptr %slot
 %jn = add i64 %j, 1
 %jd = icmp eq i64 %jn, 40
 br i1 %jd, label %exit, label %tables
exit: ret void
}}
define i1 @check(i64 %mask, i64 %width, i64 %seed, i64 %mode) {{
entry: br label %bytes
bytes:
 %i = phi i64 [0, %entry], [%next, %bytes]
 %all = phi i1 [true, %entry], [%ok, %bytes]
 %row = udiv i64 %i, {stride}
 %column = urem i64 %i, {stride}
 %inside = sub i64 %column, 16
 %shifted = lshr i64 %mask, %row
 %bit = trunc i64 %shifted to i1
 %in_width = icmp ult i64 %inside, %width
 %zero = and i1 %bit, %in_width
 %pattern = call i8 @pattern(i64 %i, i64 %seed)
 %expected = select i1 %zero, i8 0, i8 %pattern
 %ptr = getelementptr i8, ptr @data, i64 %i
 %actual = load i8, ptr %ptr
 %equal = icmp eq i8 %actual, %expected
 %ok = and i1 %all, %equal
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, {size}
 br i1 %done, label %tables, label %bytes
tables:
 %j = phi i64 [0, %bytes], [%jn, %tables]
 %previous = phi i1 [%ok, %bytes], [%combined, %tables]
 %value = call ptr @physical(i64 %j, i64 %mode)
 %slot = getelementptr ptr, ptr @table, i64 %j
 %loaded = load ptr, ptr %slot
 %eq = icmp eq ptr %loaded, %value
 %combined = and i1 %previous, %eq
 %jn = add i64 %j, 1
 %jd = icmp eq i64 %jn, 40
 br i1 %jd, label %exit, label %tables
exit: ret i1 %combined
}}
'''
    rows = []
    for nr in (-(1 << 31), -1, 0, 1, 2, 7, 8, 9, 15, 16, 17, 31, 32, 33):
        for nc in (-(1 << 31), -1, 0, 1, 2, 7, 8, 31, 32, 33, 65):
            for mode in range(3):
                for seed in (0, 127):
                    touched = {(i if mode == 0 else 37 - i if mode == 1 else i % 2)
                               for i in range(max(nr, 0))} if nc > 0 else set()
                    mask = sum(1 << i for i in touched)
                    rows.append(f'%case {{i32 {nr}, i32 {nc}, i64 {mask}, i64 {mode}, i64 {seed}}}')
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ','.join(rows) + ']\n'
    before = ''.join(field(i, kind, name) for i, (kind, name) in enumerate(
        [('i32', 'nr'), ('i32', 'nc'), ('i64', 'mask'), ('i64', 'mode'), ('i64', 'seed')]))
    before += ' call void @setup(i64 %seed, i64 %mode)\n %input = getelementptr ptr, ptr @table, i64 2'
    after = ''' %positive = icmp sgt i32 %nc, 0
 %wide = zext i32 %nc to i64
 %bytes = shl i64 %wide, 2
 %width = select i1 %positive, i64 %bytes, i64 0
 %ok = call i1 @check(i64 %mask, i64 %width, i64 %seed, i64 %mode)'''
    main = main_loop(len(rows), bodies, before, ' call void @$label(i32 %nr, i32 %nc, ptr %input)', after)
    return prefix + ''.join(bodies.values()) + main + attrs, len(rows), hashes, {'checked_bytes_per_call': size, 'checked_table_pointers': 40}


def fill_sessions(storage):
    seeds = [(0, 0), (1, 1), (65535, 65535), (0x12345678, 0x9ABCDEF0), ((1 << 64) - 1, 1 << 63)]
    for a, b in seeds:
        for initialized in (False, True):
            for count in range(5):
                if storage == 8:
                    sequences = [(-3, 0, 1, 2, 3, 4, 5, 7), (8, 9, 15, 16, 17, 31, 32, 33), (63, 64, 65, 0, -1, 2)]
                else:
                    remaining = 4 - count
                    sequences = [(-3, 0, *([1] * remaining), -1), (remaining, 0, -1), (remaining // 2, remaining - remaining // 2)]
                for sequence in sequences:
                    yield (a, b, count, initialized, bytes((i * 37 + count + 17) & 255 for i in range(storage))), sequence


def random_step(state, n):
    a, b, count, initialized, data = state
    if not initialized:
        a, b, initialized = 60147, 13822, True
    output = bytearray()
    for _ in range(max(n, 0)):
        if count == 4:
            a = 36969 * (a & 65535) + (a >> 16)
            b = 18000 * (b & 65535) + (b >> 16)
            value = ((a << 16) + b) & ((1 << 64) - 1)
            assert len(data) == 8, 'original four-byte global cannot hold a regenerated i64'
            data = value.to_bytes(8, 'little')
            count = 0
        output.append(data[count])
        count += 1
    return (a, b, count, initialized, data), output


def fill_program(saved, projected, storage):
    deps = {'fillrand.a.0', 'fillrand.a.1', 'fillrand.count', 'fillrand.mt', 'fillrand.r'}
    bodies, attrs, hashes = functions(saved, projected, 'fillrand', deps)
    prefix = f'''target datalayout = "e-p:64:64:64:64"
%state = type {{i64, i64, i64, i1, ptr}}
%case = type {{ptr, ptr, ptr, i32, i64, ptr}}
@fillrand.a.0 = global i64 0, align 16
@fillrand.a.1 = global i64 0, align 8
@fillrand.count = global i64 4, align 8
@fillrand.mt = global i1 false, align 8
@fillrand.r = global [{storage} x i8] zeroinitializer, align 8
@destination = global [160 x i8] zeroinitializer, align 16
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
define i32 @compare_bytes(ptr %a, ptr %b, i64 %n) {{
entry:
 %empty = icmp eq i64 %n, 0
 br i1 %empty, label %equal, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %advance]
 %ap = getelementptr i8, ptr %a, i64 %i
 %bp = getelementptr i8, ptr %b, i64 %i
 %av = load i8, ptr %ap
 %bv = load i8, ptr %bp
 %same = icmp eq i8 %av, %bv
 br i1 %same, label %advance, label %different
advance:
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %n
 br i1 %done, label %equal, label %loop
equal: ret i32 0
different: ret i32 1
}}
define void @setup(ptr %row) {{
entry:
 %state = load ptr, ptr %row
 %has_state = icmp ne ptr %state, null
 br i1 %has_state, label %reset, label %buffer
reset:
'''
    for index, name, kind, align in [(0, 'a.0', 'i64', 16), (1, 'a.1', 'i64', 8), (2, 'count', 'i64', 8), (3, 'mt', 'i1', 8)]:
        prefix += f' %s{index} = getelementptr %state, ptr %state, i32 0, i32 {index}\n %v{index} = load {kind}, ptr %s{index}\n store {kind} %v{index}, ptr @fillrand.{name}, align {align}\n'
    prefix += f''' %rp = getelementptr %state, ptr %state, i32 0, i32 4
 %r = load ptr, ptr %rp
 call void @llvm.memcpy.p0.p0.i64(ptr @fillrand.r, ptr %r, i64 {storage}, i1 false)
 br label %buffer
buffer:
 %bp = getelementptr %case, ptr %row, i32 0, i32 5
 %initial = load ptr, ptr %bp
 call void @llvm.memcpy.p0.p0.i64(ptr @destination, ptr %initial, i64 160, i1 false)
 ret void
}}
define i1 @check(ptr %row) {{
 %ep = getelementptr %case, ptr %row, i32 0, i32 1
 %expected = load ptr, ptr %ep
'''
    previous = 'true'
    for index, name, kind, align in [(0, 'a.0', 'i64', 16), (1, 'a.1', 'i64', 8), (2, 'count', 'i64', 8), (3, 'mt', 'i1', 8)]:
        prefix += f' %p{index} = getelementptr %state, ptr %expected, i32 0, i32 {index}\n %e{index} = load {kind}, ptr %p{index}\n %a{index} = load {kind}, ptr @fillrand.{name}, align {align}\n %eq{index} = icmp eq {kind} %a{index}, %e{index}\n %all{index} = and i1 {previous}, %eq{index}\n'
        previous = f'%all{index}'
    prefix += f''' %rp = getelementptr %state, ptr %expected, i32 0, i32 4
 %r = load ptr, ptr %rp
 %rc = call i32 @compare_bytes(ptr @fillrand.r, ptr %r, i64 {storage})
 %req = icmp eq i32 %rc, 0
 %dp = getelementptr %case, ptr %row, i32 0, i32 2
 %d = load ptr, ptr %dp
 %dc = call i32 @compare_bytes(ptr @destination, ptr %d, i64 160)
 %deq = icmp eq i32 %dc, 0
 %both = and i1 %req, %deq
 %ok = and i1 {previous}, %both
 ret i1 %ok
}}
'''
    rows = []

    def save_state(name, state):
        a, b, count, initialized, data = state
        return (byte_global(name + '_bytes', data)
                + f'@{name} = private constant %state {{i64 {signed(a, 64)}, i64 {signed(b, 64)}, i64 {count}, i1 {str(initialized).lower()}, ptr @{name}_bytes}}\n')

    sessions = 0
    for si, (state, sequence) in enumerate(fill_sessions(storage)):
        sessions += 1
        prefix += save_state(f'initial{si}', state)
        for turn, n in enumerate(sequence):
            state, output = random_step(state, n)
            i = len(rows)
            start = 16 + (si + turn) % 8
            initial = bytes((j * 17 + si) % 255 + 1 for j in range(160))
            expected = bytearray(initial)
            expected[start:start + len(output)] = output
            prefix += save_state(f'expected{i}', state)
            prefix += byte_global(f'dest{i}', bytes(expected)) + byte_global(f'buffer{i}', initial)
            rows.append('%case {ptr ' + (f'@initial{si}' if turn == 0 else 'null')
                        + f', ptr @expected{i}, ptr @dest{i}, i32 {n}, i64 {start}, ptr @buffer{i}}}')
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ','.join(rows) + ']\n'
    before = ' call void @setup(ptr %row)\n' + field(3, 'i32', 'n') + field(4, 'i64', 'start')
    before += ' %input = getelementptr i8, ptr @destination, i64 %start'
    main = main_loop(len(rows), bodies, before, ' call void @$label(ptr %input, i32 %n)', ' %ok = call i1 @check(ptr %row)')
    return prefix + ''.join(bodies.values()) + main + attrs, len(rows), hashes, {'storage_bytes': storage, 'sessions': sessions, 'checked_destination_bytes': 160}


def wrong_sturm_base(body):
    return re.sub(r'(getelementptr[^\n]*, ptr )%1(,)', r'\g<1>%2\2', body, count=1)


def zero_result(body):
    return re.sub(r'ret i32 %[^\s]+', 'ret i32 0', body, count=1)


def omitted_output(body):
    return re.sub(r'(?m)^[ \t]*store i8 %[^\n]+\n', '', body, count=1)


def wrong_random_multiplier(body):
    return body.replace(', 36969', ', 36968', 1)


def omitted_memset(body):
    return re.sub(r'(?m)^[ \t]*tail call void @llvm.memset.p0.i64\([^\n]+\n', '', body, count=1)


def repeated_row(body):
    return re.sub(r'(getelementptr[^\n]*, i64 )56\b', r'\g<1>48', body, count=1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('comparison-dir', 'projected-dir', 'output-dir', 'llvm-opt'):
        parser.add_argument('--' + option, type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    proof = json.loads((args.projected_dir / 'report.json').read_text())
    baseline = json.loads((args.comparison_dir / 'report.json').read_text())
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    if revision != proof['python_revision'] or revision != baseline['python_revision']:
        parser.error('Python reference changed')
    args.output_dir.mkdir(parents=True, exist_ok=False)
    rows = []
    cases = [
        ('case-00159', 'sturm', 'sturm', sturm_program, [('wrong-base', wrong_sturm_base), ('zero-result', zero_result)]),
        ('case-00203', 'fillrand', 'fillrand-original-storage', lambda s, p: fill_program(s, p, 4), [('omitted-output', omitted_output)]),
        ('case-00203', 'fillrand', 'fillrand-wide-storage', lambda s, p: fill_program(s, p, 8), [('omitted-output', omitted_output), ('wrong-multiplier', wrong_random_multiplier)]),
        ('case-00475', 'zeromatrix', 'zeromatrix', matrix_program, [('omitted-clear', omitted_memset), ('repeated-row', repeated_row)]),
    ]
    for identity, name, label, factory, controls in cases:
        evidence = next(c for c in proof['cases'] if c['directory'] == identity)
        assert evidence['function'] == name and evidence['graph_matches'] and evidence['llvm_verified']
        assert not evidence['baseline_output_superseded']
        saved, projected = args.comparison_dir / identity, args.projected_dir / identity
        assert digest(saved / 'input.ll') == evidence['input_sha256']
        for version in ('python', 'rust'):
            assert digest(saved / f'{version}.ll') == evidence['source_sha256'][version]
            assert digest(projected / f'{version}-projected.ll') == evidence['projection_sha256'][version]
        assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
        source, count, hashes, scope = factory(saved, projected)
        path = args.output_dir / f'{label}.ll'
        path.write_text(source)
        result = verify_run(args.llvm_opt, path)
        if result.returncode:
            raise ValueError(f'{label} oracle failed: {result.returncode}: {result.stderr[:300]}')
        for version in ('rust', 'python_projected'):
            for kind, mutate in controls:
                path = args.output_dir / f'{label}-{version}-{kind}.ll'
                path.write_text(replace_function(source, version, mutate))
                if verify_run(args.llvm_opt, path).returncode != 1:
                    raise ValueError('defined control did not fail its intended oracle')
        rows.append({'directory': identity, 'function': name, 'label': label, 'scenarios': count, 'calls': count * 5,
                     'negative_controls': len(controls) * 2, 'source_sha256': hashes, 'scope': scope})
        print(label, count * 5, 'actual/source/projected calls;', len(controls) * 2, 'defined controls pass', flush=True)
    report = {'python_revision': revision, 'cases': rows,
              'scope': 'Actual five bodies. Sturm ordered-negative counts and zero-pivot/NaN/Inf paths; matrix entire storage/table/alias footprint. Fillrand all state and bytes across sequential calls: four-byte original storage only on defined non-regenerating paths, eight-byte controlled backing for regeneration. The input LP64 eight-byte store into a four-byte global is a corpus defect, not a Python/Rust pass difference.',
              'artifacts': {p.name: digest(p) for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')


if __name__ == '__main__':
    main()
