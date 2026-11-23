#!/usr/bin/env python3
"""Check bounded overflow audits, exact shift domains and private pointer loads."""
import argparse
import hashlib
import json
from pathlib import Path
import sys

sys.dont_write_bytecode = True
from check_lsr_cleanup_review import links  # noqa: E402
from check_lsr_counter_phases import verify  # noqa: E402
from check_lsr_stable_base_execution import field, main_loop  # noqa: E402
from classify_lsr_differences import parse_module, printed  # noqa: E402
from lsr_integer_forms import canonicalize_literal_shifts, prove_bounded_integer_promises  # noqa: E402
from lsr_pointer_formulas import retime_private_update_loads  # noqa: E402

POINTER = '''define i64 @f(ptr %slot, ptr %out, i16 %limit) {
entry:
 %base = load volatile ptr, ptr %slot
 %start = getelementptr i8, ptr %base, i64 64
 br label %head
head:
 %p = phi ptr [%start, %entry], [%update, %latch]
 %tick = phi i16 [0, %entry], [%next, %latch]
 %hash = phi i64 [0, %entry], [%sum, %latch]
 %cap = icmp eq i16 %tick, %limit
 br i1 %cap, label %exit, label %latch
latch:
 %update = getelementptr i8, ptr %p, i64 1
 %byte = load volatile i8, ptr %update
 %index = zext i16 %tick to i64
 %address = getelementptr i8, ptr %out, i64 %index
 store i8 %byte, ptr %address
 %wide = zext i8 %byte to i64
 %rolled = mul i64 %hash, 131
 %sum = add i64 %rolled, %wide
 %next = add i16 %tick, 1
 br label %head
exit: ret i64 %hash
}
'''


def signed(n, bits):
    return (n + (1 << (bits - 1))) % (1 << bits) - (1 << (bits - 1))


def shift_checks(opt, output):
    from llvm_ir.instructions import FLAG_NSW, FLAG_NUW

    laws, calls, fixtures = 0, 0, 0
    for bits in range(1, 9):
        size, sign = 1 << bits, 1 << (bits - 1)
        for shift in range(bits):
            for flags, spelling in ((0, ''), (FLAG_NUW, 'nuw '), (FLAG_NSW, 'nsw '), (FLAG_NUW | FLAG_NSW, 'nuw nsw ')):
                source = f'define i{bits} @f(i{bits} %x) {{\n %v = shl {spelling}i{bits} %x, {shift}\n ret i{bits} %v\n}}\n'
                module = parse_module(source)
                allowed = not (flags & FLAG_NSW and shift == bits - 1)
                assert bool(canonicalize_literal_shifts(module, 'f')) == allowed
                links(module)
                for x in range(size):
                    unsigned_product, signed_product = x << shift, signed(x, bits) * (1 << shift)
                    before_poison = bool(flags & FLAG_NUW and unsigned_product >= size
                                         or flags & FLAG_NSW and not -sign <= signed_product < sign)
                    after_poison = bool(flags & FLAG_NUW and unsigned_product >= size
                                        or flags & FLAG_NSW and not -sign <= signed(x, bits) * signed(1 << shift, bits) < sign)
                    if allowed:
                        assert before_poison == after_poison
                        assert unsigned_product % size == (x * (1 << shift)) % size
                        laws += 1
                if bits != 8 or not allowed:
                    continue
                text = printed(module)
                verify(opt, output, f'shift-{shift}-{flags}', text)
                fixtures += 1
                records = [x for x in range(size)
                           if not (flags & FLAG_NUW and x << shift >= size
                                   or flags & FLAG_NSW and not -sign <= signed(x, bits) * (1 << shift) < sign)]
                rows = ','.join(f'%case {{i8 {x}, i8 {(x << shift) % size}}}' for x in records)
                bodies = {'original': source.replace('@f(', '@original('), 'projected': text.replace('@f(', '@projected(')}
                program = f'%case = type {{i8,i8}}\n@rows = constant [{len(records)} x %case] [{rows}]\n'
                program += ''.join(bodies.values()) + main_loop(len(records), bodies,
                    field(0, 'i8', 'x') + field(1, 'i8', 'expected'),
                    ' %actual = call i8 @$label(i8 %x)', ' %ok = icmp eq i8 %actual, %expected')
                verify(opt, output, f'shift-run-{shift}-{flags}', program, execute=True)
                calls += 2 * len(records)
    # The excluded sign-bit nsw case really has a different domain.
    assert not -128 <= 1 * 128 < 128 and -128 <= 1 * -128 < 128
    for shift in (8, 255):
        source = f'define i8 @f(i8 %x) {{\n %s = shl i8 %x, {shift}\n ret i8 %s\n}}\n'
        assert not canonicalize_literal_shifts(parse_module(source), 'f')
        verify(opt, output, f'bad-shift-{shift}', source)
        fixtures += 1
    return laws, calls, fixtures


