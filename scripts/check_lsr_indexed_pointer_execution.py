#!/usr/bin/env python3
"""Execute actual board and BMH functions after stable indexed-address projection."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import byte_global, digest  # noqa: E402
from check_lsr_pointer_phase_execution import functions, replace_function, verify_run  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

GLOBALS = ('mymove', 'mik', 'mjk', 'uik', 'ujk', 'mk', 'uk')


def board_cases():
    seeds = (0, 1, 17, 127, 255)
    counts = (-10, 0, 7, -(1 << 31), (1 << 31) - 1 - 361)
    for color in (0, 1, 2, 3, 255, 256, -1):
        for pattern in range(6):
            for liberties in range(4):
                for si, seed in enumerate(seeds):
                    target = (0, 18, 180, 342, 360)[si]
                    if pattern < 4:
                        board = bytes([(0, 1, 2, 255)[pattern]] * 361)
                    elif pattern == 4:
                        board = bytes((i * 37 + seed) & 255 for i in range(361))
                    else:
                        board = bytearray([int(color == 0)] * 361)
                        board[target] = color & 255
                        board = bytes(board)
                    if liberties < 2:
                        liberty = bytes([liberties] * 361)
                    elif liberties == 2:
                        liberty = bytes((0, 1, 2, 255)[(i + seed) % 4] for i in range(361))
                    else:
                        liberty = bytearray([1] * 361)
                        liberty[target] = 0
                        liberty = bytes(liberty)
                    initial = [-777, 27, -9, 31, 42, counts[si], counts[(si + 2) % 5]]
                    move = color if seed % 2 else color ^ 1
                    expected, result = initial[:], bytearray(board)
                    expected[0] = move
                    selected = (1, 2, 5) if color == move else (3, 4, 6)
                    row_index, col_index, count_index = selected
                    hits = [i for i in range(361) if board[i] == color and liberty[i] == 0]
                    for i in hits:
                        result[i] = 0
                    expected[row_index] = hits[0] // 19 if len(hits) == 1 else -1
                    expected[col_index] = hits[0] % 19 if len(hits) == 1 else -1
                    expected[count_index] += len(hits)
                    assert all(-(1 << 31) <= n < 1 << 31 for n in expected)
                    yield board, liberty, bytes(result), initial, expected, color, move


def board_program(saved, projected):
    dependencies = {*GLOBALS, 'p', 'l', 'eval'}
    bodies, attrs, hashes = functions(saved, projected, 'examboard', dependencies)
    prefix = '%case = type {ptr, ptr, ptr, ptr, ptr, i32, i32}\n'
    prefix += '@p = global [361 x i8] zeroinitializer, align 16\n@l = global [361 x i8] zeroinitializer, align 16\n'
    prefix += ''.join(f'@{name} = global i32 0\n' for name in GLOBALS)
    prefix += '''@eval_input = global ptr null
@eval_move = global i32 0
@eval_calls = global i32 0
@eval_color = global i32 0
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
define void @eval(i32 noundef %color) nounwind {
 %input = load ptr, ptr @eval_input
 call void @llvm.memcpy.p0.p0.i64(ptr @l, ptr %input, i64 361, i1 false)
 %move = load i32, ptr @eval_move
 store i32 %move, ptr @mymove
 store i32 %color, ptr @eval_color
 %old = load i32, ptr @eval_calls
 %new = add i32 %old, 1
 store i32 %new, ptr @eval_calls
 ret void
}
define void @setup(ptr %case) {
entry:
 %board = load ptr, ptr %case
 call void @llvm.memcpy.p0.p0.i64(ptr @p, ptr %board, i64 361, i1 false)
 call void @llvm.memset.p0.i64(ptr @l, i8 -91, i64 361, i1 false)
 %lp = getelementptr %case, ptr %case, i32 0, i32 1
 %liberty = load ptr, ptr %lp
 store ptr %liberty, ptr @eval_input
 %mp = getelementptr %case, ptr %case, i32 0, i32 6
 %move = load i32, ptr %mp
 store i32 %move, ptr @eval_move
 %gp = getelementptr %case, ptr %case, i32 0, i32 3
 %globals = load ptr, ptr %gp
 store i32 0, ptr @eval_calls
'''
    for i, name in enumerate(GLOBALS):
        prefix += f' %g{i} = getelementptr i32, ptr %globals, i64 {i}\n %v{i} = load i32, ptr %g{i}\n store i32 %v{i}, ptr @{name}\n'
    prefix += ' ret void\n}\ndefine i1 @check(ptr %case) {\nentry:\n'
    prefix += ''' %ep = getelementptr %case, ptr %case, i32 0, i32 4
 %expected = load ptr, ptr %ep
 %calls = load i32, ptr @eval_calls
 %calls_ok = icmp eq i32 %calls, 1
 %cp = getelementptr %case, ptr %case, i32 0, i32 5
 %color = load i32, ptr %cp
 %seen = load i32, ptr @eval_color
 %color_ok = icmp eq i32 %color, %seen
 %trace_ok = and i1 %calls_ok, %color_ok
'''
    previous = '%trace_ok'
    for i, name in enumerate(GLOBALS):
        prefix += f' %gp{i} = getelementptr i32, ptr %expected, i64 {i}\n %wanted{i} = load i32, ptr %gp{i}\n %actual{i} = load i32, ptr @{name}\n %eq{i} = icmp eq i32 %actual{i}, %wanted{i}\n %ok{i} = and i1 {previous}, %eq{i}\n'
        previous = f'%ok{i}'
    prefix += f''' %bp = getelementptr %case, ptr %case, i32 0, i32 2
 %board = load ptr, ptr %bp
 %lp = getelementptr %case, ptr %case, i32 0, i32 1
 %liberty = load ptr, ptr %lp
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [{previous}, %entry], [%ok, %loop]
 %pp = getelementptr i8, ptr @p, i64 %i
 %pv = load i8, ptr %pp
 %bp0 = getelementptr i8, ptr %board, i64 %i
 %bv = load i8, ptr %bp0
 %p_ok = icmp eq i8 %pv, %bv
 %lp0 = getelementptr i8, ptr @l, i64 %i
 %lv = load i8, ptr %lp0
 %ep0 = getelementptr i8, ptr %liberty, i64 %i
 %ev = load i8, ptr %ep0
 %l_ok = icmp eq i8 %lv, %ev
 %both = and i1 %p_ok, %l_ok
 %ok = and i1 %all, %both
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 361
 br i1 %done, label %exit, label %loop
exit: ret i1 %ok
}}
'''
    rows = []
    for i, (board, liberty, expected_board, initial, expected, color, move) in enumerate(board_cases()):
        for name, data in [('board', board), ('liberty', liberty), ('expected', expected_board)]:
            prefix += byte_global(f'{name}{i}', data)
        for name, values in [('initial', initial), ('globals', expected)]:
            prefix += f'@{name}{i} = private constant [7 x i32] [' + ','.join(f'i32 {v}' for v in values) + ']\n'
        rows.append(f'%case {{ptr @board{i}, ptr @liberty{i}, ptr @expected{i}, ptr @initial{i}, ptr @globals{i}, i32 {color}, i32 {move}}}')
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ','.join(rows) + ']\n'
    main = ['define i32 @main() {', 'entry: br label %loop', 'loop:',
            ' %i = phi i64 [0, %entry], [%next, %loop]', ' %all = phi i1 [true, %entry], [%ok, %loop]',
            f' %case = getelementptr [{len(rows)} x %case], ptr @rows, i64 0, i64 %i',
            ' %cp = getelementptr %case, ptr %case, i32 0, i32 5', ' %color = load i32, ptr %cp']
    previous = '%all'
    for label in bodies:
        main += [' call void @setup(ptr %case)', f' call void @{label}(i32 %color)', f' %eq_{label} = call i1 @check(ptr %case)',
                 f' %all_{label} = and i1 {previous}, %eq_{label}']
        previous = f'%all_{label}'
    main += [f' %ok = and i1 {previous}, true', ' %next = add i64 %i, 1',
             f' %done = icmp eq i64 %next, {len(rows)}', ' br i1 %done, label %exit, label %loop',
             'exit: %status = select i1 %ok, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(main) + '\n' + attrs, len(rows), hashes


def patterns():
    yield b''  # Prefix storage makes the input's read at pattern[-1] defined.
    yield b'ABABA'
    yield b'prefix\0ignored'
    for byte in range(1, 256):
        yield bytes([byte])
    for length in (1, 2, 3, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129):
        for seed in (0, 17, 255):
            yield bytes((i * 37 + seed) % 255 + 1 for i in range(length))
        yield b'A' * length
        yield (b'AB' * length)[:length]


def bmh_program(saved, projected):
    bodies, attrs, hashes = functions(saved, projected, 'bmh_init', {'pat', 'patlen', 'skip', 'skip2', 'strlen'})
    prefix = '''@pat = global ptr null
@patlen = global i32 0
@skip = global [256 x i32] zeroinitializer, align 32
@skip2 = global i32 0
declare i64 @strlen(ptr)
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
define void @setup() {
 call void @llvm.memset.p0.i64(ptr @skip, i8 -91, i64 1024, i1 false)
 store ptr null, ptr @pat
 store i32 -777, ptr @patlen
 store i32 -777, ptr @skip2
 ret void
}
define i1 @check(ptr %input, i32 %length, i32 %shift, ptr %table) {
entry:
 %pat = load ptr, ptr @pat
 %pat_ok = icmp eq ptr %pat, %input
 %len = load i32, ptr @patlen
 %len_ok = icmp eq i32 %len, %length
 %second = load i32, ptr @skip2
 %second_ok = icmp eq i32 %second, %shift
 %a = and i1 %pat_ok, %len_ok
 %initial = and i1 %a, %second_ok
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [%initial, %entry], [%ok, %loop]
 %p = getelementptr i32, ptr @skip, i64 %i
 %actual = load i32, ptr %p
 %e = getelementptr i32, ptr %table, i64 %i
 %expected = load i32, ptr %e
 %eq = icmp eq i32 %actual, %expected
 %ok = and i1 %all, %eq
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 256
 br i1 %done, label %exit, label %loop
exit: ret i1 %ok
}
'''
    rows = []
    for i, raw in enumerate(patterns()):
        text = raw.split(b'\0')[0]
        length = len(text)
        table = [length] * 256
        for j, byte in enumerate(text):
            table[byte] = length - 1 - j
        last = text[-1] if length else 90  # Explicit prefix byte for the legacy empty case.
        table[last] = 32767
        shift = length
        for j, byte in enumerate(text[:-1]):
            if byte == last:
                shift = length - 1 - j
        prefix += byte_global(f'pattern{i}', b'Z' * 16 + raw + bytes(64))
        prefix += f'@expected{i} = private constant [256 x i32] [' + ','.join(f'i32 {v}' for v in table) + ']\n'
        rows.append(f'{{ptr, i32, i32, ptr}} {{ptr getelementptr (i8, ptr @pattern{i}, i64 16), i32 {length}, i32 {shift}, ptr @expected{i}}}')
    prefix += f'@rows = private constant [{len(rows)} x {{ptr, i32, i32, ptr}}] [' + ','.join(rows) + ']\n'
    main = ['define i32 @main() {', 'entry: br label %loop', 'loop:',
            ' %i = phi i64 [0, %entry], [%next, %loop]', ' %all = phi i1 [true, %entry], [%ok, %loop]',
            f' %row = getelementptr [{len(rows)} x {{ptr, i32, i32, ptr}}], ptr @rows, i64 0, i64 %i',
            ' %input = load ptr, ptr %row', ' %lp = getelementptr {ptr, i32, i32, ptr}, ptr %row, i32 0, i32 1',
            ' %len = load i32, ptr %lp', ' %sp = getelementptr {ptr, i32, i32, ptr}, ptr %row, i32 0, i32 2',
            ' %shift = load i32, ptr %sp', ' %tp = getelementptr {ptr, i32, i32, ptr}, ptr %row, i32 0, i32 3',
            ' %table = load ptr, ptr %tp']
    previous = '%all'
    for label in bodies:
        main += [' call void @setup()', f' call void @{label}(ptr %input)',
                 f' %eq_{label} = call i1 @check(ptr %input, i32 %len, i32 %shift, ptr %table)',
                 f' %all_{label} = and i1 {previous}, %eq_{label}']
        previous = f'%all_{label}'
    main += [f' %ok = and i1 {previous}, true', ' %next = add i64 %i, 1',
             f' %done = icmp eq i64 %next, {len(rows)}', ' br i1 %done, label %exit, label %loop',
             'exit: %status = select i1 %ok, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(main) + '\n' + attrs, len(rows), hashes


def omitted_board_clear(body):
    return re.sub(r'(?m)^[ \t]*store i8 0, ptr %[^\n]+\n', '', body, count=1)


def omitted_eval(body):
    return re.sub(r'(?m)^[ \t]*tail call void @eval\([^\n]+\n', '', body, count=1)


def omitted_skip_init(body):
    return re.sub(r'(?m)^[ \t]*store <8 x i32> %[^\n]+, ptr @skip, align 32[^\n]*\n', '', body, count=1)


def bad_sentinel(body):
    return body.replace('store i32 32767,', 'store i32 32766,', 1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('comparison-dir', 'projected-dir', 'output-dir', 'llvm-opt'):
        parser.add_argument('--' + option, type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    proof = json.loads((args.projected_dir / 'report.json').read_text())
    reference = json.loads((args.comparison_dir / 'report.json').read_text())
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    if revision != proof['python_revision'] or revision != reference['python_revision']:
        parser.error('Python reference changed')
    args.output_dir.mkdir(parents=True, exist_ok=False)
    rows = []
    for identity, name, factory, controls in [
        ('case-00293', 'examboard', board_program, [('omitted-clear', omitted_board_clear), ('omitted-eval', omitted_eval)]),
        ('case-00201', 'bmh_init', bmh_program, [('omitted-init', omitted_skip_init), ('bad-sentinel', bad_sentinel)]),
    ]:
        evidence = next(c for c in proof['cases'] if c['directory'] == identity)
        assert evidence['function'] == name and evidence['graph_matches'] and evidence['llvm_verified']
        saved, projected = args.comparison_dir / identity, args.projected_dir / identity
        assert digest(saved / 'input.ll') == evidence['input_sha256']
        for label in ('python', 'rust'):
            assert digest(saved / f'{label}.ll') == evidence['source_sha256'][label]
            assert digest(projected / f'{label}-projected.ll') == evidence['projection_sha256'][label]
        assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
        source, count, hashes = factory(saved, projected)
        path = args.output_dir / f'{identity}.ll'
        path.write_text(source)
        result = verify_run(args.llvm_opt, path)
        if result.returncode:
            raise ValueError(f'{name} oracle failed: {result.returncode}: {result.stderr[:300]}')
        for label in ('rust', 'python_projected'):
            for kind, mutate in controls:
                path = args.output_dir / f'{identity}-{label}-{kind}.ll'
                path.write_text(replace_function(source, label, mutate))
                if verify_run(args.llvm_opt, path).returncode != 1:
                    raise ValueError('defined effect/table control did not fail its oracle')
        rows.append({'directory': identity, 'function': name, 'scenarios': count, 'calls': count * 5,
                     'negative_controls': 4, 'source_sha256': hashes})
        print(name, count * 5, 'actual/source/projected calls; four defined controls pass', flush=True)
    report = {'python_revision': revision, 'cases': rows,
              'scope': 'Actual five bodies each: controlled eval populates liberties and mymove, with all board/counter/coordinate and eval-event results checked. Host strlen and full BMH tables/shift/global pointers checked; empty pattern uses explicit valid prefix storage. General eval behavior and huge patterns are not executed.',
              'artifacts': {p.name: digest(p) for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')


if __name__ == '__main__':
    main()
