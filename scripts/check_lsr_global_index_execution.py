#!/usr/bin/env python3
"""Execute device-reset effects and modular current/update address predicates."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from classify_lsr_differences import parse_module, printed  # noqa: E402
from check_lsr_pointer_differences import extract  # noqa: E402
from check_lsr_pointer_increment_execution import digest  # noqa: E402
from check_lsr_pointer_phase_execution import functions, replace_function, verify_run  # noqa: E402
from lsr_pointer_formulas import rebase_constant_address_indices  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

PREFIX = '''
%struct.DEVICE_ENTRY = type {i32, ptr}
%entry = type {i32, i32, i32}
@DEVICE = global [4096 x i8] zeroinitializer, align 16
@log = global [256 x i32] zeroinitializer
@close_count = global i32 0
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
define noundef i32 @checked_close(ptr noundef captures(none) %p) nofree nounwind {
 %id = load i32, ptr %p
 %old = load i32, ptr @close_count
 %slot = getelementptr i32, ptr @log, i32 %old
 store i32 %id, ptr %slot
 %next = add i32 %old, 1
 store i32 %next, ptr @close_count
 %odd = and i32 %id, 1
 %result = sub i32 %odd, 1
 ret i32 %result
}
define void @setup(ptr %config) {
entry:
 store i32 0, ptr @close_count
 call void @llvm.memset.p0.i64(ptr @log, i8 -1, i64 1024, i1 false)
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %row = getelementptr %entry, ptr %config, i64 %i
 %state = load i32, ptr %row
 %padp = getelementptr %entry, ptr %row, i32 0, i32 1
 %padding = load i32, ptr %padp
 %idp = getelementptr %entry, ptr %row, i32 0, i32 2
 %id = load i32, ptr %idp
 %offset = mul i64 %i, 16
 %device = getelementptr i8, ptr @DEVICE, i64 %offset
 store i32 %state, ptr %device
 %dp = getelementptr i8, ptr %device, i64 4
 store i32 %padding, ptr %dp
 %index = sub i32 %id, 1
 %handle = getelementptr i32, ptr @handles, i32 %index
 %null = icmp eq i32 %id, 0
 %value = select i1 %null, ptr null, ptr %handle
 %fp = getelementptr i8, ptr %device, i64 8
 store ptr %value, ptr %fp
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 256
 br i1 %done, label %exit, label %loop
exit: ret void
}
define i1 @check(ptr %config, ptr %wanted_log, i32 %count) {
entry:
 %actual_count = load i32, ptr @close_count
 %count_ok = icmp eq i32 %actual_count, %count
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [%count_ok, %entry], [%ok, %loop]
 %row = getelementptr %entry, ptr %config, i64 %i
 %state = load i32, ptr %row
 %padp = getelementptr %entry, ptr %row, i32 0, i32 1
 %padding = load i32, ptr %padp
 %offset = mul i64 %i, 16
 %device = getelementptr i8, ptr @DEVICE, i64 %offset
 %actual_state = load i32, ptr %device
 %dp = getelementptr i8, ptr %device, i64 4
 %actual_padding = load i32, ptr %dp
 %fp = getelementptr i8, ptr %device, i64 8
 %file = load ptr, ptr %fp
 %s0 = icmp eq i64 %i, 0
 %s128 = icmp eq i64 %i, 128
 %special = or i1 %s0, %s128
 %one = icmp eq i32 %state, 1
 %clear = or i1 %special, %one
 %expected_state = select i1 %clear, i32 0, i32 %state
 %s_ok = icmp eq i32 %actual_state, %expected_state
 %p_ok = icmp eq i32 %actual_padding, %padding
 %f_ok = icmp eq ptr %file, null
 %lp = getelementptr i32, ptr @log, i64 %i
 %ep = getelementptr i32, ptr %wanted_log, i64 %i
 %actual_id = load i32, ptr %lp
 %expected_id = load i32, ptr %ep
 %l_ok = icmp eq i32 %actual_id, %expected_id
 %a = and i1 %s_ok, %p_ok
 %b = and i1 %f_ok, %l_ok
 %ab = and i1 %a, %b
 %ok = and i1 %all, %ab
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 256
 br i1 %done, label %exit, label %loop
exit: ret i1 %ok
}
'''


def signed(value):
    return (value + (1 << 63)) % (1 << 64) - (1 << 63)


def state_value(mode, i, seed):
    if mode < 4:
        return (0, 1, -1, 2)[mode]
    if mode == 4:
        return (0, 1, -1, 2, -(1 << 31), (1 << 31) - 1)[(i + seed) % 6]
    return (i * 1103515245 + seed + (1 << 31)) % (1 << 32) - (1 << 31)


def handle_id(mode, i, seed):
    active = (False, i in (0, 128), i == 1, i == 255, True, i % 2 == seed % 2, i % 17 == seed % 17, True)[mode]
    return (i % 7 + 1 if mode == 7 else i + 1) if active else 0


def actual_program(saved, projected):
    bodies, attrs, hashes = functions(saved, projected, 'RESET_DEVICES', {'DEVICE', 'fclose'})
    bodies = {k: v.replace('@fclose(', '@checked_close(') for k, v in bodies.items()}
    prefix, rows = PREFIX, []
    prefix += '@handles = private constant [256 x i32] [' + ','.join(f'i32 {i + 1}' for i in range(256)) + ']\n'
    for status in range(6):
        for files in range(8):
            for seed in (0, 17, 255):
                case = len(rows)
                entries = [(state_value(status, i, seed), (seed * 131 + i * 37) % (1 << 31), handle_id(files, i, seed)) for i in range(256)]
                log = [entry[2] for i, entry in enumerate(entries) if i not in (0, 128) and entry[2]]
                count = len(log)
                log += [-1] * (256 - count)
                prefix += f'@config{case} = private constant [256 x %entry] [' + ','.join(f'%entry {{i32 {s}, i32 {p}, i32 {h}}}' for s, p, h in entries) + ']\n'
                prefix += f'@log{case} = private constant [256 x i32] [' + ','.join(f'i32 {v}' for v in log) + ']\n'
                rows.append(f'{{ptr, ptr, i32}} {{ptr @config{case}, ptr @log{case}, i32 {count}}}')
    prefix += f'@rows = private constant [{len(rows)} x {{ptr, ptr, i32}}] [' + ','.join(rows) + ']\n'
    main = ['define i32 @main() {', 'entry: br label %loop', 'loop:',
            ' %i = phi i64 [0, %entry], [%next, %loop]', ' %all = phi i1 [true, %entry], [%ok, %loop]',
            f' %row = getelementptr [{len(rows)} x {{ptr, ptr, i32}}], ptr @rows, i64 0, i64 %i',
            ' %config = load ptr, ptr %row', ' %lp = getelementptr {ptr, ptr, i32}, ptr %row, i32 0, i32 1',
            ' %log = load ptr, ptr %lp', ' %np = getelementptr {ptr, ptr, i32}, ptr %row, i32 0, i32 2',
            ' %n = load i32, ptr %np']
    previous = '%all'
    for label in bodies:
        main += [' call void @setup(ptr %config)', f' call void @{label}()',
                 f' %eq_{label} = call i1 @check(ptr %config, ptr %log, i32 %n)',
                 f' %all_{label} = and i1 {previous}, %eq_{label}']
        previous = f'%all_{label}'
    main += [f' %ok = and i1 {previous}, true', ' %next = add i64 %i, 1',
             f' %done = icmp eq i64 %next, {len(rows)}', ' br i1 %done, label %exit, label %loop',
             'exit: %status = select i1 %ok, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(main) + '\n' + attrs, len(rows), hashes


def reduced_program():
    prefix = '''@data = global [512 x i64] zeroinitializer
define void @fill(i64 %seed) {
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %v = mul i64 %i, 37
 %w = add i64 %v, %seed
 %p = getelementptr i64, ptr @data, i64 %i
 store i64 %w, ptr %p
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 512
 br i1 %done, label %exit, label %loop
exit: ret void
}
'''
    bodies, checks, count, scenarios = [], [], 0, 0
    origins = [0, 1, -1, -4096, (1 << 63) - 8, -(1 << 63) + 8, -16]
    for origin in origins:
        for step in (8, -8, 16):
            for trips in (1, 2, 3, 16):
                for predicate in ('eq', 'ne'):
                    i = scenarios
                    scenarios += 1
                    bound, offset = signed(origin + step * trips), signed(2048 - origin)
                    edges = 'label %exit, label %loop' if predicate == 'eq' else 'label %loop, label %exit'
                    source = f'''target datalayout = "e-p:64:64:64:64"
@data = external global [512 x i64]
define i64 @f() {{
entry: br label %loop
loop:
 %i = phi i64 [{origin}, %entry], [%next, %loop]
 %hash = phi i64 [0, %entry], [%mixed, %loop]
 %next = add i64 %i, {step}
 %p = getelementptr i8, ptr @data, i64 %i
 %q = getelementptr i8, ptr %p, i64 {offset}
 %v = load i64, ptr %q
 %up = getelementptr i8, ptr @data, i64 %next
 %uq = getelementptr i8, ptr %up, i64 {offset}
 %w = load i64, ptr %uq
 %first = icmp eq i64 %i, {origin}
 %flag = select i1 %first, i64 1099511627776, i64 0
 %h1 = mul i64 %hash, 131
 %h2 = add i64 %h1, %v
 %h3 = mul i64 %h2, 17
 %h4 = add i64 %h3, %w
 %mixed = add i64 %h4, %flag
 %done = icmp {predicate} i64 %next, {bound}
 br i1 %done, {edges}
exit: ret i64 %mixed
}}
'''
                    module = parse_module(source)
                    assert rebase_constant_address_indices(module, 'f', allow_eq_tests=True) == int(origin != 0)
                    original, _ = extract(source, 'f', f'original{i}', {'data'})
                    projected, _ = extract(printed(module), 'f', f'projected{i}', {'data'})
                    bodies += [original, projected]
                    for seed in (0, 17, -5):
                        expected = 0
                        for n in range(trips):
                            current = ((2048 + step * n) // 8) * 37 + seed
                            updated = ((2048 + step * (n + 1)) // 8) * 37 + seed
                            flag = (1 << 40) if n == 0 else 0
                            expected = signed((expected * 131 + current) * 17 + updated + flag)
                        checks += [f' call void @fill(i64 {seed})']
                        for name in (f'original{i}', f'projected{i}'):
                            checks += [f' %r{count} = call i64 @{name}()', f' %eq{count} = icmp eq i64 %r{count}, {expected}',
                                       f' %all{count} = and i1 {"true" if count == 0 else f"%all{count - 1}"}, %eq{count}']
                            count += 1
    main = ['define i32 @main() {', 'entry:', *checks, f' %status = select i1 %all{count - 1}, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies) + '\n'.join(main) + '\n', scenarios * 3, count


def early_exit(body):
    return re.sub(r'(icmp eq i64 %[\w.]+, )(-?\d+)', lambda m: m[1] + str(int(m[2]) - 16), body, count=1)


def omitted_close(body):
    return re.sub(r'(?m)^[ \t]*%[\w.]+ = tail call i32 @checked_close\([^\n]*\n', '', body, count=1)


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
    evidence = next(c for c in proof['cases'] if c['directory'] == 'case-00323')
    assert evidence['function'] == 'RESET_DEVICES' and evidence['graph_matches'] and evidence['llvm_verified']
    saved, projected = args.comparison_dir / 'case-00323', args.projected_dir / 'case-00323'
    assert digest(saved / 'input.ll') == evidence['input_sha256']
    for label in ('python', 'rust'):
        assert digest(saved / f'{label}.ll') == evidence['source_sha256'][label]
        assert digest(projected / f'{label}-projected.ll') == evidence['projection_sha256'][label]
    assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
    args.output_dir.mkdir(parents=True, exist_ok=False)
    actual, count, hashes = actual_program(saved, projected)
    path = args.output_dir / 'devices.ll'
    path.write_text(actual)
    if verify_run(args.llvm_opt, path).returncode:
        raise ValueError('actual state/padding/pointer/close-order oracle failed')
    for label in ('rust', 'python_projected'):
        for kind, mutate in [('early-exit', early_exit), ('omitted-close', omitted_close)]:
            path = args.output_dir / f'{label}-{kind}.ll'
            path.write_text(replace_function(actual, label, mutate))
            if verify_run(args.llvm_opt, path).returncode != 1:
                raise ValueError('defined device control did not fail its oracle')
    reduced, scenarios, calls = reduced_program()
    path = args.output_dir / 'modular-indices.ll'
    path.write_text(reduced)
    if verify_run(args.llvm_opt, path).returncode:
        raise ValueError('modular current/update address/predicate checksum failed')
    # origin=-4096, step=8, trips=3, eq => function 76. Both controls remain in the data array.
    for kind, old, new in [('wrong-bound', '%next, 24', '%next, 16'),
                           ('wrong-compensation', 'ptr %p, i64 2048', 'ptr %p, i64 2056')]:
        path = args.output_dir / f'modular-{kind}.ll'
        path.write_text(replace_function(reduced, 'projected76', lambda body: body.replace(old, new, 1)))
        if verify_run(args.llvm_opt, path).returncode != 1:
            raise ValueError('defined modular control did not fail its checksum')
    report = {'python_revision': revision, 'directory': 'case-00323', 'actual_scenarios': count,
              'actual_calls': count * 5, 'source_sha256': hashes, 'actual_negative_controls': 4,
              'reduced_scenarios': scenarios, 'reduced_calls': calls, 'reduced_negative_controls': 2,
              'scope': 'Five actual reset functions with a non-deallocating controlled close interface preserving nofree/capture contracts. Check every device state/padding/pointer and complete close-order log; real FILE lifetime behavior is not executed. Reduced current/update EQ/NE checks cover wrapping origins and signed steps.',
              'artifacts': {p.name: digest(p) for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('RESET_DEVICES:', count * 5, 'actual/source/projected calls;', calls, 'modular calls; six defined controls pass', flush=True)


if __name__ == '__main__':
    main()
