#!/usr/bin/env python3
"""Execute actual board output and allocation functions plus the phase lemmas."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from check_lsr_pointer_differences import extract  # noqa: E402
from check_lsr_pointer_phases import LOAD_PHASE  # noqa: E402
from lsr_pointer_formulas import move_initial_byte_offset_to_load  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

VERSIONS = [('original', 'input.ll'), ('python', 'python.ll'), ('rust', 'rust-output.ll')]


def current_sources(saved, projected, evidence):
    """Select replay snapshots while binding unchanged input/reference files."""
    if evidence.get('current_outputs_saved'):
        for filename in ('input.ll', 'python.ll'):
            assert (saved / filename).read_bytes() == (projected / filename).read_bytes()
        assert hashlib.sha256((projected / 'rust-output.ll').read_bytes()).hexdigest() == evidence['rust_replay']['rust_output_sha256']
        return projected
    return saved


def verify_run(opt, path):
    result = subprocess.run([str(opt), '-passes=verify', '-disable-output', str(path)], capture_output=True, timeout=30, check=True)
    path.with_suffix('.verify.stderr').write_bytes(result.stderr)
    result = subprocess.run([str(opt.with_name('lli')), str(path)], capture_output=True, timeout=60, check=False)
    path.with_suffix('.stdout').write_bytes(result.stdout)
    path.with_suffix('.stderr').write_bytes(result.stderr)
    return result


def functions(directory, projected, name, dependencies):
    bodies, groups, hashes = {}, {}, {}
    sources = [(label, (directory / filename).read_text()) for label, filename in VERSIONS]
    sources += [(f'{label}_projected', (projected / f'{label}-projected.ll').read_text()) for label in ('python', 'rust')]
    for label, source in sources:
        body, attrs = extract(source, name, label, dependencies)
        mapping = {number: str(len(groups) + i) for i, number in enumerate(sorted(attrs))}
        body = re.sub(r' #(\d+)', lambda m: ' #' + mapping[m[1]], body)
        groups.update({mapping[number]: value for number, value in attrs.items()})
        bodies[label] = body
        hashes[label] = hashlib.sha256(source.encode()).hexdigest()
    attrs = '\n'.join(f'attributes #{n} = {{ {v} }}' for n, v in groups.items())
    return bodies, attrs + '\n', hashes


def replace_function(source, name, mutate):
    match = re.search(r'^define[^\n]*@' + name + r'\([^\n]*\{\n[\s\S]*?^}', source, re.MULTILINE)
    if match is None:
        raise ValueError('missing negative-control function')
    body = mutate(match[0])
    if body == match[0]:
        raise ValueError('negative control did not mutate')
    return source[:match.start()] + body + source[match.end():]


def board_scenarios():
    colors = [(0, 0), (1, 1), (1, 2), (2, 1), (2, 2), (3, 3), (-1, 2), (2, -1)]
    counters = [0, -1, 1, -(1 << 31), (1 << 31) - 1]
    return [(seed, a, b, counters[i % 5], counters[(i + 2) % 5])
            for seed in (0, 1, 17, 255, 256, 257, 258, 511)
            for i, (a, b) in enumerate(colors)]


def board_program(directory, projected):
    source = (directory / 'input.ll').read_text()
    globals_ir = '\n'.join(line for line in source.splitlines() if line.startswith('@')) + '\n'
    globals_ir, count = re.subn(r'^@p = external[^\n]*$', '@p = global [19 x [19 x i8]] zeroinitializer, align 16', globals_ir, flags=re.MULTILINE)
    if count != 1:
        raise ValueError('unexpected board global')
    for name in ('umove', 'mymove', 'mk', 'uk'):
        globals_ir, count = re.subn(r'^@' + name + r' = external[^\n]*$', f'@{name} = global i32 0', globals_ir, flags=re.MULTILINE)
        if count != 1:
            raise ValueError('unexpected color/capture global')
    deps = set(re.findall(r'^@([\w.]+)', globals_ir, re.MULTILINE)) | {'puts', 'printf', 'putchar'}
    bodies, attrs, hashes = functions(directory, projected, 'showboard', deps)
    prefix = globals_ir + '''
@phase_marker = private constant [10 x i8] c"LSR_PHASE\\00"
declare i32 @puts(ptr)
declare i32 @printf(ptr, ...)
declare i32 @putchar(i32)
define void @fill(i64 %seed) {
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %scaled = mul i64 %i, 37
 %pattern = add i64 %scaled, %seed
 %constant = sub i64 %seed, 256
 %use_constant = icmp uge i64 %seed, 256
 %raw = select i1 %use_constant, i64 %constant, i64 %pattern
 %byte = trunc i64 %raw to i8
 %p = getelementptr i8, ptr @p, i64 %i
 store i8 %byte, ptr %p
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 361
 br i1 %done, label %exit, label %loop
exit: ret void
}
define i1 @unchanged(i64 %seed, i32 %a, i32 %b, i32 %c, i32 %d) {
entry:
 %x0 = load i32, ptr @umove
 %x1 = load i32, ptr @mymove
 %x2 = load i32, ptr @mk
 %x3 = load i32, ptr @uk
 %c0 = icmp eq i32 %x0, %a
 %c1 = icmp eq i32 %x1, %b
 %c2 = icmp eq i32 %x2, %c
 %c3 = icmp eq i32 %x3, %d
 %a0 = and i1 %c0, %c1
 %a1 = and i1 %c2, %c3
 %globals = and i1 %a0, %a1
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [%globals, %entry], [%ok, %loop]
 %scaled = mul i64 %i, 37
 %pattern = add i64 %scaled, %seed
 %constant = sub i64 %seed, 256
 %use_constant = icmp uge i64 %seed, 256
 %raw = select i1 %use_constant, i64 %constant, i64 %pattern
 %expected = trunc i64 %raw to i8
 %p = getelementptr i8, ptr @p, i64 %i
 %actual = load i8, ptr %p
 %eq = icmp eq i8 %actual, %expected
 %ok = and i1 %all, %eq
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 361
 br i1 %done, label %exit, label %loop
exit: ret i1 %ok
}
'''
    tail = ['define i32 @main() {', 'entry:']
    calls = 0
    for seed, a, b, c, d in board_scenarios():
        for label in bodies:
            tail += [f' call void @fill(i64 {seed})', f' store i32 {a}, ptr @umove',
                     f' store i32 {b}, ptr @mymove', f' store i32 {c}, ptr @mk', f' store i32 {d}, ptr @uk',
                     f' %marker{calls} = call i32 @puts(ptr @phase_marker)', f' call void @{label}()',
                     f' %ok{calls} = call i1 @unchanged(i64 {seed}, i32 {a}, i32 {b}, i32 {c}, i32 {d})',
                     f' %all{calls} = and i1 {"true" if calls == 0 else f"%all{calls-1}"}, %ok{calls}']
            calls += 1
    tail += [f' %status = select i1 %all{calls-1}, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(tail) + '\n' + attrs, hashes, calls


def board_oracle(stdout, versions):
    marker = b'LSR_PHASE\n'
    pieces = stdout.split(marker)
    if pieces[0] or len(pieces) != 1 + len(board_scenarios()) * versions:
        return False
    for i, (seed, _, _, mk, uk) in enumerate(board_scenarios()):
        texts = pieces[1 + i * versions:1 + (i + 1) * versions]
        if any(text != texts[0] for text in texts):
            return False
        lines = texts[0].decode('ascii').splitlines()
        if lines[0] != '   A B C D E F G H J K L M N O P Q R S T':
            return False
        rows = [line for line in lines if re.match(r'^(?: [1-9]|1[0-9]) ', line)]
        if len(rows) != 19:
            return False
        for row, line in enumerate(rows):
            expected = f'{19-row:2d}'
            for col in range(19):
                value = (seed - 256) if seed >= 256 else ((19 * row + col) * 37 + seed) & 255
                glyph = 'O' if value == 1 else ('X' if value else ('+' if row in (3, 9, 15) and col in (3, 9, 15) else '-'))
                expected += ' ' + glyph
            if line[:40] != expected:
                return False
        if f'You have captured {mk} pieces' not in texts[0].decode() or f'I have captured {uk} pieces' not in texts[0].decode():
            return False
    return True


def backward_program():
    source = LOAD_PHASE.replace(' %i = phi', ' %hash = phi i64 [0, %entry], [%sum, %loop]\n %i = phi').replace(
        ' %next = getelementptr', ' %mixed = mul i64 %hash, 131\n %sum = add i64 %mixed, %v\n %next = getelementptr').replace('ret i64 %v', 'ret i64 %sum')
    projected = parse_module(source)
    assert move_initial_byte_offset_to_load(projected, 'f') == 1
    original, _ = extract(source, 'f', 'original', set())
    rewritten, _ = extract(printed(projected), 'f', 'projected', set())
    prefix = '''
@buffer = global [128 x i64] zeroinitializer
define void @fill(i64 %seed) {
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %scaled = mul i64 %i, 37
 %value = add i64 %scaled, %seed
 %p = getelementptr i64, ptr @buffer, i64 %i
 store i64 %value, ptr %p
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 128
 br i1 %done, label %exit, label %loop
exit: ret void
}
'''
    tail, count = ['define i32 @main(){', 'entry:'], 0
    for seed in (0, 17, 255):
        for trips in (1, 2, 3, 5, 16):
            for base, index in [(0, trips), (1, trips * 2 + 1), (7, 64), (32, -1), (64, -7)]:
                checksum = 0
                for turn in range(trips):
                    checksum = (checksum * 131 + (base + index - 1 - turn) * 37 + seed) & ((1 << 64) - 1)
                expected = (checksum + (1 << 63)) % (1 << 64) - (1 << 63)
                tail += [f' call void @fill(i64 {seed})', f' %base{count} = getelementptr i64, ptr @buffer, i64 {base}']
                for label in ('original', 'projected'):
                    tail += [f' %{label}{count} = call i64 @{label}(ptr %base{count}, i64 {index * 8}, i64 {trips})',
                             f' %{label}_ok{count} = icmp eq i64 %{label}{count}, {expected}']
                tail += [f' %ok{count} = and i1 %original_ok{count}, %projected_ok{count}',
                         f' %all{count} = and i1 {"true" if count == 0 else f"%all{count-1}"}, %ok{count}']
                count += 1
    tail += [f' %status = select i1 %all{count-1}, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + original + rewritten + '\n'.join(tail) + '\n', count * 2


def allocation_program(directory, projected):
    bodies, attrs, hashes = functions(directory, projected, 'new_Array2D_double', {'malloc', 'free'})
    bodies = {label: body.replace('@malloc(', '@tracked_malloc(').replace('@free(', '@tracked_free(')
              for label, body in bodies.items()}
    prefix = r"""
