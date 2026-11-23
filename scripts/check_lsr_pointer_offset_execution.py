#!/usr/bin/env python3
"""Execute the actual fsm constructor and check every transition-table cell."""
import argparse
import json
from pathlib import Path
import re
import struct
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import byte_global, digest  # noqa: E402
from check_lsr_pointer_phase_execution import functions, replace_function, verify_run  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

PREFIX = '''
%class.state = type {[128 x ptr]}
@_ZTV3fsm = constant [4 x ptr] zeroinitializer
@object = global [3 x ptr] zeroinitializer, align 16
@allocation = global ptr null
@size = global i64 0
@calls = global i32 0
declare noalias ptr @malloc(i64)
declare void @free(ptr)
declare void @llvm.trap()
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
declare i32 @llvm.smax.i32(i32, i32)
define i32 @__gxx_personality_v0(...) { ret i32 0 }
define noalias noundef nonnull ptr @_Znam(i64 %size) {
entry:
 %p = call ptr @malloc(i64 %size)
 %null = icmp eq ptr %p, null
 br i1 %null, label %fail, label %success
fail: call void @llvm.trap()
 unreachable
success:
 call void @llvm.memset.p0.i64(ptr %p, i8 -91, i64 %size, i1 false)
 store ptr %p, ptr @allocation
 store i64 %size, ptr @size
 %old = load i32, ptr @calls
 %new = add i32 %old, 1
 store i32 %new, ptr @calls
 ret ptr %p
}
define void @setup() {
 call void @llvm.memset.p0.i64(ptr @object, i8 -91, i64 24, i1 false)
 store i32 0, ptr @calls
 ret void
}
define i1 @check(i64 %states, ptr %table) {
entry:
 %allocation = load ptr, ptr @allocation
 %size = load i64, ptr @size
 %wanted_size = mul i64 %states, 1024
 %size_ok = icmp eq i64 %size, %wanted_size
 %calls = load i32, ptr @calls
 %calls_ok = icmp eq i32 %calls, 1
 %vtable = load ptr, ptr @object
 %expected_vtable = getelementptr i8, ptr @_ZTV3fsm, i64 16
 %vtable_ok = icmp eq ptr %vtable, %expected_vtable
 %arrayp = getelementptr i8, ptr @object, i64 8
 %array = load ptr, ptr %arrayp
 %array_ok = icmp eq ptr %array, %allocation
 %sparep = getelementptr i8, ptr @object, i64 16
 %spare = load ptr, ptr %sparep
 %spare_ok = icmp eq ptr %spare, null
 %a = and i1 %size_ok, %calls_ok
 %b = and i1 %vtable_ok, %array_ok
 %ab = and i1 %a, %b
 %shape_ok = and i1 %ab, %spare_ok
 %cells = mul i64 %states, 128
 br i1 %shape_ok, label %loop, label %exit
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%ok, %loop]
 %cell = getelementptr ptr, ptr %array, i64 %i
 %actual = load ptr, ptr %cell
 %tp = getelementptr i32, ptr %table, i64 %i
 %target = load i32, ptr %tp
 %empty = icmp slt i32 %target, 0
 %index = sext i32 %target to i64
 %offset = mul i64 %index, 1024
 %address = getelementptr i8, ptr %array, i64 %offset
 %expected = select i1 %empty, ptr null, ptr %address
 %eq = icmp eq ptr %actual, %expected
 %ok = and i1 %all, %eq
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %cells
 br i1 %done, label %exit, label %loop
exit:
 %result = phi i1 [false, %entry], [%ok, %loop]
 call void @free(ptr %allocation)
 ret i1 %result
}
'''


def inputs():
    yield []
    yield [(1, 2, 65), (1, 3, 66)]
    for char in range(128):
        yield [(1, 0, char)]
    for states in (1, 2, 3, 7, 15):
        for length in (1, 2, 3, 7, 16, 31, 63):
            for seed in (0, 1, 17):
                edges = [(1 + (i * 7 + seed) % states, (i * 3 + seed) % (states + 1),
                          (i * 37 + seed) % 128) for i in range(length)]
                yield edges
    yield [(2, 3, 127), (2, 1, 127)]  # Last transition wins.
    yield [(3, 0, 0), (1, 3, 127), (3, 2, 0)]


