#!/usr/bin/env python3
"""Check affine recurrence views, strict dependencies and bounded scaled exits."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from check_lsr_pointer_differences import extract  # noqa: E402
from check_lsr_pointer_phase_execution import replace_function, verify_run  # noqa: E402
from check_lsr_stable_base_execution import field, main_loop  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_affine_counters import (  # noqa: E402
    iteration_updates, normalize_affine_cycles, normalize_affine_observations, normalize_bounded_scaled_tests,
)
from lsr_cleanup_review import delete_unused_pure, share_dominating_integer_arithmetic, share_stable_pure  # noqa: E402

SOURCE = '''target datalayout = "e-p:64:64:64:64"
define i64 @f(i64 noundef %seed, ptr noundef %base, i16 %trips, i16 %early, ptr %out) {
entry:
 %base_int = ptrtoint ptr %base to i64
 br label %head
head:
 %iv = phi i64 [%seed, %entry], [%ni, %latch]
 %pv = phi ptr [%base, %entry], [%np, %latch]
 %fuel = phi i16 [0, %entry], [%fn, %latch]
 %hash = phi i64 [0, %entry], [%sum, %latch]
 br label %body
body:
 %ni = add i64 %iv, 3
 %np = getelementptr i8, ptr %pv, i64 -8
 %pi = ptrtoint ptr %pv to i64
 %pni = ptrtoint ptr %np to i64
 %off = sub i64 %pi, %base_int
 %noff = sub i64 %pni, %base_int
 %v0 = mul i64 %iv, 131
 %v1 = add i64 %v0, %ni
 %p0 = mul i64 %off, 17
 %p1 = add i64 %p0, %noff
 %mixed = xor i64 %v1, %p1
 %roll = mul i64 %hash, 65599
 %sum = add i64 %roll, %mixed
 br label %latch
latch:
 store i64 %iv, ptr %out
 %o1 = getelementptr i64, ptr %out, i64 1
 store i64 %ni, ptr %o1
 %o2 = getelementptr i64, ptr %out, i64 2
 store i64 %off, ptr %o2
 %o3 = getelementptr i64, ptr %out, i64 3
 store i64 %noff, ptr %o3
 %o4 = getelementptr i64, ptr %out, i64 4
 store i64 %sum, ptr %o4
 %fn = add i16 %fuel, 1
 %last = icmp eq i16 %fn, %trips
 %stop = icmp eq i16 %fn, %early
 %done = or i1 %last, %stop
 br i1 %done, label %exit, label %head
exit: ret i64 %sum
}
'''

SCALED = '''define i64 @f(i64 noundef %n) {
entry:
 %bound = and i64 %n, 7
 %nonzero = icmp ne i64 %bound, 0
 br i1 %nonzero, label %enter, label %bypass
enter: br label %head
head:
 %i = phi i64 [1, %enter], [%next, %head]
 %next = add i64 %i, 1
 %left = mul i64 %i, 8
 %right = mul i64 %bound, 8
 %done = icmp eq i64 %left, %right
 br i1 %done, label %exit, label %head
exit: ret i64 %i
bypass: ret i64 0
}
'''


def project(module):
    counters = normalize_affine_cycles(module, 'f')
    observations = normalize_affine_observations(module, 'f')
    scaled = normalize_bounded_scaled_tests(module, 'f')
    delete_unused_pure(module, 'f')
    updates = iteration_updates(module, 'f')
    share_stable_pure(module, 'f', excluded=updates)
    share_dominating_integer_arithmetic(module, 'f', excluded=updates)
    delete_unused_pure(module, 'f')
    links(module)
    return counters, observations, scaled


def verify(opt, directory, name, source):
    path = directory / f'{name}.ll'
    path.write_text(source)
    subprocess.run([str(opt), '-passes=verify', '-disable-output', str(path)], check=True, capture_output=True, timeout=30)


def fixture_checks(opt, directory):
    checked = 0
    # Each rejection still leaves the independent eligible recurrence available.
    guards = [
        (SOURCE.replace('i64 noundef %seed', 'i64 %seed'), 1),
        (SOURCE.replace('ptr noundef %base', 'ptr %base'), 1),
        (SOURCE.replace('noundef ', ''), 0),
        (SOURCE.replace('%ni = add i64', '%ni = add nsw i64'), 1),
        (SOURCE.replace('%ni = add i64', '%ni = add nuw i64'), 1),
        (SOURCE.replace('%iv = phi i64 [%seed, %entry], [%ni, %latch]', '%iv = phi i64 [%seed, %entry], [%ni, %latch], !annotation !0') + '\n!0 = !{!"keep"}\n', 1),
        (SOURCE.replace('%iv, 3\n', '%iv, 3, !annotation !0\n') + '\n!0 = !{!"keep"}\n', 1),
        (SOURCE.replace('%np = getelementptr i8', '%np = getelementptr inbounds i8'), 1),
        (SOURCE.replace('%np = getelementptr i8', '%np = getelementptr nusw i8'), 1),
        (SOURCE.replace('%pv, i64 -8\n', '%pv, i64 -8, !annotation !0\n') + '\n!0 = !{!"keep"}\n', 1),
        (SOURCE.replace('e-p:64:64:64:64', 'e-p:64:64:64:32'), 1),
        (SOURCE.replace('e-p:64:64:64:64', 'e-p:64:64:64:64-p1:64:64-ni:1')
         .replace('ptr noundef %base', 'ptr addrspace(1) noundef %base').replace('%pv = phi ptr ', '%pv = phi ptr addrspace(1) ')
         .replace('ptr %pv', 'ptr addrspace(1) %pv').replace('ptr %base to', 'ptr addrspace(1) %base to').replace('ptr %np to', 'ptr addrspace(1) %np to'), 1),
        (SOURCE.replace('%ni = add i64 %iv, 3', '%ni = add i64 3, %iv'), 1),
        (SOURCE.replace('%np = getelementptr i8, ptr %pv, i64 -8', '%np = getelementptr i8, ptr %pv, i64 %seed'), 1),
    ]
    for i, (source, expected) in enumerate(guards):
        module = parse_module(source)
        assert normalize_affine_cycles(module, 'f')['cycles'] == expected, i
        links(module)
        verify(opt, directory, f'cycle-guard-{i}', printed(module))
        checked += 1
    # All current and update uses are live. The original first non-PHI is an
    # update that is erased; later view insertion must keep a live anchor.
    self_loop = SOURCE.replace(' br label %body\nbody:\n', '').replace(' br label %latch\nlatch:\n', '').replace('%latch]', '%head]')
    module = parse_module(self_loop)
    assert project(module)[0]['cycles'] == 2
    verify(opt, directory, 'header-updates', printed(module))
    checked += 1
    subtraction = parse_module(SOURCE.replace('%ni = add i64 %iv, 3', '%ni = sub i64 %iv, 3'))
    assert project(subtraction)[0]['cycles'] == 2
    verify(opt, directory, 'subtraction-update', printed(subtraction))
    checked += 1
    # EH pads keep mandatory first placement.
    eh = '''declare i32 @personality(...)
declare void @might_throw()
define i64 @f(i64 noundef %seed) personality ptr @personality {
entry: invoke void @might_throw() to label %exit unwind label %head
head:
 %iv = phi i64 [%seed, %entry], [%next, %latch]
 %pad = landingpad {ptr, i32} cleanup
 br label %latch
latch:
 %next = add i64 %iv, 1
 invoke void @might_throw() to label %exit unwind label %head
exit: ret i64 0
}
'''
    module = parse_module(eh)
    assert normalize_affine_cycles(module, 'f') == {'cycles': 0, 'headers': 0}
    verify(opt, directory, 'exception-pad', printed(module))
    checked += 1
    # Cancelled coefficients still consume their potentially poison roots.
    poison = '''define i64 @f(i64 noundef %x) {
entry:
 %p = add nsw i64 %x, 1
 %cancel = sub i64 %p, %p
 ret i64 %cancel
}
'''
    module = parse_module(poison)
    project(module)
    from llvm_ir.instructions import Add, Freeze, Mul
    values = [i for f in module.functions for b in f for i in b]
    root = next(i for i in values if isinstance(i, Add) and i.flags)
    assert any(isinstance(i, Mul) and i.operands[0] is root and i.operands[1].value == 0 for i in values)
    verify(opt, directory, 'cancelled-poison-dependency', printed(module))
    checked += 1
    choices = '''define i64 @f() {
entry:
 %a = freeze i64 undef
 %b = freeze i64 undef
 %x = add i64 %a, 1
 %y = sub i64 %x, %b
 ret i64 %y
}
'''
    module = parse_module(choices)
    project(module)
    freezes = [i for f in module.functions for b in f for i in b if isinstance(i, Freeze)]
    assert len(freezes) == 2 and all(f.uses for f in freezes)
    verify(opt, directory, 'independent-freezes', printed(module))
    checked += 1
    independent = SOURCE.replace('entry:\n', 'entry:\n %a = freeze i64 undef\n %b = freeze i64 undef\n').replace(
        '%iv = phi i64 [%seed,', '%iv = phi i64 [%a,').replace(
        ' %fuel = phi', ' %other = phi i64 [%b, %entry], [%other_next, %latch]\n %fuel = phi').replace(
        ' %ni = add', ' %other_next = add i64 %other, 3\n %both = add i64 %iv, %other\n %ni = add').replace(
        '%v0 = mul i64 %iv', '%v0 = mul i64 %both')
    module = parse_module(independent)
    assert project(module)[0]['cycles'] == 3
    freezes = [i for f in module.functions for b in f for i in b if isinstance(i, Freeze)]
    assert len(freezes) == 2 and all(f.uses for f in freezes)
    verify(opt, directory, 'independent-cycle-seeds', printed(module))
    checked += 1
    for i, expression in enumerate(('add i64 %x, 1', 'shl i64 %x, %shift', 'udiv i64 %x, 3')):
        source = f'define i64 @f(i64 %x, i64 noundef %shift) {{\nentry:\n %y = {expression}\n ret i64 %y\n}}\n'
        module = parse_module(source)
        assert normalize_affine_observations(module, 'f') == 0
        verify(opt, directory, f'opaque-choice-{i}', printed(module))
        checked += 1
    # This stage does not fold vectors or widen narrower recurrences.
    vector = 'define <2 x i64> @f(<2 x i64> noundef %x) {\nentry:\n %a = add <2 x i64> %x, <i64 1, i64 1>\n ret <2 x i64> %a\n}\n'
    module = parse_module(vector)
    assert normalize_affine_observations(module, 'f') == 0
    verify(opt, directory, 'vector-boundary', printed(module))
    checked += 1
    scaled_guards = [
        SCALED.replace('%i = phi i64 [1,', '%i = phi i64 [2,'),
        SCALED.replace('%i, 1\n', '%i, 2\n'),
        SCALED.replace('%i, 8', '%i, 3').replace('%bound, 8', '%bound, 3'),
        SCALED.replace('%i, 8', '%i, 4'),
        SCALED.replace('%left = mul i64', '%left = mul nsw i64'),
        SCALED.replace('%right = mul i64', '%right = mul nuw i64'),
        SCALED.replace('%done = icmp eq', '%done = icmp samesign eq'),
        SCALED.replace('%done = icmp eq', '%done = icmp ult'),
        SCALED.replace('label %exit, label %head', 'label %head, label %exit'),
        SCALED.replace('%bound = and i64 %n, 7', '%bound = add i64 %n, 0'),
        SCALED.replace('i64 noundef %n', 'i64 %n'),
        SCALED.replace('%i, 8\n', '%i, 8, !annotation !0\n') + '\n!0 = !{!"keep"}\n',
    ]
    for i, source in enumerate(scaled_guards):
        module = parse_module(source)
        assert normalize_bounded_scaled_tests(module, 'f') == [], i
        verify(opt, directory, f'scaled-guard-{i}', printed(module))
        checked += 1
    module = parse_module(SCALED)
    changes = normalize_bounded_scaled_tests(module, 'f')
    assert len(changes) == 1 and changes[0]['bound_unsigned_range'] == [1, 7]
    verify(opt, directory, 'bounded-scaled-test', printed(module))
    return checked + 1


def laws():
    identities = 0
    for seed in range(256):
        for step in (0, 1, 2, 3, 7, 8, 127, 128, 129, 255):
            value, iteration = seed, 1
            for _ in range(514):
                assert (seed + ((iteration - 1) & 255) * step) & 255 == value
                value = (value + step) & 255
                iteration = (iteration + 1) & 255
                identities += 1
    first_exits = 0
    for bits in range(3, 9):
        modulus = 1 << bits
        for shift in range(1, bits):
            factor = 1 << shift
            for bound in range(1, (modulus - 1) // factor + 1):
                first = next(i for i in range(1, bound + 1) if (i * factor) % modulus == bound * factor)
                assert first == bound
                first_exits += 1
            # Outside the proved interval the scaled test aliases a different
            # counter value. A blanket factor cancellation would be unsound.
            assert ((1 + modulus // factor) * factor) % modulus == factor
    return identities, first_exits


def execution_program(source, projected, stride, pointer_stride):
    from check_lsr_pointer_increment_execution import signed
    bodies = {label: extract(text, 'f', label, set())[0] for label, text in [('original', source), ('projected', projected)]}
    rows = []
    mask = (1 << 64) - 1
    for seed in (0, 1, 2, 127, 255, (1 << 31) - 1, 1 << 31, (1 << 63) - 1, 1 << 63, mask - 1, mask):
        for trips in (1, 2, 3, 7, 8, 17, 31, 255, 256, 257):
            for early in (0, 1, 7, 16, 255, 256):
                count = min(trips, early) if early else trips
                value, offset, rolling = seed, 0, 0
                for _ in range(count):
                    updated = (value + stride) & mask
                    next_offset = (offset + pointer_stride) & mask
                    mixed = ((value * 131 + updated) ^ (offset * 17 + next_offset)) & mask
                    rolling = (rolling * 65599 + mixed) & mask
                    outputs = (value, updated, offset, next_offset, rolling)
                    value, offset = updated, next_offset
                fields = [f'i64 {signed(seed, 64)}', f'i16 {trips}', f'i16 {early}', f'i64 {signed(rolling, 64)}']
                fields += [f'i64 {signed(v, 64)}' for v in outputs]
                rows.append('%case {' + ', '.join(fields) + '}')
    prefix = '%case = type {i64, i16, i16, i64, i64, i64, i64, i64, i64}\n@base = global i8 0\n@out = global [5 x i64] zeroinitializer\n'
    prefix += f'@rows = private constant [{len(rows)} x %case] [' + ','.join(rows) + ']\n'
    before = field(0, 'i64', 'seed') + field(1, 'i16', 'trips') + field(2, 'i16', 'early') + field(3, 'i64', 'expected')
    after = ' %r_ok = icmp eq i64 %actual, %expected\n'
    previous = '%r_ok'
    for i in range(5):
        before += field(i + 4, 'i64', f'e{i}')
        after += f' %p{i} = getelementptr i64, ptr @out, i64 {i}\n %v{i} = load i64, ptr %p{i}\n %c{i} = icmp eq i64 %v{i}, %e{i}\n %ok{i} = and i1 {previous}, %c{i}\n'
        previous = f'%ok{i}'
    after += f' %ok = and i1 {previous}, true\n'
    main = main_loop(len(rows), bodies, before,
                     ' %actual = call i64 @$label(i64 %seed, ptr @base, i16 %trips, i16 %early, ptr @out)', after)
    return prefix + ''.join(bodies.values()) + main, len(rows) * 2


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root.resolve()))
    args.output_dir.mkdir(parents=True, exist_ok=False)
    identities, exits = laws()
    fixtures = fixture_checks(args.llvm_opt, args.output_dir)
    calls = 0
    from llvm_ir.constants import ConstantInt
    from llvm_ir.instructions import Phi
    from llvm_ir.transform import set_operand
    for i, (stride, pointer_stride) in enumerate(((3, -8), (-2, -208), (0, 0), ((1 << 63) - 1, 96), (-(1 << 63), -(1 << 63)))):
        source = SOURCE.replace('%iv, 3\n', f'%iv, {stride}\n').replace('%pv, i64 -8\n', f'%pv, i64 {pointer_stride}\n')
        module = parse_module(source)
        assert project(module)[0]['cycles'] == 2
        projected = printed(module)
        # Normalization is stable; every current/update observation remains live.
        project(module)
        assert printed(module) == projected
        program, count = execution_program(source, projected, stride, pointer_stride)
        path = args.output_dir / f'execution-{i}.ll'
        path.write_text(program)
        assert verify_run(args.llvm_opt, path).returncode == 0
        calls += count
        if i == 0:
            for control in ('stride', 'origin'):
                bad = parse_module(projected)
                update = next(iter(iteration_updates(bad, 'f')))
                if control == 'stride':
                    set_operand(update, 1, ConstantInt(type=update.type, value=2))
                else:
                    phi = update.operands[0]
                    assert isinstance(phi, Phi)
                    position = next(j for j in (0, 2) if isinstance(phi.operands[j], ConstantInt))
                    set_operand(phi, position, ConstantInt(type=phi.type, value=2))
                wrong, _ = execution_program(source, printed(bad), stride, pointer_stride)
                path = args.output_dir / f'wrong-{control}.ll'
                path.write_text(wrong)
                assert verify_run(args.llvm_opt, path).returncode == 1
    scaled = parse_module(SCALED)
    project(scaled)
    bodies = {label: extract(source, 'f', label, set())[0]
              for label, source in [('original', SCALED), ('projected', printed(scaled))]}
    from check_lsr_pointer_increment_execution import signed
    inputs = [*range(256), (1 << 31) - 1, 1 << 31, 1 << 61, (1 << 63) - 1, 1 << 63, (1 << 64) - 1]
    rows = [f'%case {{i64 {signed(n, 64)}, i64 {n & 7}}}' for n in inputs]
    program = '%case = type {i64, i64}\n' + f'@rows = constant [{len(rows)} x %case] [' + ','.join(rows) + ']\n'
    program += ''.join(bodies.values()) + main_loop(len(rows), bodies,
                field(0, 'i64', 'n') + field(1, 'i64', 'expected'), ' %actual = call i64 @$label(i64 %n)',
                ' %ok = icmp eq i64 %actual, %expected')
    path = args.output_dir / 'scaled-execution.ll'
    path.write_text(program)
    assert verify_run(args.llvm_opt, path).returncode == 0
    path = args.output_dir / 'scaled-wrong-return.ll'
    path.write_text(replace_function(program, 'projected', lambda body: re.sub(r'ret i64 %[\w.]+', 'ret i64 0', body, count=1)))
    assert verify_run(args.llvm_opt, path).returncode == 1
    report = {'verified_structural_fixtures': fixtures, 'modular_recurrence_identities': identities,
              'bounded_first_exits': exits, 'original_projected_calls': calls,
              'scaled_original_projected_calls': len(rows) * 2, 'negative_controls': 3,
              'scope': 'Plain i64 scalar/integral AS0 byte-pointer current and update views, stable variable seeds, modular integer/address wrap, early stops, all five output cells and independent rolling hashes. Abstract pointer offsets are converted to integers, never dereferenced. Actual Cholesky memory/alias/FP coverage is recorded separately. Cancelled poison dependencies and independent choices have structural guards; invalid scaled-factor cancellation is rejected.',
              'artifacts': {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in args.output_dir.glob('*.ll')}}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print({key: value for key, value in report.items() if key not in ('scope', 'artifacts')})


if __name__ == '__main__':
    main()
