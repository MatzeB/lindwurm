#!/usr/bin/env python3
"""Execute actual set_fderives phases and check its controlled closure interface."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_pointer_increment_execution import digest  # noqa: E402
from check_lsr_pointer_phase_execution import functions, replace_function, verify_run  # noqa: E402
from review_lsr_promises import unnamed  # noqa: E402

PREFIX = '''
%scenario = type {i32, i32, ptr, ptr, ptr, ptr, ptr, ptr}
@nvars = global i32 0
@ntokens = global i32 0
@nsyms = global i32 0
@rulesetsize = global i32 0
@varsetsize = global i32 0
@derives = global ptr null
@ritem = global ptr null
@rrhs = global ptr null
@firsts = global ptr null
@fderives = global ptr null
@alloc_calls = global i32 0
@free_calls = global i32 0
@rtc_calls = global i32 0
@alloc0 = global ptr null
@alloc1 = global ptr null
@size0 = global i32 0
@size1 = global i32 0
@bad = global i1 false
@expected_firsts = global ptr null
@expected_closure = global ptr null
declare noalias ptr @calloc(i64, i64)
declare void @free(ptr)
declare void @llvm.trap()
declare void @llvm.memcpy.p0.p0.i64(ptr, ptr, i64, i1 immarg)
define ptr @mallocate(i32 %bytes, ...) {
entry:
 %zero = icmp eq i32 %bytes, 0
 %safe = select i1 %zero, i32 1, i32 %bytes
 %size = zext i32 %safe to i64
 %allocation = call ptr @calloc(i64 1, i64 %size)
 %failed = icmp eq ptr %allocation, null
 br i1 %failed, label %error, label %record
error: call void @llvm.trap()
 unreachable
record:
 %calls = load i32, ptr @alloc_calls
 %next = add i32 %calls, 1
 store i32 %next, ptr @alloc_calls
 %first = icmp eq i32 %calls, 0
 %slot = select i1 %first, ptr @alloc0, ptr @alloc1
 %sizeslot = select i1 %first, ptr @size0, ptr @size1
 store ptr %allocation, ptr %slot
 store i32 %bytes, ptr %sizeslot
 ret ptr %allocation
}
define void @tracked_free(ptr %p) {
 %expected = load ptr, ptr @alloc1
 %correct = icmp eq ptr %p, %expected
 %bad = xor i1 %correct, true
 %oldbad = load i1, ptr @bad
 %newbad = or i1 %oldbad, %bad
 store i1 %newbad, ptr @bad
 %old = load i32, ptr @free_calls
 %new = add i32 %old, 1
 store i32 %new, ptr @free_calls
 call void @free(ptr %p)
 ret void
}
define i1 @equal_words(ptr %a, ptr %b, i64 %length) {
entry:
 %empty = icmp eq i64 %length, 0
 br i1 %empty, label %exit, label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%ok, %loop]
 %ap = getelementptr i32, ptr %a, i64 %i
 %bp = getelementptr i32, ptr %b, i64 %i
 %av = load i32, ptr %ap
 %bv = load i32, ptr %bp
 %eq = icmp eq i32 %av, %bv
 %ok = and i1 %all, %eq
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, %length
 br i1 %done, label %exit, label %loop
exit:
 %result = phi i1 [true, %entry], [%ok, %loop]
 ret i1 %result
}
define void @RTC(ptr %matrix, i32 %n) {
 %expected_n = load i32, ptr @nvars
 %count_ok = icmp eq i32 %n, %expected_n
 %expected_p = load ptr, ptr @alloc1
 %pointer_ok = icmp eq ptr %matrix, %expected_p
 %cols = load i32, ptr @varsetsize
 %size = mul i32 %n, %cols
 %length = zext i32 %size to i64
 %wanted = load ptr, ptr @expected_firsts
 %data_ok = call i1 @equal_words(ptr %matrix, ptr %wanted, i64 %length)
 %a = and i1 %count_ok, %pointer_ok
 %ok = and i1 %a, %data_ok
 %bad = xor i1 %ok, true
 %oldbad = load i1, ptr @bad
 %newbad = or i1 %bad, %oldbad
 store i1 %newbad, ptr @bad
 %old = load i32, ptr @rtc_calls
 %new = add i32 %old, 1
 store i32 %new, ptr @rtc_calls
 %closure = load ptr, ptr @expected_closure
 %bytes = mul i64 %length, 4
 call void @llvm.memcpy.p0.p0.i64(ptr %matrix, ptr %closure, i64 %bytes, i1 false)
 ret void
}
define void @setup(ptr %case) {
 %np = getelementptr %scenario, ptr %case, i32 0, i32 0
 %rp = getelementptr %scenario, ptr %case, i32 0, i32 1
 %dp = getelementptr %scenario, ptr %case, i32 0, i32 2
 %hp = getelementptr %scenario, ptr %case, i32 0, i32 3
 %ip = getelementptr %scenario, ptr %case, i32 0, i32 4
 %fp = getelementptr %scenario, ptr %case, i32 0, i32 5
 %cp = getelementptr %scenario, ptr %case, i32 0, i32 6
 %n = load i32, ptr %np
 %r = load i32, ptr %rp
 %d = load ptr, ptr %dp
 %h = load ptr, ptr %hp
 %i = load ptr, ptr %ip
 %f = load ptr, ptr %fp
 %c = load ptr, ptr %cp
 store i32 %n, ptr @nvars
 store i32 %n, ptr @nsyms
 store i32 0, ptr @ntokens
 store i32 %r, ptr @rulesetsize
 store i32 -1, ptr @varsetsize
 store ptr %d, ptr @derives
 store ptr %h, ptr @rrhs
 store ptr %i, ptr @ritem
 store ptr %f, ptr @expected_firsts
 store ptr %c, ptr @expected_closure
 store i32 0, ptr @alloc_calls
 store i32 0, ptr @free_calls
 store i32 0, ptr @rtc_calls
 store i1 false, ptr @bad
 ret void
}
define i1 @check(ptr %case) {
 %n = load i32, ptr %case
 %rp = getelementptr %scenario, ptr %case, i32 0, i32 1
 %r = load i32, ptr %rp
 %ep = getelementptr %scenario, ptr %case, i32 0, i32 7
 %expected = load ptr, ptr %ep
 %nr = mul i32 %n, %r
 %length = zext i32 %nr to i64
 %data = load ptr, ptr @alloc0
 %data_ok = call i1 @equal_words(ptr %data, ptr %expected, i64 %length)
 %biased = load ptr, ptr @fderives
 %pointer_ok = icmp eq ptr %data, %biased
 %cols = load i32, ptr @varsetsize
 %rounded = add i32 %n, 31
 %expected_cols = udiv i32 %rounded, 32
 %cols_ok = icmp eq i32 %cols, %expected_cols
 %ac = load i32, ptr @alloc_calls
 %fc = load i32, ptr @free_calls
 %rc = load i32, ptr @rtc_calls
 %ac_ok = icmp eq i32 %ac, 2
 %fc_ok = icmp eq i32 %fc, 1
 %rc_ok = icmp eq i32 %rc, 1
 %size0 = load i32, ptr @size0
 %size1 = load i32, ptr @size1
 %wanted0 = mul i32 %nr, 4
 %nc = mul i32 %n, %expected_cols
 %wanted1 = mul i32 %nc, 4
 %s0_ok = icmp eq i32 %size0, %wanted0
 %s1_ok = icmp eq i32 %size1, %wanted1
 %bad = load i1, ptr @bad
 %no_bad = xor i1 %bad, true
 %a = and i1 %data_ok, %pointer_ok
 %b = and i1 %cols_ok, %ac_ok
 %c = and i1 %fc_ok, %rc_ok
 %d = and i1 %s0_ok, %s1_ok
 %ab = and i1 %a, %b
 %cd = and i1 %c, %d
 %abcd = and i1 %ab, %cd
 %result = and i1 %abcd, %no_bad
 call void @free(ptr %data)
 ret i1 %result
}
'''


def array(name, values, width):
    values = values or [0]
    return f'@{name} = private constant [{len(values)} x i{width}] [' + ','.join(f'i{width} {v}' for v in values) + ']\n'


def words(rows, columns):
    result = []
    for row in rows:
        values = [0] * columns
        for bit in row:
            values[bit // 32] |= 1 << (bit % 32)
        result.extend(values)
    return result


def grammar(n, pattern, seed):
    lists, targets = [], [-1]
    for i in range(n):
        count = (0, 1, 1, 1, 3, i % 5, 2)[pattern]
        rules = []
        for j in range(count):
            target = (i if pattern == 1 else (i + 1 if pattern == 2 else (i * (seed + 1) + j * 7 + 1) % n))
            if pattern == 2 and i == n - 1 or pattern == 5 and (i + j) % 2 == 0:
                target = -1
            rules.append(len(targets))
            targets.append(target)
        lists.append(rules)
    first = [{targets[r] for r in rules if targets[r] >= 0} for rules in lists]
    closure = [row | {i} for i, row in enumerate(first)]
    for k in range(n):
        for i in range(n):
            if k in closure[i]:
                closure[i] |= closure[k]
    derived = [set().union(*(set(lists[j]) for j in row)) for row in closure]
    return lists, targets, first, closure, derived


def program(saved, projected):
    deps = {'nvars', 'ntokens', 'nsyms', 'rulesetsize', 'varsetsize', 'derives', 'rrhs', 'ritem',
            'fderives', 'firsts', 'mallocate', 'RTC', 'free'}
    bodies, attrs, hashes = functions(saved, projected, 'set_fderives', deps)
    bodies = {name: body.replace('@free(', '@tracked_free(') for name, body in bodies.items()}
    prefix, rows = PREFIX, []
    configurations = [(0, 0, 0)] + [(n, p, s) for n in (1, 2, 3, 7, 31, 32, 33, 65) for p in range(7) for s in (0, 1)]
    for index, (n, pattern, seed) in enumerate(configurations):
        lists, targets, first, closure, derived = grammar(n, pattern, seed)
        columns = (n + 31) // 32
        rulesize = (len(targets) - 1 + 32) // 32
        for i, rules in enumerate(lists):
            # Negative tails terminate both +2 and wrong +4 byte readers.
            prefix += array(f'list{index}_{i}', rules + [-1] * 64, 16)
        pointers = [f'ptr @list{index}_{i}' for i in range(n)] or ['ptr null']
        prefix += f'@lists{index} = private constant [{len(pointers)} x ptr] [' + ','.join(pointers) + ']\n'
        prefix += array(f'rrhs{index}', list(range(len(targets))), 16)
        prefix += array(f'ritem{index}', targets, 16)
        prefix += array(f'first{index}', words(first, columns), 32)
        prefix += array(f'closure{index}', words(closure, columns), 32)
        prefix += array(f'derived{index}', words(derived, rulesize), 32)
        rows.append(f'%scenario {{i32 {n}, i32 {rulesize}, ptr @lists{index}, ptr @rrhs{index}, ptr @ritem{index}, ptr @first{index}, ptr @closure{index}, ptr @derived{index}}}')
    prefix += f'@rows = private constant [{len(rows)} x %scenario] [' + ','.join(rows) + ']\n'
    main = ['define i32 @main() {', 'entry: br label %loop', 'loop:',
            ' %i = phi i64 [0, %entry], [%next, %loop]', ' %all = phi i1 [true, %entry], [%ok, %loop]',
            f' %case = getelementptr [{len(rows)} x %scenario], ptr @rows, i64 0, i64 %i']
    previous = '%all'
    for label in bodies:
        main += [' call void @setup(ptr %case)', f' call void @{label}()', f' %eq_{label} = call i1 @check(ptr %case)',
                 f' %all_{label} = and i1 {previous}, %eq_{label}']
        previous = f'%all_{label}'
    main += [f' %ok = and i1 {previous}, true', ' %next = add i64 %i, 1',
             f' %done = icmp eq i64 %next, {len(rows)}', ' br i1 %done, label %exit, label %loop',
             'exit: %status = select i1 %ok, i32 0, i32 1', ' ret i32 %status', '}']
    return prefix + ''.join(bodies.values()) + '\n'.join(main) + '\n' + attrs, len(rows), hashes


def wrong_reader(body, which):
    candidates = [m for m in re.finditer(r'(%[\w.]+) = getelementptr i8, ptr %[\w.]+, i64 2\b', body)
                  if re.search(r'load i16, ptr ' + re.escape(m[1]) + r'\b', body)]
    if len(candidates) != 2:
        raise ValueError('expected both recurrence readers')
    m = candidates[which]
    return body[:m.start()] + m[0][:-1] + '4' + body[m.end():]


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
    evidence = next(c for c in proof['cases'] if c['directory'] == 'case-00276')
    assert evidence['function'] == 'set_fderives' and evidence['graph_matches'] and evidence['llvm_verified']
    saved, projected = args.comparison_dir / 'case-00276', args.projected_dir / 'case-00276'
    assert digest(saved / 'input.ll') == evidence['input_sha256']
    for label in ('python', 'rust'):
        assert digest(saved / f'{label}.ll') == evidence['source_sha256'][label]
        assert digest(projected / f'{label}-projected.ll') == evidence['projection_sha256'][label]
    assert unnamed((saved / 'rust-output.ll').read_text()) == (saved / 'rust.ll').read_text()
    args.output_dir.mkdir(parents=True, exist_ok=False)
    source, count, hashes = program(saved, projected)
    path = args.output_dir / 'set-fderives.ll'
    path.write_text(source)
    result = verify_run(args.llvm_opt, path)
    if result.returncode:
        raise ValueError(f'actual grammar oracle failed: {result.returncode}: {result.stderr[:300]}')
    for label in ('rust', 'python_projected'):
        for which in (0, 1):
            path = args.output_dir / f'wrong-reader-{label}-{which}.ll'
            path.write_text(replace_function(source, label, lambda body: wrong_reader(body, which)))
            if verify_run(args.llvm_opt, path).returncode != 1:
                raise ValueError('defined reader control did not fail the first/derived-set oracle')
    report = {'python_revision': revision, 'directory': 'case-00276', 'scenarios': count,
              'calls': count * 5, 'source_sha256': hashes, 'negative_controls': 4,
              'scope': 'Actual five functions with zeroed real allocations and a checked oracle closure interface. ntokens=0 avoids the original input biased inbounds pointer being outside its allocation. nvars in {0,1,2,3,7,31,32,33,65}; word/rule bitset boundaries, empty lists, terminals, cycles and varied rule lists.',
              'artifacts': {p.name: digest(p) for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print('set_fderives:', count * 5, 'actual/source/projected calls; four defined reader controls pass', flush=True)


if __name__ == '__main__':
    main()
