#!/usr/bin/env python3
"""Execute loaded-pointer phase cases with independent memory/state oracles."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import byte_global, digest, scenarios, word  # noqa: E402
from check_lsr_pointer_phase_execution import functions, replace_function, verify_run  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

CASES = {'case-00060': 'S_skipword', 'case-00052': 'encode'}


def skip_program(saved, projected):
    bodies, attrs, hashes = functions(saved, projected, 'S_skipword', {'__ctype_b_loc'})
    flags = [16384 if word(i & 255) else (8192 if i & 255 in (9, 10, 32) else 0) for i in range(-128, 256)]
    prefix = '@ctype = private constant [384 x i16] [' + ','.join(f'i16 {v}' for v in flags) + ']\n'
    prefix += '''@ctype_slot = private constant ptr getelementptr (i16, ptr @ctype, i64 128)
@cursor = global ptr null
define ptr @__ctype_b_loc() { ret ptr @ctype_slot }
'''
    rows = []
    for i, (source, _, _, _) in enumerate(scenarios('S_wordcpy')):
        length = 0
        while length < len(source) and word(source[length]):
            length += 1
        assert len(source) <= 64
        prefix += byte_global(f'source{i}', source + bytes(128 - len(source)))
        rows.append(f'{{ptr, i64}} {{ptr @source{i}, i64 {length}}}')
    prefix += f'@rows = private constant [{len(rows)} x {{ptr, i64}}] [' + ','.join(rows) + ']\n'
    main = ['define i32 @main() {', 'entry: br label %loop', 'loop:',
            ' %i = phi i64 [0, %entry], [%next, %loop]', ' %all = phi i1 [true, %entry], [%ok, %loop]',
            f' %row = getelementptr [{len(rows)} x {{ptr, i64}}], ptr @rows, i64 0, i64 %i',
            ' %source = load ptr, ptr %row', ' %lengthp = getelementptr {ptr, i64}, ptr %row, i32 0, i32 1',
            ' %length = load i64, ptr %lengthp', ' %expected = getelementptr i8, ptr %source, i64 %length']
    previous = '%all'
    for label in bodies:
        main += [' store ptr %source, ptr @cursor', f' call void @{label}(ptr @cursor)',
                 f' %actual_{label} = load ptr, ptr @cursor',
                 f' %eq_{label} = icmp eq ptr %actual_{label}, %expected',
                 f' %all_{label} = and i1 {previous}, %eq_{label}']
        previous = f'%all_{label}'
    main += [f' %ok = and i1 {previous}, true', ' %next = add i64 %i, 1',
             f' %done = icmp eq i64 %next, {len(rows)}', ' br i1 %done, label %exit, label %loop',
             'exit: %status = select i1 %ok, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(main) + '\n' + attrs, len(rows), hashes


ENCODE_PREFIX = '''
%struct.item = type { [4 x i16], ptr }
%state = type {i32, i32, ptr, [24 x i8], ptr, ptr}
%context = type {ptr, i32, i32, i32, i32, ptr}
@grammarNts = global ptr null
@errorState = global ptr null
@globalMap = global ptr null
@tag = global i8 0
@other_tag = global i8 0
@state = global %state zeroinitializer, align 16
@existing = global %state zeroinitializer, align 16
@buckets = global [32 x ptr] zeroinitializer
@vector = global [8 x ptr] zeroinitializer
@context = global %context {ptr @buckets, i32 32, i32 8, i32 3, i32 0, ptr @vector}, align 16
@old_node = global {ptr, ptr} {ptr @existing, ptr null}
@new_node = global {ptr, ptr} zeroinitializer
@flag = global i32 0
@new_calls = global i32 0
@eq_calls = global i32 0
@eq_result = global i32 0
@bad_arguments = global i1 false
@expected_tail = global ptr null
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
declare void @llvm.trap()
define ptr @zalloc(i32 %size) { call void @llvm.trap()
 unreachable }
define void @zfree(ptr %p) { call void @llvm.trap()
 unreachable }
define i32 @equivSet(ptr %a, ptr %b) {
 %aok = icmp eq ptr %a, @state
 %bok = icmp eq ptr %b, @existing
 %ok = and i1 %aok, %bok
 %bad = xor i1 %ok, true
 %oldbad = load i1, ptr @bad_arguments
 %anybad = or i1 %oldbad, %bad
 store i1 %anybad, ptr @bad_arguments
 %old = load i32, ptr @eq_calls
 %new = add i32 %old, 1
 store i32 %new, ptr @eq_calls
 %result = load i32, ptr @eq_result
 ret i32 %result
}
define ptr @newList(ptr %a, ptr %tail) {
 %aok = icmp eq ptr %a, @state
 %expected = load ptr, ptr @expected_tail
 %tok = icmp eq ptr %tail, %expected
 %ok = and i1 %aok, %tok
 %bad = xor i1 %ok, true
 %oldbad = load i1, ptr @bad_arguments
 %anybad = or i1 %oldbad, %bad
 store i1 %anybad, ptr @bad_arguments
 %old = load i32, ptr @new_calls
 %new = add i32 %old, 1
 store i32 %new, ptr @new_calls
 store ptr %a, ptr @new_node
 %next = getelementptr {ptr, ptr}, ptr @new_node, i32 0, i32 1
 store ptr %tail, ptr %next
 ret ptr @new_node
}
define void @reset(ptr %symbols, i64 %bucket, i32 %mode, i1 %bypass) {
 call void @llvm.memset.p0.i64(ptr @buckets, i8 0, i64 256, i1 false)
 call void @llvm.memset.p0.i64(ptr @vector, i8 0, i64 64, i1 false)
 %countp = getelementptr i8, ptr @context, i64 16
 store i32 3, ptr %countp
 store i32 -7, ptr @state
 %tagp = getelementptr i8, ptr @state, i64 8
 %tag = select i1 %bypass, ptr null, ptr @tag
 store ptr %tag, ptr %tagp
 %symbolsp = getelementptr i8, ptr @state, i64 40
 store ptr %symbols, ptr %symbolsp
 %itemsp = getelementptr i8, ptr @state, i64 48
 store ptr @items, ptr %itemsp
 store i32 99, ptr @existing
 %existing_tagp = getelementptr i8, ptr @existing, i64 8
 %mismatch = icmp eq i32 %mode, 2
 %existing_tag = select i1 %mismatch, ptr @other_tag, ptr %tag
 store ptr %existing_tag, ptr %existing_tagp
 %match = icmp eq i32 %mode, 1
 %eq = zext i1 %match to i32
 store i32 %eq, ptr @eq_result
 %empty = icmp eq i32 %mode, 0
 %head = select i1 %empty, ptr null, ptr @old_node
 %slot = getelementptr ptr, ptr @buckets, i64 %bucket
 store ptr %head, ptr %slot
 store ptr %head, ptr @expected_tail
 store i32 -1, ptr @flag
 store i32 0, ptr @new_calls
 store i32 0, ptr @eq_calls
 store i1 false, ptr @bad_arguments
 ret void
}
define i1 @check(ptr %result, ptr %symbols, i64 %bucket, i32 %mode, i1 %bypass) {
 %match = icmp eq i32 %mode, 1
 %expected_result = select i1 %match, ptr @existing, ptr @state
 %ok0 = icmp eq ptr %result, %expected_result
 %id = load i32, ptr @state
 %expected_id = select i1 %match, i32 99, i32 3
 %ok1 = icmp eq i32 %id, %expected_id
 %flag = load i32, ptr @flag
 %expected_flag = select i1 %match, i32 0, i32 1
 %ok2 = icmp eq i32 %flag, %expected_flag
 %countp = getelementptr i8, ptr @context, i64 16
 %count = load i32, ptr %countp
 %expected_count = select i1 %match, i32 3, i32 4
 %ok3 = icmp eq i32 %count, %expected_count
 %new = load i32, ptr @new_calls
 %ok4 = icmp eq i32 %new, %expected_flag
 %eq = load i32, ptr @eq_calls
 %m1 = icmp eq i32 %mode, 1
 %m3 = icmp eq i32 %mode, 3
 %eq_called = or i1 %m1, %m3
 %expected_eq = zext i1 %eq_called to i32
 %ok5 = icmp eq i32 %eq, %expected_eq
 %bad = load i1, ptr @bad_arguments
 %ok6 = xor i1 %bad, true
 %tagp = getelementptr i8, ptr @state, i64 8
 %tag = load ptr, ptr %tagp
 %expected_tag = select i1 %bypass, ptr null, ptr @tag
 %ok7 = icmp eq ptr %tag, %expected_tag
 %symbolsp = getelementptr i8, ptr @state, i64 40
 %stored_symbols = load ptr, ptr %symbolsp
 %ok8 = icmp eq ptr %stored_symbols, %symbols
 %itemsp = getelementptr i8, ptr @state, i64 48
 %items = load ptr, ptr %itemsp
 %ok9 = icmp eq ptr %items, @items
 %a = and i1 %ok0, %ok1
 %b = and i1 %ok2, %ok3
 %c = and i1 %ok4, %ok5
 %d = and i1 %ok6, %ok7
 %e = and i1 %ok8, %ok9
 %ab = and i1 %a, %b
 %cd = and i1 %c, %d
 %abcd = and i1 %ab, %cd
 %initial = and i1 %abcd, %e
 br label %buckets
buckets:
 %i = phi i64 [0, %0], [%inext, %buckets]
 %all = phi i1 [%initial, %0], [%next_ok, %buckets]
 %slot = getelementptr ptr, ptr @buckets, i64 %i
 %actual_head = load ptr, ptr %slot
 %wanted_head = select i1 %match, ptr @old_node, ptr @new_node
 %selected = icmp eq i64 %i, %bucket
 %expected_head = select i1 %selected, ptr %wanted_head, ptr null
 %head_ok = icmp eq ptr %actual_head, %expected_head
 %next_ok = and i1 %all, %head_ok
 %inext = add i64 %i, 1
 %done = icmp eq i64 %inext, 32
 br i1 %done, label %vectors, label %buckets
vectors:
 %j = phi i64 [0, %buckets], [%jnext, %vectors]
 %vec_all = phi i1 [%next_ok, %buckets], [%vec_ok, %vectors]
 %vslot = getelementptr ptr, ptr @vector, i64 %j
 %actual_value = load ptr, ptr %vslot
 %third = icmp eq i64 %j, 3
 %insert = xor i1 %match, true
 %filled = and i1 %third, %insert
 %expected_value = select i1 %filled, ptr @state, ptr null
 %value_ok = icmp eq ptr %actual_value, %expected_value
 %vec_ok = and i1 %vec_all, %value_ok
 %jnext = add i64 %j, 1
 %vend = icmp eq i64 %jnext, 8
 br i1 %vend, label %exit, label %vectors
exit: ret i1 %vec_ok
}
'''


def encode_program(saved, projected):
    deps = {'grammarNts', 'errorState', 'globalMap', 'equivSet', 'newList', 'zalloc', 'zfree', 'llvm.memcpy.p0.p0.i64'}
    bodies, attrs, hashes = functions(saved, projected, 'encode', deps)
    prefix = ENCODE_PREFIX
    costs = [(j * 37) % 401 - 200 for j in range(16)]
    pointers = [j * 33 + 256 for j in range(16)]
    items = [f'%struct.item {{[4 x i16] [i16 {c}, i16 0, i16 0, i16 0], ptr inttoptr (i64 {p} to ptr)}}'
             for c, p in zip(costs, pointers, strict=True)]
    prefix += '@items = private constant [16 x %struct.item] [' + ','.join(items) + '], align 16\n'
    inputs = [[], *[[j] for j in range(1, 16)]]
    for length in (2, 3, 4, 7, 16, 23, 31):
        seq = [(j * 7 + length) % 15 + 1 for j in range(length)]
        inputs += [seq, list(reversed(seq)), seq[:length // 2] + [0] + seq[length // 2:]]
    rows = []
    for i, seq in enumerate(inputs):
        assert len(seq) < 64
        prefix += f'@symbols{i} = private constant [128 x i16] [' + ','.join(f'i16 {x}' for x in seq + [0] * (128 - len(seq))) + ']\n'
        value = 0
        for symbol in seq:
            if symbol == 0:
                break
            value ^= (costs[symbol] << 4) + pointers[symbol]
        for mode in range(4):
            for bypass in (False, True):
                bucket = 0 if bypass else (value >> 4) & 31
                rows.append(f'{{ptr, i64, i32, i1}} {{ptr @symbols{i}, i64 {bucket}, i32 {mode}, i1 {str(bypass).lower()}}}')
    prefix += f'@rows = private constant [{len(rows)} x {{ptr, i64, i32, i1}}] [' + ','.join(rows) + ']\n'
    main = ['define i32 @main() {', 'entry: br label %loop', 'loop:',
            ' %i = phi i64 [0, %entry], [%next, %loop]', ' %all = phi i1 [true, %entry], [%ok, %loop]',
            f' %row = getelementptr [{len(rows)} x {{ptr, i64, i32, i1}}], ptr @rows, i64 0, i64 %i',
            ' %symbols = load ptr, ptr %row',
            ' %bp = getelementptr {ptr, i64, i32, i1}, ptr %row, i32 0, i32 1', ' %bucket = load i64, ptr %bp',
            ' %mp = getelementptr {ptr, i64, i32, i1}, ptr %row, i32 0, i32 2', ' %mode = load i32, ptr %mp',
            ' %xp = getelementptr {ptr, i64, i32, i1}, ptr %row, i32 0, i32 3', ' %bypass = load i1, ptr %xp']
    previous = '%all'
    for label in bodies:
        main += [' call void @reset(ptr %symbols, i64 %bucket, i32 %mode, i1 %bypass)',
                 f' %r_{label} = call ptr @{label}(ptr @context, ptr @state, ptr @flag)',
                 f' %eq_{label} = call i1 @check(ptr %r_{label}, ptr %symbols, i64 %bucket, i32 %mode, i1 %bypass)',
                 f' %all_{label} = and i1 {previous}, %eq_{label}']
        previous = f'%all_{label}'
    main += [f' %ok = and i1 {previous}, true', ' %next = add i64 %i, 1',
             f' %done = icmp eq i64 %next, {len(rows)}', ' br i1 %done, label %exit, label %loop',
             'exit: %status = select i1 %ok, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(main) + '\n' + attrs, len(rows), hashes


def wrong_reader(body, step, width):
    for match in re.finditer(r'(%[\w.]+) = getelementptr i8, ptr %[\w.]+, i64 ' + str(step) + r'\b', body):
        if re.search(r'load i' + str(width) + ', ptr ' + re.escape(match[1]) + r'\b', body):
            update = match[0].rsplit(' ', 1)[0] + ' ' + str(step * 2)
            return body[:match.start()] + update + body[match.end():]
    raise ValueError('missing reader increment')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for option in ('comparison-dir', 'projected-dir', 'output-dir', 'llvm-opt'):
        parser.add_argument('--' + option, type=Path, required=True)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    proof = json.loads((args.projected_dir / 'report.json').read_text())
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    reference = json.loads((args.comparison_dir / 'report.json').read_text())
    if revision != proof['python_revision'] or revision != reference['python_revision']:
        parser.error('Python revision changed')
    args.output_dir.mkdir(parents=True, exist_ok=False)
    rows = []
    for identity, name in CASES.items():
        row = next(c for c in proof['cases'] if c['directory'] == identity)
        assert row['function'] == name and row['graph_matches'] and row['llvm_verified']
        saved, projected = args.comparison_dir / identity, args.projected_dir / identity
        assert digest(saved / 'input.ll') == row['input_sha256']
        for label in ('python', 'rust'):
            assert digest(saved / f'{label}.ll') == row['source_sha256'][label]
            assert digest(projected / f'{label}-projected.ll') == row['projection_sha256'][label]
        assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
        factory = skip_program if name == 'S_skipword' else encode_program
        source, scenarios_count, hashes = factory(saved, projected)
        path = args.output_dir / f'{identity}.ll'
        path.write_text(source)
        result = verify_run(args.llvm_opt, path)
        if result.returncode:
            raise ValueError(f'{name} execution failed: {result.returncode}: {result.stderr[:300]}')
        for label in ('rust', 'python_projected'):
            path = args.output_dir / f'{identity}-wrong-reader-{label}.ll'
            step, width = (1, 8) if name == 'S_skipword' else (2, 16)
            path.write_text(replace_function(source, label, lambda body: wrong_reader(body, step, width)))
            if verify_run(args.llvm_opt, path).returncode != 1:
                raise ValueError(f'{name} defined reader control did not fail its oracle')
        rows.append({'directory': identity, 'function': name, 'scenarios': scenarios_count,
                     'calls': scenarios_count * 5, 'negative_controls': 2, 'source_sha256': hashes})
        print(name, scenarios_count * 5, 'actual/source/projected calls; two defined controls pass', flush=True)
    report = {'python_revision': revision, 'cases': rows,
              'artifacts': {p.name: digest(p) for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')


if __name__ == '__main__':
    main()