def range_checks(opt, output):
    template = '''define i8 @f(i3 %x) {
 %wide = zext i3 %x to i8
 %value = shl nuw nsw i8 %wide, 2
 ret i8 %value
}
'''
    cases = [(template, 1),
             (template.replace('i3', 'i7'), 0),
             (template.replace('i3', 'i7').replace('shl nuw nsw', 'shl nuw').replace('%wide, 2', '%wide, 1'), 1),
             (template.replace('shl nuw nsw i8 %wide, 2', 'mul nsw i8 %wide, -1'), 1),
             (template.replace('shl nuw nsw i8 %wide, 2', 'mul nuw nsw i8 %wide, -1'), 0),
             (template.replace('shl nuw nsw i8 %wide, 2', 'add nuw nsw i8 %wide, 120'), 1),
             (template.replace('shl nuw nsw i8 %wide, 2', 'add nuw nsw i8 %wide, 127'), 0),
             (template.replace('shl nuw nsw i8 %wide, 2', 'add nsw i8 %wide, 200'), 1),
             (template.replace('%wide, 2\n', '%wide, 2, !annotation !0\n') + '\n!0 = !{!"keep"}\n', 0),
             (template.replace('zext i3 %x', 'zext i3 poison'), 1),
             (template.replace('i8', 'i129'), 1),
             (template.replace('%wide, 2', '%wide, 8'), 0)]
    for index, (source, count) in enumerate(cases):
        module = parse_module(source)
        before = printed(module)
        proofs = prove_bounded_integer_promises(module, 'f')
        assert len(proofs) == count, index
        assert printed(module) == before  # The executable witness keeps flags.
        assert prove_bounded_integer_promises(module, 'f', discharge=True) == proofs
        assert not prove_bounded_integer_promises(module, 'f')
        links(module)
        if 'zext i3 poison' in source:
            assert 'zext i3 poison' in printed(module)
        verify(opt, output, f'range-{index}', printed(module))
    module = parse_module(template + template.replace('@f(', '@other('))
    assert len(prove_bounded_integer_promises(module, 'f', discharge=True)) == 1
    other = next(f for f in module.functions if f.name == 'other')
    assert next(i for b in other for i in b if type(i).__name__ == 'Shl').flags
    verify(opt, output, 'range-outside-scope', printed(module))
    return len(cases) + 1