@alloc_calls = global i64 0
@free_calls = global i64 0
@size_hash = global i64 0
@fail_at = global i64 -1
declare ptr @malloc(i64)
declare void @free(ptr)
declare void @abort() noreturn
define ptr @tracked_malloc(i64 %size) {
entry:
 %index = load i64, ptr @alloc_calls
 %next = add i64 %index, 1
 store i64 %next, ptr @alloc_calls
 %old = load i64, ptr @size_hash
 %mix = mul i64 %old, 131
 %hash = add i64 %mix, %size
 store i64 %hash, ptr @size_hash
 %fail = load i64, ptr @fail_at
 %stop = icmp eq i64 %index, %fail
 br i1 %stop, label %failure, label %allocate
failure: ret ptr null
allocate:
 %p = call ptr @malloc(i64 %size)
 %null = icmp eq ptr %p, null
 br i1 %null, label %oom, label %success
oom:
 call void @abort()
 unreachable
success: ret ptr %p
}
define void @tracked_free(ptr %p) {
 %old = load i64, ptr @free_calls
 %new = add i64 %old, 1
 store i64 %new, ptr @free_calls
 call void @free(ptr %p)
 ret void
}
define i1 @exercise(ptr %fn, i32 %rows, i32 %cols, i64 %fail, i64 %calls, i64 %hash) {
entry:
 store i64 0, ptr @alloc_calls
 store i64 0, ptr @free_calls
 store i64 0, ptr @size_hash
 store i64 %fail, ptr @fail_at
 %result = call ptr %fn(i32 %rows, i32 %cols)
 %c = load i64, ptr @alloc_calls
 %h = load i64, ptr @size_hash
 %f = load i64, ptr @free_calls
 %expect_live = icmp eq i64 %fail, -1
 %expect_free = icmp sge i64 %fail, 3
 %free_number = zext i1 %expect_free to i64
 %calls_ok = icmp eq i64 %c, %calls
 %hash_ok = icmp eq i64 %h, %hash
 %free_ok = icmp eq i64 %f, %free_number
 %a = and i1 %calls_ok, %hash_ok
 %trace_ok = and i1 %a, %free_ok
 %null = icmp eq ptr %result, null
 br i1 %expect_live, label %live, label %failed
failed:
 %failed_ok = and i1 %trace_ok, %null
 ret i1 %failed_ok
live: br i1 %null, label %bad, label %setup
setup:
 %n = zext i32 %rows to i64
 %m = zext i32 %cols to i64
 %cells = mul i64 %n, %m
 br label %fill
fill:
 %i = phi i64 [0, %setup], [%next, %fill_value]
 %row = udiv i64 %i, %m
 %col = urem i64 %i, %m
 %slot = getelementptr ptr, ptr %result, i64 %row
 %p = load ptr, ptr %slot
 %row_null = icmp eq ptr %p, null
 br i1 %row_null, label %bad, label %fill_value
fill_value:
 %scaled = mul i64 %row, 256
 %marker = add i64 %scaled, %col
 %fp = uitofp i64 %marker to double
 %address = getelementptr double, ptr %p, i64 %col
 store double %fp, ptr %address
 %next = add i64 %i, 1
 %filled = icmp eq i64 %next, %cells
 br i1 %filled, label %read_entry, label %fill
read_entry: br label %read
read:
 %ri = phi i64 [0, %read_entry], [%rn, %read]
 %all = phi i1 [%trace_ok, %read_entry], [%ok, %read]
 %rr = udiv i64 %ri, %m
 %rc = urem i64 %ri, %m
 %rs = getelementptr ptr, ptr %result, i64 %rr
 %rp = load ptr, ptr %rs
 %ra = getelementptr double, ptr %rp, i64 %rc
 %actual = load double, ptr %ra
 %rscaled = mul i64 %rr, 256
 %rm = add i64 %rscaled, %rc
 %expected = uitofp i64 %rm to double
 %same = fcmp oeq double %actual, %expected
 %ok = and i1 %all, %same
 %rn = add i64 %ri, 1
 %done = icmp eq i64 %rn, %cells
 br i1 %done, label %free_entry, label %read
free_entry: br label %release
release:
 %fi = phi i64 [0, %free_entry], [%fnxt, %release]
 %fs = getelementptr ptr, ptr %result, i64 %fi
 %fpointer = load ptr, ptr %fs
 call void @free(ptr %fpointer)
 %fnxt = add i64 %fi, 1
 %freed = icmp eq i64 %fnxt, %n
 br i1 %freed, label %exit, label %release
exit:
 call void @free(ptr %result)
 ret i1 %ok
bad: ret i1 false
}
"""
    rows = [(n, m, -1) for n in range(1, 9) for m in range(1, 6)]
    rows += [(n, 3, 0) for n in range(1, 9)]
    # Failure at row 0/1 enters an unbounded out-of-bounds cleanup in the input
    # itself. Exercise its defined failure paths at row 2 or later instead.
    rows += [(n, 2, fail) for n in range(3, 9) for fail in range(3, n + 1)]
    tail, count = ['define i32 @main(){', 'entry:'], 0
    for n, m, fail in rows:
        calls = n + 1 if fail < 0 else fail + 1
        checksum = 0
        for size in [n * 8, *([m * 8] * (calls - 1))]:
            checksum = (checksum * 131 + size) & ((1 << 64) - 1)
        checksum = (checksum + (1 << 63)) % (1 << 64) - (1 << 63)
        for label in bodies:
            tail += [f' %ok{count} = call i1 @exercise(ptr @{label}, i32 {n}, i32 {m}, i64 {fail}, i64 {calls}, i64 {checksum})',
                     f' %all{count} = and i1 {"true" if count == 0 else f"%all{count-1}"}, %ok{count}']
            count += 1
    tail += [f' %status = select i1 %all{count-1}, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(tail) + '\n' + attrs, hashes, count


def fixed_trip_program():
    from lsr_fixed_trip_tests import normalize_fixed_trip_tests

    bodies, calls = [], []
    rows = [((seed * 257 + 32760 + 32768) % 65536 - 32768, n, False)
            for seed in range(256) for n in (3, 5)]
    rows += [(32767, 1, False), (-32768, 256, False), (32767, 3, True)]
    count = 0
    for i, (start, trips, not_equal) in enumerate(rows):
        bound = (start + 19 * trips + 32768) % 65536 - 32768
        pred, yes, no = ('ne', 'loop', 'exit') if not_equal else ('eq', 'exit', 'loop')
        source = f"""
