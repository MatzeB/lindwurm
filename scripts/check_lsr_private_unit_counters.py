#!/usr/bin/env python3
"""Check private unit-counter predicates and existing integer update motion."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from check_lsr_counter_phases import verify  # noqa: E402
from check_lsr_stable_base_execution import field, main_loop  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_counter_phases import hoist_integer_counter_updates, normalize_private_unit_tests  # noqa: E402

SOURCE = '''define i16 @f(i8 noundef %seed, i8 noundef %bound, i16 %fuel) {
entry: br label %head
head:
 %c = phi i8 [%seed, %entry], [%u, %latch]
 %ticks = phi i16 [0, %entry], [%count, %latch]
 %count = add i16 %ticks, 1
 %cap = icmp eq i16 %count, %fuel
 br i1 %cap, label %exit, label %latch
latch:
 %u = add i8 %c, -1
 %test = icmp eq i8 %u, %bound
 br i1 %test, label %exit, label %head
exit: ret i16 %count
}
'''


def project(module):
    changes = normalize_private_unit_tests(module, 'f')
    moved = hoist_integer_counter_updates(module, 'f')
    links(module)
    assert normalize_private_unit_tests(module, 'f') == []
    assert hoist_integer_counter_updates(module, 'f') == 0
    return changes, moved


def fixtures(opt, output):
    annotation = '\n!0 = !{!"keep"}\n'
    cases = [
        (SOURCE, 1), (SOURCE.replace('%u, %bound', '%c, %bound'), 1),
        (SOURCE.replace('i8', 'i129'), 1),
        (SOURCE.replace('add i8 %c, -1', 'sub i8 %c, 1'), 1),
        (SOURCE.replace('i8 %u, %bound', 'i8 %bound, %u'), 1),
        (SOURCE.replace('icmp eq i8', 'icmp ne i8').replace(
            'br i1 %test, label %exit, label %head', 'br i1 %test, label %head, label %exit'), 1),
        (SOURCE.replace('i8 noundef %seed', 'i8 %seed'), 0),
        (SOURCE.replace('i8 noundef %bound', 'i8 %bound'), 0),
        (SOURCE.replace('add i8 %c', 'add nsw i8 %c'), 0),
        (SOURCE.replace('add i8 %c', 'add nuw i8 %c'), 0),
        (SOURCE.replace('add i8 %c, -1', 'add i8 %c, 2'), 0),
        (SOURCE.replace('icmp eq i8', 'icmp samesign eq i8'), 0),
        (SOURCE.replace('icmp eq i8', 'icmp ugt i8'), 0),
        (SOURCE.replace(' %cap =', ' %escape = zext i8 %c to i16\n %cap ='), 0),
        (SOURCE.replace(' %test =', ' %escape = zext i8 %u to i16\n %test ='), 0),
        (SOURCE.replace('i16 %fuel)', 'i16 %fuel, ptr %out)').replace(
            ' %test =', ' store i8 %c, ptr %out\n %test ='), 0),
        (SOURCE.replace('[%u, %latch]\n', '[%u, %latch], !annotation !0\n') + annotation, 0),
        (SOURCE.replace('i8 %c, -1\n', 'i8 %c, -1, !annotation !0\n') + annotation, 0),
        (SOURCE.replace('i8 %u, %bound\n', 'i8 %u, %bound, !annotation !0\n') + annotation, 0),
    ]
    for i, (source, expected) in enumerate(cases):
        module = parse_module(source)
        changed = normalize_private_unit_tests(module, 'f')
        assert len(changed) == expected, i
        assert normalize_private_unit_tests(module, 'f') == []
        links(module)
        verify(opt, output, f'unit-guard-{i}', printed(module))

    # Moving a promised update cannot change its flags or add consumers. The
    # original update's value may be poison on a bypass, where it stays unused.
    for flags in ('', 'nsw ', 'nuw ', 'nuw nsw '):
        module = parse_module(SOURCE.replace('add i8', 'add ' + flags + 'i8'))
        f = module.functions[0]
        update = next(i for b in f for i in b if i.name == 'u')
        before = (update.flags, list(update.uses))
        assert hoist_integer_counter_updates(module, 'f') == 1
        assert (update.flags, list(update.uses)) == before
        assert update.parent.name == 'head'
        assert hoist_integer_counter_updates(module, 'f') == 0
        links(module)
        verify(opt, output, 'motion-' + (flags.strip().replace(' ', '-') or 'plain'), printed(module))
    for operation in ('udiv i8 %c, 2', 'ashr i8 %c, 1', 'add i8 %c, -1, !annotation !0'):
        source = SOURCE.replace('add i8 %c, -1', operation) + annotation
        module = parse_module(source)
        update = next(i for b in module.functions[0] for i in b if i.name == 'u')
        assert hoist_integer_counter_updates(module, 'f') == 0
        assert update.parent.name == 'latch'
        verify(opt, output, 'motion-reject-' + operation.split()[0] + str(len(operation)), printed(module))
    module = parse_module(SOURCE.replace('i8 noundef %seed', 'i8 %seed'))
    assert hoist_integer_counter_updates(module, 'f') == 0
    verify(opt, output, 'motion-reject-choices', printed(module))
    eh = '''declare i32 @personality(...)
declare void @thrower()
define i16 @f(i8 noundef %seed, i8 noundef %bound) personality ptr @personality {
entry: invoke void @thrower() to label %exit unwind label %head
head:
 %c = phi i8 [%seed, %entry], [%u, %latch]
 %pad = landingpad {ptr, i32} cleanup
 %test = icmp eq i8 %c, %bound
 br i1 %test, label %exit, label %latch
latch:
 %u = add i8 %c, -1
 invoke void @thrower() to label %exit unwind label %head
exit: ret i16 0
}
'''
    module = parse_module(eh)
    assert normalize_private_unit_tests(module, 'f') == []
    assert hoist_integer_counter_updates(module, 'f') == 0
    verify(opt, output, 'motion-reject-eh', printed(module))
    return len(cases) + 9


def execute(opt, output, name, source, records, *, rebase):
    module = parse_module(source)
    if rebase:
        assert project(module)[0]
    else:
        assert hoist_integer_counter_updates(module, 'f') == 1
        assert hoist_integer_counter_updates(module, 'f') == 0
    bodies = {'original': source.replace('@f(', '@original('),
              'projected': printed(module).replace('@f(', '@projected(')}
    rows = ',\n'.join(f'%case {{i8 {s}, i8 {b}, i16 {f}, i16 {e}}}' for s, b, f, e in records)
    prefix = '%case = type {i8, i8, i16, i16}\n' + f'@rows = constant [{len(records)} x %case] [\n{rows}\n]\n'
    before = ''.join(field(i, kind, tag) for i, (kind, tag) in enumerate(
        [('i8', 'seed'), ('i8', 'bound'), ('i16', 'fuel'), ('i16', 'expected')]))
    harness = main_loop(len(records), bodies, before,
                        ' %actual = call i16 @$label(i8 %seed, i8 %bound, i16 %fuel)',
                        ' %ok = icmp eq i16 %actual, %expected')
    program = prefix + ''.join(bodies.values()) + harness
    verify(opt, output, name, program, execute=True)
    return program, 2 * len(records)


def executions(opt, output):
    calls = 0
    for direction in (1, -1):
        for current in (False, True):
            source = SOURCE.replace('add i8 %c, -1', f'add i8 %c, {direction}')
            if current:
                source = source.replace('i8 %u, %bound', 'i8 %c, %bound')
            records = []
            for seed in range(256):
                for bound in (0, 1, 63, 127, 128, 129, 254, 255):
                    for fuel in (1, 2, 7, 257):
                        # Enumerate the actual observed stream independently
                        # of the distance formula in the implementation.
                        value = seed
                        for turn in range(1, fuel + 1):
                            observed = value if current else (value + direction) % 256
                            if turn == fuel or observed == bound:
                                break
                            value = (value + direction) % 256
                        records.append((seed, bound, fuel, turn))
            program, count = execute(opt, output, f'unit-{direction}-{current}', source, records, rebase=True)
            calls += count
    # Defined bounds force an early exit immediately before an nsw/nuw update
    # would overflow. Hoisting may compute that poison but must not consume it.
    motion_calls = 0
    for tag, operation, samples in (
        ('nsw-up', 'add nsw i8 %c, 1', [(s, 255, n, n) for s in range(120, 128) for n in range(1, 129 - s)]),
        ('nsw-down', 'add nsw i8 %c, -1', [(s, 127, n, n) for s in range(-128, -120) for n in range(1, s + 130)]),
        ('nuw-up', 'add nuw i8 %c, 1', [(s, 37, n, n) for s in range(248, 256) for n in range(1, 257 - s)]),
        ('nuw-down', 'sub nuw i8 %c, 1', [(s, 37, n, n) for s in range(8) for n in range(1, s + 2)]),
    ):
        source = SOURCE.replace('add i8 %c, -1', operation)
        _, count = execute(opt, output, 'motion-' + tag, source, samples, rebase=False)
        motion_calls += count
    # Mutate only the projected definition; the original and oracle stay fixed.
    start = program.index('define i16 @projected(')
    end = program.index('\n}', start) + 2
    body = program[start:end]
    for name, mutated in (
        ('return', body.replace('ret i16 %count', 'ret i16 0')),
        ('seed', body.replace('%c = phi i8 [0, %entry]', '%c = phi i8 [1, %entry]')),
    ):
        assert mutated != body
        verify(opt, output, 'wrong-counter-' + name, program[:start] + mutated + program[end:], execute=True, success=False)
    return calls, motion_calls


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root))
    args.output_dir.mkdir(parents=True, exist_ok=False)
    checked = fixtures(args.llvm_opt, args.output_dir)
    calls, motion = executions(args.llvm_opt, args.output_dir)
    revision = subprocess.check_output(['git', '-C', str(args.python_root), 'rev-parse', 'HEAD'], text=True).strip()
    summary = {'python_revision': revision, 'fixtures': checked, 'private_unit_calls': calls,
               'poison_bypass_motion_calls': motion, 'defined_controls': 2,
               'sources_sha256': {p: hashlib.sha256(Path(__file__).with_name(p).read_bytes()).hexdigest()
                                  for p in ('lsr_counter_phases.py', Path(__file__).name)},
               'scope': 'Reduced private scalar equality counters, all defined i8 seeds and eight bounds, both unit strides/read phases, early exit and full-period wrap. Promised updates execute only on defined paths; newly computed bypass poison is unused. No corpus applications executed.'}
    (args.output_dir / 'report.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(f'{checked} fixtures; {calls} private unit calls; {motion} promised-update bypass calls; two controls rejected')


if __name__ == '__main__':
    main()
