#!/usr/bin/env python3
"""Check modular counter views, observed updates, and property boundaries."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_cleanup_review import delete_unused_pure  # noqa: E402
from lsr_counter_bits import normalize_low_bit_views, share_constant_integer_counters  # noqa: E402

SOURCE = '''define i64 @f(i16 %trips, i16 %early, ptr %out) {
entry: br label %head
head:
 %wide = phi i8 [1, %entry], [%wn, %latch]
 %small = phi i3 [1, %entry], [%sn, %latch]
 %i = phi i16 [0, %entry], [%next, %latch]
 %hash = phi i64 [0, %entry], [%sum, %latch]
 %mask = and i8 %wide, 7
 br label %body
body:
 %wn = add i8 %wide, 1
 %current = zext i3 %small to i8
 %x = zext i8 %current to i64
 %y = zext i8 %mask to i64
 %mixed = mul i64 %hash, 131
 %one = add i64 %mixed, %x
 %two = add i64 %one, %y
 br label %latch
latch:
 %sn = add i3 %small, 1
 %u = zext i3 %sn to i64
 %sum = add i64 %two, %u
 store i64 %sum, ptr %out
 %next = add i16 %i, 1
 %last = icmp eq i16 %next, %trips
 %stop = icmp eq i16 %next, %early
 %done = or i1 %last, %stop
 br i1 %done, label %exit, label %head
exit: ret i64 %sum
}
'''


def project(module):
    counters = share_constant_integer_counters(module, 'f')
    views = normalize_low_bit_views(module, 'f')
    delete_unused_pure(module, 'f')
    links(module)
    return counters, views


def execution_program(projected, source=SOURCE, phase=0):
    from check_lsr_pointer_differences import extract
    original, _ = extract(source, 'f', 'original', set())
    rewritten, _ = extract(projected, 'f', 'projected', set())
    text = '@out = global i64 0\n' + original + rewritten + 'define i32 @main() {\nentry:\n'
    previous, calls = 'true', 0
    for trips in (*range(1, 18), 31, 64, 127, 128, 255, 256, 257, 511):
        for early in (0, 1, 7, 8, 17, 255, 256, 257):
            count = min(trips, early) if early else trips
            expected = 0
            for i in range(count):
                expected = (expected * 131 + ((1 + i) % 8) + ((1 + i + phase) % 8) + ((2 + i + phase) % 8)) % (1 << 64)
            for name in ('original', 'projected'):
                k = calls
                text += f''' store i64 {expected ^ 1}, ptr @out
 %r{k} = call i64 @{name}(i16 {trips}, i16 {early}, ptr @out)
 %v{k} = load i64, ptr @out
 %ret{k} = icmp eq i64 %r{k}, {expected}
 %mem{k} = icmp eq i64 %v{k}, {expected}
 %both{k} = and i1 %ret{k}, %mem{k}
 %all{k} = and i1 {previous}, %both{k}
'''
                previous = f'%all{k}'
                calls += 1
    return text + f' %status = select i1 {previous}, i32 0, i32 1\n ret i32 %status\n}}\n', calls


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path)
    parser.add_argument('--output-dir', type=Path)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    # Exhaust every seed/step at small widths, including different wide high
    # bits and repeated wrap. This proves a relation, not a bounded-trip guess.
    identities = 0
    for wide_bits in range(2, 6):
        for small_bits in range(1, wide_bits):
            for seed in range(1 << wide_bits):
                for step in range(1 << wide_bits):
                    wide, small = seed, seed % (1 << small_bits)
                    for _ in range(2 * (1 << wide_bits)):
                        assert small == wide % (1 << small_bits)
                        wide = (wide + step) % (1 << wide_bits)
                        small = (small + step) % (1 << small_bits)
                    identities += 1
    swapped = SOURCE.replace('[1, %entry], [%sn, %latch]', '[%sn, %latch], [1, %entry]')
    same = SOURCE.replace('i3', 'i8').replace('%current = zext i8 %small to i8', '%current = add i8 %small, 0')
    conditional = SOURCE.replace('i16 %trips,', 'i1 %enter, i16 %trips,').replace(
        'entry: br label %head', 'entry: br i1 %enter, label %head, label %bypass')
    conditional = conditional.replace('exit: ret i64 %sum', 'bypass: ret i64 0\nexit: ret i64 %sum')
    high_bits = SOURCE.replace('phi i8 [1,', 'phi i8 [9,').replace('%wide, 1', '%wide, 9')
    negative = SOURCE.replace('%wide, 1', '%wide, -1').replace('%small, 1', '%small, -1')
    positives = [SOURCE, swapped, same, conditional, high_bits, negative]
    witnesses = []
    for source in positives:
        module = parse_module(source)
        counters, views = project(module)
        assert counters['phis'] == 1
        assert counters['truncated_views'] == (0 if source == same else 1)
        if source != same:
            assert views == {'casts': 1, 'shared_masks': 1}
        output = printed(module)
        assert project(module) == ({'phis': 0, 'truncated_views': 0}, {'casts': 0, 'shared_masks': 0})
        assert printed(module) == output
        witnesses.append(output)
    phase_source = SOURCE.replace('phi i3 [1,', 'phi i3 [2,').replace(
        'entry: br', 'entry: %unit_step = add i16 0, 1\n br').replace('%next = add i16 %i, 1', '%next = add i16 %i, %unit_step')
    module = parse_module(phase_source)
    assert share_constant_integer_counters(module, 'f', updated_views=True) == {
        'phis': 1, 'truncated_views': 1, 'updated_views': 1}
    normalize_low_bit_views(module, 'f')
    delete_unused_pure(module, 'f')
    links(module)
    phase_witness = printed(module)
    assert share_constant_integer_counters(module, 'f', updated_views=True)['phis'] == 0
    # Also cover the update already being the first non-PHI instruction.
    at_anchor = phase_source.replace(' %wn = add i8 %wide, 1\n', '').replace(
        ' %mask =', ' %wn = add i8 %wide, 1\n %mask =')
    module = parse_module(at_anchor)
    assert share_constant_integer_counters(module, 'f', updated_views=True)['updated_views'] == 1
    links(module)
    anchor_witness = printed(module)
    phase_guards = [phase_source.replace('%wn = add', '%wn = add nsw'),
                    phase_source.replace('%sn = add', '%sn = add nuw'),
                    phase_source.replace('phi i3 [2,', 'phi i3 [3,'),
                    phase_source.replace('%small, 1', '%small, 2')]
    for source in phase_guards:
        assert share_constant_integer_counters(parse_module(source), 'f', updated_views=True)['phis'] == 0
    guards = [SOURCE.replace('%wn = add', '%wn = add nuw'),
              SOURCE.replace('%wn = add', '%wn = add nsw'),
              SOURCE.replace('%sn = add', '%sn = add nuw'),
              SOURCE.replace('%sn = add', '%sn = add nsw'),
              SOURCE.replace('phi i3 [1,', 'phi i3 [2,'),
              SOURCE.replace('%small, 1', '%small, 2'),
              SOURCE.replace('phi i3 [1,', 'phi i3 [undef,'),
              SOURCE.replace('phi i8 [1,', 'phi i8 [poison,'),
              SOURCE.replace('entry: br', 'entry: %fixed = freeze i8 undef\n br').replace('phi i8 [1,', 'phi i8 [%fixed,'),
              SOURCE.replace('%small, 1\n', '%small, 1, !test !0\n') + '!0 = !{}\n',
              SOURCE.replace('i3 [1, %entry], [%sn, %latch]\n', 'i3 [1, %entry], [%sn, %latch], !test !0\n') + '!0 = !{}\n',
              SOURCE.replace('%sn = add i3 %small', '%sn = add i3 0')]
    for source in guards:
        module = parse_module(source)
        before = printed(module)
        assert share_constant_integer_counters(module, 'f')['phis'] == 0
        assert printed(module) == before
        links(module)
    view = '''define i8 @f(i8 noundef %x) {
entry:
 %low = and i8 %x, 7
 br label %body
body:
 %tr = trunc i8 %x to i3
 %ext = zext i3 %tr to i8
 %sum = add i8 %ext, %low
 ret i8 %sum
}
'''
    module = parse_module(view)
    assert normalize_low_bit_views(module, 'f') == {'casts': 1, 'shared_masks': 1}
    links(module)
    cast_guards = [view.replace('trunc i8', 'trunc nuw i8'), view.replace('zext i3', 'zext nneg i3'),
                   view.replace('i8 noundef', 'i8'),
                   view.replace('to i3\n', 'to i3, !test !0\n') + '!0 = !{}\n']
    for source in cast_guards:
        module = parse_module(source)
        assert normalize_low_bit_views(module, 'f') == {'casts': 0, 'shared_masks': 0}
        links(module)
    # A sibling's mask does not dominate the cast; retain the newly made mask.
    diamond = view.replace('i8 noundef %x)', 'i8 noundef %x, i1 %c)').replace(
        'entry:\n %low', 'entry: br i1 %c, label %left, label %body\nleft:\n %low').replace(
        '%sum = add i8 %ext, %low', '%sum = add i8 %ext, 0')
    module = parse_module(diamond)
    assert normalize_low_bit_views(module, 'f') == {'casts': 1, 'shared_masks': 0}
    links(module)
    print(identities, 'exhaustive seed/step identities;', len(positives), 'positives;',
          len(guards) + len(cast_guards) + 1, 'recurrence/cast/dominance guards pass')
    print('updated views: two placement positives and four phase/property guards pass')
    if args.llvm_opt:
        from check_lsr_pointer_phase_execution import replace_function, verify_run
        with tempfile.TemporaryDirectory(prefix='lsr-counter-bits-') as temp:
            directory = args.output_dir or Path(temp)
            if args.output_dir:
                directory.mkdir(parents=True, exist_ok=False)
            sources = [*positives, *witnesses, *guards, view, *cast_guards, diamond,
                       phase_source, phase_witness, at_anchor, anchor_witness, *phase_guards]
            for i, source in enumerate(sources):
                path = Path(temp) / f'{i}.ll'
                path.write_text(source)
                subprocess.run([str(args.llvm_opt), '-passes=verify', '-disable-output', str(path)], check=True, capture_output=True, timeout=30)
            source, calls = execution_program(witnesses[0])
            path = directory / 'counter-bits.ll'
            path.write_text(source)
            assert verify_run(args.llvm_opt, path).returncode == 0
            phased, phase_calls = execution_program(phase_witness, phase_source, 1)
            phase_path = directory / 'counter-phase.ll'
            phase_path.write_text(phased)
            assert verify_run(args.llvm_opt, phase_path).returncode == 0
            for i, mutate in enumerate([lambda b: b.replace(', 7\n', ', 3\n', 1),
                                        lambda b: re.sub(r'(?m)^[ \t]*store i64 [^\n]+\n', '', b, count=1)]):
                path = directory / f'control-{i}.ll'
                path.write_text(replace_function(source, 'projected', mutate))
                assert verify_run(args.llvm_opt, path).returncode == 1
            report = {'seed_step_identities': identities, 'verified_fixtures': len(sources), 'calls': calls + phase_calls,
                      'negative_controls': 2, 'fixture_sha256': [hashlib.sha256(s.encode()).hexdigest() for s in sources],
                      'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in directory.glob('*.ll')}}
            (directory / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
            print(len(sources), 'fixtures LLVM-verify;', calls + phase_calls, 'execution calls and two defined controls pass')


if __name__ == '__main__':
    main()