def program(saved, projected):
    name = '_ZN3fsmC2EP6triple'
    dependencies = {'_ZTV3fsm', '_Znam', '__gxx_personality_v0', 'llvm.memset.p0.i64', 'llvm.smax.i32'}
    bodies, attrs, hashes = functions(saved, projected, name, dependencies)
    prefix, rows = PREFIX, []
    for index, edges in enumerate(inputs()):
        states = 1 + max([0, *(v for source, target, _ in edges for v in (source, target))])
        table = [-1] * (states * 128)
        for source, target, char in edges:
            assert 0 < source < states and 0 <= target < states and 0 <= char < 128
            table[source * 128 + char] = target
        data = b''.join(struct.pack('<iiB3x', *triple) for triple in [*edges, (0, 0, 0)])
        prefix += byte_global(f'input{index}', data).rstrip() + ', align 16\n'
        prefix += f'@table{index} = private constant [{len(table)} x i32] [' + ','.join(f'i32 {v}' for v in table) + ']\n'
        rows.append(f'{{ptr, i64, ptr}} {{ptr @input{index}, i64 {states}, ptr @table{index}}}')
    prefix += f'@rows = private constant [{len(rows)} x {{ptr, i64, ptr}}] [' + ','.join(rows) + ']\n'
    main = ['define i32 @main() {', 'entry: br label %loop', 'loop:',
            ' %i = phi i64 [0, %entry], [%next, %loop]', ' %all = phi i1 [true, %entry], [%ok, %loop]',
            f' %row = getelementptr [{len(rows)} x {{ptr, i64, ptr}}], ptr @rows, i64 0, i64 %i',
            ' %input = load ptr, ptr %row',
            ' %np = getelementptr {ptr, i64, ptr}, ptr %row, i32 0, i32 1', ' %n = load i64, ptr %np',
            ' %tp = getelementptr {ptr, i64, ptr}, ptr %row, i32 0, i32 2', ' %table = load ptr, ptr %tp']
    previous = '%all'
    for label in bodies:
        main += [' call void @setup()', f' call void @{label}(ptr @object, ptr %input)',
                 f' %eq_{label} = call i1 @check(i64 %n, ptr %table)', f' %all_{label} = and i1 {previous}, %eq_{label}']
        previous = f'%all_{label}'
    main += [f' %ok = and i1 {previous}, true', ' %next = add i64 %i, 1',
             f' %done = icmp eq i64 %next, {len(rows)}', ' br i1 %done, label %exit, label %loop',
             'exit: %status = select i1 %ok, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(main) + '\n' + attrs, len(rows), hashes


def wrong_field(body):
    for match in re.finditer(r'(%[\w.]+) = getelementptr i8, ptr %[\w.]+, i64 8\b', body):
        if re.search(r'load i8, ptr ' + re.escape(match[1]) + r'\b', body):
            return body[:match.start()] + match[0][:-1] + '9' + body[match.end():]
    raise ValueError('missing character field')


def omitted_transition(body):
    stores = list(re.finditer(r'^\s*store ptr %[\w.]+, ptr %[\w.]+, align 8[^\n]*', body, re.MULTILINE))
    if len(stores) != 2:
        raise ValueError('unexpected table and transition stores')
    store = stores[-1]
    return body[:store.start()] + body[store.end():]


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
    evidence = next(c for c in proof['cases'] if c['directory'] == 'case-00232')
    assert evidence['function'] == '_ZN3fsmC2EP6triple' and evidence['graph_matches'] and evidence['llvm_verified']
    saved, projected = args.comparison_dir / 'case-00232', args.projected_dir / 'case-00232'
    assert digest(saved / 'input.ll') == evidence['input_sha256']
    for label in ('python', 'rust'):
        assert digest(saved / f'{label}.ll') == evidence['source_sha256'][label]
        assert digest(projected / f'{label}-projected.ll') == evidence['projection_sha256'][label]
    assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
    args.output_dir.mkdir(parents=True, exist_ok=False)
    source, count, hashes = program(saved, projected)
    path = args.output_dir / 'fsm.ll'
    path.write_text(source)
    result = verify_run(args.llvm_opt, path)
    if result.returncode:
        raise ValueError(f'fsm state/cell oracle failed: {result.returncode}: {result.stderr[:300]}')
    for label in ('rust', 'python_projected'):
        for kind, mutate in [('wrong-character', wrong_field), ('omitted-transition', omitted_transition)]:
            path = args.output_dir / f'{label}-{kind}.ll'
            path.write_text(replace_function(source, label, mutate))
            if verify_run(args.llvm_opt, path).returncode != 1:
                raise ValueError('defined field/store control did not fail the transition oracle')
    report = {'python_revision': revision, 'directory': 'case-00232', 'scenarios': count,
              'calls': count * 5, 'source_sha256': hashes, 'negative_controls': 4,
              'scope': 'Actual constructor bodies with real fresh successful allocation, known vtable identity and no exception execution. Valid state IDs and every character 0..127; all transition cells, object fields and allocation sizes checked. Other methods/destruction, negative characters, exceptional allocation and overlapping object/input buffers are not executed.',
              'artifacts': {p.name: digest(p) for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('fsm:', count * 5, 'actual/source/projected constructor calls; four defined field/store controls pass', flush=True)


if __name__ == '__main__':
    main()