define i32 @f(i16 %fuel) {{
entry: br label %loop
loop:
 %a = phi i8 [19, %entry], [%anext, %body]
 %b = phi i16 [{start}, %entry], [%bnext, %body]
 %iteration = phi i16 [0, %entry], [%count, %body]
 %count = add i16 %iteration, 1
 %early = icmp eq i16 %count, %fuel
 br i1 %early, label %exit, label %body
body:
 %anext = add i8 %a, -1
 %bnext = add i16 %b, 19
 %done = icmp {pred} i16 %bnext, {bound}
 br i1 %done, label %{yes}, label %{no}
exit:
 %stopped = phi i1 [false, %loop], [true, %body]
 %n = zext i16 %count to i32
 %s = zext i1 %stopped to i32
 %flag = shl i32 %s, 16
 %display = zext i8 %a to i32
 %top = shl i32 %display, 24
 %low = or i32 %n, %flag
 %result = or i32 %low, %top
 ret i32 %result
}}
"""
        projected = parse_module(source)
        changes = normalize_fixed_trip_tests(projected, 'f')
        assert len(changes) == 1 and changes[0]['trips'] == trips
        bodies += [source.replace('@f(', f'@fixed_o{i}(', 1), printed(projected).replace('@f(', f'@fixed_n{i}(', 1)]
        for fuel in (1, 2, 3, 5, 257):
            length = min(fuel, trips)
            expected = length | (int(fuel > trips) << 16) | (((19 - length + 1) & 255) << 24)
            expected = (expected + (1 << 31)) % (1 << 32) - (1 << 31)
            for label in (f'fixed_o{i}', f'fixed_n{i}'):
                calls += [f' %v{count} = call i32 @{label}(i16 {fuel})',
                          f' %ok{count} = icmp eq i32 %v{count}, {expected}',
                          f' %all{count} = and i1 {"true" if count == 0 else f"%all{count-1}"}, %ok{count}']
                count += 1
    main = ['define i32 @main(){', 'entry:', *calls,
            f' %status = select i1 %all{count-1}, i32 0, i32 1', ' ret i32 %status', '}']
    return ''.join(bodies) + '\n'.join(main) + '\n', count


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--comparison-dir', type=Path, required=True)
    parser.add_argument('--projected-dir', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    args.output_dir.mkdir(parents=True, exist_ok=False)
    proof = json.loads((args.projected_dir / 'report.json').read_text())
    sources = {}
    for case in proof['cases']:
        projected = args.projected_dir / case['directory']
        saved = current_sources(args.comparison_dir / case['directory'], projected, case)
        sources[case['directory']] = saved
        assert hashlib.sha256((saved / 'input.ll').read_bytes()).hexdigest() == case['input_sha256']
        for label, expected in case['source_sha256'].items():
            if hashlib.sha256((saved / f'{label}.ll').read_bytes()).hexdigest() != expected:
                raise ValueError('saved output changed')
        if unnamed((saved / 'rust-output.ll').read_text()) != (saved / 'rust.ll').read_text():
            raise ValueError('raw Rust output changed')
        for label, expected in case['projection_sha256'].items():
            if hashlib.sha256((args.projected_dir / case['directory'] / f'{label}-projected.ll').read_bytes()).hexdigest() != expected:
                raise ValueError('projected output changed')
    board, hashes, calls = board_program(sources['case-00291'], args.projected_dir / 'case-00291')
    path = args.output_dir / 'showboard.ll'
    path.write_text(board)
    result = verify_run(args.llvm_opt, path)
    if result.returncode or not board_oracle(result.stdout, 5):
        raise ValueError(f'actual board oracle failed: exit {result.returncode}; {result.stderr.decode()[:500]}')
    print('showboard:', calls, 'actual/source/projected calls pass the cell, capture-text, byte-output and global-state oracles', flush=True)
    for label, pattern, replacement in [
        ('wrong-address', r'(getelementptr i8, ptr %[\w.]+, i64 )57\b', r'\g<1>58'),
        ('wrong-trip', r'(icmp eq i64 %[\w.]+, )0\b', r'\g<1>-19'),
    ]:
        path = args.output_dir / f'showboard-{label}.ll'
        path.write_text(replace_function(board, 'rust', lambda body: re.sub(pattern, replacement, body, count=1)))
        result = verify_run(args.llvm_opt, path)
        if result.returncode or board_oracle(result.stdout, 5):
            raise ValueError('actual negative control was not a defined failing oracle case')
    backward, backward_calls = backward_program()
    path = args.output_dir / 'backward.ll'
    path.write_text(backward)
    result = verify_run(args.llvm_opt, path)
    if result.returncode:
        raise ValueError('backward-load checksum oracle failed')
    path = args.output_dir / 'backward-wrong-offset.ll'
    path.write_text(replace_function(backward, 'projected', lambda body: re.sub(
        r'(getelementptr i8, ptr %[\w.]+, i64 )-8\b', r'\g<1>0', body, count=1)))
    if verify_run(args.llvm_opt, path).returncode != 1:
        raise ValueError('backward negative control did not fail its checksum')
    allocation, allocation_hashes, allocation_calls = allocation_program(
        sources['case-00369'], args.projected_dir / 'case-00369')
    path = args.output_dir / 'allocation.ll'
    path.write_text(allocation)
    if verify_run(args.llvm_opt, path).returncode:
        raise ValueError('actual allocation oracle failed')

    def oversize(body):
        shifts = list(re.finditer(r'shl nsw i64 %[\w.]+, 3\b', body))
        if len(shifts) != 2:
            raise ValueError('unexpected allocation sizes')
        shift = shifts[1]
        return body[:shift.start()] + shift[0][:-1] + '4' + body[shift.end():]

    for label, change in [('oversize-row', oversize), ('null-result', lambda body: re.sub(
            r'ret ptr %[\w.]+', 'ret ptr null', body, count=1))]:
        path = args.output_dir / f'allocation-{label}.ll'
        path.write_text(replace_function(allocation, 'rust', change))
        if verify_run(args.llvm_opt, path).returncode != 1:
            raise ValueError('allocation negative control did not fail its oracle')
    fixed, fixed_calls = fixed_trip_program()
    path = args.output_dir / 'fixed-trips.ll'
    path.write_text(fixed)
    if verify_run(args.llvm_opt, path).returncode:
        raise ValueError('fixed-trip wrapping/early-exit oracle failed')
    path = args.output_dir / 'fixed-wrong-trip.ll'
    path.write_text(replace_function(fixed, 'fixed_n0', lambda body: body.replace(
        'icmp eq i8 %anext, 16', 'icmp eq i8 %anext, 15', 1)))
    if verify_run(args.llvm_opt, path).returncode != 1:
        raise ValueError('fixed-trip negative control did not fail its oracle')
    report = {'python_revision': proof['python_revision'], 'showboard_calls': calls,
              'showboard_scenarios': len(board_scenarios()), 'showboard_sources': hashes,
              'showboard_negative_controls': 2, 'backward_calls': backward_calls,
              'backward_negative_controls': 1, 'allocation_calls': allocation_calls,
              'allocation_sources': allocation_hashes, 'allocation_negative_controls': 2,
              'fixed_trip_calls': fixed_calls, 'fixed_trip_negative_controls': 1,
              'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