def pointer_fixtures(opt, output):
    annotation = '\n!0 = !{!"keep"}\n'
    cases = [(POINTER, 1),
             (POINTER.replace('load volatile i8', 'load atomic i8').replace('ptr %update\n', 'ptr %update monotonic, align 1\n'), 1),
             (POINTER.replace(' %update =', ' %other = ptrtoint ptr %p to i64\n %update ='), 0),
             (POINTER.replace(' %byte =', ' store ptr %update, ptr %out\n %byte ='), 0),
             (POINTER.replace('ptr %p, i64 1', 'ptr %p, i64 0'), 0),
             (POINTER.replace('%start = getelementptr', '%start = getelementptr inbounds'), 0),
             (POINTER.replace('%update = getelementptr', '%update = getelementptr inbounds'), 0),
             (POINTER.replace(' br label %head\nhead:', ' store ptr %start, ptr %out\n br label %head\nhead:'), 0),
             (POINTER.replace('[%update, %latch]\n', '[%update, %latch], !annotation !0\n') + annotation, 0),
             (POINTER.replace('ptr %p, i64 1\n', 'ptr %p, i64 1, !annotation !0\n') + annotation, 0),
             ('target datalayout = "e-p:64:64:64:32"\n' + POINTER, 0)]
    for root in ('undef', 'poison'):
        cases.append((POINTER.replace(' %base = load volatile ptr, ptr %slot\n', '').replace('ptr %base,', f'ptr {root},'), 1))
    for index, (source, expected) in enumerate(cases):
        module = parse_module(source)
        assert len(retime_private_update_loads(module, 'f')) == expected, index
        links(module)
        assert not retime_private_update_loads(module, 'f')
        result = printed(module)
        if '%base = load' in source:
            assert result.count('load volatile ptr') == 1
        verify(opt, output, f'pointer-{index}', result)
    return len(cases)


def defined_bypasses(opt, output):
    for root in ('undef', 'poison'):
        source = POINTER.replace(' %base = load volatile ptr, ptr %slot\n', '').replace('ptr %base,', f'ptr {root},')
        module = parse_module(source)
        assert len(retime_private_update_loads(module, 'f')) == 1
        program = source.replace('@f(', '@original(') + printed(module).replace('@f(', '@projected(')
        program += '''define i32 @main() {
 %a = call i64 @original(ptr null, ptr null, i16 0)
 %b = call i64 @projected(ptr null, ptr null, i16 0)
 %x = icmp eq i64 %a, 0
 %y = icmp eq i64 %b, 0
 %ok = and i1 %x, %y
 %result = select i1 %ok, i32 0, i32 1
 ret i32 %result
}
'''
        verify(opt, output, 'bypass-' + root, program, execute=True)
    return 4


def pointer_executions(opt, output):
    from check_lsr_pointer_phase_execution import replace_function

    calls = 0
    for step in (-7, -1, 1, 7):
        for origin in (-64, -1, 0, 64):
            source = POINTER.replace('ptr %base, i64 64', f'ptr %base, i64 {origin}').replace('ptr %p, i64 1', f'ptr %p, i64 {step}')
            module = parse_module(source)
            assert len(retime_private_update_loads(module, 'f')) == 1
            projected = printed(module)
            records = []
            for seed in (0, 1, 17, 127, 255):
                for n in (0, 1, 2, 3, 7, 8, 17, 32, 33):
                    h = 0
                    for i in range(n):
                        h = (h * 131 + ((512 + origin + step * (i + 1)) * 13 + seed) % 256) % (1 << 64)
                    records.append((seed, n, signed(h, 64)))
            rows = ','.join(f'%case {{i8 {seed},i16 {n},i64 {h}}}' for seed, n, h in records)
            prefix = f'%case = type {{i8,i16,i64}}\n@rows = constant [{len(records)} x %case] [{rows}]\n'
            prefix += f'''@data = global [1024 x i8] zeroinitializer
@trace = global [260 x i8] zeroinitializer
@slot = global ptr null
declare void @llvm.memset.p0.i64(ptr, i8, i64, i1 immarg)
define void @fill(i8 %seed) {{
entry: br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %x = mul i64 %i, 13
 %byte = trunc i64 %x to i8
 %value = add i8 %byte, %seed
 %p = getelementptr i8, ptr @data, i64 %i
 store i8 %value, ptr %p
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 1024
 br i1 %done, label %exit, label %loop
exit: ret void
}}
define i1 @check(i8 %seed, i16 %n) {{
entry:
 %count = zext i16 %n to i64
 br label %loop
loop:
 %i = phi i64 [0, %entry], [%next, %loop]
 %all = phi i1 [true, %entry], [%combined, %loop]
 %x = mul i64 %i, 13
 %byte = trunc i64 %x to i8
 %expected = add i8 %byte, %seed
 %p = getelementptr i8, ptr @data, i64 %i
 %actual = load i8, ptr %p
 %input_ok = icmp eq i8 %actual, %expected
 %trace_index = urem i64 %i, 260
 %written = icmp ult i64 %trace_index, %count
 %position = add i64 %trace_index, 1
 %offset = mul i64 %position, {step}
 %address = add i64 %offset, {512 + origin}
 %scaled = mul i64 %address, 13
 %low = trunc i64 %scaled to i8
 %written_byte = add i8 %low, %seed
 %wanted = select i1 %written, i8 %written_byte, i8 177
 %tp = getelementptr i8, ptr @trace, i64 %trace_index
 %got = load i8, ptr %tp
 %trace_ok = icmp eq i8 %got, %wanted
 %both = and i1 %input_ok, %trace_ok
 %combined = and i1 %all, %both
 %next = add i64 %i, 1
 %done = icmp eq i64 %next, 1024
 br i1 %done, label %exit, label %loop
exit: ret i1 %combined
}}
'''
            before = field(0, 'i8', 'seed') + field(1, 'i16', 'n') + field(2, 'i64', 'expected')
            before += ''' call void @fill(i8 %seed)
 call void @llvm.memset.p0.i64(ptr @trace, i8 177, i64 260, i1 false)
 %base = getelementptr i8, ptr @data, i64 512
 store ptr %base, ptr @slot
'''
            bodies = {'original': source.replace('@f(', '@original('), 'projected': projected.replace('@f(', '@projected(')}
            after = ''' %memory = call i1 @check(i8 %seed, i16 %n)
 %returned = icmp eq i64 %actual, %expected
 %saved = load ptr, ptr @slot
 %same = icmp eq ptr %saved, %base
 %both = and i1 %memory, %returned
 %ok = and i1 %both, %same'''
            program = prefix + ''.join(bodies.values()) + main_loop(len(records), bodies, before,
                ' %actual = call i64 @$label(ptr @slot, ptr @trace, i16 %n)', after)
            verify(opt, output, f'load-run-{step}-{origin}', program, execute=True)
            calls += 2 * len(records)
            if step == 1 and origin == 64:
                wrong = replace_function(program, 'projected', lambda s: s.replace('ptr %base, i64 65', 'ptr %base, i64 64'))
                assert wrong != program
                verify(opt, output, 'wrong-load-origin', wrong, execute=True, success=False)
    return calls


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--python-root', type=Path, default=Path(__file__).resolve().parent.parent / "python")
    parser.add_argument('--llvm-opt', type=Path, required=True)
    parser.add_argument('--output-dir', type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.python_root))
    args.output_dir.mkdir(parents=True, exist_ok=False)
    laws, arithmetic_calls, shifts = shift_checks(args.llvm_opt, args.output_dir)
    ranges = range_checks(args.llvm_opt, args.output_dir)
    pointers = pointer_fixtures(args.llvm_opt, args.output_dir)
    calls = pointer_executions(args.llvm_opt, args.output_dir)
    bypasses = defined_bypasses(args.llvm_opt, args.output_dir)
    report = {'shift_poison_domain_laws': laws, 'defined_shift_calls': arithmetic_calls,
              'shift_fixtures': shifts, 'range_fixtures': ranges, 'pointer_fixtures': pointers,
              'pointer_stream_calls': calls, 'defined_controls': 1,
              'defined_undef_poison_bypass_calls': bypasses,
              'sources_sha256': {name: hashlib.sha256(Path(__file__).with_name(name).read_bytes()).hexdigest()
                                 for name in (Path(__file__).name, 'lsr_integer_forms.py', 'lsr_pointer_formulas.py')},
              'scope': 'Exact shift/multiply bit and poison domains at reduced widths; admitted defined i8 calls; unconditional range audit separate from executable promises; private pointer load phases retain a single opaque seed read. Actual reduced pointer reads/traces, all input storage and untouched trace cells checked. Undef/poison fixtures are structural except four defined zero-trip bypass calls, which never access the invalid pointers. No corpus application execution.'}
    (args.output_dir / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    print({k: v for k, v in report.items() if k not in ('sources_sha256', 'scope')})


if __name__ == '__main__':
    main()
